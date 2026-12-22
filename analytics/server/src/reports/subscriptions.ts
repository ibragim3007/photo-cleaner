import { db } from "../db.js";
import { Prisma } from "../generated/prisma/client.js";
import { installFilter, periodFilter, type Filters } from "./filters.js";

const recentCount = 20;

interface Totals {
  subscriptions: number;
  /** US dollars, refunds taken off. */
  revenue: number;
  /** The same after the store's commission and taxes, as RevenueCat estimates them. */
  proceeds: number;
  active: number;
  /** Subscriptions whose first period is over, so they could renew. */
  due: number;
  renewed: number;
  refunded: number;
  /** Still active, but won't renew. */
  cancelled: number;
}

const totals = Prisma.sql`
  count(*)::int AS subscriptions,
  coalesce(sum(revenue), 0)::float AS revenue,
  coalesce(sum(proceeds), 0)::float AS proceeds,
  count(*) FILTER (WHERE active)::int AS active,
  count(*) FILTER (WHERE due)::int AS due,
  count(*) FILTER (WHERE due AND renewals > 0)::int AS renewed,
  count(*) FILTER (WHERE refunded)::int AS refunded,
  count(*) FILTER (WHERE active AND cancelled)::int AS cancelled`;

/**
 * `subscriptions`: one row per subscription begun in the period, with the install that bought it.
 * A subscription belongs to the install of its first event: a renewal after the account was reset
 * or the app reinstalled still counts for the way that led to the purchase.
 */
function subscriptionTables(filters: Filters): Prisma.Sql {
  return Prisma.sql`WITH owned AS (
      SELECT DISTINCT ON (r.original_transaction_id) r.original_transaction_id AS id, i.id AS install_id
      FROM subscription_events r JOIN installs i ON i.id = r.install_id OR i.revenuecat_id = ANY(r.user_ids)
      ORDER BY r.original_transaction_id, r.occurred_at, (i.id = r.install_id) DESC NULLS LAST, i.first_seen_at
    ), linked AS (
      -- Only now the filter: before, it could hand a subscription over to another install.
      SELECT o.id, o.install_id FROM owned o JOIN installs i ON i.id = o.install_id WHERE ${installFilter(filters)}
    ), histories AS (
      SELECT l.id, l.install_id,
        coalesce(min(r.purchased_at), min(r.occurred_at)) AS bought_at,
        (array_agg(r.product_id ORDER BY r.occurred_at))[1] AS product_id,
        (array_agg(r.expires_at ORDER BY r.occurred_at))[1] AS first_expires_at,
        -- The latest word, not the latest date: a refund brings it back to today.
        (array_agg(r.expires_at ORDER BY r.occurred_at DESC) FILTER (WHERE r.expires_at IS NOT NULL))[1] AS expires_at,
        count(*) FILTER (WHERE r.type = 'RENEWAL') AS renewals,
        sum(r.price) FILTER (WHERE ${isPayment}) AS revenue,
        sum(r.price * r.take_home) FILTER (WHERE ${isPayment}) AS proceeds,
        coalesce(sum(CASE WHEN r.type = 'CANCELLATION' AND r.reason = 'CUSTOMER_SUPPORT' THEN 1
          WHEN r.type = 'REFUND_REVERSED' THEN -1 ELSE 0 END), 0) > 0 AS refunded,
        (array_agg(r.type ORDER BY r.occurred_at DESC) FILTER (WHERE r.type IN
          ('INITIAL_PURCHASE', 'NON_RENEWING_PURCHASE', 'RENEWAL', 'EXPIRATION')))[1] = 'EXPIRATION' AS expired,
        coalesce((array_agg(r.type ORDER BY r.occurred_at DESC) FILTER (WHERE r.type IN
          ('INITIAL_PURCHASE', 'RENEWAL', 'UNCANCELLATION')
          OR (r.type = 'CANCELLATION' AND r.reason <> 'CUSTOMER_SUPPORT')))[1] = 'CANCELLATION', false) AS cancelled,
        (array_agg(r.reason ORDER BY r.occurred_at DESC) FILTER (WHERE r.type = 'EXPIRATION'))[1] AS end_reason
      FROM linked l JOIN subscription_events r ON r.original_transaction_id = l.id GROUP BY 1, 2
    ), subscriptions AS MATERIALIZED (
      SELECT h.*, NOT coalesce(h.expired, false) AND coalesce(h.expires_at > now(), true) AS active,
        coalesce(h.first_expires_at < now(), false) AS due, p.source, p.seq
      FROM histories h LEFT JOIN LATERAL (
        -- The tap that led to it: the nearest in time, even if the approval came days later.
        SELECT e.params->>'source' AS source, e.seq FROM events e
        WHERE e.install_id = h.install_id AND e.name = 'premium_purchase_tapped'
        ORDER BY abs(extract(epoch FROM e.occurred_at - h.bought_at)) LIMIT 1
      ) p ON true
      WHERE ${periodFilter(filters, Prisma.sql`h.bought_at`)}
    )`;
}

const isPayment = Prisma.sql`r.type IN
  ('INITIAL_PURCHASE', 'RENEWAL', 'NON_RENEWING_PURCHASE', 'CANCELLATION', 'REFUND_REVERSED')`;

export async function subscriptionsReport(filters: Filters) {
  const tables = subscriptionTables(filters);
  // Purchases carry the store's environment, not ours.
  const store = filters.environment === "appstore" ? "PRODUCTION" : "SANDBOX";

  const [all, sources, moments, plans, endings, recent, unlinked] = await Promise.all([
    db.$queryRaw<[Totals]>`${tables} SELECT ${totals} FROM subscriptions`,

    db.$queryRaw<({ key: string | null } & Totals)[]>`${tables}
      SELECT source AS key, ${totals} FROM subscriptions GROUP BY 1 ORDER BY revenue DESC`,

    db.$queryRaw<({ key: string } & Totals)[]>`${tables}
      SELECT CASE WHEN s.source IS NULL THEN 'unknown' WHEN s.source = 'onboarding' THEN 'onboarding'
          WHEN EXISTS (SELECT 1 FROM events e WHERE e.install_id = s.install_id AND e.name = 'swipe_limit_reached' AND e.seq < s.seq) THEN 'after_limit'
          WHEN EXISTS (SELECT 1 FROM events e WHERE e.install_id = s.install_id AND e.name = 'swipe_started' AND e.seq < s.seq) THEN 'after_swipes'
          ELSE 'before_swipes' END AS key, ${totals}
      FROM subscriptions s GROUP BY 1`,

    db.$queryRaw<({ key: string } & Totals)[]>`${tables}
      SELECT product_id AS key, ${totals} FROM subscriptions GROUP BY 1 ORDER BY revenue DESC`,

    db.$queryRaw<{ key: string; count: number }[]>`${tables}
      SELECT CASE WHEN refunded THEN 'refund' ELSE coalesce(end_reason, 'UNKNOWN') END AS key, count(*)::int AS count
      FROM subscriptions WHERE NOT active GROUP BY 1 ORDER BY 2 DESC`,

    db.$queryRaw<{
      install_id: string; product_id: string; source: string | null; bought_at: Date; renewals: number;
      revenue: number | null; active: boolean; cancelled: boolean; refunded: boolean;
    }[]>`${tables}
      SELECT install_id, product_id, source, bought_at, renewals::int, revenue, active, cancelled, refunded
      FROM subscriptions ORDER BY bought_at DESC LIMIT ${recentCount}`,

    // Bought in a version that didn't link the two yet, or its events never arrived.
    db.$queryRaw<[{ count: number }]>`
      SELECT count(DISTINCT r.original_transaction_id)::int AS count FROM subscription_events r
      WHERE r.environment = ${store} AND NOT EXISTS (
        SELECT 1 FROM subscription_events o JOIN installs i ON i.id = o.install_id OR i.revenuecat_id = ANY(o.user_ids)
        WHERE o.original_transaction_id = r.original_transaction_id)`,
  ]);

  return {
    totals: all[0],
    sources,
    moments,
    plans,
    endings,
    recent: recent.map((row) => ({
      installId: row.install_id,
      productId: row.product_id,
      source: row.source,
      boughtAt: row.bought_at,
      renewals: row.renewals,
      revenue: row.revenue ?? 0,
      active: row.active,
      cancelled: row.cancelled,
      refunded: row.refunded,
    })),
    unlinked: unlinked[0].count,
  };
}
