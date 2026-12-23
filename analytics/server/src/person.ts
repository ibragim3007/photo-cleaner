import { randomUUID } from "node:crypto";
import { db } from "./db.js";
import type { Prisma } from "./generated/prisma/client.js";

type Params = Record<string, string | number>;

interface Phone {
  language: string;
  country: string | null;
  deviceModel: string | null;
}

interface Purchase {
  transactionId: string;
  productId: string;
  price: number;
  days: number;
  expiresAt: Date;
}

const day = 86_400_000;

/** Plays one made-up person's way through the app: for the sample data and the tests. */
export class Person {
  readonly id = randomUUID();
  readonly revenueCatId: string;
  readonly subscriptionEvents: Prisma.SubscriptionEventCreateManyInput[] = [];
  readonly events: {
    id: string; installId: string; sessionId: string; seq: number; name: string; params: Params;
    activeSeconds: number; appVersion: string; occurredAt: Date;
  }[] = [];
  private readonly startedAt: Date;
  private sessionId = randomUUID();
  private active = 0;
  private paywallId = "";

  constructor(
    readonly environment: string,
    private now: Date,
    readonly appVersion = "1.0",
    private readonly phone: Phone = { language: "ru", country: "RU", deviceModel: "iPhone18,3" },
  ) {
    this.startedAt = now;
    // Told apart from the real ones, to be removed together with the person.
    this.revenueCatId = `${environment}:${this.id}`;
  }

  log(name: string, params: Params = {}): this {
    this.events.push({
      id: randomUUID(), installId: this.id, sessionId: this.sessionId, seq: this.events.length + 1, name, params,
      activeSeconds: this.active, appVersion: this.appVersion, occurredAt: this.now,
    });
    return this;
  }

  /** Time with the app on screen. */
  spend(seconds: number): this {
    this.active += seconds;
    this.now = new Date(this.now.getTime() + seconds * 1000);
    return this;
  }

  /** The app is put away and opened again; after half an hour it's a new visit. */
  leave(seconds: number): this {
    this.log("app_background");
    this.now = new Date(this.now.getTime() + seconds * 1000);
    if (seconds >= 30 * 60) {
      this.sessionId = randomUUID();
      this.log("session_start");
    }
    return this;
  }

  get date(): Date {
    return this.now;
  }

  /** Forgets what would have happened after `date`. */
  cutAt(date: Date): void {
    const index = this.events.findIndex((event) => event.occurredAt > date);
    if (index >= 0) this.events.length = index;
  }

  step(step: string): this {
    return this.log("onboarding_step", { step });
  }

  /** A new paywall; `paywall` events after it belong to it. */
  openPaywall(source: string): this {
    this.paywallId = randomUUID();
    return this.paywall("paywall_shown", source);
  }

  paywall(name: string, source: string, params: Params = {}): this {
    return this.log(name, { source, paywall_id: this.paywallId, ...params });
  }

  /** What RevenueCat's webhooks say about the subscription bought at `date`. */
  subscribe(productId: string, price: number, days: number, date = this.now): Purchase {
    const expiresAt = new Date(date.getTime() + days * day);
    const purchase = { transactionId: randomUUID(), productId, price, days, expiresAt };
    this.fromStore("INITIAL_PURCHASE", purchase, date, { price, purchasedAt: date });
    return purchase;
  }

  renew(purchase: Purchase): void {
    const date = purchase.expiresAt;
    purchase.expiresAt = new Date(date.getTime() + purchase.days * day);
    this.fromStore("RENEWAL", purchase, date, { price: purchase.price, purchasedAt: date });
  }

  fromStore(
    type: string, purchase: Purchase, occurredAt: Date, fields: Partial<Prisma.SubscriptionEventCreateManyInput> = {},
  ): void {
    this.subscriptionEvents.push({
      id: `${this.revenueCatId}:${randomUUID()}`, type, environment: "SANDBOX", userIds: [this.revenueCatId], installId: this.id,
      originalTransactionId: purchase.transactionId, productId: purchase.productId, periodType: "NORMAL", price: 0,
      takeHome: 0.85, expiresAt: purchase.expiresAt, occurredAt, ...fields,
    });
  }

  get install() {
    return {
      id: this.id, environment: this.environment, appVersion: this.appVersion, osVersion: "26.2",
      locale: this.phone.country ? `${this.phone.language}_${this.phone.country}` : this.phone.language, ...this.phone,
      isPremium: this.events.some((event) => event.name === "premium_purchased")
        && !this.subscriptionEvents.some((event) => event.type === "EXPIRATION"),
      firstSeenAt: this.startedAt, lastSeenAt: this.events.at(-1)?.occurredAt ?? this.startedAt, revenueCatId: this.revenueCatId,
    };
  }
}

export async function savePeople(people: Person[]): Promise<void> {
  const events = people.flatMap((person) => person.events);
  const chunk = 2000;
  await db.install.createMany({ data: people.map((person) => person.install) });
  for (let index = 0; index < events.length; index += chunk) {
    await db.event.createMany({ data: events.slice(index, index + chunk) });
  }
  await db.subscriptionEvent.createMany({ data: people.flatMap((person) => person.subscriptionEvents) });
}

/** Everyone of a made-up data source, with their events and subscriptions. */
export async function removePeople(environment: string): Promise<void> {
  await db.subscriptionEvent.deleteMany({ where: { id: { startsWith: `${environment}:` } } });
  await db.install.deleteMany({ where: { environment } });
}
