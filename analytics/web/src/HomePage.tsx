import { Bars, Card, Columns, SplitBar, Table, Tile } from "./charts";
import { duration, number, people, percent, plural } from "./format";
import { Funnel } from "./Funnel";
import { action, mode, source } from "./labels";
import type { HomeReport } from "./reports";

export function HomePage({ report }: { report: HomeReport }) {
  const { totals, funnel, giftTiming, afterGift, firstActions, modes, paths, paywallCounts, paywallDays, firstPaywall } = report;
  const [seen = 0, opened = 0] = funnel.map((step) => step.reached);
  const timing = (key: string) => giftTiming.find((row) => row.key === key)?.count ?? 0;
  const after = (key: string | null) => afterGift.find((row) => row.key === key);
  const swipedAfterGift = afterGift.reduce((sum, row) => sum + row.swiped, 0);
  const sawPaywall = firstPaywall.reduce((sum, row) => sum + row.count, 0);

  return (
    <>
      <div className="tiles">
        <Tile label="Попали на главную" value={number(totals.people)} note={seen < totals.people ? `подарок ждал ${number(seen)}: у Premium его нет` : undefined} />
        <Tile isMain label="Открыли подарок" value={percent(opened, seen)} note={`${number(timing("right_away"))} сразу, за первые 10 секунд`} />
        <Tile label="Свайпнули в первый визит" value={percent(totals.swipedFirstVisit, totals.people)} note={people(totals.swipedFirstVisit)} />
        <Tile label="Вернулись ещё раз" value={percent(totals.returned, totals.people)} note={people(totals.returned)} />
        <Tile label="Купили уже после онбординга" value={percent(totals.bought, totals.people)} note={people(totals.bought)} />
      </div>

      <Card wide title="Первый подарок по шагам" note="Каждый шаг засчитан один раз и только после предыдущих. Время — только пока приложение на экране.">
        <Funnel
          funnel={funnel}
          details={{
            gift_seen: (
              <SplitBar
                parts={[
                  { key: "right_away", label: "Открыли сразу", value: timing("right_away"), tone: 3 },
                  { key: "first_visit", label: "Позже, но в первый визит", value: timing("first_visit"), tone: 2 },
                  { key: "later", label: "В другой раз", value: timing("later"), tone: 1 },
                  { key: "never", label: "Не открыли", value: timing("never"), tone: "none" },
                ]}
              />
            ),
            gift_opened: (
              <Bars
                whole={opened}
                bars={[
                  { key: "start", label: "Нажали «Начать свайпать»", value: after("start")?.count ?? 0 },
                  { key: "closed", label: "Закрыли крестиком", value: after("closed")?.count ?? 0 },
                  { key: "left", label: "Вышли из приложения", value: after(null)?.count ?? 0, isMuted: true },
                  { key: "swiped", label: "Воспользовались в тот же визит", value: swipedAfterGift },
                ]}
              />
            ),
          }}
        />
      </Card>

      <div className="cards">
        <Card title="Первое действие на главной" note="Что человек нажал раньше всего">
          <Bars
            whole={totals.people}
            bars={firstActions.map((row) => ({
              key: row.key ?? "none",
              label: row.key ? action(row.key) : "Ничего, просто ушёл",
              value: row.count,
              isMuted: row.key === null,
            }))}
          />
        </Card>

        <Card title="Какие режимы открывают" note="Доля от всех, кто попал на главную">
          <Table
            head={["Режим", "В первый визит", "Хоть раз"]}
            rows={modes.map((row) => ({
              key: row.key,
              cells: [mode(row.key), percent(row.firstVisit, totals.people), percent(row.ever, totals.people)],
            }))}
          />
        </Card>
      </div>

      <Card wide title="Частые пути первого визита" note="Первые пять действий после того, как открылась главная">
        <ol className="paths">
          {paths.map((row) => (
            <li key={row.path.join()}>
              <span className="path">
                {row.path.length === 0 && <span className="chip quiet">Ничего не нажал</span>}
                {row.path.map((key, index) => (
                  <span key={index} className={key === "paywall" || key === "purchase" ? "chip strong" : "chip"}>
                    {action(key)}
                  </span>
                ))}
              </span>
              <span className="path-facts">
                <strong>{percent(row.count, totals.people)}</strong> {people(row.count)}
                <small>{row.bought > 0 ? `${number(row.bought)} потом купили` : "никто не купил"}</small>
              </span>
            </li>
          ))}
        </ol>
      </Card>

      <div className="cards">
        <Card title="Сколько пейволов увидел один человек" note="После главной, без онбординга">
          <Columns
            axis="Показов пейвола"
            columns={Array.from({ length: 7 }, (_, shows) => {
              const row = paywallCounts.find((item) => item.shows === shows) ?? { people: 0, bought: 0 };
              return {
                key: shows,
                label: shows === 6 ? "6+" : String(shows),
                value: row.people,
                details: [["людей", number(row.people)], ["купили", number(row.bought)]],
              };
            })}
          />
        </Card>

        <Card title="В какой день показали пейвол" note="Считая от первого захода на главную">
          <Columns
            axis="Дней прошло"
            columns={Array.from({ length: 8 }, (_, day) => {
              const row = paywallDays.find((item) => item.day === day) ?? { shows: 0, people: 0 };
              return {
                key: day,
                label: day === 7 ? "7+" : String(day),
                value: row.shows,
                details: [["показов", number(row.shows)], ["людей", number(row.people)]],
              };
            })}
          />
        </Card>
      </div>

      <Card
        wide
        title="Где человек встретил первый пейвол после главной"
        note={`Его увидели ${plural(sawPaywall, "человек", "человека", "человек")} из ${number(totals.people)}. Время — сколько пользовались приложением до него.`}
      >
        <Table
          head={["Место", "Людей", "Доля", "Обычно через"]}
          rows={firstPaywall.map((row) => ({
            key: row.key,
            cells: [source(row.key), number(row.count), percent(row.count, sawPaywall), duration(row.medianSeconds)],
          }))}
        />
      </Card>
    </>
  );
}
