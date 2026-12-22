// The webhook as RevenueCat calls it: payloads follow the samples in its documentation.
import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import type { AddressInfo } from "node:net";
import { after, before, test } from "node:test";

const secret = "test-secret-of-the-webhook";
process.env.REVENUECAT_WEBHOOK_SECRET = secret;
const { app } = await import("../src/app.js");
const { db } = await import("../src/db.js");

const run = `test-${randomUUID()}`;
const installId = randomUUID();
const revenueCatId = `$RCAnonymousID:${run}`;
let server: ReturnType<typeof app.listen>;
let address = "";

before(async () => {
  server = app.listen(0);
  await new Promise((resolve) => server.once("listening", resolve));
  address = `http://localhost:${(server.address() as AddressInfo).port}/api`;
});

after(async () => {
  server.close();
  await db.subscriptionEvent.deleteMany({ where: { id: { startsWith: run } } });
  await db.install.deleteMany({ where: { id: installId } });
  await db.$disconnect();
});

const purchase = (fields: object = {}) => ({
  api_version: "1.0",
  event: {
    event_timestamp_ms: 1658726378679, product_id: "photo_cleaner_weekly_regular", period_type: "NORMAL",
    purchased_at_ms: 1658726374000, expiration_at_ms: 1659331174000, environment: "SANDBOX", entitlement_id: null,
    entitlement_ids: ["clean_me_pro"], presented_offering_id: null, transaction_id: "1", original_transaction_id: run,
    is_family_share: false, country_code: "US", app_user_id: revenueCatId, aliases: [revenueCatId],
    original_app_user_id: revenueCatId, currency: "USD", price: 4.99, price_in_purchased_currency: 4.99,
    subscriber_attributes: { analytics_install_id: { updated_at_ms: 1662955084635, value: installId } },
    store: "APP_STORE", takehome_percentage: 0.7, tax_percentage: 0.1, commission_percentage: 0.15, offer_code: null,
    type: "INITIAL_PURCHASE", id: `${run}-1`, app_id: "1234567890", ...fields,
  },
});

const send = (body: unknown, authorization: string | null = secret) =>
  fetch(`${address}/revenuecat/webhook`, {
    method: "POST",
    headers: { "Content-Type": "application/json", ...(authorization ? { Authorization: authorization } : {}) },
    body: JSON.stringify(body),
  });

const stored = () => db.subscriptionEvent.findMany({ where: { id: { startsWith: run } } });

test("strangers are turned away", async () => {
  assert.equal((await send(purchase(), null)).status, 401);
  assert.equal((await send(purchase(), "wrong")).status, 401);
  assert.equal((await stored()).length, 0);
});

test("a purchase is stored once, however many times it's sent", async () => {
  assert.equal((await send(purchase())).status, 200);
  assert.equal((await send(purchase())).status, 200);
  const [event, ...rest] = await stored();
  assert.equal(rest.length, 0);
  assert.equal(event?.installId, installId);
  assert.deepEqual(event?.userIds, [revenueCatId]);
  assert.equal(event?.price, 4.99);
  assert.equal(event?.takeHome?.toFixed(2), "0.75");
});

test("events with nothing for the reports are accepted and dropped", async () => {
  const transfer = {
    type: "TRANSFER", id: `${run}-2`, app_id: "1", event_timestamp_ms: 1658726378679, store: "APP_STORE",
    environment: "PRODUCTION", transferred_from: ["a"], transferred_to: ["b"],
  };
  assert.equal((await send({ api_version: "1.0", event: transfer })).status, 200);
  assert.equal((await send(purchase({ type: "TEST", id: `${run}-3` }))).status, 200);
  assert.equal((await send(purchase({ is_family_share: true, id: `${run}-4` }))).status, 200);
  assert.equal((await stored()).length, 1);
});

test("missing and null fields don't break it; a broken event stays with RevenueCat to retry", async () => {
  const bare = purchase({
    type: "EXPIRATION", id: `${run}-5`, price: null, tax_percentage: null, commission_percentage: null,
    subscriber_attributes: undefined, aliases: null, expiration_reason: "UNSUBSCRIBE",
  });
  assert.equal((await send(bare)).status, 200);
  const event = (await stored()).find((row) => row.type === "EXPIRATION");
  assert.equal(event?.reason, "UNSUBSCRIBE");
  assert.equal(event?.installId, null);
  assert.equal((await send(purchase({ id: `${run}-6`, product_id: null }))).status, 400);
});

test("the app's events tie an install to RevenueCat, even one known before", async () => {
  const batch = (seq: number, id: string | null) => ({
    sentAt: Date.now(),
    install: { id: installId, environment: "debug", osVersion: "26.2", locale: "en_US", revenueCatId: id },
    events: [{
      id: randomUUID(), sessionId: randomUUID(), seq, name: "session_start", params: {}, activeSeconds: 0,
      appVersion: "1.0", occurredAt: Date.now(),
    }],
  });
  const post = async (body: unknown) =>
    (await fetch(`${address}/events`, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) })).status;
  const linked = async () => (await db.install.findUnique({ where: { id: installId } }))?.revenueCatId;

  assert.equal(await post(batch(1, null)), 204);
  assert.equal(await linked(), null);
  assert.equal(await post(batch(2, revenueCatId)), 204);
  assert.equal(await linked(), revenueCatId);
  assert.equal(await post(batch(3, null)), 204);
  assert.equal(await linked(), revenueCatId, "a batch without it doesn't undo the link");
});
