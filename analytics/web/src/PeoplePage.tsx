import { useEffect, useState } from "react";
import { Card, Switch } from "./charts";
import { ago, country, flag, language, number, plural, time } from "./format";
import { fetchPeople, type Filters, type PeopleQuery, type PeopleReport } from "./reports";

const plans = [["all", "Все"], ["premium", "Premium"], ["free", "Бесплатно"]] as const;
/** Typing pauses this long before the search goes out. */
const searchDelay = 300;

export function PeoplePage({ filters, onFail }: { filters: Filters; onFail: (reason: unknown, text: string) => void }) {
  const [query, setQuery] = useState<PeopleQuery>({ plan: null, search: "", page: 1 });
  const [text, setText] = useState("");
  const [report, setReport] = useState<PeopleReport>();
  const [isLoading, setIsLoading] = useState(true);

  useEffect(() => {
    const search = text.trim();
    if (search === query.search) return;
    const timer = setTimeout(() => setQuery((query) => ({ ...query, search, page: 1 })), searchDelay);
    return () => clearTimeout(timer);
  }, [text, query.search]);

  // Other people: back to their first page.
  useEffect(() => setQuery((query) => (query.page === 1 ? query : { ...query, page: 1 })), [filters.environment, filters.version, filters.country]);

  useEffect(() => {
    let isCurrent = true;
    setIsLoading(true);
    fetchPeople(filters, query)
      .then((report) => isCurrent && setReport(report))
      .catch((reason) => isCurrent && onFail(reason, "Не получилось загрузить людей. Обновите страницу"))
      .finally(() => isCurrent && setIsLoading(false));
    return () => {
      isCurrent = false;
    };
  }, [filters, query]);

  if (!report) return isLoading ? <p className="splash">Считаем…</p> : null;
  const pages = Math.max(1, Math.ceil(report.total / report.pageSize));

  return (
    <div className={isLoading ? "report loading" : "report"} aria-busy={isLoading}>
      <Card
        title="Устройства" note={`${plural(report.total, "устройство", "устройства", "устройств")}, сначала те, кто заходил недавно. Нажмите на строку, чтобы увидеть весь путь`}
        action={
          <div className="people-tools">
            <input type="search" aria-label="Поиск" placeholder="ID или модель" value={text} onChange={(event) => setText(event.target.value)} spellCheck={false} />
            <Switch
              label="План" options={plans} value={query.plan ?? "all"}
              onChange={(plan) => setQuery({ ...query, plan: plan === "all" ? null : plan, page: 1 })}
            />
          </div>
        }
      >
        {report.people.length === 0 ? <p className="empty-chart">Никого не нашлось</p> : (
          <div className="table-scroll">
            <table className="people">
              <thead>
                <tr>
                  {["Устройство", "План", "Версия", "Язык", "Страна", "Визитов", "Событий", "Впервые", "Заходил"].map((title) => <th key={title} scope="col">{title}</th>)}
                </tr>
              </thead>
              <tbody>
                {report.people.map((row) => (
                  <tr key={row.id}>
                    <th scope="row">
                      <a href={`#person/${row.id}`}>{row.device ?? "iPhone"}</a> <code>{row.id.slice(0, 8)}</code>
                    </th>
                    <td>{row.isPremium ? <span className="badge">PREMIUM</span> : <span className="quiet">Бесплатно</span>}</td>
                    <td>{row.version}</td>
                    <td title={language(row.language)}>{row.language?.toUpperCase() ?? "—"}</td>
                    <td>{row.country ? <><span className="flag-icon">{flag(row.country)}</span> {country(row.country)}</> : "—"}</td>
                    <td>{number(row.visits)}</td>
                    <td>{number(row.events)}</td>
                    <td>{time(row.firstSeenAt)}</td>
                    <td title={time(row.lastSeenAt)}>{ago(row.lastSeenAt)}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
        {pages > 1 && (
          <nav className="pager" aria-label="Страницы">
            <button type="button" disabled={query.page === 1} onClick={() => setQuery({ ...query, page: query.page - 1 })}>← Назад</button>
            <span>{number(query.page)} из {number(pages)}</span>
            <button type="button" disabled={query.page >= pages} onClick={() => setQuery({ ...query, page: query.page + 1 })}>Дальше →</button>
          </nav>
        )}
      </Card>
    </div>
  );
}
