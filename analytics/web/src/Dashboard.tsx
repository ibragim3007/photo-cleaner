import { useEffect, useState } from "react";
import { ActivityPage } from "./ActivityPage";
import { ApiError, signOut, type User } from "./api";
import { CountriesPage } from "./CountriesPage";
import { country } from "./format";
import { FeedbackPage } from "./FeedbackPage";
import { HomePage } from "./HomePage";
import { Icon, type IconName } from "./icons";
import { environments } from "./labels";
import { OnboardingPage } from "./OnboardingPage";
import { OverviewPage } from "./OverviewPage";
import { PaywallPage } from "./PaywallPage";
import { PeoplePage } from "./PeoplePage";
import { PersonPage } from "./PersonPage";
import { fetchFilterOptions, fetchReport, type Environment, type FilterOption, type Filters, type Reports } from "./reports";
import { RetentionPage } from "./RetentionPage";
import { SubscriptionsPage } from "./SubscriptionsPage";

type ReportPage = keyof Reports;
type Page = ReportPage | "people";

const groups: [title: string, pages: Page[]][] = [
  ["Аналитика", ["overview", "activity", "retention", "countries", "people"]],
  ["Путь человека", ["onboarding", "home", "feedback"]],
  ["Деньги", ["paywall", "subscriptions"]],
];

/** `note` says whom the page's period is about. */
const pages: Record<Page, { name: string; title: string; note?: string }> = {
  overview: { name: "Обзор", title: "Как дела у приложения" },
  activity: { name: "Активность", title: "Что делают за визит", note: "Визиты, начатые за этот период" },
  retention: { name: "Удержание", title: "Кто возвращается", note: "Люди, у которых нужный день после установки пришёлся на этот период. Сегодняшний не считается: он ещё не закончился" },
  countries: { name: "Страны", title: "Откуда люди", note: "Люди, которые открывали приложение за этот период" },
  people: { name: "Люди и устройства", title: "Люди и устройства" },
  onboarding: { name: "Онбординг", title: "Онбординг", note: "Люди, которые установили приложение за этот период" },
  home: { name: "Главная", title: "Главный экран", note: "Люди, которые впервые попали на главную за этот период" },
  feedback: { name: "Отзывы", title: "Отзывы", note: "Вопрос «Нравится ли вам CleanMe?» после очистки и отзывы, присланные за этот период" },
  paywall: { name: "Пейвол", title: "Пейвол и подарок", note: "Пейволы, показанные за этот период" },
  subscriptions: { name: "Подписки", title: "Подписки", note: "Подписки, оформленные за этот период, и всё, что с ними было потом" },
};

const periods: [number | null, string][] = [[1, "Сегодня"], [7, "7 дней"], [30, "30 дней"], [90, "90 дней"], [null, "Всё время"]];

interface Place {
  page: Page;
  /** Someone's own page. */
  person?: string;
}

function placeFromAddress(): Place {
  const [page, id] = location.hash.slice(1).split("/");
  if (page === "person" && id) return { page: "people", person: decodeURIComponent(id) };
  return { page: page && Object.hasOwn(pages, page) ? (page as Page) : "overview" };
}

export function Dashboard({ user, onSignOut }: { user: User; onSignOut: () => void }) {
  const [{ page, person }, setPlace] = useState(placeFromAddress);
  const [options, setOptions] = useState<FilterOption[]>();
  const [filters, setFilters] = useState<Filters>();
  const [error, setError] = useState<string>();
  const { title, note } = pages[page];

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
        setFilters({ environment: environment ?? "appstore", days: 7, version: null, country: null });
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

  /** The same filters as a new object: whatever depends on them loads again. */
  function refresh() {
    setError(undefined);
    setFilters((filters) => filters && { ...filters });
  }

  const source = options?.find((option) => option.environment === filters?.environment);
  return (
    <div className="frame">
      <aside className="sidebar">
        <a className="brand" href="#overview">
          <img src="/logo.png" alt="" />
          <span>CleanMe<br />Аналитика</span>
        </a>
        {filters && (
          <select
            className="country" aria-label="Страна" value={filters.country ?? ""}
            onChange={(event) => setFilters({ ...filters, country: event.target.value || null })}
          >
            <option value="">Все страны</option>
            {[...(source?.countries ?? [])].map((code) => [code, country(code)] as const).sort((a, b) => a[1].localeCompare(b[1], "ru"))
              .map(([code, name]) => <option key={code} value={code}>{name}</option>)}
          </select>
        )}
        <nav aria-label="Разделы">
          {groups.map(([title, keys]) => (
            <section key={title}>
              <h2>{title}</h2>
              {keys.map((key) => (
                <a key={key} href={`#${key}`} aria-current={key === page ? "page" : undefined}>
                  <Icon name={key satisfies IconName} />
                  {pages[key].name}
                </a>
              ))}
            </section>
          ))}
        </nav>
        <button type="button" className="sign-out" onClick={leave}>
          <Icon name="exit" />
          Выйти <span>{user.login}</span>
        </button>
      </aside>

      <main className="page">
        <header className="page-head">
          <div>
            <p className="kicker">Аналитика приложения</p>
            <h1>{person ? "Путь человека" : title}</h1>
          </div>
          {!person && <button type="button" className="refresh" onClick={refresh}><Icon name="refresh" />Обновить</button>}
        </header>
        {error && <p className="error" role="alert">{error}</p>}
        {person && <PersonPage id={person} onFail={fail} />}
        {!person && options && filters && (
          <>
            <FilterRow options={options} filters={filters} page={page} onChange={setFilters} />
            {note && <p className="period-note">{note}</p>}
            {filters.environment === "demo" && (
              <p className="banner">Это демо-данные: люди придуманы, чтобы посмотреть на экраны. Выводов по ним делать нельзя.</p>
            )}
            {page === "people"
              ? <PeoplePage filters={filters} onFail={fail} />
              : <ReportView key={page} page={page} filters={filters} onFail={fail} />}
          </>
        )}
      </main>
    </div>
  );
}

function FilterRow({ options, filters, page, onChange }: {
  options: FilterOption[]; filters: Filters; page: Page; onChange: (filters: Filters) => void;
}) {
  const versions = options.find((option) => option.environment === filters.environment)?.versions ?? [];
  return (
    <div className="filters">
      {page !== "people" && (
        <div className="segments" role="group" aria-label="Период">
          {periods.map(([days, label]) => (
            <button key={label} type="button" aria-pressed={filters.days === days} onClick={() => onChange({ ...filters, days })}>
              {/* Retention counts only the days that are over. */}
              {days === 1 && page === "retention" ? "Вчера" : label}
            </button>
          ))}
        </div>
      )}
      <select
        aria-label="Версия, с которой человек начал" title="Версия, с которой человек начал" value={filters.version ?? ""}
        onChange={(event) => onChange({ ...filters, version: event.target.value || null })}
      >
        <option value="">Все версии</option>
        {versions.map((version) => <option key={version} value={version}>Версия {version}</option>)}
      </select>
      <select
        className="source" aria-label="Данные" value={filters.environment}
        onChange={(event) => onChange({ ...filters, environment: event.target.value as Environment, version: null, country: null })}
      >
        {(Object.entries(environments) as [Environment, string][]).map(([key, label]) => {
          const installs = options.find((option) => option.environment === key)?.installs ?? 0;
          return <option key={key} value={key} disabled={installs === 0 && key !== filters.environment}>{label}{installs === 0 ? " — пусто" : ""}</option>;
        })}
      </select>
    </div>
  );
}

/** The report of a page. While another one loads, the previous stays up, dimmed. */
function ReportView({ page, filters, onFail }: { page: ReportPage; filters: Filters; onFail: (reason: unknown, text: string) => void }) {
  const [report, setReport] = useState<Reports[ReportPage]>();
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
              : page === "feedback"
                ? "Вопрос приложение задаёт не раньше третьей очистки и не в первый день."
                : "Они появятся, как только приложение пришлёт первые."}{" "}
            Попробуйте другой период, страну или источник данных.
          </p>
        </div>
      ) : (
        <PageView page={page} report={report} />
      )}
    </div>
  );
}

function PageView({ page, report }: { page: ReportPage; report: Reports[ReportPage] }) {
  switch (page) {
    case "overview": return <OverviewPage report={report as Reports["overview"]} />;
    case "activity": return <ActivityPage report={report as Reports["activity"]} />;
    case "retention": return <RetentionPage report={report as Reports["retention"]} />;
    case "countries": return <CountriesPage report={report as Reports["countries"]} />;
    case "onboarding": return <OnboardingPage report={report as Reports["onboarding"]} />;
    case "home": return <HomePage report={report as Reports["home"]} />;
    case "feedback": return <FeedbackPage report={report as Reports["feedback"]} />;
    case "paywall": return <PaywallPage report={report as Reports["paywall"]} />;
    case "subscriptions": return <SubscriptionsPage report={report as Reports["subscriptions"]} />;
  }
}

function isEmpty(page: ReportPage, report: Reports[ReportPage]): boolean {
  switch (page) {
    // Its strip is about the present moment, whatever the period.
    case "overview": return (report as Reports["overview"]).live.month === 0 && (report as Reports["overview"]).now.visits === 0;
    case "activity": return (report as Reports["activity"]).now.visits === 0;
    case "retention": return (report as Reports["retention"]).cohorts.length === 0 && (report as Reports["retention"]).curve.length === 0;
    case "countries": return (report as Reports["countries"]).countries.length === 0;
    case "onboarding": return (report as Reports["onboarding"]).totals.started === 0;
    case "home": return (report as Reports["home"]).totals.people === 0;
    case "feedback": {
      const { shown, yes, no, later, sent } = (report as Reports["feedback"]).totals;
      return shown + yes + no + later + sent === 0;
    }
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
