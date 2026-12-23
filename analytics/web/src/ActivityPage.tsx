import { useState } from "react";
import { Card, Columns, Switch, Table, Tile } from "./charts";
import { decimal, duration, number, percent } from "./format";
import { VisitTiles } from "./OverviewPage";
import type { ActivityReport, Bucket } from "./reports";
import { TimeChart, type Tone, type Unit } from "./TimeChart";

type Measure = "swipes" | "deleted" | "cleanups";
const measures: readonly (readonly [Measure, string])[] = [["swipes", "Свайпы"], ["deleted", "Удалено"], ["cleanups", "Очистки"]];
const measureLabels: Record<Measure, string> = { swipes: "Свайпов", deleted: "Удалено", cleanups: "Очисток" };

const groupNames = { first: "Самый первый визит", later: "Следующие визиты", free: "Без Premium", premium: "С Premium" };
const groupOrder = Object.keys(groupNames) as (keyof typeof groupNames)[];

type Distribution = keyof ActivityReport["distributions"];
const distributions: readonly (readonly [Distribution, string])[] = [["seconds", "Время"], ["swipes", "Свайпы"], ["deleted", "Удалено"]];
const axes: Record<Distribution, string> = { seconds: "Сколько длился визит", swipes: "Свайпов за визит", deleted: "Удалено за визит" };

/** «10–24», «1–3 мин», «150+». */
function range(kind: Distribution, from: number, next: number | undefined): string {
  if (kind === "seconds") {
    if (next === undefined) return `${from / 60}+ мин`;
    return from < 60 ? `${from}–${next} с` : `${from / 60}–${next / 60} мин`;
  }
  if (next === undefined) return `${from}+`;
  return next - from === 1 ? String(from) : `${from}–${next - 1}`;
}

export function ActivityPage({ report }: { report: ActivityReport }) {
  const { now, before, buckets, groups } = report;
  const [measure, setMeasure] = useState<Measure>("swipes");
  const [kind, setKind] = useState<Distribution>("seconds");
  const at = buckets.map((bucket) => bucket.at);
  const isHourly = at.some((moment) => !moment.endsWith("T00:00"));
  const chart = (key: Exclude<keyof Bucket, "at">, label: string, tone: Tone, unit: Unit) => (
    <TimeChart at={at} unit={unit} series={[{ label, tone, values: buckets.map((bucket) => bucket[key]) }]} />
  );
  const rows = report.distributions[kind];

  return (
    <>
      <div className="tiles six">
        <Tile
          isMain label="Людей в день" value={decimal(now.peoplePerDay)} change={{ now: now.peoplePerDay, before: before?.peoplePerDay }}
          note={`всего ${number(now.people)}`}
        />
        <Tile
          label="Время в день" value={duration(now.secondsPerDay)} change={{ now: now.secondsPerDay, before: before?.secondsPerDay }}
          note="у того, кто зашёл"
        />
        <Tile
          label="Длина визита" value={duration(now.seconds)} change={{ now: now.seconds, before: before?.seconds }}
          note={`половина короче ${duration(now.medianSeconds)}`}
        />
        <VisitTiles report={report} />
      </div>

      <div className="cards">
        <Card title={isHourly ? "Людей по часам" : "Людей в день"} note="Разные люди, которые открыли приложение">
          {chart("people", "Людей", "violet", "count")}
        </Card>
        <Card title="Время на человека" note={isHourly ? "На экране в визитах, начатых в этот час" : "Сколько приложение было на экране за день"}>
          {chart("secondsPerPerson", "На человека", "green", "time")}
        </Card>
      </div>

      <Card
        title="Что делают за один визит" note="В среднем на визит, считая и те, где ничего не свайпали и не удаляли"
        action={<Switch label="Что показать" options={measures} value={measure} onChange={setMeasure} />}
      >
        {chart(measure, measureLabels[measure], "violet", "average")}
      </Card>

      <Card
        title="Насколько визиты разные" note="Доля визитов: среднее часто делают несколько очень активных людей"
        action={<Switch label="Что показать" options={distributions} value={kind} onChange={setKind} />}
      >
        <Columns
          axis={axes[kind]}
          columns={rows.map(({ from, visits }, index) => ({
            key: from, label: range(kind, from, rows[index + 1]?.from), value: visits, text: percent(visits, now.visits),
            details: [["визитов", number(visits)], ["от всех", percent(visits, now.visits)]],
          }))}
        />
      </Card>

      <Card title="Кто делает больше" note="Средние за один визит">
        <Table
          head={["Кто", "Визитов", "Длина визита", "Свайпов", "Удалено", "Очисток"]}
          rows={groupOrder.flatMap((key) => {
            const row = groups.find((group) => group.key === key);
            return row ? [{
              key, cells: [groupNames[key], number(row.visits), duration(row.seconds), decimal(row.swipes), decimal(row.deleted), decimal(row.cleanups)],
            }] : [];
          })}
        />
      </Card>
    </>
  );
}
