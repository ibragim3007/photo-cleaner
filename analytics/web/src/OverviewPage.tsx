import { useState } from "react";
import { Card, Shades, Switch, Tile } from "./charts";
import { country, decimal, duration, flag, language, number, people, percent } from "./format";
import { Heatmap } from "./Heatmap";
import { eventName, mode } from "./labels";
import type { Bucket, Count, OverTime, OverviewReport } from "./reports";
import { TimeChart, type Unit } from "./TimeChart";

const funnelSteps: Record<string, string> = {
  opened: "Открыли приложение",
  finished: "Закончили онбординг",
  swiped: "Начали свайпать сами",
  cleaned: "Удалили фото или видео",
  returned: "Вернулись после этого",
  plans: "Увидели цены",
  tapped: "Нажали «Купить»",
  bought: "Купили Premium",
};

const daily = [["people", "Люди"], ["visits", "Визиты"], ["secondsPerPerson", "Время"]] as const;
const dailyNotes: Record<(typeof daily)[number][0], [label: string, note: string, unit: Unit]> = {
  people: ["Людей", "Сколько разных людей открыли приложение", "count"],
  visits: ["Визитов", "Перерыв дольше получаса — уже новый визит", "count"],
  secondsPerPerson: ["На человека", "Сколько приложение было на экране у одного человека", "time"],
};

/** What one visit is made of; the same on the overview and on the activity page. */
export function VisitTiles({ report: { now, before } }: { report: OverTime }) {
  return (
    <>
      <Tile
        label="Свайпов за визит" value={decimal(now.swipes)} change={{ now: now.swipes, before: before?.swipes }}
        note={`свайпают в ${percent(now.swipedVisits, now.visits)} визитов`}
      />
      <Tile
        label="Удаляют за визит" value={decimal(now.deleted)} change={{ now: now.deleted, before: before?.deleted }}
        note="фото и видео в среднем"
      />
      <Tile
        label="Очисток за визит" value={decimal(now.cleanups)} change={{ now: now.cleanups, before: before?.cleanups }}
        note={`хоть одна — в ${percent(now.cleanedVisits, now.visits)} визитов`}
      />
    </>
  );
}

export function OverviewPage({ report }: { report: OverviewReport }) {
  const { now, before, buckets, live } = report;
  const [shown, setShown] = useState<(typeof daily)[number][0]>("people");
  const [label, note, unit] = dailyNotes[shown];
  const values = (key: Exclude<keyof Bucket, "at">) => buckets.map((bucket) => bucket[key]);
  const at = buckets.map((bucket) => bucket.at);
  const step = at.some((moment) => !moment.endsWith("T00:00")) ? "часам" : "дням";

  return (
    <>
      <dl className="live">
        <div className="online"><dt>сейчас в приложении</dt><dd>{number(live.online)}</dd></div>
        <div><dt>DAU · за сутки</dt><dd>{number(live.day)}</dd></div>
        <div><dt>WAU · за 7 дней</dt><dd>{number(live.week)}</dd></div>
        <div><dt>MAU · за 30 дней</dt><dd>{number(live.month)}</dd></div>
        <div title="DAU / MAU: какая часть месячной аудитории заходит за сутки"><dt>DAU / MAU</dt><dd>{percent(live.day, live.month)}</dd></div>
      </dl>

      <div className="tiles">
        <Tile isMain label="Активные люди" value={number(now.people)} change={{ now: now.people, before: before?.people }} note="открывали приложение" />
        <Tile label="Новые люди" value={number(now.newPeople)} change={{ now: now.newPeople, before: before?.newPeople }} note="открыли впервые" />
        <Tile
          label="Визиты" value={number(now.visits)} change={{ now: now.visits, before: before?.visits }}
          note={now.people > 0 ? `${decimal(now.visits / now.people)} на человека` : undefined}
        />
        <Tile
          label="Длина визита" value={duration(now.seconds)} change={{ now: now.seconds, before: before?.seconds }}
          note={`половина короче ${duration(now.medianSeconds)}`}
        />
      </div>
      <div className="tiles">
        <VisitTiles report={report} />
        <Tile
          label="С Premium" value={percent(now.premium, now.people)} note={people(now.premium)}
          change={{ now: now.premium / (now.people || 1), before: before?.people ? before.premium / before.people : undefined }}
        />
      </div>

      <Card title={`Активность по ${step}`} note={note} action={<Switch label="Что показать" options={daily} value={shown} onChange={setShown} />}>
        <TimeChart at={at} unit={unit} series={[{ label, tone: "violet", values: values(shown) }]} />
      </Card>

      <div className="cards">
        <Card title={`Новые люди по ${step}`} note="Открыли приложение в первый раз">
          <TimeChart kind="columns" at={at} series={[{ label: "Новых", tone: "orange", values: values("newPeople") }]} />
        </Card>
        <Card title="Когда заходят" note="Начало визитов по вашему времени">
          <Heatmap hours={report.hours} />
        </Card>
      </div>

      <div className="cards">
        <Card title="Как новый человек осваивается" note="Кто установил за этот период. Каждый шаг — только после всех предыдущих">
          <ShortFunnel steps={report.habit} />
        </Card>
        <Card title="Как новый человек доходит до покупки" note="Те же люди, в онбординге и после него">
          <ShortFunnel steps={report.purchase} />
        </Card>
      </div>

      <div className="cards">
        <Card title="Режимы" note="Сколько раз открыли и сколько человек">
          <Shades tone="violet" rows={report.modes.map((row) => ({ key: row.key, label: mode(row.key), value: row.count, extra: people(row.people) }))} />
        </Card>
        <Card title="Частые события" note="Сколько раз случилось и у скольких человек">
          <Shades tone="green" rows={report.events.map((row) => ({ key: row.key, label: eventName(row.key), value: row.count, extra: people(row.people) }))} />
        </Card>
      </div>

      <div className="cards small">
        <Top title="Страны" tone="yellow" rows={report.countries} whole={now.people} name={(key) => <><span className="flag-icon">{flag(key)}</span> {country(key)}</>} />
        <Top title="Язык iPhone" tone="green" rows={report.languages} whole={now.people} name={language} />
        <Top title="Модели" tone="violet" rows={report.devices} whole={now.people} name={(key) => key ?? "Неизвестно"} />
        <Top title="Версии" tone="orange" rows={report.versions} whole={now.people} name={(key) => key ?? "Неизвестно"} />
      </div>
    </>
  );
}

function Top({ title, rows, whole, tone, name }: {
  title: string; rows: Count[]; whole: number; tone: "violet" | "green" | "orange" | "yellow"; name: (key: string | null) => React.ReactNode;
}) {
  return (
    <Card title={title}>
      <Shades tone={tone} rows={rows.map((row) => ({ key: row.key ?? "", label: name(row.key), value: row.count, extra: percent(row.count, whole) }))} />
    </Card>
  );
}

function ShortFunnel({ steps }: { steps: { key: string; reached: number }[] }) {
  const start = steps[0]?.reached ?? 0;
  if (start === 0) return <p className="empty-chart">Новых людей пока нет</p>;
  return (
    <ol className="short-funnel">
      {steps.map((step, index) => {
        const before = steps[index - 1]?.reached;
        const isWeak = before !== undefined && before > 0 && step.reached / before < 0.25;
        return (
          <li key={step.key}>
            <span className="short-number">{index + 1}</span>
            <span className="short-name">{funnelSteps[step.key]}</span>
            <span className="short-count">{people(step.reached)}</span>
            <span className="short-track"><span style={{ width: `${(step.reached / start) * 100}%` }} /></span>
            <strong>{percent(step.reached, start)}</strong>
            {before !== undefined && <small className={isWeak ? "weak-step" : undefined}>{percent(step.reached, before)} от предыдущего шага</small>}
          </li>
        );
      })}
    </ol>
  );
}
