import { useEffect, useState } from "react";
import { ApiError, signOut, type User } from "./api";
import { HomePage } from "./HomePage";
import { environments } from "./labels";
import { OnboardingPage } from "./OnboardingPage";
import { PaywallPage } from "./PaywallPage";
import { PersonPage } from "./PersonPage";
import { fetchFilterOptions, fetchReport, type Environment, type FilterOption, type Filters, type Reports } from "./reports";
import { SubscriptionsPage } from "./SubscriptionsPage";

type Page = keyof Reports;

const pages: [Page, string][] = [["onboarding", "Онбординг"], ["home", "Главная"], ["paywall", "Пейвол"], ["subscriptions", "Подписки"]];
const periods: [number | null, string][] = [[7, "7 дней"], [30, "30 дней"], [90, "90 дней"], [null, "Всё время"]];

/** Whom each page's period is about. */
const periodNotes: Record<Page, string> = {
  onboarding: "Люди, которые установили приложение за этот период",
  home: "Люди, которые впервые попали на главную за этот период",
  paywall: "Пейволы, показанные за этот период",
  subscriptions: "Подписки, оформленные за этот период, и всё, что с ними было потом",
};

interface Place {
  page: Page;
  /** Someone's own page, opened from the subscriptions. */
  person?: string;
}

function placeFromAddress(): Place {
  const [page, id] = location.hash.slice(1).split("/");
  if (page === "person" && id) return { page: "subscriptions", person: decodeURIComponent(id) };
  return { page: pages.find(([key]) => key === page)?.[0] ?? "onboarding" };
}

export function Dashboard({ user, onSignOut }: { user: User; onSignOut: () => void }) {
  const [{ page, person }, setPlace] = useState(placeFromAddress);
  const [options, setOptions] = useState<FilterOption[]>();
  const [filters, setFilters] = useState<Filters>();
  const [error, setError] = useState<string>();

  /** An expired session leads back to the sign-in page. */
  function fail(reason: unknown, text: string) {
    if (reason instanceof ApiError && reason.status === 401) onSignOut();
    else setError(text);
  }

  useEffect(() => {
    const follow = () => {
      setPlace(placeFromAddress());
      setError(undefined);
      scrollTo(0, 0);
    };
    addEventListener("hashchange", follow);
    return () => removeEventListener("hashchange", follow);
  }, []);

  useEffect(() => {
    fetchFilterOptions()
      .then((options) => {
        setOptions(options);
        // Real people first; the sample only while there's nobody else.
        const order = Object.keys(environments) as Environment[];
        const environment = order.find((key) => options.some((option) => option.environment === key));
        setFilters({ environment: environment ?? "appstore", days: 30, version: null });
      })
      .catch((reason) => fail(reason, "Не получилось загрузить данные. Обновите страницу"));
  }, []);

  async function leave() {
    try {
      await signOut();
      onSignOut();
    } catch {
      setError("Не получилось выйти. Попробуйте ещё раз");
    }
  }

  return (
    <>
      <header className="topbar">
        <h1>Аналитика</h1>
        <nav aria-label="Разделы">
          {pages.map(([key, label]) => (
            <a key={key} href={`#${key}`} aria-current={key === page ? "page" : undefined}>
              {label}
            </a>
          ))}
        </nav>
        <span className="user">{user.login}</span>
        <button type="button" onClick={leave}>Выйти</button>
      </header>
      <main className="page">
        {error && <p className="error" role="alert">{error}</p>}
        {person && <PersonPage id={person} onFail={fail} />}
        {!person && options && filters && (
          <>
            <FilterRow options={options} filters={filters} note={periodNotes[page]} onChange={setFilters} />
            {filters.environment === "demo" && (
              <p className="banner">Это демо-данные: люди придуманы, чтобы посмотреть на экраны. Выводов по ним делать нельзя.</p>
            )}
            <ReportView key={page} page={page} filters={filters} onFail={fail} />
          </>
        )}
      </main>
    </>
  );
}

function FilterRow({ options, filters, note, onChange }: {
  options: FilterOption[]; filters: Filters; note: string; onChange: (filters: Filters) => void;
}) {
  const versions = options.find((option) => option.environment === filters.environment)?.versions ?? [];
  return (
    <div className="filters">
      <div className="segments" role="group" aria-label="Период">
        {periods.map(([days, label]) => (
          <button key={label} type="button" aria-pressed={filters.days === days} onClick={() => onChange({ ...filters, days })}>
            {label}
          </button>
        ))}
      </div>
      <label>
        Данные
        <select value={filters.environment} onChange={(event) => onChange({ ...filters, environment: event.target.value as Environment, version: null })}>
          {(Object.entries(environments) as [Environment, string][]).map(([key, label]) => {
            const installs = options.find((option) => option.environment === key)?.installs ?? 0;
            return <option key={key} value={key} disabled={installs === 0 && key !== filters.environment}>{label}{installs === 0 ? " — пусто" : ""}</option>;
          })}
        </select>
      </label>
      <label>
        Версия
        <select value={filters.version ?? ""} onChange={(event) => onChange({ ...filters, version: event.target.value || null })}>
          <option value="">Все</option>
          {versions.map((version) => <option key={version}>{version}</option>)}
        </select>
      </label>
      <span className="filters-note">{note}</span>
    </div>
  );
}

/** The report of a page. While another one loads, the previous stays up, dimmed. */
function ReportView({ page, filters, onFail }: { page: Page; filters: Filters; onFail: (reason: unknown, text: string) => void }) {
  const [report, setReport] = useState<Reports[Page]>();
  const [isLoading, setIsLoading] = useState(true);

  useEffect(() => {
    let isCurrent = true;
    setIsLoading(true);
    fetchReport(page, filters)
      .then((report) => isCurrent && setReport(report))
      .catch((reason) => isCurrent && onFail(reason, "Не получилось загрузить отчёт. Обновите страницу"))
      .finally(() => isCurrent && setIsLoading(false));
    return () => {
      isCurrent = false;
    };
  }, [page, filters]);

  if (!report) return isLoading ? <p className="splash">Считаем…</p> : null;
  return (
    <div className={isLoading ? "report loading" : "report"} aria-busy={isLoading}>
      {isEmpty(page, report) ? (
        <div className="empty">
          <h2>Событий за это время нет</h2>
          <p>
            {page === "subscriptions"
              ? "О подписках сообщает RevenueCat: они появятся, когда в нём включён вебхук и кто-нибудь купит Premium."
              : "Они появятся, как только приложение пришлёт первые."}{" "}
            Попробуйте другой период или источник данных.
          </p>
        </div>
      ) : (
        <PageView page={page} report={report} />
      )}
    </div>
  );
}

function PageView({ page, report }: { page: Page; report: Reports[Page] }) {
  switch (page) {
    case "onboarding": return <OnboardingPage report={report as Reports["onboarding"]} />;
    case "home": return <HomePage report={report as Reports["home"]} />;
    case "paywall": return <PaywallPage report={report as Reports["paywall"]} />;
    case "subscriptions": return <SubscriptionsPage report={report as Reports["subscriptions"]} />;
  }
}

function isEmpty(page: Page, report: Reports[Page]): boolean {
  switch (page) {
    case "onboarding": return (report as Reports["onboarding"]).totals.started === 0;
    case "home": return (report as Reports["home"]).totals.people === 0;
    case "paywall": {
      const { totals, gate } = report as Reports["paywall"];
      return totals.shows === 0 && gate.gated === 0;
    }
    case "subscriptions": {
      const { totals, unlinked } = report as Reports["subscriptions"];
      return totals.subscriptions === 0 && unlinked === 0;
    }
  }
}
