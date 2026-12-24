// The reports on made-up people whose answers are known. Runs against DATABASE_URL under
// data sources of its own, removed afterwards.
import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import { after, test } from "node:test";
import { db } from "../src/db.js";
import { Person, removePeople, savePeople } from "../src/person.js";
import { fromLocale } from "../src/ingest.js";
import { activityReport } from "../src/reports/activity.js";
import { countriesReport } from "../src/reports/countries.js";
import { filtersSchema, type Filters } from "../src/reports/filters.js";
import { feedbackReport } from "../src/reports/feedback.js";
import { homeReport } from "../src/reports/home.js";
import { onboardingReport } from "../src/reports/onboarding.js";
import { overviewReport } from "../src/reports/overview.js";
import { paywallReport } from "../src/reports/paywall.js";
import { peopleReport } from "../src/reports/people.js";
import { personReport } from "../src/reports/person.js";
import { retentionReport } from "../src/reports/retention.js";
import { subscriptionsReport } from "../src/reports/subscriptions.js";

const environments: string[] = [];
const now = () => new Date(Date.now() - 3 * 86_400_000);

/** A data source with just these people in it. */
async function source(build: (person: (date?: Date, country?: string, deviceModel?: string) => Person) => void): Promise<Filters> {
  const environment = `test-${randomUUID()}`;
  environments.push(environment);
  const people: Person[] = [];
  build((date = now(), country = "RU", deviceModel = "iPhone18,3") => {
    const person = new Person(environment, date, "1.0", { language: "ru", country, deviceModel });
    people.push(person);
    return person;
  });
  await savePeople(people);
  return { environment, timeZone: "UTC" } as unknown as Filters;
}

after(async () => {
  for (const environment of environments) await removePeople(environment);
  await db.$disconnect();
});

const beforeTour = (person: Person) =>
  person.step("welcome").spend(5).step("features").spend(5).step("privacy").spend(5).step("photos").spend(5);
const finish = (person: Person) =>
  person.step("paywall").spend(5).step("notifications").spend(5).log("onboarding_finished").spend(5);
const wholeOnboarding = (person: Person) =>
  finish(beforeTour(person).step("library").spend(5).step("tour").spend(20).log("tour_completed").spend(5));

const reached = (report: { funnel: { key: string; reached: number }[] }, key: string) =>
  report.funnel.find((step) => step.key === key)?.reached;

test("own swipes past the ten count on top, not in the funnel's last step", async () => {
  const report = await onboardingReport(await source((person) => {
    wholeOnboarding(person()).log("swipe_started", { mode: "photos" });
    // No photo access: straight to the paywall, past the ten — and still swiping later.
    finish(beforeTour(person())).log("swipe_started", { mode: "photos" });
  }));
  assert.equal(report.totals.ownSwipes, 2);
  assert.equal(report.totals.ownSwipesPastTour, 1);
  assert.equal(reached(report, "own_swipes"), 1);
  assert.equal(reached(report, "photos"), 2);
  assert.equal(reached(report, "library"), 1);
  assert.equal(reached(report, "paywall"), 1);
  assert.equal(report.funnel.find((step) => step.key === "photos")?.bypassed, 1);
});

test("a step counts once, and only after the ones before it", async () => {
  const report = await onboardingReport(await source((person) => {
    // Closed on the demos and started over: the welcome screen twice.
    beforeTour(person().step("welcome").spend(3).step("features").leave(10));
    // The ten finished event with no tour screen before it isn't a step.
    beforeTour(person()).step("library").log("tour_completed");
    // Swiped on their own before finishing the ten.
    const early = person().log("swipe_started", { mode: "photos" });
    wholeOnboarding(early);
  }));
  assert.equal(reached(report, "welcome"), 3);
  assert.equal(reached(report, "features"), 3);
  assert.equal(reached(report, "library"), 2);
  assert.equal(reached(report, "tour_completed"), 1);
  assert.equal(reached(report, "home"), 1);
  assert.equal(reached(report, "own_swipes"), 0);
  assert.equal(report.totals.ownSwipes, 1);
});

test("time on a step is time on screen, without the breaks", async () => {
  const report = await onboardingReport(await source((person) => {
    person().step("welcome").spend(4).leave(9000).spend(6).step("features");
  }));
  assert.equal(report.funnel[0]?.medianSeconds, 10);
  assert.equal(report.funnel[0]?.returned, 1);
});

test("people who came with Premium stay out of the onboarding funnel", async () => {
  const report = await onboardingReport(await source((person) => {
    beforeTour(person()).log("onboarding_paywall_skipped");
    beforeTour(person());
  }));
  assert.equal(report.totals.started, 1);
});

test("the gift: opened right away, later, never", async () => {
  const report = await homeReport(await source((person) => {
    person().log("home_shown", { gift: "welcome" }).spend(3).log("swipe_gift_collected").spend(5)
      .log("gift_closed", { result: "start" }).log("swipe_started", { mode: "photos" });
    person().log("home_shown", { gift: "welcome" }).spend(60).log("swipe_gift_collected").log("gift_closed", { result: "closed" });
    person().log("home_shown", { gift: "welcome" }).leave(86_400).log("swipe_gift_collected");
    person().log("home_shown", { gift: "welcome" });
    person().log("home_shown", { gift: "none" });
  }));
  assert.equal(report.totals.people, 5);
  assert.equal(report.totals.swipedFirstVisit, 1);
  assert.deepEqual(report.funnel.map((step) => step.reached), [4, 3, 1, 0]);
  assert.deepEqual(Object.fromEntries(report.giftTiming.map((row) => [row.key, row.count])), {
    right_away: 1, first_visit: 1, later: 1, never: 1,
  });
  assert.deepEqual(report.afterGift.find((row) => row.key === "start"), { key: "start", count: 1, swiped: 1 });
});

test("changed their mind at payment: cancelled and never bought", async () => {
  const report = await paywallReport(await source((person) => {
    const plan = { plan: "yearly", place: "page" };
    // Cancelled for good.
    person().openPaywall("onboarding").paywall("paywall_plans_shown", "onboarding").paywall("premium_purchase_tapped", "onboarding", plan)
      .paywall("premium_purchase_cancelled", "onboarding", plan);
    // Cancelled, then bought on the same paywall.
    person().openPaywall("onboarding").paywall("paywall_plans_shown", "onboarding").paywall("paywall_other_plans", "onboarding")
      .paywall("premium_purchase_tapped", "onboarding", plan).paywall("premium_purchase_cancelled", "onboarding", plan)
      .paywall("premium_purchase_tapped", "onboarding", plan).paywall("premium_purchased", "onboarding", plan);
    // Bought on the second paywall, after swiping.
    person().openPaywall("onboarding").paywall("paywall_plans_shown", "onboarding").paywall("paywall_dismissed", "onboarding")
      .log("swipe_started", { mode: "photos" }).openPaywall("home").paywall("paywall_plans_shown", "home")
      .paywall("premium_purchase_tapped", "home", plan).paywall("premium_purchased", "home", plan);
  }));
  assert.equal(report.totals.shows, 4);
  assert.equal(report.totals.people, 3);
  assert.equal(report.totals.tappedPeople, 3);
  assert.equal(report.totals.cancelledPeople, 2);
  assert.equal(report.totals.changedMind, 1);
  assert.equal(report.totals.boughtPeople, 2);
  assert.deepEqual(Object.fromEntries(report.outcomes.map((row) => [row.key, row.count])), {
    cancelled: 1, bought_after_cancel: 1, bought: 1,
  });
  assert.deepEqual(Object.fromEntries(report.moments.map((row) => [row.key, row.count])), { onboarding: 1, after_swipes: 1 });
  assert.deepEqual(report.numbers.map((row) => [row.number, row.shows, row.bought]), [[1, 3, 1], [2, 1, 1]]);
  assert.equal(report.otherPlans.find((row) => row.opened)?.bought, 1);
});

const day = 86_400_000;
const ago = (days: number) => new Date(Date.now() - days * day);

test("subscriptions: revenue, renewals and refunds by where they were bought", async () => {
  const report = await subscriptionsReport(await source((person) => {
    // A week bought in onboarding 3 days ago (see `now`) is still in its first period.
    const fresh = person().openPaywall("onboarding").paywall("premium_purchase_tapped", "onboarding");
    fresh.subscribe("weekly", 7, 7);
    // Renewed twice, then auto-renewal turned off: active until the end of the week.
    const loyal = person().openPaywall("home").paywall("premium_purchase_tapped", "home");
    const week = loyal.subscribe("weekly", 7, 7, ago(16));
    loyal.renew(week);
    loyal.renew(week);
    loyal.fromStore("CANCELLATION", week, ago(1), { reason: "UNSUBSCRIBE" });
    // Ran out after the first period.
    const gone = person().openPaywall("home").paywall("premium_purchase_tapped", "home");
    const once = gone.subscribe("weekly", 7, 7, ago(20));
    gone.fromStore("EXPIRATION", once, once.expiresAt, { reason: "UNSUBSCRIBE" });
    // Refunded a day later: the year's end is still far off, but it's over.
    const refund = person().openPaywall("home").paywall("premium_purchase_tapped", "home");
    const year = refund.subscribe("yearly", 40, 365, ago(3));
    year.expiresAt = ago(2);
    refund.fromStore("CANCELLATION", year, ago(2), { price: -40, reason: "CUSTOMER_SUPPORT" });
  }));
  const { subscriptions, revenue, proceeds, active, due, renewed, refunded, cancelled } = report.totals;
  assert.deepEqual({ subscriptions, revenue, active, due, renewed, refunded, cancelled }, {
    subscriptions: 4, revenue: 35, active: 2, due: 2, renewed: 1, refunded: 1, cancelled: 1,
  });
  assert.equal(Math.round(proceeds * 100), 2975);
  assert.deepEqual(report.sources.map((row) => [row.key, row.subscriptions, row.revenue]), [["home", 3, 28], ["onboarding", 1, 7]]);
  assert.deepEqual(Object.fromEntries(report.endings.map((row) => [row.key, row.count])), { UNSUBSCRIBE: 1, refund: 1 });
});

test("a renewal after a reinstall counts for the install that bought it", async () => {
  let buyer!: Person;
  let reinstalled!: Person;
  const report = await subscriptionsReport(await source((person) => {
    buyer = person().openPaywall("onboarding").paywall("premium_purchase_tapped", "onboarding");
    reinstalled = person();
    const week = buyer.subscribe("weekly", 7, 7, ago(8));
    buyer.renew(week);
    // By then RevenueCat names the new install.
    Object.assign(buyer.subscriptionEvents.at(-1)!, { installId: reinstalled.id });
  }));
  assert.equal(report.totals.subscriptions, 1);
  assert.equal(report.totals.revenue, 14);
  assert.equal(report.recent[0]?.installId, buyer.id);
});

test("a person is found by either ID", async () => {
  let buyer!: Person;
  await source((person) => {
    buyer = person().openPaywall("home").paywall("premium_purchase_tapped", "home");
    buyer.subscribe("weekly", 7, 7);
  });
  for (const id of [buyer.id, buyer.revenueCatId]) {
    const found = await personReport(id);
    assert.equal(found?.install.id, buyer.id);
    assert.equal(found?.events.length, 2);
    assert.equal(found?.subscriptionEvents.length, 1);
  }
  assert.equal(await personReport("nobody"), null);
});

/** Noon UTC, `days` ago: far from midnight on either side. */
const noon = (days: number) => {
  const date = ago(days);
  date.setUTCHours(12, 0, 0, 0);
  return date;
};

test("a visit: time on screen, swipes with the ten's, what was deleted", async () => {
  const report = await activityReport(await source((person) => {
    person(noon(2)).log("session_start").log("tour_swipe", { number: 1 }).log("tour_swipe", { number: 2 }).spend(60)
      .log("swipes_done", { mode: "photos", count: 25 }).log("swipes_done", { mode: "photos", count: 13 })
      .log("cleanup_done", { count: 10 }).log("cleanup_done", { count: 2 })
      // A short break is the same visit, and isn't time on screen; a long one starts another.
      .leave(600).spend(40).leave(3600).spend(20).log("app_background");
    // A made-up amount doesn't break the report.
    person(noon(2)).log("session_start").log("cleanup_done", { count: "many" });
  }));
  assert.equal(report.now.people, 2);
  assert.equal(report.now.visits, 3);
  assert.equal(report.now.seconds * 3, 120);
  assert.equal(report.now.swipes * 3, 40);
  assert.equal(report.now.deleted * 3, 12);
  assert.equal(report.now.cleanups, 1);
  assert.equal(report.now.swipedVisits, 1);
  assert.equal(report.now.secondsPerDay, 60);
  assert.equal(report.before, null);
  assert.deepEqual(Object.fromEntries(report.groups.map((row) => [row.key, row.visits])), { first: 2, later: 1, free: 3 });
  assert.deepEqual(report.distributions.swipes.map((row) => row.visits), [2, 0, 0, 1, 0, 0, 0]);
  assert.deepEqual(report.distributions.seconds.map((row) => row.visits), [2, 0, 1, 0, 0, 0, 0]);
});

test("the period is calendar days, next to as many before them", async () => {
  const filters = await source((person) => {
    person(noon(1)).log("session_start");
    person(noon(6)).log("session_start");
    person(noon(8)).log("session_start");
    person(noon(9)).log("session_start");
    person(noon(20)).log("session_start");
  });
  const report = await overviewReport({ ...filters, days: 7 });
  assert.equal(report.now.newPeople, 2);
  assert.equal(report.before?.newPeople, 2);
  assert.equal(report.now.people, 2);
  assert.equal(report.buckets.length, 7);
  assert.equal(report.buckets.reduce((sum, bucket) => sum + bucket.visits, 0), 2);
  assert.equal(report.buckets[0]?.people, 1);
  assert.deepEqual([report.live.day <= report.live.week, report.live.week, report.live.month], [true, 2, 5]);
  // The same moment is another day further east.
  const east = await overviewReport({ ...filters, days: 7, timeZone: "Pacific/Kiritimati" });
  assert.equal(east.buckets.length, 7);
  const today = await overviewReport({ ...filters, days: 1 });
  assert.ok(today.buckets.length >= 1 && today.buckets.length <= 24);
});

test("retention: that very day, among those whose day is over", async () => {
  const filters = await source((person) => {
    // Came back the next day and on day 7.
    person(noon(10)).log("session_start").leave(86_400).leave(6 * 86_400);
    // Only on day 2: not a day 1 return.
    person(noon(10)).log("session_start").leave(2 * 86_400);
    // Their day 1 is today and isn't over yet.
    person(noon(1)).log("session_start");
  });
  const { curve, cohorts } = await retentionReport(filters);
  const on = (day: number) => curve.find((row) => row.day === day);
  assert.deepEqual(on(1), { day: 1, people: 2, returned: 1 });
  assert.deepEqual(on(2), { day: 2, people: 2, returned: 1 });
  assert.deepEqual(on(7), { day: 7, people: 2, returned: 1 });
  assert.equal(on(10), undefined);
  assert.equal(cohorts.reduce((sum, cohort) => sum + cohort.people, 0), 3);
  assert.ok(cohorts.every((cohort) => cohort.returned[0] === cohort.people));
  // Day 7 was three days ago: in the last week, not in the last two days.
  const recent = await retentionReport({ ...filters, days: 2 });
  assert.equal(recent.curve.find((row) => row.day === 7), undefined);
  assert.equal(recent.curve.find((row) => row.day === 9)?.people, 2);
});

test("feedback: answers, reasons and the latest words first", async () => {
  const filters = await source((person) => {
    person().log("review_question_shown").log("review_question_answered", { answer: "yes" });
    person().log("review_question_shown").log("review_question_answered", { answer: "later" });
    // Asked, then closed the app.
    person().log("review_question_shown");
    person().log("review_question_shown").log("review_question_answered", { answer: "no" })
      .log("feedback_sent", { reasons: "limits,missing", text: "Нужен виджет" });
    person(noon(1), "PL", "iPhone18,1").log("review_question_shown").log("review_question_answered", { answer: "no" })
      .log("feedback_sent", { reasons: "limits" });
    person(noon(20)).log("feedback_sent", { text: "Только слова" });
  });
  const report = await feedbackReport(filters);
  assert.deepEqual(report.totals, { shown: 5, yes: 1, no: 2, later: 1, sent: 3, withText: 2 });
  assert.deepEqual(report.reasons, [{ key: "limits", count: 2 }, { key: "missing", count: 1 }]);
  assert.deepEqual(report.entries.map((entry) => [entry.reasons, entry.text]), [
    [["limits"], null], [["limits", "missing"], "Нужен виджет"], [[], "Только слова"],
  ]);
  assert.equal(report.entries[0]?.device, "iPhone 17 Pro");
  assert.equal((await feedbackReport({ ...filters, days: 7 })).totals.sent, 2);
  assert.equal((await feedbackReport({ ...filters, country: "PL" })).totals.sent, 1);
});

test("countries: each with its own figures", async () => {
  const filters = await source((person) => {
    person(noon(9), "PL").log("session_start").log("swipes_done", { count: 20 }).leave(86_400);
    person(noon(9), "PL").log("session_start").openPaywall("home").paywall("premium_purchased", "home");
    person(noon(9), "JP").log("session_start").spend(30).log("app_background");
  });
  const { countries } = await countriesReport(filters);
  assert.deepEqual(countries.map((row) => [row.key, row.people, row.visits, row.bought, row.newPeople]), [["PL", 2, 3, 1, 2], ["JP", 1, 1, 0, 1]]);
  assert.deepEqual(countries[0]?.day1, { people: 2, returned: 1 });
  assert.equal(countries[1]?.seconds, 30);
  assert.deepEqual((await countriesReport({ ...filters, country: "JP" })).countries.map((row) => row.key), ["JP"]);
});

test("people: the latest first, found by plan, ID and model", async () => {
  let buyer!: Person;
  const filters = await source((person) => {
    buyer = person(noon(5), "PL", "iPhone18,1").log("session_start").log("premium_purchased");
    person(noon(2), "RU", "iPhone14,5").log("session_start").leave(86_400);
  });
  const find = async (extra: object) => (await peopleReport({ ...filters, page: 1, ...extra })).people.map((row) => row.device);
  assert.deepEqual(await find({}), ["iPhone 13", "iPhone 17 Pro"]);
  assert.deepEqual(await find({ plan: "premium" }), ["iPhone 17 Pro"]);
  assert.deepEqual(await find({ plan: "free" }), ["iPhone 13"]);
  assert.deepEqual(await find({ search: buyer.id.slice(0, 13).toUpperCase() }), ["iPhone 17 Pro"]);
  assert.deepEqual(await find({ search: "17 pro" }), ["iPhone 17 Pro"]);
  assert.deepEqual(await find({ search: "%" }), []);
  const all = await peopleReport({ ...filters, page: 1 });
  assert.equal(all.total, 2);
  assert.equal(all.people[0]?.visits, 2);
  assert.deepEqual((await peopleReport({ ...filters, page: 2 })).people, []);
});

test("the region comes from the phone's settings, not from the language", () => {
  assert.deepEqual(fromLocale("ru_RU"), { language: "ru", country: "RU" });
  assert.deepEqual(fromLocale("zh-Hans_CN"), { language: "zh", country: "CN" });
  assert.deepEqual(fromLocale("en_US@rg=plzzzz"), { language: "en", country: "PL" });
  assert.deepEqual(fromLocale("en"), { language: "en", country: null });
  assert.equal(filtersSchema.safeParse({ environment: "demo", timeZone: "Nowhere/City" }).success, false);
});
