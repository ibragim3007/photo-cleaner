import { Bars, Card, Columns, Rate, Table, Tile } from "./charts";
import { duration, fewPeople, number, people, percent, share } from "./format";
import { Funnel, most, passages, weakSpots } from "./Funnel";
import { steps } from "./labels";
import type { Count, OnboardingReport, Scenario } from "./reports";

const count = (rows: Count[], key: string | null) => rows.find((row) => row.key === key)?.count ?? 0;

const scenarioGroups: { title: string; rows: [key: string, label: string][] }[] = [
  { title: "Доступ к фото", rows: [["access_full", "Полный"], ["access_limited", "Только выбранные фото"], ["access_denied", "Без доступа"]] },
  { title: "Десятка", rows: [["tour_done", "Прошли все 10"], ["tour_not_done", "Не прошли"]] },
  { title: "Удаление после десятки", rows: [["tour_cleanup", "Удалили отмеченное"], ["tour_no_cleanup", "Не стали удалять"]] },
  { title: "Другие предложения", rows: [["other_plans", "Открыли полный список"], ["no_other_plans", "Видели только годовой план"]] },
  { title: "Уведомления", rows: [["notifications_on", "Разрешили"], ["notifications_off", "Отказались или отложили"]] },
];

const scenarioNames = Object.fromEntries(
  scenarioGroups.flatMap((group) => group.rows.map(([key, label]) => [key, `${group.title.toLowerCase()} — ${label.toLowerCase()}`])),
);

export function OnboardingPage({ report }: { report: OnboardingReport }) {
  const { funnel, totals, details, scenarios } = report;
  const reached = (key: string) => funnel.find((step) => step.key === key)?.reached ?? 0;

  return (
    <>
      <div className="tiles">
        <Tile label="Начали онбординг" value={number(totals.started)} />
        <Tile
          label="Дошли до главной"
          value={percent(totals.finished, totals.started)}
          note={`${people(totals.finished)}, любым путём`}
        />
        <Tile
          label="Свайпают сами"
          value={percent(totals.ownSwipes, totals.started)}
          note={
            <>
              {people(totals.ownSwipes)}
              {totals.ownSwipesPastTour > 0 && <>, из них {number(totals.ownSwipesPastTour)} не по порядку шагов, например в обход десятки</>}
            </>
          }
        />
        <Tile
          isMain
          label="Купили Premium"
          value={percent(totals.bought, totals.started)}
          note={people(totals.bought) + (totals.bought > 0 ? `, из них ${number(totals.boughtInOnboarding)} прямо в онбординге` : "")}
        />
      </div>

      <Highlights report={report} />

      <Card
        wide
        title="Путь по шагам"
        note="Каждый шаг засчитан человеку один раз и только после всех предыдущих. Время — только пока приложение на экране."
      >
        <Funnel
          funnel={funnel}
          details={{
            features: (
              <Bars
                whole={reached("features")}
                bars={[
                  { key: "swipe", label: "Прошли демо свайпа", value: count(details.demos, "swipePhotos") },
                  { key: "similar", label: "Прошли демо похожих", value: count(details.demos, "similarPhotos") },
                  { key: "compress", label: "Прошли демо сжатия", value: count(details.demos, "compressVideos") },
                ]}
              />
            ),
            photos: (
              <Bars
                whole={reached("photos")}
                bars={[
                  { key: "full", label: "Дали полный доступ", value: count(details.access, "full") },
                  { key: "limited", label: "Только выбранные фото", value: count(details.access, "limited") },
                  {
                    key: "denied",
                    label: "Отказали",
                    value: count(details.access, "denied"),
                    note: details.accessLater > 0 ? `${number(details.accessLater)} потом включили в Настройках` : undefined,
                  },
                  { key: "none", label: "Не ответили", value: count(details.access, null), isMuted: true },
                ]}
              />
            ),
            tour: <TourSwipes report={report} />,
            tour_completed: (
              <Bars
                whole={reached("tour_completed")}
                bars={[{ key: "cleanup", label: "Сразу удалили отмеченное", value: details.tourCleanup }]}
              />
            ),
            paywall: (
              <Bars
                whole={reached("paywall")}
                bars={[
                  { key: "found", label: "Увидели находки", value: count(details.paywall, "page_found") },
                  { key: "result", label: "Увидели результат", value: count(details.paywall, "page_result") },
                  { key: "plans", label: "Дошли до цены", value: count(details.paywall, "page_plans") },
                  { key: "others", label: "Открыли другие предложения", value: count(details.paywall, "paywall_other_plans") },
                  { key: "tapped", label: "Нажали «Купить»", value: count(details.paywall, "premium_purchase_tapped") },
                  { key: "cancelled", label: "Закрыли окно оплаты", value: count(details.paywall, "premium_purchase_cancelled") },
                  { key: "bought", label: "Купили", value: count(details.paywall, "premium_purchased") },
                  {
                    key: "gate",
                    label: "Вместо цены — просьба о доступе",
                    value: count(details.paywall, "paywall_access_gate_shown"),
                    isMuted: true,
                  },
                ]}
              />
            ),
            notifications: (
              <Bars
                whole={reached("notifications")}
                bars={[
                  { key: "allowed", label: "Разрешили", value: count(details.notifications, "allowed") },
                  { key: "skipped", label: "«Не сейчас»", value: count(details.notifications, "skipped") },
                  { key: "denied", label: "Отказали в окне iOS", value: count(details.notifications, "denied") },
                ]}
              />
            ),
            home: <Bars whole={reached("home")} bars={[{ key: "gift", label: "Открыли подарок", value: details.gift }]} />,
          }}
        />
      </Card>

      <Scenarios scenarios={scenarios} />
    </>
  );
}

/** The three things to look at first. */
function Highlights({ report }: { report: OnboardingReport }) {
  const ways = passages(report.funnel).filter((way) => way.step.reached >= fewPeople);
  const { loss, slow } = weakSpots(ways);
  const best = most(
    report.scenarios.filter((scenario) => scenario.people >= fewPeople && scenario.bought > 0),
    (scenario) => share(scenario.bought, scenario.people),
  );
  if (!loss && !slow && !best) return null;

  return (
    <div className="highlights">
      {loss && (
        <div>
          <h2>Где теряем больше всего</h2>
          <p>
            <strong>{steps[loss.step.key]?.title}</strong>: уходят {percent(loss.lost, loss.step.reached)}, это {people(loss.lost)}
          </p>
        </div>
      )}
      {slow && (
        <div>
          <h2>Где задерживаются</h2>
          <p>
            <strong>{steps[slow.step.key]?.title}</strong>: обычно {duration(slow.step.medianSeconds)}, а каждый десятый дольше{" "}
            {duration(slow.step.p90Seconds)}
          </p>
        </div>
      )}
      {best && (
        <div>
          <h2>Кто покупает чаще</h2>
          <p>
            <strong>{percent(best.bought, best.people)}</strong> купили в группе «{scenarioNames[best.key]}», в среднем{" "}
            {percent(report.totals.bought, report.totals.started)}
          </p>
        </div>
      )}
    </div>
  );
}

function TourSwipes({ report: { details, funnel } }: { report: OnboardingReport }) {
  const started = funnel.find((step) => step.key === "tour")?.reached ?? 0;
  const swipes = details.tourDirections.reduce((sum, row) => sum + row.count, 0);
  const directions = [["left", "Удалить"], ["right", "Оставить"], ["down", "Сжать"], ["up", "В альбом"]] as const;
  return (
    <>
      <Columns
        axis="Номер свайпа"
        columns={Array.from({ length: 10 }, (_, index) => {
          const value = details.tourSwipes.find((row) => row.number === index + 1)?.count ?? 0;
          return {
            key: index,
            label: String(index + 1),
            value,
            details: [["человек дошли", number(value)], ["от начавших десятку", percent(value, started)]],
          };
        })}
      />
      <p className="inline-facts">
        {directions.map(([key, label]) => (
          <span key={key}>
            {label} <strong>{percent(count(details.tourDirections, key), swipes)}</strong>
          </span>
        ))}
      </p>
    </>
  );
}

function Scenarios({ scenarios }: { scenarios: Scenario[] }) {
  const byKey = Object.fromEntries(scenarios.map((scenario) => [scenario.key, scenario]));
  const top = Math.max(...scenarios.filter((row) => row.people >= fewPeople).map((row) => share(row.bought, row.people)), 0.01);
  return (
    <Card
      wide
      title="Какой сценарий приводит к покупке"
      note="Доля купивших среди тех, кто сделал выбор так или иначе. Это связь, а не причина: кто больше заинтересован, тот и проходит дальше."
    >
      <Table
        head={["Сценарий", "Людей", "Купили", "Из них в онбординге", "Доля купивших"]}
        rows={scenarioGroups.flatMap((group) =>
          group.rows.map(([key, label]) => {
            const row = byKey[key] ?? { people: 0, bought: 0, boughtInOnboarding: 0 };
            return {
              key,
              cells: [
                <>
                  <small>{group.title}</small>
                  {label}
                </>,
                number(row.people),
                number(row.bought),
                number(row.boughtInOnboarding),
                <Rate part={row.bought} whole={row.people} top={top} />,
              ],
            };
          }),
        )}
      />
    </Card>
  );
}
