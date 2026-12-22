import { createHash, timingSafeEqual } from "node:crypto";
import { Router } from "express";
import { z } from "zod";
import { db } from "./db.js";
import { env } from "./env.js";

/** The customer attribute the app writes its install to (`PremiumConfig.installAttribute`). */
const installAttribute = "analytics_install_id";

/** Events with something to say about a subscription. The rest are accepted and dropped. */
const types = [
  "INITIAL_PURCHASE", "RENEWAL", "NON_RENEWING_PURCHASE", "CANCELLATION", "UNCANCELLATION", "EXPIRATION",
  "BILLING_ISSUE", "PRODUCT_CHANGE", "SUBSCRIPTION_EXTENDED", "REFUND_REVERSED",
];

const time = z.number().transform((ms) => new Date(ms));
const fraction = z.number().min(0).max(1);

const subscriptionEvent = z.object({
  id: z.string().min(1),
  type: z.string(),
  environment: z.enum(["PRODUCTION", "SANDBOX"]),
  event_timestamp_ms: time,
  app_user_id: z.string(),
  original_app_user_id: z.string().nullish(),
  aliases: z.array(z.string()).nullish(),
  subscriber_attributes: z.record(z.string(), z.object({ value: z.string().nullish() })).nullish(),
  original_transaction_id: z.string(),
  product_id: z.string(),
  period_type: z.string().nullish(),
  price: z.number().nullish(),
  tax_percentage: fraction.nullish(),
  commission_percentage: fraction.nullish(),
  cancel_reason: z.string().nullish(),
  expiration_reason: z.string().nullish(),
  country_code: z.string().nullish(),
  purchased_at_ms: time.nullish(),
  expiration_at_ms: time.nullish(),
});

const envelope = z.object({
  event: z.looseObject({ type: z.string(), is_family_share: z.boolean().nullish() }),
});

const digest = (text: string) => createHash("sha256").update(text).digest();

export const revenueCat = Router();

/** https://www.revenuecat.com/docs/integrations/webhooks */
revenueCat.post("/webhook", async (req, res) => {
  const secret = env.REVENUECAT_WEBHOOK_SECRET;
  if (!secret) {
    res.status(503).json({ error: "not_configured" });
    return;
  }
  if (!timingSafeEqual(digest(req.headers.authorization ?? ""), digest(secret))) {
    res.status(401).json({ error: "unauthorized" });
    return;
  }

  const body = envelope.safeParse(req.body);
  if (!body.success) {
    res.status(400).json({ error: "invalid_request" });
    return;
  }
  // Test events, transfers and the like; family members who get it without paying.
  if (!types.includes(body.data.event.type) || body.data.event.is_family_share) {
    res.json({ stored: false });
    return;
  }

  const parsed = subscriptionEvent.safeParse(body.data.event);
  if (!parsed.success) {
    // An error makes RevenueCat keep the event and show it as failed, so it can be sent again.
    console.error("RevenueCat webhook: unexpected event", body.data.event.type, parsed.error.issues);
    res.status(400).json({ error: "invalid_request" });
    return;
  }

  const event = parsed.data;
  const installId = z.uuid().safeParse(event.subscriber_attributes?.[installAttribute]?.value);
  await db.subscriptionEvent.createMany({
    data: {
      id: event.id,
      type: event.type,
      environment: event.environment,
      userIds: [...new Set([event.app_user_id, event.original_app_user_id, ...(event.aliases ?? [])].filter((id) => id != null))],
      installId: installId.success ? installId.data : null,
      originalTransactionId: event.original_transaction_id,
      productId: event.product_id,
      periodType: event.period_type,
      price: event.price,
      takeHome:
        event.tax_percentage != null && event.commission_percentage != null
          ? Math.max(0, 1 - event.tax_percentage - event.commission_percentage)
          : null,
      reason: event.cancel_reason ?? event.expiration_reason,
      country: event.country_code,
      purchasedAt: event.purchased_at_ms,
      expiresAt: event.expiration_at_ms,
      occurredAt: event.event_timestamp_ms,
    },
    skipDuplicates: true,
  });
  res.json({ stored: true });
});
