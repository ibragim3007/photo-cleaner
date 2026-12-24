// Sample data to look at the dashboard with, kept apart as the "demo" data source.
// npm run demo -w server            replaces it with a fresh set
// npm run demo -w server -- clear   removes it
import { db } from "../db.js";
import { Person, removePeople, savePeople } from "../person.js";

const peopleCount = 700;
const days = 45;

// The same set every time: a seeded generator (mulberry32).
let state = 20261222;
function random(): number {
  state = (state + 0x6d2b79f5) | 0;
  let t = Math.imul(state ^ (state >>> 15), 1 | state);
  t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
  return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
}
const chance = (probability: number) => random() < probability;
/** Mostly around `typical`, with a long tail, like real waiting times. */
const around = (typical: number) => typical * Math.exp((random() + random() + random() - 1.5) * 1.1);
function pick<T extends string>(weights: Record<T, number>): T {
  const entries = Object.entries(weights) as [T, number][];
  let left = random() * entries.reduce((sum, [, weight]) => sum + weight, 0);
  for (const [key, weight] of entries) if ((left -= weight) < 0) return key;
  return entries[0]![0];
}

/** The time zone's offset is what puts evenings of different countries at different hours. */
const countries: Record<string, { weight: number; language: string; offset: number }> = {
  RU: { weight: 30, language: "ru", offset: 3 }, US: { weight: 22, language: "en", offset: -5 }, DE: { weight: 9, language: "de", offset: 1 },
  KZ: { weight: 8, language: "ru", offset: 5 }, UA: { weight: 7, language: "uk", offset: 2 }, PL: { weight: 6, language: "pl", offset: 1 },
  GB: { weight: 5, language: "en", offset: 0 }, TR: { weight: 5, language: "tr", offset: 3 }, FR: { weight: 4, language: "fr", offset: 1 },
  ES: { weight: 3, language: "es", offset: 1 }, BR: { weight: 3, language: "pt", offset: -3 }, JP: { weight: 2, language: "ja", offset: 9 },
};
const models = {
  "iPhone18,3": 14, "iPhone18,1": 13, "iPhone18,2": 11, "iPhone17,3": 12, "iPhone17,1": 10, "iPhone17,2": 8, "iPhone15,4": 9,
  "iPhone16,1": 6, "iPhone14,5": 8, "iPhone13,2": 5, "iPhone12,1": 6, "iPhone19,2": 4, "iPhone14,6": 3,
};
/** How likely the app is opened at each hour of the person's day. */
const hours = [2, 1, 1, 1, 1, 2, 4, 7, 9, 8, 7, 7, 9, 9, 8, 8, 9, 10, 12, 14, 16, 17, 13, 6];

/** Somewhere in the last `days`, at an hour people use their phones. */
function arrival(offset: number): Date {
  for (;;) {
    const date = new Date(Date.now() - random() * days * 86_400_000);
    if (chance(hours[(date.getUTCHours() + offset + 24) % 24]! / 17)) return date;
  }
}

const plans = { yearly: "photo_cleaner_yearly_regular", weekly: "photo_cleaner_weekly_regular", monthly: "photo_cleaner_monthly_regular" };

/** The buy button and what the App Store sheet ended with. */
function tapBuy(person: Person, source: string, plan: string, resolve: number, place = "page"): boolean {
  const params = { plan, offering: "default", place };
  person.paywall("premium_purchase_tapped", source, params).spend(around(7));
  if (chance(resolve)) {
    person.paywall("premium_purchased", source, params);
    return true;
  }
  const end = pick({ premium_purchase_cancelled: 88, premium_purchase_failed: 8, premium_purchase_pending: 4 });
  person.paywall(end, source, params).spend(around(4));
  if (end === "premium_purchase_cancelled" && chance(0.16)) {
    person.paywall("premium_purchase_tapped", source, params).spend(around(8)).paywall("premium_purchased", source, params);
    return true;
  }
  return false;
}

/** Any paywall but onboarding's. Returns whether Premium was bought. */
function seePaywall(person: Person, source: string, interest: number, hasGift = false): boolean {
  person.openPaywall(source).spend(0.8).paywall("paywall_plans_shown", source, { offering: "default" }).spend(around(6));
  const plan = pick({ [plans.yearly]: 6, [plans.weekly]: 4 });
  if (chance(interest) && tapBuy(person, source, plan, 0.45)) return true;
  if (hasGift) {
    person.paywall("paywall_gift_shown", source, { plan: plans.monthly }).spend(around(3));
    if (chance(0.62)) {
      person.paywall("paywall_gift_opened", source).spend(around(9));
      if (chance(0.13) && tapBuy(person, source, plans.monthly, 0.5, "gift")) return true;
    }
  }
  person.paywall("paywall_dismissed", source, { gift: hasGift ? 1 : 0 }).spend(1);
  return false;
}

function live(person: Person): void {
  person.log("session_start").step("welcome").spend(around(9));
  if (chance(0.07)) return void person.leave(60);

  person.step("features");
  for (const [demo, seconds, loss] of [["swipePhotos", 8, 0.05], ["similarPhotos", 14, 0.06], ["compressVideos", 11, 0.04]] as const) {
    person.spend(around(seconds));
    if (chance(loss)) return void person.leave(60);
    person.log("onboarding_demo_done", { demo });
  }
  person.spend(around(3)).step("privacy").spend(around(7));
  if (chance(0.03)) return void person.leave(60);

  person.step("photos").spend(around(8));
  let access = pick({ full: 74, limited: 9, denied: 17 });
  person.log("photo_access_answer", { status: access, via: "prompt" });
  if (access === "denied") {
    person.spend(around(14));
    if (chance(0.35)) return void person.leave(60);
    if (chance(0.45)) {
      person.leave(around(25));
      access = "full";
      person.log("photo_access_answer", { status: "full", via: "settings" });
    }
  }

  let isPremium = false;
  if (access !== "denied") {
    person.spend(2).step("library").spend(around(16));
    if (chance(0.05)) return void person.leave(60);
    if (chance(0.97)) {
      person.step("tour");
      const stopsAt = chance(0.14) ? 1 + Math.floor(random() * 8) : 10;
      for (let number = 1; number <= stopsAt; number++) {
        person.spend(around(number === 1 ? 5 : 2.2));
        person.log("tour_swipe", { number, direction: pick({ left: 46, right: 44, up: 4, down: 6 }) });
      }
      if (stopsAt < 10) return void person.leave(60);
      person.spend(0.4).log("tour_completed", { swiped: 10 }).spend(around(6));
      if (chance(0.38)) person.log("cleanup_done", { count: 4, tour: 1 }).spend(1.6);
      if (chance(0.03)) return void person.leave(60);
    }
  }

  person.step("paywall");
  if (access !== "full") {
    person.openPaywall("onboarding");
    // Behind the gate the plans never come up.
    person.events.at(-1)!.name = "paywall_access_gate_shown";
    person.spend(around(6)).paywall("paywall_access_gate_dismissed", "onboarding", { access });
  } else {
    const source = "onboarding";
    person.openPaywall(source).paywall("paywall_step", source, { step: "found" }).spend(around(6));
    if (chance(0.05)) return void person.leave(60);
    person.paywall("paywall_step", source, { step: "result" }).spend(around(5));
    if (chance(0.04)) return void person.leave(60);
    person.paywall("paywall_step", source, { step: "plans" }).paywall("paywall_plans_shown", source, { offering: "default" }).spend(around(9));
    const cleaned = person.events.some((event) => event.name === "cleanup_done");
    const opensOthers = chance(0.27);
    if (opensOthers) person.paywall("paywall_other_plans", source).spend(around(7));
    if (chance((opensOthers ? 0.25 : 0.1) + (cleaned ? 0.06 : 0))) {
      isPremium = tapBuy(person, source, opensOthers && chance(0.6) ? plans.weekly : plans.yearly, 0.48);
    }
    if (!isPremium) person.paywall("paywall_dismissed", source, { gift: 0 });
  }
  person.spend(1).step("notifications").spend(around(5));
  if (chance(0.02)) return void person.leave(60);
  person.log("notifications_answer", { answer: pick({ allowed: 58, denied: 14, skipped: 28 }) }).log("onboarding_finished");
  person.spend(1).log("home_shown", { gift: isPremium ? "none" : "welcome" });

  for (let visit = 1; ; visit++) {
    isPremium = visitHome(person, visit, isPremium, access !== "denied");
    if (!chance(visit === 1 ? 0.46 : 0.72) || visit > 12) return void person.leave(60);
    person.leave(around(26 * 3600));
    if (person.date.getTime() > Date.now()) return;
    person.log("home_shown", { gift: isPremium ? "none" : "daily" });
    if (!isPremium) {
      person.spend(0.6);
      isPremium = seePaywall(person, "app_launch", 0.05, (visit + 1) % 3 === 2);
    }
  }
}

const complaints: Record<string, string[]> = {
  limits: ["Свайпы кончаются на самом интересном", "Хотелось бы больше бесплатных сжатий"],
  price: ["Дороговато за год"],
  confusing: ["Не сразу понял, куда деваются удалённые фото"],
  slow: ["Долго ищет похожие на большой галерее"],
  wrong_photos: ["Отметил как размытое нормальное фото"],
  little_space: ["Думал, место освободится сразу"],
  trust: ["Страшно удалить что-то важное"],
  missing: ["Не хватает виджета", "Добавьте поиск по скриншотам"],
};

function askForReview(person: Person): void {
  const answer = pick({ yes: 60, no: 22, later: 18 });
  person.log("review_question_shown").spend(around(4)).log("review_question_answered", { answer });
  if (answer !== "no" || chance(0.3)) return;
  const reason = pick({ limits: 30, price: 20, confusing: 10, slow: 12, wrong_photos: 9, little_space: 9, trust: 5, missing: 12 });
  const text = pick(Object.fromEntries(complaints[reason]!.map((text) => [text, 1])));
  person.spend(around(15)).log("feedback_sent", chance(0.5) ? { reasons: reason, text } : { reasons: reason });
}

function visitHome(person: Person, visit: number, wasPremium: boolean, hasAccess: boolean): boolean {
  let isPremium = wasPremium;
  let swipes = isPremium && chance(0.5);
  if (!isPremium && chance(visit === 1 ? 0.79 : 0.6)) {
    person.spend(around(visit === 1 ? 5 : 4)).log("swipe_gift_collected", { total: visit === 1 ? 150 : 125, streak_day: visit, welcome: visit === 1 ? 1 : 0 });
    person.spend(around(6));
    if (chance(0.09)) return isPremium;
    swipes = chance(0.72);
    person.log("gift_closed", { result: swipes ? "start" : "closed", place: "home" });
  }
  person.spend(around(3));
  if (swipes) {
    person.log("mode_opened", { mode: "swipePhotos", from: "gift" });
    if (!hasAccess) return isPremium;
    person.spend(around(4)).log("swipe_started", { mode: "photos" });
    for (let left = Math.min(150, Math.round(around(60))); left > 0; left -= 25) {
      const count = Math.min(25, left);
      person.spend(around(count * 2)).log("swipes_done", { mode: "photos", count, to_delete: Math.round(count * 0.4 * random() * 2) });
    }
    if (chance(0.55)) person.log("cleanup_done", { count: Math.ceil(around(18)), tour: 0 }).spend(3);
    if (!isPremium && chance(0.3)) {
      person.spend(around(150)).log("swipe_limit_reached", { mode: "photos", limit: 150, welcome_day: visit === 1 ? 1 : 0 });
      if (chance(0.7)) isPremium = seePaywall(person, "daily_done", 0.14);
    }
  }
  if (visit > 1 && chance(0.12)) askForReview(person);
  if (chance(0.12)) person.log("home_action", { action: pick({ settings: 7, vault: 3 }) }).spend(around(12));
  if (!isPremium && chance(0.08)) {
    person.log("premium_button_tap", { hook: "premium" });
    isPremium = seePaywall(person, "home", 0.2);
  }
  if (chance(0.45)) {
    const mode = pick({ similarPhotos: 34, junkPhotos: 24, swipeVideos: 16, compressVideos: 18, compressPhotos: 8 });
    person.spend(around(4)).log("mode_opened", { mode, from: pick({ recommendation: 5, tile: 5 }) }).spend(around(30));
    const source = { similarPhotos: "similar_delete", junkPhotos: "junk_delete", swipeVideos: "video_delete", compressVideos: "compress", compressPhotos: "compress" }[mode];
    if (!isPremium && hasAccess && chance(mode.startsWith("compress") ? 0.2 : 0.5)) isPremium = seePaywall(person, source, 0.17);
    if (isPremium) person.log("cleanup_done", { count: Math.ceil(around(35)), tour: 0 });
  }
  return isPremium;
}

const terms: Record<string, { price: number; days: number; renews: number }> = {
  [plans.yearly]: { price: 39.99, days: 365, renews: 0.5 },
  [plans.monthly]: { price: 12.99, days: 30, renews: 0.75 },
  [plans.weekly]: { price: 6.99, days: 7, renews: 0.7 },
};

/** How the subscription went on after the purchase, up to now. */
function keepSubscription(person: Person): void {
  const bought = person.events.find((event) => event.name === "premium_purchased");
  if (!bought) return;
  const productId = String(bought.params.plan);
  const { price, days, renews } = terms[productId]!;
  const purchase = person.subscribe(productId, price, days, bought.occurredAt);
  const later = (date: Date, days: number) => new Date(date.getTime() + days * 86_400_000);

  if (chance(0.05)) {
    const date = later(bought.occurredAt, 1 + random() * 2);
    if (date.getTime() > Date.now()) return;
    purchase.expiresAt = date;
    person.fromStore("CANCELLATION", purchase, date, { price: -price, reason: "CUSTOMER_SUPPORT" });
    person.fromStore("EXPIRATION", purchase, later(date, 0.001), { reason: "CUSTOMER_SUPPORT" });
    return;
  }
  for (;;) {
    const stays = chance(renews);
    const isBilling = !stays && chance(0.2);
    const cancelledAt = later(purchase.expiresAt, -days * random() * 0.9);
    if (!stays && !isBilling && cancelledAt.getTime() < Date.now()) {
      person.fromStore("CANCELLATION", purchase, cancelledAt, { reason: "UNSUBSCRIBE" });
    }
    if (purchase.expiresAt.getTime() > Date.now()) return;
    if (!stays) {
      person.fromStore("EXPIRATION", purchase, purchase.expiresAt, { reason: isBilling ? "BILLING_ERROR" : "UNSUBSCRIBE" });
      return;
    }
    person.renew(purchase);
  }
}

await removePeople("demo");
if (process.argv[2] === "clear") {
  console.log("Demo data removed.");
} else {
  const people = Array.from({ length: peopleCount }, () => {
    const country = pick(Object.fromEntries(Object.entries(countries).map(([key, { weight }]) => [key, weight])));
    const { language, offset } = countries[country]!;
    const phone = { country, language: chance(0.85) ? language : "en", deviceModel: pick(models) };
    const person = new Person("demo", arrival(offset), chance(0.6) ? "1.1" : "1.0", phone);
    live(person);
    person.cutAt(new Date());
    return person;
  });
  people.forEach(keepSubscription);
  await savePeople(people);
  console.log(`Demo data: ${people.length} people, ${people.reduce((sum, person) => sum + person.events.length, 0)} events.`);
}
await db.$disconnect();
