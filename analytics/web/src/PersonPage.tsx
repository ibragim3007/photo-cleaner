import { useEffect, useState } from "react";
import { ApiError } from "./api";
import { Card } from "./charts";
import { dateTime, duration, money, plural } from "./format";
import { environments, eventText, plan, storeEventText } from "./labels";
import { fetchPerson, type PersonReport } from "./reports";
import { PersonSearch } from "./SubscriptionsPage";

/** One person's way through the app, with what the App Store says about their subscription. */
export function PersonPage({ id, onFail }: { id: string; onFail: (reason: unknown, text: string) => void }) {
  const [person, setPerson] = useState<PersonReport | null>();

  useEffect(() => {
    let isCurrent = true;
    setPerson(undefined);
    fetchPerson(id)
      .then((person) => isCurrent && setPerson(person))
      .catch((reason) => {
        if (!isCurrent) return;
        if (reason instanceof ApiError && reason.status === 404) setPerson(null);
        else onFail(reason, "Не получилось загрузить человека. Обновите страницу");
      });
    return () => {
      isCurrent = false;
    };
  }, [id]);

  if (person === undefined) return <p className="splash">Ищем…</p>;
  if (person === null) {
    return (
      <Card title="Такого человека нет" note="Проверьте ID. Если он верный, события с этого телефона ещё не приходили">
        <PersonSearch />
      </Card>
    );
  }

  const { install, events, subscriptionEvents } = person;
  const rows = [
    ...events.map((event) => ({
      id: event.id, at: event.occurredAt, isStore: false, text: eventText(event.name, event.params), active: event.activeSeconds,
    })),
    ...subscriptionEvents.map((event) => ({
      id: event.id, at: event.occurredAt, isStore: true, active: null,
      text: [storeEventText(event.type, event.reason), plan(event.productId), event.price ? money(event.price) : null].filter(Boolean).join(" · "),
    })),
  ];
  // Events come by their number, newest first; a stable sort keeps that order within one moment.
  rows.sort((a, b) => Date.parse(b.at) - Date.parse(a.at)).reverse();

  return (
    <>
      <a className="back" href="#subscriptions">← К подпискам</a>
      <Card title="Человек" note={`Впервые открыл приложение ${dateTime(install.firstSeenAt)}`}>
        <dl className="facts">
          <div><dt>Данные</dt><dd>{environments[install.environment]}</dd></div>
          <div><dt>Версия</dt><dd>{install.appVersion}, iOS {install.osVersion}</dd></div>
          <div><dt>Язык</dt><dd>{install.locale}</dd></div>
          <div><dt>ID установки</dt><dd><code>{install.id}</code></dd></div>
          <div><dt>ID в RevenueCat</dt><dd>{install.revenueCatId ? <code>{install.revenueCatId}</code> : "ещё не связан"}</dd></div>
        </dl>
      </Card>
      <Card title="Что происходило" note={`${plural(rows.length, "событие", "события", "событий")}. Синим отмечено то, что сообщил App Store. Время слева от текста — сколько приложение было на экране`}>
        <ol className="timeline">
          {rows.map((row) => (
            <li key={row.id} className={row.isStore ? "store" : undefined}>
              <time dateTime={row.at}>{dateTime(row.at)}</time>
              <span className="count">{row.active === null ? "" : duration(row.active)}</span>
              <span>{row.text}</span>
            </li>
          ))}
        </ol>
      </Card>
    </>
  );
}
