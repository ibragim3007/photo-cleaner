import { useState, type FormEvent } from "react";
import { Bars, Card, Rate, Table, Tile } from "./charts";
import { date, money, number, percent, plural, share } from "./format";
import { moments, plan, source } from "./labels";
import type { SubscriptionsReport, SubscriptionTotals } from "./reports";

const endings: Record<string, string> = {
  UNSUBSCRIBE: "Отключили автопродление",
  BILLING_ERROR: "Не прошла оплата",
  refund: "Вернули деньги",
  PRICE_INCREASE: "Не согласились с новой ценой",
  DEVELOPER_INITIATED: "Отменили мы",
  UNKNOWN: "Причина неизвестна",
};

export function SubscriptionsPage({ report }: { report: SubscriptionsReport }) {
  const { totals, sources, plans, recent, unlinked } = report;
  const ended = report.endings.reduce((sum, row) => sum + row.count, 0);

  return (
    <>
      {unlinked > 0 && (
        <p className="banner">
          Ещё {plural(unlinked, "подписка", "подписки", "подписок")} за всё время не связаны с людьми в аналитике и не вошли в цифры ниже: их
          оформили в версии без этой связи, или события с телефона не дошли.
        </p>
      )}

      <div className="tiles">
        <Tile isMain label="Выручка" value={money(totals.revenue)} note={`за вычетом возвратов; после комиссии и налогов ≈ ${money(totals.proceeds)}`} />
        <Tile label="Новых подписок" value={number(totals.subscriptions)} note={`в среднем ${money(share(totals.revenue, totals.subscriptions))} с каждой`} />
        <Tile
          label="Продлили"
          value={percent(totals.renewed, totals.due)}
          note={totals.due > 0 ? `${number(totals.renewed)} из ${number(totals.due)}, у кого закончился первый период` : "первый период ещё ни у кого не закончился"}
        />
        <Tile
          label="Активны сейчас"
          value={percent(totals.active, totals.subscriptions)}
          note={totals.cancelled > 0 ? `${number(totals.active)}, но ${number(totals.cancelled)} уже отключили продление` : number(totals.active)}
        />
        <Tile label="Вернули деньги" value={percent(totals.refunded, totals.subscriptions)} note={number(totals.refunded)} />
      </div>

      <Card wide title="Где купили и как дальше платят" note="«Продлили» — доля от подписок, у которых первый период уже закончился">
        <Totals name="Место" rows={sources.map((row) => ({ ...row, label: row.key ? source(row.key) : "Неизвестно" }))} />
      </Card>

      <Card wide title="В какой момент купили и как дальше платят">
        <Totals
          name="Момент"
          rows={[...moments, ["unknown", "Неизвестно"] as const].flatMap(([key, label]) => {
            const row = report.moments.find((item) => item.key === key);
            return row ? [{ ...row, label }] : [];
          })}
        />
      </Card>

      <Card wide title="Какой план приносит больше">
        <Totals name="План" rows={plans.map((row) => ({ ...row, label: plan(row.key) }))} />
      </Card>

      <div className="cards">
        <Card title="Почему подписки закончились" note={plural(ended, "подписка", "подписки", "подписок")}>
          <Bars whole={ended} empty="Пока ни одна не закончилась" bars={report.endings.map((row) => ({ key: row.key, label: endings[row.key] ?? row.key, value: row.count }))} />
        </Card>
        <Card title="Найти человека" note="Весь его путь в приложении и по подписке">
          <PersonSearch />
        </Card>
      </div>

      <Card wide title="Последние подписки" note="Дата ведёт к пути человека">
        <Table
          head={["Купил", "План", "Где", "Продлений", "Заплатил", "Сейчас"]}
          rows={recent.map((row) => ({
            key: row.installId + row.boughtAt,
            cells: [
              <a href={`#person/${row.installId}`}>{date(row.boughtAt)}</a>,
              plan(row.productId), row.source ? source(row.source) : "—", number(row.renewals), money(row.revenue),
              row.refunded ? "вернул деньги" : !row.active ? "закончилась" : row.cancelled ? "не продлит" : "активна",
            ],
          }))}
        />
      </Card>
    </>
  );
}

function Totals({ name, rows }: { name: string; rows: (SubscriptionTotals & { label: string })[] }) {
  return (
    <Table
      head={[name, "Подписок", "Выручка", "С одной подписки", "Активны", "Вернули", "Продлили"]}
      rows={rows.map((row) => ({
        key: row.label,
        cells: [
          row.label, number(row.subscriptions), money(row.revenue), money(share(row.revenue, row.subscriptions)),
          number(row.active), number(row.refunded), <Rate part={row.renewed} whole={row.due} top={1} />,
        ],
      }))}
    />
  );
}

/** Opens a person by the ID from RevenueCat or from our database. */
export function PersonSearch() {
  const [id, setId] = useState("");

  function open(event: FormEvent) {
    event.preventDefault();
    location.hash = `person/${encodeURIComponent(id.trim())}`;
  }

  return (
    <form className="search" onSubmit={open}>
      <label>
        App User ID из RevenueCat или ID установки
        <input value={id} onChange={(event) => setId(event.target.value)} placeholder="$RCAnonymousID:…" spellCheck={false} required />
      </label>
      <button type="submit">Открыть</button>
    </form>
  );
}
