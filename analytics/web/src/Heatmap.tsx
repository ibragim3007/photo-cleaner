import { useState } from "react";
import { plural } from "./format";

const weekdays = ["Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"];

/** Visits by day of the week and hour. A table underneath, so the figures can be read without the colors. */
export function Heatmap({ hours }: { hours: { weekday: number; hour: number; visits: number }[] }) {
  const [active, setActive] = useState<{ weekday: number; hour: number }>();
  const visits = (weekday: number, hour: number) => hours.find((row) => row.weekday === weekday && row.hour === hour)?.visits ?? 0;
  const top = Math.max(...hours.map((row) => row.visits), 1);

  return (
    <div>
      <table className="heatmap" onPointerLeave={() => setActive(undefined)}>
        <thead>
          <tr>
            <th><span className="hidden">День</span></th>
            {Array.from({ length: 24 }, (_, hour) => (
              <th key={hour} scope="col"><span className={hour % 3 === 0 ? undefined : "hidden"}>{hour}</span></th>
            ))}
          </tr>
        </thead>
        <tbody>
          {weekdays.map((name, index) => (
            <tr key={name}>
              <th scope="row">{name}</th>
              {Array.from({ length: 24 }, (_, hour) => {
                const count = visits(index + 1, hour);
                return (
                  <td key={hour} onPointerEnter={() => setActive({ weekday: index + 1, hour })}>
                    <span className="cell" style={count > 0 ? { "--heat": `${15 + (count / top) * 85}%` } as React.CSSProperties : undefined}>
                      <span className="hidden">{count}</span>
                    </span>
                  </td>
                );
              })}
            </tr>
          ))}
        </tbody>
      </table>
      <p className="heat-note">
        <span>
          {active
            ? <><strong>{plural(visits(active.weekday, active.hour), "визит", "визита", "визитов")}</strong> · {weekdays[active.weekday - 1]}, {active.hour}:00–{active.hour + 1}:00</>
            : "Наведите на клетку, чтобы увидеть число визитов"}
        </span>
        <span className="heat-legend" aria-hidden="true">
          меньше {[20, 45, 70, 100].map((heat) => <span key={heat} className="cell" style={{ "--heat": `${heat}%` } as React.CSSProperties} />)} больше
        </span>
      </p>
    </div>
  );
}
