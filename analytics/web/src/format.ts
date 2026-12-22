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
  if (seconds < 60) return `${Math.round(seconds)} с`;
  const minutes = Math.floor(seconds / 60);
  if (minutes < 10) {
    const rest = Math.round(seconds % 60);
    return rest > 0 && rest < 60 ? `${minutes} мин ${rest} с` : `${minutes} мин`;
  }
  if (minutes < 60) return `${minutes} мин`;
  const hours = Math.round(seconds / 3600);
  return hours < 48 ? `${hours} ч` : `${Math.round(hours / 24)} дн`;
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
