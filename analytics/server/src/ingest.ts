import express, { Router } from "express";
import { rateLimit } from "express-rate-limit";
import { z } from "zod";
import { db } from "./db.js";
import { visitorKey } from "./visitor.js";

const name = z.string().regex(/^[a-z][a-z0-9_]{0,49}$/);
const shortText = z.string().max(50);

const batch = z.object({
  /// The phone's clock as the batch left, to correct a wrong one.
  sentAt: z.coerce.date(),
  install: z.object({
    id: z.uuid(),
    environment: z.enum(["appstore", "testflight", "debug"]),
    osVersion: shortText,
    locale: shortText,
    // Builds from before these were sent leave them out.
    language: z.string().regex(/^[a-z]{2,3}$/).nullish().catch(null),
    country: z.string().regex(/^[A-Z]{2}$/).nullish().catch(null),
    deviceModel: shortText.nullish(),
    isPremium: z.boolean().optional(),
    revenueCatId: z.string().min(1).max(200).nullish(),
  }),
  events: z
    .array(
      z.object({
        id: z.uuid(),
        sessionId: z.uuid(),
        seq: z.number().int().positive().max(2 ** 31 - 1),
        name,
        params: z
          .record(name, z.union([z.string().max(200), z.number()]))
          .refine((params) => Object.keys(params).length <= 20),
        activeSeconds: z.number().nonnegative(),
        appVersion: shortText,
        occurredAt: z.coerce.date(),
      }),
    )
    .min(1)
    .max(100),
});

/** Below this the difference is the network, not the clock. */
const clockTolerance = 60_000;

/** `ru_RU`, `zh-Hans_CN`, `en_US@rg=plzzzz` (English of the US, the region set to Poland). */
export function fromLocale(locale: string): { language: string | null; country: string | null } {
  const region = /[@;]rg=([a-z]{2})zzzz/i.exec(locale)?.[1] ?? /_([A-Z]{2})(?=@|_|$)/.exec(locale)?.[1];
  return { language: /^[a-z]{2,3}(?=[-_@]|$)/.exec(locale)?.[0] ?? null, country: region?.toUpperCase() ?? null };
}

export const ingest = Router();

/** Events from the app. Open: the app has no accounts, and a key inside it wouldn't be a secret. */
ingest.post(
  "/",
  rateLimit({ windowMs: 60_000, limit: 120, keyGenerator: visitorKey, standardHeaders: true, legacyHeaders: false }),
  express.json({ limit: "256kb" }),
  async (req, res) => {
    const input = batch.safeParse(req.body);
    if (!input.success) {
      res.status(400).json({ error: "invalid_request", issues: input.error.issues.slice(0, 5) });
      return;
    }

    const { install, events, sentAt } = input.data;
    const drift = Date.now() - sentAt.getTime();
    const correction = Math.abs(drift) > clockTolerance ? drift : 0;
    const rows = events.map((event) => ({
      ...event,
      installId: install.id,
      occurredAt: new Date(event.occurredAt.getTime() + correction),
    }));
    const first = rows.reduce((a, b) => (a.seq < b.seq ? a : b));
    const lastSeenAt = rows.reduce((a, b) => (a.occurredAt > b.occurredAt ? a : b)).occurredAt;
    const locale = fromLocale(install.locale);
    const language = install.language ?? locale.language;
    const country = install.country ?? locale.country;
    // What can change over an install's life. RevenueCat's ID isn't there until it's up.
    const current = {
      locale: install.locale, osVersion: install.osVersion, language, country,
      deviceModel: install.deviceModel ?? undefined, isPremium: install.isPremium, revenueCatId: install.revenueCatId ?? undefined,
    };

    await db.$transaction([
      db.install.createMany({
        data: {
          ...current, id: install.id, environment: install.environment, appVersion: first.appVersion,
          firstSeenAt: first.occurredAt, lastSeenAt,
        },
        skipDuplicates: true,
      }),
      db.install.updateMany({ where: { id: install.id }, data: current }),
      // Apart: a batch that waited offline mustn't turn the time back.
      db.install.updateMany({ where: { id: install.id, lastSeenAt: { lt: lastSeenAt } }, data: { lastSeenAt } }),
      db.event.createMany({ data: rows, skipDuplicates: true }),
    ]);
    res.status(204).end();
  },
);
