import express, { Router } from "express";
import { rateLimit } from "express-rate-limit";
import { z } from "zod";
import { db } from "./db.js";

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

export const ingest = Router();

/** Events from the app. Open: the app has no accounts, and a key inside it wouldn't be a secret. */
ingest.post(
  "/",
  rateLimit({ windowMs: 60_000, limit: 120, standardHeaders: true, legacyHeaders: false }),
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

    await db.$transaction([
      db.install.createMany({
        data: { ...install, appVersion: first.appVersion, firstSeenAt: first.occurredAt },
        skipDuplicates: true,
      }),
      // An install known from before RevenueCat was up, or whose ID there has changed.
      ...(install.revenueCatId
        ? [
            db.install.updateMany({
              where: { id: install.id, OR: [{ revenueCatId: null }, { revenueCatId: { not: install.revenueCatId } }] },
              data: { revenueCatId: install.revenueCatId },
            }),
          ]
        : []),
      db.event.createMany({ data: rows, skipDuplicates: true }),
    ]);
    res.status(204).end();
  },
);
