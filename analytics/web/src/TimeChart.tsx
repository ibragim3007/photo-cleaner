import { useEffect, useRef, useState, type KeyboardEvent, type PointerEvent } from "react";
import { Table } from "./charts";
import { amount, bucketName, bucketTick, decimal, duration, isHourly, number } from "./format";

export type Tone = "violet" | "orange" | "green";

export interface Series {
  label: string;
  tone: Tone;
  values: number[];
}

/** What the figures are: decides their looks and where the grid lines go. */
export type Unit = "count" | "average" | "time" | "share";

const show: Record<Unit, (value: number) => string> = {
  count: number,
  average: decimal,
  time: (value) => (value === 0 ? "0" : duration(value)),
  share: (value) => amount(value * 100) + "%",
};

const margin = { top: 12, right: 8, bottom: 26, left: 44 };
/** Past this many points columns are too thin to tell apart. */
const columnLimit = 60;

/** Round grid lines from zero to just above `top`. */
export function ticks(top: number, unit: Unit): number[] {
  const rough = (top || 1) / 4;
  let step: number;
  if (unit === "time") {
    step = [1, 2, 5, 10, 15, 30, 60, 120, 300, 600, 900, 1800, 3600, 7200, 14_400].find((step) => step >= rough) ?? Math.ceil(rough / 3600) * 3600;
  } else {
    const power = 10 ** Math.floor(Math.log10(rough));
    step = [1, 2, 5, 10].map((part) => part * power).find((step) => step >= rough * 0.999)!;
    if (unit === "count") step = Math.max(1, step);
  }
  const count = Math.max(1, Math.ceil((top || step) / step - 0.001));
  return Array.from({ length: count + 1 }, (_, index) => index * step);
}

/** A smooth line that never rises above or dips below the points themselves. */
function curve(points: [x: number, y: number][]): string {
  const slopes = points.slice(1).map(([x, y], index) => (y - points[index]![1]) / (x - points[index]![0]));
  const tangents = points.map((_, index) => {
    const [before, after] = [slopes[index - 1], slopes[index]];
    if (before === undefined || after === undefined) return before ?? after ?? 0;
    return before * after <= 0 ? 0 : (2 * before * after) / (before + after);
  });
  return points.reduce((path, [x, y], index) => {
    if (index === 0) return `M${x},${y}`;
    const [x0, y0] = points[index - 1]!;
    const third = (x - x0) / 3;
    return `${path}C${x0 + third},${y0 + tangents[index - 1]! * third} ${x - third},${y - tangents[index]! * third} ${x},${y}`;
  }, "");
}

/** Figures over time (`at` are local dates), or over anything else that has `names`. */
export function TimeChart({ at, names, series, unit = "count", kind = "area", height = 260, axis = "Дата" }: {
  at?: string[]; names?: { tick: string; name: string }[]; series: Series[]; unit?: Unit; kind?: "area" | "columns"; height?: number; axis?: string;
}) {
  const frame = useRef<HTMLDivElement>(null);
  const [width, setWidth] = useState(0);
  const [active, setActive] = useState<number>();

  useEffect(() => {
    const observer = new ResizeObserver(([entry]) => setWidth(entry!.contentRect.width));
    observer.observe(frame.current!);
    return () => observer.disconnect();
  }, []);

  const hourly = at !== undefined && isHourly(at);
  const points = names ?? at?.map((moment) => ({ tick: bucketTick(moment, hourly), name: bucketName(moment, hourly) })) ?? [];
  const count = points.length;
  const isColumns = kind === "columns" && count <= columnLimit;
  const grid = ticks(Math.max(0, ...series.flatMap((row) => row.values)), unit);
  const top = grid.at(-1)!;
  const inner = { width: Math.max(0, width - margin.left - margin.right), height: height - margin.top - margin.bottom };
  const band = isColumns ? inner.width / count : inner.width / Math.max(1, count - 1);
  const x = (index: number) => margin.left + (isColumns ? band * (index + 0.5) : count === 1 ? inner.width / 2 : band * index);
  const y = (value: number) => margin.top + inner.height * (1 - value / top);
  const every = Math.max(1, Math.ceil((names ? 34 : 62) / Math.max(band, 0.01)));
  const column = Math.min(24, Math.max(2, (band * 0.62) / series.length - 2));

  function point(event: PointerEvent) {
    const position = event.clientX - frame.current!.getBoundingClientRect().left - margin.left;
    const index = isColumns ? Math.floor(position / band) : Math.round(position / band);
    setActive(Math.min(count - 1, Math.max(0, index || 0)));
  }

  function step(event: KeyboardEvent) {
    const move = { ArrowLeft: -1, ArrowRight: 1 }[event.key];
    if (!move) return;
    event.preventDefault();
    setActive((index = count - 1) => Math.min(count - 1, Math.max(0, index + move)));
  }

  const current = active === undefined ? undefined : points[active];
  return (
    <div>
      {series.length > 1 && (
        <ul className="legend">
          {series.map((row) => <li key={row.label}><span className="swatch" data-tone={row.tone} />{row.label}</li>)}
        </ul>
      )}
      <div ref={frame} className="time-chart" style={{ height }}>
        {width > 0 && count > 0 && (
          <svg
            width={width} height={height} tabIndex={0} role="img"
            aria-label={`${series.map((row) => row.label).join(", ")}: ${points[0]!.name} — ${points.at(-1)!.name}. Стрелки влево и вправо показывают значения`}
            onPointerMove={point} onPointerDown={point} onPointerLeave={() => setActive(undefined)}
            onFocus={(event) => event.currentTarget.matches(":focus-visible") && setActive(count - 1)} onBlur={() => setActive(undefined)} onKeyDown={step}
          >
            {grid.map((value) => (
              <g key={value}>
                <line className="grid-line" x1={margin.left} x2={width - margin.right} y1={y(value)} y2={y(value)} />
                <text className="tick" x={margin.left - 10} y={y(value) + 4} textAnchor="end">{show[unit](value)}</text>
              </g>
            ))}
            {points.map((item, index) => index % every === 0 && (
              <text
                key={index} className="tick" x={x(index)} y={height - 6}
                textAnchor={isColumns || count === 1 ? "middle" : index === 0 ? "start" : index === count - 1 ? "end" : "middle"}
              >
                {item.tick}
              </text>
            ))}
            {series.map((row, order) => isColumns ? (
              <g key={row.label} data-ink={row.tone}>
                {row.values.map((value, index) => {
                  if (value === 0) return null;
                  const left = x(index) + (order - series.length / 2) * (column + 2) + 1;
                  const rise = y(0) - y(value);
                  const round = Math.min(4, rise, column / 2);
                  return (
                    <path
                      key={index} className={active === index ? "column lifted" : "column"}
                      d={`M${left},${y(0)}v${round - rise}q0,${-round} ${round},${-round}h${column - round * 2}q${round},0 ${round},${round}v${rise - round}Z`}
                    />
                  );
                })}
              </g>
            ) : (
              <g key={row.label} data-ink={row.tone}>
                {count > 1 && (
                  <>
                    <path className="area" d={`${curve(row.values.map((value, index) => [x(index), y(value)]))}L${x(count - 1)},${y(0)}L${x(0)},${y(0)}Z`} />
                    <path className="line" d={curve(row.values.map((value, index) => [x(index), y(value)]))} />
                  </>
                )}
                {count === 1 && <circle className="dot" cx={x(0)} cy={y(row.values[0]!)} r={5} />}
              </g>
            ))}
            {active !== undefined && !isColumns && (
              <>
                <line className="crosshair" x1={x(active)} x2={x(active)} y1={margin.top} y2={y(0)} />
                {series.map((row) => <circle key={row.label} data-ink={row.tone} className="dot" cx={x(active)} cy={y(row.values[active]!)} r={5} />)}
              </>
            )}
          </svg>
        )}
        {active !== undefined && current && (
          <div className={x(active) > width / 2 ? "chart-tip left" : "chart-tip"} style={{ left: x(active) }} role="status">
            <span>{current.name}</span>
            {series.map((row) => (
              <span key={row.label}>
                {series.length > 1 && <span className="line-key" data-tone={row.tone} />}
                {row.label}: <strong>{show[unit](row.values[active]!)}</strong>
              </span>
            ))}
          </div>
        )}
      </div>
      <details className="as-table">
        <summary>Таблицей</summary>
        <Table
          head={[axis, ...series.map((row) => row.label)]}
          rows={points.map((item, index) => ({ key: index, cells: [item.name, ...series.map((row) => show[unit](row.values[index]!))] }))}
        />
      </details>
    </div>
  );
}
