import type { ReactNode } from "react";
import { fewPeople, number, percent, share } from "./format";

export function Card({ title, note, children, wide }: { title: string; note?: ReactNode; children: ReactNode; wide?: boolean }) {
  return (
    <section className={wide ? "card wide" : "card"}>
      <h2>{title}</h2>
      {note && <p className="note">{note}</p>}
      {children}
    </section>
  );
}

export function Tile({ label, value, note, isMain }: { label: string; value: string; note?: ReactNode; isMain?: boolean }) {
  return (
    <div className={isMain ? "tile main" : "tile"}>
      <span className="tile-label">{label}</span>
      <strong className="tile-value">{value}</strong>
      {note && <span className="tile-note">{note}</span>}
    </div>
  );
}

export interface Bar {
  key: string;
  label: string;
  value: number;
  /** Quieter: what didn't happen, "unknown" and the like. */
  isMuted?: boolean;
  /** Under the label. */
  note?: string;
}

/** Ranked bars: each value next to its bar, and its share of `whole`. */
export function Bars({ bars, whole, empty = "Пока никто" }: { bars: Bar[]; whole: number; empty?: string }) {
  if (bars.every((bar) => bar.value === 0)) return <p className="empty-chart">{empty}</p>;
  return (
    <ul className="bars">
      {bars.map((bar) => (
        <li key={bar.key} className={bar.isMuted ? "muted" : undefined}>
          <span className="bar-label">
            {bar.label}
            {bar.note && <small>{bar.note}</small>}
          </span>
          <span className="bar-track">
            <span className="bar-fill" style={{ width: `${share(bar.value, whole) * 100}%` }} />
          </span>
          <span className="bar-share">{percent(bar.value, whole)}</span>
          <span className="bar-count">{number(bar.value)}</span>
        </li>
      ))}
    </ul>
  );
}

export interface Column {
  key: string | number;
  label: string;
  value: number;
  /** On the cap; the value itself if left out. */
  text?: string;
  /** Too few people for the figure to mean much. */
  isWeak?: boolean;
  /** Lines of the tooltip and columns of the table. */
  details: [name: string, value: string][];
}

/** Columns with a tooltip each and the same numbers as a table. */
export function Columns({ columns, axis }: { columns: Column[]; axis: string }) {
  const top = Math.max(...columns.map((column) => column.value), 0);
  if (top === 0) return <p className="empty-chart">Пока нет данных</p>;
  return (
    <>
      <ol className="columns" aria-label={axis}>
        {columns.map((column) => (
          <li key={column.key} className={column.isWeak ? "weak" : undefined} tabIndex={0} aria-label={`${column.label}: ${column.details.map((detail) => detail.join(" ")).join(", ")}`}>
            <span className="column-plot">
              <span className="column-value">{column.text ?? number(column.value)}</span>
              <span className="column-fill" style={{ height: `calc((100% - var(--cap)) * ${column.value / top})` }} />
            </span>
            <span className="column-label">{column.label}</span>
            <span className="tip" aria-hidden="true">
              {column.details.map(([name, value]) => (
                <span key={name}>
                  <strong>{value}</strong> {name}
                </span>
              ))}
              {column.isWeak && <span>мало данных</span>}
            </span>
          </li>
        ))}
      </ol>
      <p className="axis">{axis}</p>
      <details className="as-table">
        <summary>Таблицей</summary>
        <Table
          head={[axis, ...(columns[0]?.details.map(([name]) => name) ?? [])]}
          rows={columns.map((column) => ({ key: column.key, cells: [column.label, ...column.details.map(([, value]) => value)] }))}
        />
      </details>
    </>
  );
}

export interface Part {
  key: string;
  label: string;
  value: number;
  /** A step of the ordinal ramp, or the gray of "didn't happen". */
  tone: 1 | 2 | 3 | "none";
}

/** One whole split into ordered parts, with the figures in the legend. */
export function SplitBar({ parts }: { parts: Part[] }) {
  const whole = parts.reduce((sum, part) => sum + part.value, 0);
  if (whole === 0) return <p className="empty-chart">Пока нет данных</p>;
  return (
    <div className="split">
      <div className="split-bar" role="img" aria-label={parts.map((part) => `${part.label}: ${percent(part.value, whole)}`).join(", ")}>
        {parts.filter((part) => part.value > 0).map((part) => (
          <span key={part.key} data-tone={part.tone} style={{ flexGrow: part.value }} title={`${part.label}: ${number(part.value)}`} />
        ))}
      </div>
      <ul>
        {parts.map((part) => (
          <li key={part.key}>
            <span className="swatch" data-tone={part.tone} />
            <span>{part.label}</span>
            <strong>{percent(part.value, whole)}</strong>
            <span className="count">{number(part.value)}</span>
          </li>
        ))}
      </ul>
    </div>
  );
}

export function Table({ head, rows }: { head: string[]; rows: { key: string | number; cells: ReactNode[] }[] }) {
  return (
    <div className="table-scroll">
      <table>
        <thead>
          <tr>
            {head.map((title) => (
              <th key={title} scope="col">{title}</th>
            ))}
          </tr>
        </thead>
        <tbody>
          {rows.map((row) => (
            <tr key={row.key}>
              {row.cells.map((cell, index) => (index === 0 ? <th key={index} scope="row">{cell}</th> : <td key={index}>{cell}</td>))}
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}

/** A share as a figure and a small bar on a scale common to the table; quiet when there are too few people. */
export function Rate({ part, whole, top }: { part: number; whole: number; top: number }) {
  if (whole === 0) return "—";
  const isWeak = whole < fewPeople;
  return (
    <span className={isWeak ? "rate weak" : "rate"} title={isWeak ? "Мало людей: доля ещё ни о чём не говорит" : undefined}>
      <span className="rate-track">
        <span className="rate-fill" style={{ width: `${top > 0 ? Math.min(1, share(part, whole) / top) * 100 : 0}%` }} />
      </span>
      <strong>{percent(part, whole)}</strong>
      {isWeak && <small>мало данных</small>}
    </span>
  );
}
