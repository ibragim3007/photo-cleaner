// The reports on made-up people whose answers are known. Runs against DATABASE_URL under
// data sources of its own, removed afterwards.
import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import { after, test } from "node:test";
import { db } from "../src/db.js";
import { Person, removePeople, savePeople } from "../src/person.js";
import type { Filters } from "../src/reports/filters.js";
import { homeReport } from "../src/reports/home.js";
import { onboardingReport } from "../src/reports/onboarding.js";
import { paywallReport } from "../src/reports/paywall.js";
import { personReport } from "../src/reports/person.js";
import { subscriptionsReport } from "../src/reports/subscriptions.js";

const environments: string[] = [];
const now = () => new Date(Date.now() - 3 * 86_400_000);

/** A data source with just these people in it. */
async function source(build: (person: () => Person) => void): Promise<Filters> {
  const environment = `test-${randomUUID()}`;
  environments.push(environment);
  const people: Person[] = [];
  build(() => {
    const person = new Person(environment, now());
    people.push(person);
    return person;
  });
  await savePeople(people);
  return { environment } as unknown as Filters;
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
