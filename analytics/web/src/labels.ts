import type { Environment, EventParams } from "./reports";

export const environments: Record<Environment, string> = {
  appstore: "App Store",
  testflight: "TestFlight",
  debug: "Отладка",
  demo: "Демо-данные",
};

interface StepText {
  title: string;
  /** What's on the screen. */
  about: string;
  /** Not going on from here isn't leaving: what to call it instead. */
  stayed?: string;
}

export const steps: Record<string, StepText> = {
  welcome: { title: "Приветствие", about: "Первый экран после установки" },
  features: { title: "Три демо", about: "Свайп, похожие и сжатие на примерах" },
  privacy: { title: "Приватность", about: "«Фото не покидают iPhone»" },
  photos: { title: "Доступ к фото", about: "Системный запрос доступа" },
  library: { title: "Отчёт о галерее", about: "Сканирование и сколько можно освободить" },
  tour: { title: "Десятка началась", about: "10 пробных свайпов на своих фото" },
  tour_completed: { title: "Десятка пройдена", about: "Итог и предложение удалить отмеченное" },
  paywall: { title: "Пейвол", about: "Находки, результат, годовой план" },
  notifications: { title: "Уведомления", about: "Просьба разрешить напоминания" },
  home: { title: "Главная", about: "Онбординг закончен", stayed: "Пока не свайпали сами" },
  own_swipes: { title: "Свайпает сам", about: "Первый свайп в обычном «Свайп фото»" },
  gift_seen: { title: "Увидел подарок", about: "Первый подарок ждёт на главной", stayed: "Не открыли" },
  gift_opened: { title: "Открыл подарок", about: "Коробка открыта, свайпы начислены", stayed: "Не стали свайпать" },
  swiped: { title: "Начал свайпать", about: "Первый свайп после подарка", stayed: "Лимит не потратили" },
  limit: { title: "Потратил все свайпы", about: "Дневной лимит закончился" },
};

export const sources: Record<string, string> = {
  onboarding: "Онбординг",
  app_launch: "При запуске приложения",
  home: "Кнопка Premium на главной",
  daily_limit: "Кончились свайпы",
  daily_done: "Экран «На сегодня всё»",
  period: "Закрытый период в «Свайп фото»",
  video_daily_limit: "Кончились видео",
  video_daily_done: "Лимит видео",
  similar: "Закрытые группы «Похожих»",
  similar_delete: "Удаление в «Похожих»",
  junk_delete: "Удаление мусорных фото",
  video_delete: "Удаление видео",
  tournament_delete: "Удаление после турнира",
  compress: "Сжатие",
};

/** How far people had got with the app by the time they bought. */
export const moments: readonly (readonly [key: string, label: string])[] = [
  ["onboarding", "В онбординге"],
  ["before_swipes", "После онбординга, ещё до своих свайпов"],
  ["after_swipes", "После первых своих свайпов"],
  ["after_limit", "После того, как упёрлись в лимит"],
];

const modes: Record<string, string> = {
  swipePhotos: "Свайп фото",
  swipeVideos: "Свайп видео",
  similarPhotos: "Похожие",
  junkPhotos: "Мусорные фото",
  compressPhotos: "Сжатие фото",
  compressVideos: "Сжатие видео",
  livePhotos: "Live в обычные",
  tournament: "Турнир фото",
};

const actions: Record<string, string> = {
  gift: "Открыл подарок",
  premium_button: "Кнопка Premium",
  settings: "Настройки",
  vault: "Сейф",
  swiping: "Свайпает",
  cleanup: "Удалил",
  limit: "Лимит",
  paywall: "Пейвол",
  purchase: "Купил",
};

export const mode = (key: string) => modes[key] ?? key;

/** An action on Home: a button, a moment, or a mode (`mode_…`). */
export const action = (key: string) =>
  actions[key] ?? (key.startsWith("mode_") ? mode(key.slice("mode_".length)) : key);

export const source = (key: string) => sources[key] ?? key;

export function plan(productId: string): string {
  if (productId.includes("yearly")) return "Год";
  if (productId.includes("monthly")) return "Месяц";
  if (productId.includes("weekly")) return "Неделя";
  return productId;
}

export const places: Record<string, string> = {
  page: "на экране пейвола",
  other_plans: "в полном списке",
  gift: "в подарке",
};

/** Kinds of app events, for counting them. */
const events: Record<string, string> = {
  onboarding_step: "Шаг онбординга", onboarding_demo_done: "Прошёл демо", photo_access_answer: "Ответ о доступе к фото",
  tour_swipe: "Свайп в десятке", tour_completed: "Десятка пройдена", notifications_answer: "Ответ об уведомлениях",
  onboarding_finished: "Онбординг закончен", onboarding_paywall_skipped: "Пейвол пропущен", home_shown: "Главная",
  swipe_gift_collected: "Открыл подарок", gift_closed: "Закрыл подарок", mode_opened: "Открыл режим", home_action: "Настройки или Сейф",
  premium_button_tap: "Кнопка Premium", swipe_started: "Начал свайпать", swipes_done: "Пачка свайпов", swipe_limit_reached: "Свайпы кончились",
  review_question_shown: "Вопрос «Нравится ли CleanMe?»", review_question_answered: "Ответ, нравится ли CleanMe", feedback_sent: "Отзыв",
  tournament_started: "Начал турнир", tournament_finished: "Закончил турнир",
  cleanup_done: "Удалил фото или видео", paywall_shown: "Пейвол", paywall_access_gate_shown: "Просьба о доступе на пейволе",
  paywall_step: "Страница пейвола", paywall_plans_shown: "Увидел цены", paywall_other_plans: "Другие предложения",
  paywall_dismissed: "Закрыл пейвол", paywall_gift_shown: "Подарок на пейволе", paywall_gift_opened: "Открыл подарок на пейволе",
  premium_purchase_tapped: "Нажал «Купить»", premium_purchase_cancelled: "Передумал на оплате", premium_purchased: "Купил",
};

export const eventName = (key: string) => events[key] ?? key;

const storeEvents: Record<string, string> = {
  INITIAL_PURCHASE: "Подписка оформлена",
  NON_RENEWING_PURCHASE: "Покупка",
  RENEWAL: "Подписка продлена",
  CANCELLATION: "Автопродление отключено",
  UNCANCELLATION: "Автопродление снова включено",
  EXPIRATION: "Подписка закончилась",
  BILLING_ISSUE: "Не прошла оплата",
  PRODUCT_CHANGE: "Сменил план",
  SUBSCRIPTION_EXTENDED: "Подписку продлили бесплатно",
  REFUND_REVERSED: "Возврат отменён",
};

export const storeEventText = (type: string, reason: string | null) =>
  type === "CANCELLATION" && reason === "CUSTOMER_SUPPORT" ? "Деньги вернули" : (storeEvents[type] ?? type);

const access: Record<string, string> = { full: "полный", limited: "только выбранные фото", denied: "отказ" };
const answers: Record<string, string> = { allowed: "разрешил", denied: "отказал", skipped: "«Не сейчас»" };
const directions: Record<string, string> = { left: "удалить", right: "оставить", up: "в альбом", down: "сжать" };
const paywallPages: Record<string, string> = { found: "«Что нашли»", result: "«Что получится»", plans: "цена" };

const likes: Record<string, string> = { yes: "да", no: "нет", later: "закрыл без ответа" };
/** The same words as on the chips in the app. */
const feedbackReasons: Record<string, string> = {
  limits: "Много ограничений", price: "Дорого", confusing: "Сложно", slow: "Тормозит",
  wrong_photos: "Не те фото", little_space: "Мало очистил", trust: "Боюсь потерять фото", missing: "Не хватает функции",
};

export const feedbackReason = (key: string) => feedbackReasons[key] ?? key;

/** An app event in plain words; an unknown one (from a newer app) as it is. */
export function eventText(name: string, params: EventParams): string {
  const of = (key: string) => String(params[key] ?? "");
  const purchase = `${plan(of("plan"))}, ${places[of("place")] ?? of("place")}`;
  switch (name) {
    case "session_start": return "Открыл приложение";
    case "app_background": return "Свернул приложение";
    case "onboarding_step": return `Онбординг: ${steps[of("step")]?.title ?? of("step")}`;
    case "onboarding_demo_done": return `Прошёл демо: ${mode(of("demo"))}`;
    case "photo_access_answer": return `Доступ к фото: ${access[of("status")] ?? of("status")}`;
    case "tour_swipe": return `Десятка, свайп ${of("number")}: ${directions[of("direction")] ?? of("direction")}`;
    case "tour_completed": return "Десятка пройдена";
    case "notifications_answer": return `Уведомления: ${answers[of("answer")] ?? of("answer")}`;
    case "onboarding_finished": return "Онбординг закончен";
    case "onboarding_paywall_skipped": return "Пейвол пропущен: Premium уже есть";
    case "home_shown": return "Главная";
    case "swipe_gift_collected": return `Открыл подарок: ${of("total")} свайпов`;
    case "gift_closed": return of("result") === "start" ? "Нажал «Начать свайпать»" : "Закрыл подарок";
    case "mode_opened": return `Открыл режим: ${mode(of("mode"))}`;
    case "home_action": return `На главной: ${action(of("action"))}`;
    case "premium_button_tap": return "Нажал кнопку Premium";
    case "swipe_started": return of("mode") === "videos" ? "Начал свайпать видео" : "Начал свайпать фото";
    case "swipes_done": return `Свайпов: ${of("count")}, из них на удаление ${of("to_delete")}`;
    case "swipe_limit_reached": return "Свайпы кончились";
    case "review_question_shown": return "Увидел вопрос «Нравится ли вам CleanMe?»";
    case "review_question_answered": return `Нравится ли CleanMe: ${likes[of("answer")] ?? of("answer")}`;
    case "feedback_sent": {
      const reasons = of("reasons").split(",").filter(Boolean).map(feedbackReason).join(", ");
      return `Отзыв: ${[reasons, of("text") && `«${of("text")}»`].filter(Boolean).join(" · ")}`;
    }
    case "cleanup_done": return `Удалил: ${of("count")}`;
    case "paywall_shown": return `Пейвол: ${source(of("source"))}`;
    case "paywall_access_gate_shown": return "Вместо пейвола — просьба о доступе к фото";
    case "paywall_access_granted": return "Дал доступ к фото на пейволе";
    case "paywall_access_gate_dismissed": return "Закрыл просьбу о доступе";
    case "paywall_step": return `Пейвол, страница: ${paywallPages[of("step")] ?? of("step")}`;
    case "paywall_plans_shown": return "Увидел цены";
    case "paywall_other_plans": return "Открыл другие предложения";
    case "premium_purchase_tapped": return `Нажал «Купить»: ${purchase}`;
    case "premium_purchase_cancelled": return `Передумал на оплате: ${purchase}`;
    case "premium_purchased": return `Купил: ${purchase}`;
    case "premium_purchase_pending": return `Ждёт подтверждения покупки: ${purchase}`;
    case "premium_purchase_failed": return `Ошибка оплаты: ${purchase}`;
    case "premium_restored": return "Восстановил покупки";
    case "paywall_gift_shown": return "Увидел подарок на пейволе";
    case "paywall_gift_opened": return "Открыл подарок на пейволе";
    case "paywall_gift_expired": return "Подарок на пейволе сгорел";
    case "paywall_dismissed": return "Закрыл пейвол";
    default: return [name, ...Object.entries(params).map(([key, value]) => `${key}: ${value}`)].join(" · ");
  }
}
