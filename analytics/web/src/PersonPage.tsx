import { useEffect, useState } from "react";
import { ApiError } from "./api";
import { Card, Tile } from "./charts";
import { country, dateTime, duration, flag, language, money, number, plural } from "./format";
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

  const { install, totals, events, subscriptionEvents } = person;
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
      <a className="back" href="#people">← Все люди</a>
      <div className="tiles">
        <Tile isMain label="Визитов" value={number(totals.visits)} note={`последний раз ${dateTime(install.lastSeenAt)}`} />
        <Tile label="Время в приложении" value={duration(totals.seconds)} note={`${duration(totals.visits ? totals.seconds / totals.visits : null)} за визит`} />
        <Tile label="Свайпов" value={number(totals.swipes)} />
        <Tile label="Удалено фото и видео" value={number(totals.deleted)} note={plural(totals.cleanups, "очистка", "очистки", "очисток")} />
      </div>
      <Card title={install.device ?? "Человек"} note={`Впервые открыл приложение ${dateTime(install.firstSeenAt)}`}>
        <dl className="facts">
          <div><dt>Данные</dt><dd>{environments[install.environment]}</dd></div>
          <div><dt>Версия</dt><dd>{install.appVersion}, iOS {install.osVersion}</dd></div>
          <div><dt>Страна</dt><dd>{install.country && flag(install.country)} {country(install.country)}</dd></div>
          <div><dt>Язык iPhone</dt><dd>{language(install.language)}</dd></div>
          <div><dt>Premium</dt><dd>{install.isPremium ? "Есть" : "Нет"}</dd></div>
          <div><dt>ID установки</dt><dd><code>{install.id}</code></dd></div>
          <div><dt>ID в RevenueCat</dt><dd>{install.revenueCatId ? <code>{install.revenueCatId}</code> : "ещё не связан"}</dd></div>
        </dl>
      </Card>
      <Card title="Что происходило" note={`${plural(rows.length, "событие", "события", "событий")}. Цветом отмечено то, что сообщил App Store. Время слева от текста — сколько приложение было на экране`}>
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
