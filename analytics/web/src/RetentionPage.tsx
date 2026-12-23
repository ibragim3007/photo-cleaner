import { Card, Tile } from "./charts";
import { day, number, people, percent, plural, share } from "./format";
import type { RetentionReport } from "./reports";
import { TimeChart } from "./TimeChart";

const weeks = 8;

export function RetentionPage({ report: { curve, cohorts } }: { report: RetentionReport }) {
  const tile = (number: number) => {
    const row = curve.find((item) => item.day === number);
    return (
      <Tile
        isMain={number === 1} label={`${number}-й день`} value={row ? percent(row.returned, row.people) : "—"}
        note={row ? `вернулись ${row.returned} из ${people(row.people)}` : `никто ещё не дожил до ${number}-го дня`}
      />
    );
  };
  // Cohorts are small at first: the scale of the tint is the best of the later weeks.
  const top = Math.max(...cohorts.flatMap((cohort) => cohort.returned.slice(1).map((count) => share(count, cohort.people))), 0.01);

  return (
    <>
      <div className="tiles">{tile(1)}{tile(7)}{tile(30)}</div>

      <Card title="Кривая удержания" note="Какая часть людей открыла приложение ровно на N-й день после установки. День установки — нулевой">
        {curve.length > 0 ? (
          <TimeChart
            axis="День" unit="share" names={curve.map((row) => ({ tick: String(row.day), name: `${row.day}-й день, ${plural(row.people, "человек", "человека", "человек")}` }))}
            series={[{ label: "Вернулись", tone: "violet", values: curve.map((row) => share(row.returned, row.people)) }]}
          />
        ) : <p className="empty-chart">Ещё никто не прожил с приложением полный день после установки</p>}
      </Card>

      <Card title="По неделям установки" note="Строка — люди, которые впервые открыли приложение на одной неделе. Клетка — какая часть заходила через N недель. За последние 8 недель, период сверху на неё не влияет">
        <div className="table-scroll">
          <table className="cohorts">
            <thead>
              <tr>
                <th scope="col">Неделя с</th>
                <th scope="col">Людей</th>
                {Array.from({ length: weeks }, (_, index) => <th key={index} scope="col">{index === 0 ? "Сразу" : `+${index}`}</th>)}
              </tr>
            </thead>
            <tbody>
              {cohorts.map((cohort) => (
                <tr key={cohort.week}>
                  <th scope="row">{day(`${cohort.week}T00:00`)}</th>
                  <td>{number(cohort.people)}</td>
                  {Array.from({ length: weeks }, (_, index) => {
                    const count = cohort.returned[index];
                    if (count === undefined) return <td key={index}><span className="cohort none"><span className="hidden">ещё не было</span></span></td>;
                    const value = share(count, cohort.people);
                    const isCurrent = index === cohort.returned.length - 1;
                    return (
                      <td key={index}>
                        <span
                          className={index === 0 ? "cohort start" : isCurrent ? "cohort current" : "cohort"}
                          style={{ "--heat": `${Math.min(1, value / top) * 45}%` } as React.CSSProperties}
                          title={`${people(count)}${isCurrent ? ". Неделя ещё идёт" : ""}`}
                        >
                          {percent(count, cohort.people)}
                        </span>
                      </td>
                    );
                  })}
                </tr>
              ))}
            </tbody>
          </table>
        </div>
        <p className="note">Пунктиром обведена текущая неделя: она ещё не закончилась, и цифра подрастёт.</p>
      </Card>
    </>
  );
}
