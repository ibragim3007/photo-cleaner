import { useState } from "react";
import { Card, Rate, Shades, Tile } from "./charts";
import { country, decimal, duration, fewPeople, flag, number, people, percent, share } from "./format";
import type { CountriesReport, CountryRow } from "./reports";

interface Field {
  key: string;
  title: string;
  /** What to sort by. */
  value: (row: CountryRow) => number;
  show: (row: CountryRow, all: CountryRow[]) => React.ReactNode;
}

const returned = (key: "day1" | "day7", title: string): Field => ({
  key, title, value: (row) => share(row[key].returned, row[key].people),
  show: (row, all) => (
    <Rate
      part={row[key].returned} whole={row[key].people}
      top={Math.max(...all.filter((item) => item[key].people >= fewPeople).map((item) => share(item[key].returned, item[key].people)), 0.01)}
    />
  ),
});

const fields: Field[] = [
  { key: "people", title: "Людей", value: (row) => row.people, show: (row) => number(row.people) },
  { key: "newPeople", title: "Новых", value: (row) => row.newPeople, show: (row) => number(row.newPeople) },
  { key: "secondsPerDay", title: "Время в день", value: (row) => row.secondsPerDay, show: (row) => duration(row.secondsPerDay) },
  { key: "seconds", title: "Длина визита", value: (row) => row.seconds, show: (row) => duration(row.seconds) },
  { key: "swipes", title: "Свайпов за визит", value: (row) => row.swipes, show: (row) => decimal(row.swipes) },
  { key: "deleted", title: "Удалено за визит", value: (row) => row.deleted, show: (row) => decimal(row.deleted) },
  { key: "cleanups", title: "Очисток за визит", value: (row) => row.cleanups, show: (row) => decimal(row.cleanups) },
  returned("day1", "Вернулись на 1‑й день"),
  returned("day7", "На 7‑й день"),
  { key: "bought", title: "Купили", value: (row) => row.bought, show: (row) => number(row.bought) },
];

export function CountriesPage({ report: { countries } }: { report: CountriesReport }) {
  const [sortKey, setSortKey] = useState("people");
  const field = fields.find((item) => item.key === sortKey)!;
  const rows = [...countries].sort((a, b) => field.value(b) - field.value(a) || b.people - a.people);
  const total = countries.reduce((sum, row) => sum + row.people, 0);
  const known = countries.filter((row) => row.key !== null);
  const [first] = known;
  const buyers = known.reduce<CountryRow | undefined>((best, row) => (row.bought > (best?.bought ?? 0) ? row : best), undefined);

  return (
    <>
      <div className="tiles">
        <Tile isMain label="Стран" value={number(known.length)} note={people(total)} />
        {first && <Tile label="Больше всего людей" value={country(first.key)} note={`${number(first.people)}, это ${percent(first.people, total)}`} />}
        {buyers && <Tile label="Больше всего покупателей" value={country(buyers.key)} note={people(buyers.bought)} />}
      </div>

      <Card title="Где открывают приложение" note="Регион из настроек iPhone: геопозицию приложение не спрашивает">
        <Shades
          tone="violet"
          rows={countries.slice(0, 12).map((row) => ({
            key: row.key ?? "", label: <><span className="flag-icon">{flag(row.key)}</span> {country(row.key)}</>, value: row.people, extra: percent(row.people, total),
          }))}
        />
      </Card>

      <Card title="Чем страны отличаются" note="Нажмите на заголовок, чтобы отсортировать. Удержание бледное там, где людей пока мало">
        <div className="table-scroll">
          <table className="sortable">
            <thead>
              <tr>
                <th scope="col">Страна</th>
                {fields.map((item) => (
                  <th key={item.key} scope="col" aria-sort={item.key === sortKey ? "descending" : undefined}>
                    <button type="button" onClick={() => setSortKey(item.key)}>{item.title}</button>
                  </th>
                ))}
              </tr>
            </thead>
            <tbody>
              {rows.map((row) => (
                <tr key={row.key ?? ""}>
                  <th scope="row"><span className="flag-icon">{flag(row.key)}</span> {country(row.key)}</th>
                  {fields.map((item) => <td key={item.key}>{item.show(row, countries)}</td>)}
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </Card>
    </>
  );
}
