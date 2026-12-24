import { useState } from "react";
import { Bars, Card, SplitBar, Switch, Tile } from "./charts";
import { country, dateTime, flag, number, percent, plural } from "./format";
import { feedbackReason } from "./labels";
import type { FeedbackReport } from "./reports";

const kinds = [["all", "Все"], ["text", "С текстом"]] as const;

export function FeedbackPage({ report }: { report: FeedbackReport }) {
  const { totals, reasons, entries } = report;
  const [kind, setKind] = useState<"all" | "text">("all");
  const [reason, setReason] = useState("");
  const answered = totals.yes + totals.no;
  // A reason chosen before may be missing from another period.
  const chosen = reasons.some((row) => row.key === reason) ? reason : "";
  const list = entries.filter((entry) => (kind === "all" || entry.text) && (!chosen || entry.reasons.includes(chosen)));

  return (
    <>
      <div className="tiles">
        <Tile isMain label="Отзывов" value={number(totals.sent)} note={`${number(totals.withText)} с текстом`} />
        <Tile label="Показали вопрос" value={number(totals.shown)} note="«Нравится ли вам CleanMe?»" />
        <Tile label="Нравится" value={percent(totals.yes, answered)} note={`${number(totals.yes)} из ${number(answered)} ответивших`} />
        <Tile label="Не очень" value={percent(totals.no, answered)} note={`${number(totals.no)} из ${number(answered)} ответивших`} />
      </div>

      <div className="cards">
        <Card title="Что ответили" note="После «Да» iOS может показать оценку со звёздами. Поставили её или нет, Apple не сообщает">
          <SplitBar
            parts={[
              { key: "yes", label: "Да, нравится", value: totals.yes, tone: 3 },
              { key: "no", label: "Не очень", value: totals.no, tone: 2 },
              { key: "later", label: "Закрыли крестиком", value: totals.later, tone: 1 },
              // Shown before the period began, answered within it: never below zero.
              { key: "none", label: "Вышли, не ответив", value: Math.max(0, totals.shown - answered - totals.later), tone: "none" },
            ]}
          />
        </Card>
        <Card title="Что не понравилось" note="Доля отзывов с этой причиной. В одном отзыве их бывает несколько">
          <Bars
            whole={totals.sent} empty="Причин пока не выбирали"
            bars={reasons.map((row) => ({ key: row.key, label: feedbackReason(row.key), value: row.count }))}
          />
        </Card>
      </div>

      <Card
        title="Все отзывы"
        note={entries.length < totals.sent ? `Последние ${number(entries.length)} из ${number(totals.sent)}` : "Сначала новые. Нажмите на устройство, чтобы увидеть весь путь человека"}
        action={
          <div className="people-tools">
            <select aria-label="Причина" value={chosen} onChange={(event) => setReason(event.target.value)}>
              <option value="">Все причины</option>
              {reasons.map((row) => <option key={row.key} value={row.key}>{feedbackReason(row.key)}</option>)}
            </select>
            <Switch label="Какие отзывы" options={kinds} value={kind} onChange={setKind} />
          </div>
        }
      >
        {list.length === 0 ? <p className="empty-chart">{entries.length === 0 ? "Отзывов за это время нет" : "Таких отзывов нет"}</p> : (
          <>
            {list.length < entries.length && <p className="note">{plural(list.length, "отзыв", "отзыва", "отзывов")}</p>}
            <ul className="feedback">
              {list.map((entry) => (
                <li key={entry.id}>
                  {entry.text && <p className="feedback-text">{entry.text}</p>}
                  {entry.reasons.length > 0 && (
                    <ul className="feedback-reasons">
                      {entry.reasons.map((key) => <li key={key}>{feedbackReason(key)}</li>)}
                    </ul>
                  )}
                  <p className="feedback-from">
                    <time dateTime={entry.at}>{dateTime(entry.at)}</time>
                    <a href={`#person/${entry.installId}`}>{entry.device ?? "iPhone"}</a>
                    <span>Версия {entry.version}</span>
                    {entry.country && <span><span className="flag-icon">{flag(entry.country)}</span>{country(entry.country)}</span>}
                    {entry.isPremium && <span className="badge">PREMIUM</span>}
                  </p>
                </li>
              ))}
            </ul>
          </>
        )}
      </Card>
    </>
  );
}
