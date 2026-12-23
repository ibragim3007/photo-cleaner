const numbers = new Intl.NumberFormat("ru-RU");
const percents = new Intl.NumberFormat("ru-RU", { style: "percent", maximumFractionDigits: 0 });
const precisePercents = new Intl.NumberFormat("ru-RU", { style: "percent", maximumFractionDigits: 1 });
const plurals = new Intl.PluralRules("ru-RU");

export const number = (value: number) => numbers.format(value);

export const share = (part: number, whole: number) => (whole > 0 ? part / whole : 0);

/** Small shares keep a decimal: 1,4% and 0,6% aren't the same. */
export function percent(part: number, whole: number): string {
  if (whole === 0) return "—";
  const value = part / whole;
  return (value > 0 && value < 0.1 ? precisePercents : percents).format(value);
}

/** «1 человек, 2 человека, 5 человек»: the number with the right form of the word. */
export function plural(count: number, one: string, few: string, many: string): string {
  const form = plurals.select(count);
  return `${number(count)} ${form === "one" ? one : form === "few" ? few : many}`;
}

export const people = (count: number) => plural(count, "человек", "человека", "человек");

/** «8 с», «2 мин 10 с», «3 ч», «2 дн». */
export function duration(seconds: number | null): string {
  if (seconds === null) return "—";
  if (seconds < 1) return "меньше 1 с";
  if (seconds < 60) return `${Math.round(seconds)}\u00a0с`;
  const minutes = Math.floor(seconds / 60);
  if (minutes < 10) {
    const rest = Math.round(seconds % 60);
    return rest > 0 && rest < 60 ? `${minutes}\u00a0мин ${rest}\u00a0с` : `${minutes}\u00a0мин`;
  }
  if (minutes < 60) return `${minutes}\u00a0мин`;
  const hours = Math.round(seconds / 3600);
  return hours < 48 ? `${hours}\u00a0ч` : `${Math.round(hours / 24)}\u00a0дн`;
}

const dollars = (digits: number) =>
  new Intl.NumberFormat("ru-RU", { style: "currency", currency: "USD", minimumFractionDigits: digits, maximumFractionDigits: digits });
const wholeDollars = dollars(0);
const exactDollars = dollars(2);

/** US dollars; cents only while they matter. */
export const money = (value: number) =>
  (Math.abs(value) >= 100 || Number.isInteger(value) ? wholeDollars : exactDollars).format(value);

const dates = new Intl.DateTimeFormat("ru-RU", { day: "numeric", month: "short", year: "numeric" });
const dateTimes = new Intl.DateTimeFormat("ru-RU", { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit", second: "2-digit" });

export const date = (iso: string) => dates.format(new Date(iso));
export const dateTime = (iso: string) => dateTimes.format(new Date(iso));

/** Below this many people a share says little. */
export const fewPeople = 20;

const decimals = new Intl.NumberFormat("ru-RU", { maximumFractionDigits: 1 });
const decimalsBelowOne = new Intl.NumberFormat("ru-RU", { maximumFractionDigits: 2 });

/** An average: 12,4; 0,35. */
export const decimal = (value: number) => (Math.abs(value) < 1 ? decimalsBelowOne : decimals).format(value);
export const amount = (value: number) => decimals.format(value);

const days = new Intl.DateTimeFormat("ru-RU", { day: "numeric", month: "short" });
const weekdays = new Intl.DateTimeFormat("ru-RU", { weekday: "short", day: "numeric", month: "long" });
const times = new Intl.DateTimeFormat("ru-RU", { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" });

/** The server's `2026-12-22T00:00` is already on this clock; an hour other than midnight means it's hourly. */
export const isHourly = (at: string[]) => at.some((moment) => !moment.endsWith("T00:00"));
export const day = (at: string) => days.format(new Date(at));
export const bucketTick = (at: string, hourly = false) => (hourly ? at.slice(11) : day(at));
export const bucketName = (at: string, hourly = false) => (hourly ? `${day(at)}, ${at.slice(11)}` : weekdays.format(new Date(at)));
export const time = (iso: string) => times.format(new Date(iso));

/** «только что», «35 мин назад», later the date itself. */
export function ago(iso: string): string {
  const minutes = Math.floor((Date.now() - Date.parse(iso)) / 60_000);
  if (minutes < 5) return "только что";
  if (minutes < 60) return `${minutes} мин назад`;
  if (minutes < 48 * 60) return `${Math.floor(minutes / 60)} ч назад`;
  return time(iso);
}

const regions = new Intl.DisplayNames("ru-RU", { type: "region", style: "short" });
const languages = new Intl.DisplayNames("ru-RU", { type: "language" });
const capital = (text: string) => text.charAt(0).toUpperCase() + text.slice(1);

export const country = (code: string | null) => (code ? (regions.of(code) ?? code) : "Неизвестно");
export const language = (code: string | null) => (code ? capital(languages.of(code) ?? code) : "Неизвестно");
/** The flag's letters are the country's, shifted. */
export const flag = (code: string | null) =>
  code ? String.fromCodePoint(...[...code].map((letter) => letter.charCodeAt(0) + 0x1f1a5)) : "🏳️";
