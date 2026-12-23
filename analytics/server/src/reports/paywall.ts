import { db } from "../db.js";
import { Prisma } from "../generated/prisma/client.js";
import { installFilter, local, periodFilter, type Filters } from "./filters.js";

/** Counts of paywall presentations; `people` are distinct. */
const counts = Prisma.sql`
  count(*)::int AS shows,
  count(DISTINCT install_id)::int AS people,
  count(*) FILTER (WHERE plans)::int AS plans,
  count(*) FILTER (WHERE tapped)::int AS tapped,
  count(*) FILTER (WHERE cancelled)::int AS cancelled,
  count(*) FILTER (WHERE bought)::int AS bought`;

export interface Counts {
  shows: number;
  people: number;
  plans: number;
  tapped: number;
  cancelled: number;
  bought: number;
}

export async function paywallReport(filters: Filters) {
  // One row per presentation: everything between the paywall opening and closing.
  // Numbered over the person's whole history, then cut to the period.
  const paywalls = Prisma.sql`WITH every AS (
      SELECT e.params->>'paywall_id' AS id, e.install_id, min(e.params->>'source') AS source,
        min(e.occurred_at) AS opened_at, min(e.seq) AS seq,
        bool_or(e.name = 'paywall_shown') AS shown,
        bool_or(e.name = 'paywall_access_gate_shown') AS gated,
        bool_or(e.name = 'paywall_step' AND e.params->>'step' = 'found') AS page_found,
        bool_or(e.name = 'paywall_step' AND e.params->>'step' = 'result') AS page_result,
        bool_or(e.name = 'paywall_plans_shown') AS plans,
        bool_or(e.name = 'paywall_other_plans') AS other_plans,
        bool_or(e.name = 'premium_purchase_tapped') AS tapped,
        bool_or(e.name = 'premium_purchase_cancelled') AS cancelled,
        bool_or(e.name = 'premium_purchase_pending') AS pending,
        bool_or(e.name = 'premium_purchase_failed') AS failed,
        bool_or(e.name = 'premium_purchased') AS bought,
        bool_or(e.name = 'paywall_gift_shown') AS gift_shown,
        bool_or(e.name = 'paywall_gift_opened') AS gift_opened,
        bool_or(e.name = 'paywall_gift_expired') AS gift_expired,
        bool_or(e.name = 'premium_purchased' AND e.params->>'place' = 'gift') AS gift_bought
      FROM events e JOIN installs i ON i.id = e.install_id
      WHERE ${installFilter(filters)} AND (e.name LIKE 'paywall\\_%' OR e.name LIKE 'premium\\_purchase%')
        AND e.params->>'paywall_id' IS NOT NULL
      GROUP BY 1, 2
    ), numbered AS (
      SELECT *, row_number() OVER (PARTITION BY install_id ORDER BY seq)::int AS number FROM every WHERE shown
    ), paywalls AS MATERIALIZED (
      SELECT * FROM numbered WHERE ${periodFilter(filters, Prisma.sql`opened_at`)}
    )`;

  const [totals, sources, numbers, days, otherPlans, outcomes, pages, gift, gate, moments, plans, dates] = await Promise.all([
    db.$queryRaw<[Counts & { tapped_people: number; cancelled_people: number; changed_mind: number; bought_people: number }]>`
      ${paywalls} SELECT ${counts},
        count(DISTINCT install_id) FILTER (WHERE tapped)::int AS tapped_people,
        count(DISTINCT install_id) FILTER (WHERE cancelled)::int AS cancelled_people,
        count(DISTINCT install_id) FILTER (WHERE bought)::int AS bought_people,
        count(DISTINCT install_id) FILTER (WHERE cancelled AND NOT EXISTS (
          SELECT 1 FROM paywalls b WHERE b.install_id = p.install_id AND b.bought))::int AS changed_mind
      FROM paywalls p`,

    db.$queryRaw<({ source: string } & Counts)[]>`${paywalls}
      SELECT source, ${counts} FROM paywalls GROUP BY 1 ORDER BY bought DESC, shows DESC`,

    db.$queryRaw<({ number: number } & Counts)[]>`${paywalls}
      SELECT least(number, 8) AS number, ${counts} FROM paywalls GROUP BY 1 ORDER BY 1`,

    db.$queryRaw<({ day: number } & Counts)[]>`${paywalls}
      SELECT least(floor(extract(epoch FROM p.opened_at - i.first_seen_at) / 86400)::int, 7) AS day, ${counts}
      FROM paywalls p JOIN installs i ON i.id = p.install_id GROUP BY 1 ORDER BY 1`,

    // The full list is offered on the onboarding paywall only.
    db.$queryRaw<({ opened: boolean } & Counts)[]>`${paywalls}
      SELECT other_plans AS opened, ${counts} FROM paywalls WHERE source = 'onboarding' AND plans GROUP BY 1 ORDER BY 1 DESC`,

    db.$queryRaw<{ key: string; count: number }[]>`${paywalls}
      SELECT CASE WHEN bought AND cancelled THEN 'bought_after_cancel' WHEN bought THEN 'bought'
          WHEN pending THEN 'pending' WHEN cancelled THEN 'cancelled' WHEN failed THEN 'failed' ELSE 'unknown' END AS key,
        count(*)::int AS count
      FROM paywalls WHERE tapped GROUP BY 1`,

    db.$queryRaw<[{ found: number; result: number; plans: number; tapped: number; bought: number; shows: number }]>`${paywalls}
      SELECT count(*)::int AS shows, count(*) FILTER (WHERE page_found)::int AS found,
        count(*) FILTER (WHERE page_result)::int AS result, count(*) FILTER (WHERE plans)::int AS plans,
        count(*) FILTER (WHERE tapped)::int AS tapped, count(*) FILTER (WHERE bought)::int AS bought
      FROM paywalls WHERE source = 'onboarding'`,

    db.$queryRaw<[{ shown: number; opened: number; bought: number; expired: number }]>`${paywalls}
      SELECT count(*) FILTER (WHERE gift_shown)::int AS shown, count(*) FILTER (WHERE gift_opened)::int AS opened,
        count(*) FILTER (WHERE gift_bought)::int AS bought, count(*) FILTER (WHERE gift_expired)::int AS expired
      FROM paywalls`,

    db.$queryRaw<[{ gated: number; granted: number }]>`${paywalls}
      SELECT count(*) FILTER (WHERE gated)::int AS gated, count(*) FILTER (WHERE gated AND shown)::int AS granted
      FROM every WHERE ${periodFilter(filters, Prisma.sql`opened_at`)}`,

    // How far people had got with the app by the time they bought.
    db.$queryRaw<{ key: string; count: number; median_seconds: number }[]>`${paywalls}
      SELECT CASE WHEN p.source = 'onboarding' THEN 'onboarding'
          WHEN EXISTS (SELECT 1 FROM events e WHERE e.install_id = p.install_id AND e.name = 'swipe_limit_reached' AND e.seq < p.seq) THEN 'after_limit'
          WHEN EXISTS (SELECT 1 FROM events e WHERE e.install_id = p.install_id AND e.name = 'swipe_started' AND e.seq < p.seq) THEN 'after_swipes'
          ELSE 'before_swipes' END AS key,
        count(*)::int AS count,
        percentile_cont(0.5) WITHIN GROUP (ORDER BY extract(epoch FROM p.opened_at - i.first_seen_at)) AS median_seconds
      FROM paywalls p JOIN installs i ON i.id = p.install_id WHERE bought GROUP BY 1`,

    db.$queryRaw<{ plan: string; place: string; tapped: number; bought: number }[]>`${paywalls}
      SELECT e.params->>'plan' AS plan, coalesce(e.params->>'place', 'page') AS place,
        count(DISTINCT p.id) FILTER (WHERE e.name = 'premium_purchase_tapped')::int AS tapped,
        count(DISTINCT p.id) FILTER (WHERE e.name = 'premium_purchased')::int AS bought
      FROM paywalls p JOIN events e ON e.install_id = p.install_id AND e.params->>'paywall_id' = p.id
        AND e.name IN ('premium_purchase_tapped', 'premium_purchased')
      GROUP BY 1, 2 ORDER BY 4 DESC, 3 DESC`,

    db.$queryRaw<{ at: string; people: number; bought: number }[]>`${paywalls}, dates AS (
        SELECT ${local(filters, Prisma.sql`opened_at`)}::date AS date, install_id, bought FROM paywalls
      )
      SELECT to_char(d, 'YYYY-MM-DD"T"HH24:MI') AS at, count(DISTINCT p.install_id)::int AS people,
        count(DISTINCT p.install_id) FILTER (WHERE p.bought)::int AS bought
      FROM generate_series((SELECT min(date) FROM dates)::timestamp, (SELECT max(date) FROM dates)::timestamp, '1 day') d
      LEFT JOIN dates p ON p.date = d GROUP BY d ORDER BY d`,
  ]);

  const { tapped_people, cancelled_people, changed_mind, bought_people, ...shown } = totals[0];
  return {
    totals: {
      ...shown,
      tappedPeople: tapped_people,
      cancelledPeople: cancelled_people,
      changedMind: changed_mind,
      boughtPeople: bought_people,
    },
    sources,
    numbers,
    days,
    otherPlans,
    outcomes,
    onboardingPages: pages[0],
    gift: gift[0],
    gate: gate[0],
    moments: moments.map(({ median_seconds, ...row }) => ({ ...row, medianSeconds: median_seconds })),
    plans,
    dates,
  };
}
