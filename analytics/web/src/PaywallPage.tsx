import { Bars, Card, Columns, Rate, Table, Tile } from "./charts";
import { duration, fewPeople, number, people, percent, plural, share } from "./format";
import { moments, places, plan, source } from "./labels";
import type { PaywallCounts, PaywallReport } from "./reports";
import { TimeChart } from "./TimeChart";

const outcomes: [key: string, label: string][] = [
  ["bought", "Оплатили сразу"],
  ["bought_after_cancel", "Закрыли оплату, но вернулись и купили"],
  ["cancelled", "Передумали в окне оплаты"],
  ["pending", "Ждут подтверждения (банк или «Попросить купить»)"],
  ["failed", "Ошибка App Store"],
  ["unknown", "Закрыли приложение на оплате"],
];

/** The best conversion among rows with enough data: the scale of their bars. */
const topRate = (rows: PaywallCounts[]) =>
  Math.max(...rows.filter((row) => row.shows >= fewPeople).map((row) => share(row.bought, row.shows)), 0.01);

const perShow = (row: PaywallCounts): [string, string][] => [
  ["показов", number(row.shows)],
  ["нажали «Купить»", number(row.tapped)],
  ["купили", number(row.bought)],
  ["конверсия", percent(row.bought, row.shows)],
];

const none: PaywallCounts = { shows: 0, people: 0, plans: 0, tapped: 0, cancelled: 0, bought: 0 };

export function PaywallPage({ report }: { report: PaywallReport }) {
  const { totals, sources, numbers, days, otherPlans, onboardingPages: pages, gift, gate } = report;
  const opened = otherPlans.find((row) => row.opened) ?? none;
  const notOpened = otherPlans.find((row) => !row.opened) ?? none;
  const listOffered = opened.shows + notOpened.shows;
  const purchases = report.moments.reduce((sum, row) => sum + row.count, 0);

  return (
    <>
      <div className="tiles">
        <Tile isMain label="Купили из увидевших пейвол" value={percent(totals.boughtPeople, totals.people)} note={`${number(totals.boughtPeople)} из ${number(totals.people)}`} />
        <Tile label="Нажали «Купить»" value={percent(totals.tappedPeople, totals.people)} note={people(totals.tappedPeople)} />
        <Tile
          label="Нажали, но передумали на оплате"
          value={percent(totals.changedMind, totals.tappedPeople)}
          note={`${number(totals.changedMind)} из ${number(totals.tappedPeople)} нажавших закрыли оплату и так и не купили`}
        />
        <Tile
          label="Открыли полный список"
          value={percent(opened.shows, listOffered)}
          note={`${number(opened.shows)} из ${number(listOffered)}, кто дошёл до цены в онбординге`}
        />
        <Tile
          label="Показов пейвола"
          value={number(totals.shows)}
          note={totals.people > 0 ? `в среднем ${number(Math.round((totals.shows / totals.people) * 10) / 10)} на человека` : undefined}
        />
      </div>

      <Card title="Пейвол по дням" note="Сколько человек увидели его в этот день и сколько из них купили">
        <TimeChart
          kind="columns" at={report.dates.map((row) => row.at)}
          series={[
            { label: "Увидели пейвол", tone: "violet", values: report.dates.map((row) => row.people) },
            { label: "Купили", tone: "green", values: report.dates.map((row) => row.bought) },
          ]}
        />
      </Card>

      <div className="cards">
        <Card title="От показа до покупки" note="По показам: один человек может увидеть пейвол много раз">
          <Bars
            whole={totals.shows}
            bars={[
              { key: "shows", label: "Пейвол открылся", value: totals.shows },
              { key: "plans", label: "Увидели цены", value: totals.plans },
              { key: "tapped", label: "Нажали «Купить»", value: totals.tapped },
              { key: "bought", label: "Купили", value: totals.bought },
            ]}
          />
          {gate.gated > 0 && (
            <p className="note">
              Ещё {plural(gate.gated, "раз", "раза", "раз")} вместо цен была просьба о полном доступе к фото: дали его{" "}
              {percent(gate.granted, gate.gated)}.
            </p>
          )}
        </Card>

        <Card title="Чем закончилось нажатие «Купить»" note={`${plural(totals.tapped, "показ", "показа", "показов")} с нажатием`}>
          <Bars
            whole={totals.tapped}
            empty="Никто ещё не нажимал"
            bars={outcomes
              .map(([key, label]) => ({
                key, label, value: report.outcomes.find((row) => row.key === key)?.count ?? 0, isMuted: key === "unknown",
              }))
              .filter((bar) => bar.value > 0)}
          />
        </Card>
      </div>

      <Card title="Где показали и где купили" note="Конверсия — доля показов, которые закончились покупкой">
        <Table
          head={["Место", "Показов", "Людей", "Нажали «Купить»", "Закрыли оплату", "Купили", "Конверсия"]}
          rows={sources.map((row) => ({
            key: row.source,
            cells: [
              source(row.source),
              number(row.shows),
              number(row.people),
              `${number(row.tapped)} · ${percent(row.tapped, row.shows)}`,
              number(row.cancelled),
              number(row.bought),
              <Rate part={row.bought} whole={row.shows} top={topRate(sources)} />,
            ],
          }))}
        />
      </Card>

      <div className="cards">
        <Card title="В какой момент покупают" note="Что человек успел сделать до покупки">
          <Bars
            whole={purchases}
            empty="Покупок пока нет"
            bars={moments.map(([key, label]) => {
              const row = report.moments.find((item) => item.key === key);
              return { key, label, value: row?.count ?? 0, note: row && `обычно через ${duration(row.medianSeconds)} после установки` };
            })}
          />
        </Card>

        <Card title="Пейвол в онбординге по страницам" note="Если убирать почти нечего, первые две страницы пропускаются">
          <Bars
            whole={pages.shows}
            bars={[
              { key: "shows", label: "Открылся", value: pages.shows },
              { key: "found", label: "«Что нашли»", value: pages.found },
              { key: "result", label: "«Что получится»", value: pages.result },
              { key: "plans", label: "Годовой план с ценой", value: pages.plans },
              { key: "tapped", label: "Нажали «Купить»", value: pages.tapped },
              { key: "bought", label: "Купили", value: pages.bought },
            ]}
          />
        </Card>
      </div>

      <div className="cards">
        <Card title="На какой по счёту показ покупают" note="Конверсия первого, второго и следующих показов одному человеку">
          <Columns
            axis="Номер показа"
            columns={Array.from({ length: 8 }, (_, index) => {
              const row = numbers.find((item) => item.number === index + 1) ?? none;
              return {
                key: index, label: index === 7 ? "8+" : String(index + 1), value: share(row.bought, row.shows),
                text: percent(row.bought, row.shows), details: perShow(row), isWeak: row.shows < fewPeople,
              };
            })}
          />
        </Card>

        <Card title="В какой день показывают и покупают" note="Конверсия показов по дням после установки">
          <Columns
            axis="Дней после установки"
            columns={Array.from({ length: 8 }, (_, day) => {
              const row = days.find((item) => item.day === day) ?? none;
              return {
                key: day, label: day === 7 ? "7+" : String(day), value: share(row.bought, row.shows),
                text: percent(row.bought, row.shows), details: perShow(row), isWeak: row.shows < fewPeople,
              };
            })}
          />
        </Card>
      </div>

      <div className="cards">
        <Card title="Помогает ли полный список" note="Онбординг: кто открыл «Другие предложения» и кто видел только год">
          <Table
            head={["Список", "Людей", "Нажали «Купить»", "Купили", "Конверсия"]}
            rows={([["Открыли", opened], ["Не открывали", notOpened]] as const).map(([label, row]) => ({
              key: label,
              cells: [
                label, number(row.people), number(row.tapped), number(row.bought),
                <Rate part={row.bought} whole={row.shows} top={topRate([opened, notOpened])} />,
              ],
            }))}
          />
        </Card>

        <Card title="Подарок после закрытия" note="Месяц на 5 минут, на 2-м, 5-м, 8-м… запуске">
          <Bars
            whole={gift.shown}
            empty="Подарок ещё не показывали"
            bars={[
              { key: "shown", label: "Увидели коробку", value: gift.shown },
              { key: "opened", label: "Открыли", value: gift.opened },
              { key: "bought", label: "Купили месяц", value: gift.bought },
              { key: "expired", label: "Досидели до конца таймера", value: gift.expired, isMuted: true },
            ]}
          />
        </Card>
      </div>

      <Card title="Какой план выбирают">
        <Table
          head={["План", "Где нажали", "Нажали «Купить»", "Купили", "Оплатили из нажавших"]}
          rows={report.plans.map((row) => ({
            key: row.plan + row.place,
            cells: [
              plan(row.plan), places[row.place] ?? row.place, number(row.tapped), number(row.bought),
              <Rate part={row.bought} whole={row.tapped} top={1} />,
            ],
          }))}
        />
      </Card>
    </>
  );
}
