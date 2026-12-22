import { db } from "../db.js";
import { Prisma } from "../generated/prisma/client.js";
import { installFilter, periodFilter, type Filters } from "./filters.js";
import { funnelTables, strictFunnel, type Step } from "./funnel.js";

/** From the first sight of the welcome gift to swiping it all away. */
const giftSteps: Step[] = [
  { key: "gift_seen", event: "home_shown", params: { gift: "welcome" } },
  { key: "gift_opened", event: "swipe_gift_collected" },
  { key: "swiped", event: "swipe_started", params: { mode: "photos" } },
  { key: "limit", event: "swipe_limit_reached", params: { mode: "photos" } },
];

/** Opened within this many seconds on screen — "right away". */
const rightAway = 10;
/** Actions of the first visit shown in a path. */
const pathLength = 5;
const topPaths = 8;

/** What event `e` was, as one word: a mode, a button or a moment. */
const actionKey = Prisma.sql`CASE e.name
  WHEN 'mode_opened' THEN 'mode_' || (e.params->>'mode')
  WHEN 'home_action' THEN e.params->>'action'
  WHEN 'swipe_gift_collected' THEN 'gift'
  WHEN 'premium_button_tap' THEN 'premium_button'
  WHEN 'swipe_started' THEN 'swiping'
  WHEN 'cleanup_done' THEN 'cleanup'
  WHEN 'swipe_limit_reached' THEN 'limit'
  WHEN 'paywall_shown' THEN 'paywall'
  WHEN 'premium_purchased' THEN 'purchase' END`;

type Count = { key: string | null; count: number };

export async function homeReport(filters: Filters) {
  // The first time each person saw Home; the period is about that moment.
  const first = Prisma.sql`
    SELECT * FROM (
      SELECT DISTINCT ON (e.install_id) e.install_id, e.seq, e.session_id, e.occurred_at, e.active_seconds AS active
      FROM events e JOIN installs i ON i.id = e.install_id
      WHERE e.name = 'home_shown' AND ${installFilter(filters)}
      ORDER BY e.install_id, e.seq
    ) f WHERE ${periodFilter(filters, Prisma.sql`f.occurred_at`)}`;
  const home = Prisma.sql`WITH home AS MATERIALIZED (${first})`;
  const gift = funnelTables(Prisma.sql`SELECT f.install_id FROM (${first}) f`, giftSteps);

  const [totals, funnel, giftTiming, afterGift, firstActions, modes, paths, paywallCounts, paywallDays, firstPaywall] =
    await Promise.all([
      db.$queryRaw<[{ people: number; swiped_first_visit: number; returned: number; bought: number }]>`${home}
        SELECT count(*)::int AS people,
          count(*) FILTER (WHERE EXISTS (SELECT 1 FROM events e WHERE e.install_id = h.install_id
            AND e.name = 'swipe_started' AND e.session_id = h.session_id))::int AS swiped_first_visit,
          count(*) FILTER (WHERE EXISTS (SELECT 1 FROM events e WHERE e.install_id = h.install_id
            AND e.name = 'session_start' AND e.seq > h.seq))::int AS returned,
          count(*) FILTER (WHERE EXISTS (SELECT 1 FROM events e WHERE e.install_id = h.install_id
            AND e.name = 'premium_purchased' AND e.seq > h.seq))::int AS bought
        FROM home h`,

      strictFunnel(Prisma.sql`SELECT f.install_id FROM (${first}) f`, giftSteps),

      db.$queryRaw<Count[]>`${gift}
        SELECT CASE WHEN o.install_id IS NULL THEN 'never'
            WHEN e1.session_id <> e0.session_id THEN 'later'
            WHEN o.active - s.active <= ${rightAway} THEN 'right_away'
            ELSE 'first_visit' END AS key, count(*)::int AS count
        FROM s0 s JOIN events e0 ON e0.install_id = s.install_id AND e0.name = 'home_shown' AND e0.seq = s.seq
        LEFT JOIN s1 o ON o.install_id = s.install_id
        LEFT JOIN events e1 ON e1.install_id = o.install_id AND e1.name = 'swipe_gift_collected' AND e1.seq = o.seq
        GROUP BY 1`,

      // The button under the opened gift, and whether swipes followed in the same visit.
      db.$queryRaw<{ key: string | null; count: number; swiped: number }[]>`${gift}
        SELECT c.result AS key, count(*)::int AS count,
          count(*) FILTER (WHERE EXISTS (SELECT 1 FROM events e WHERE e.install_id = s.install_id
            AND e.name = 'swipe_started' AND e.params->>'mode' = 'photos' AND e.seq > s.seq
            AND e.session_id = g.session_id))::int AS swiped
        FROM s1 s JOIN events g ON g.install_id = s.install_id AND g.name = 'swipe_gift_collected' AND g.seq = s.seq
        LEFT JOIN LATERAL (
          SELECT e.params->>'result' AS result FROM events e WHERE e.install_id = s.install_id
            AND e.name = 'gift_closed' AND e.seq > s.seq AND e.session_id = g.session_id ORDER BY e.seq LIMIT 1
        ) c ON true GROUP BY 1`,

      db.$queryRaw<Count[]>`${home}
        SELECT a.key, count(*)::int AS count FROM home h LEFT JOIN LATERAL (
          SELECT ${actionKey} AS key FROM events e WHERE e.install_id = h.install_id AND e.seq > h.seq
            AND e.name IN ('swipe_gift_collected', 'mode_opened', 'premium_button_tap', 'home_action')
            AND e.session_id = h.session_id ORDER BY e.seq LIMIT 1
        ) a ON true GROUP BY 1 ORDER BY 2 DESC`,

      db.$queryRaw<{ key: string; first_visit: number; ever: number }[]>`${home}
        SELECT e.params->>'mode' AS key,
          count(DISTINCT h.install_id) FILTER (WHERE e.session_id = h.session_id)::int AS first_visit,
          count(DISTINCT h.install_id)::int AS ever
        FROM home h JOIN events e ON e.install_id = h.install_id AND e.name = 'mode_opened' AND e.seq > h.seq
        GROUP BY 1 ORDER BY 3 DESC`,

      db.$queryRaw<{ path: string[] | null; count: number; bought: number }[]>`${home}, actions AS (
          SELECT h.install_id, e.seq, ${actionKey} AS key FROM home h
          JOIN events e ON e.install_id = h.install_id AND e.session_id = h.session_id AND e.seq > h.seq
          WHERE e.name IN ('swipe_gift_collected', 'mode_opened', 'premium_button_tap', 'home_action', 'swipe_started',
            'cleanup_done', 'swipe_limit_reached', 'paywall_shown', 'premium_purchased')
        ), changes AS (
          SELECT *, key IS DISTINCT FROM lag(key) OVER w AS is_new FROM actions WINDOW w AS (PARTITION BY install_id ORDER BY seq)
        ), numbered AS (
          SELECT *, row_number() OVER (PARTITION BY install_id ORDER BY seq) AS number FROM changes WHERE is_new
        ), paths AS (
          SELECT h.install_id, array_agg(n.key ORDER BY n.seq) FILTER (WHERE n.key IS NOT NULL) AS path
          FROM home h LEFT JOIN numbered n ON n.install_id = h.install_id AND n.number <= ${pathLength} GROUP BY 1
        )
        SELECT path, count(*)::int AS count,
          count(*) FILTER (WHERE EXISTS (SELECT 1 FROM events e JOIN home h ON h.install_id = e.install_id
            WHERE e.install_id = p.install_id AND e.name = 'premium_purchased' AND e.seq > h.seq))::int AS bought
        FROM paths p GROUP BY 1 ORDER BY 2 DESC LIMIT ${topPaths}`,

      db.$queryRaw<{ shows: number; people: number; bought: number }[]>`${home}, shows AS (
          SELECT h.install_id, count(e.id) FILTER (WHERE e.name = 'paywall_shown')::int AS shows,
            coalesce(bool_or(e.name = 'premium_purchased'), false) AS bought
          FROM home h LEFT JOIN events e ON e.install_id = h.install_id AND e.seq > h.seq
            AND e.name IN ('paywall_shown', 'premium_purchased') GROUP BY 1
        )
        SELECT least(shows, 6) AS shows, count(*)::int AS people, count(*) FILTER (WHERE bought)::int AS bought
        FROM shows GROUP BY 1 ORDER BY 1`,

      db.$queryRaw<{ day: number; shows: number; people: number }[]>`${home}
        SELECT least(floor(extract(epoch FROM e.occurred_at - h.occurred_at) / 86400)::int, 7) AS day,
          count(*)::int AS shows, count(DISTINCT h.install_id)::int AS people
        FROM home h JOIN events e ON e.install_id = h.install_id AND e.name = 'paywall_shown' AND e.seq > h.seq
        GROUP BY 1 ORDER BY 1`,

      db.$queryRaw<{ key: string; count: number; median: number }[]>`${home}
        SELECT p.source AS key, count(*)::int AS count,
          percentile_cont(0.5) WITHIN GROUP (ORDER BY p.active - h.active) AS median
        FROM home h CROSS JOIN LATERAL (
          SELECT e.params->>'source' AS source, e.active_seconds AS active FROM events e
          WHERE e.install_id = h.install_id AND e.name = 'paywall_shown' AND e.seq > h.seq ORDER BY e.seq LIMIT 1
        ) p GROUP BY 1 ORDER BY 2 DESC`,
    ]);

  const { people, swiped_first_visit, returned, bought } = totals[0];
  return {
    totals: { people, swipedFirstVisit: swiped_first_visit, returned, bought },
    funnel,
    giftTiming,
    afterGift,
    firstActions,
    modes: modes.map(({ key, first_visit, ever }) => ({ key, firstVisit: first_visit, ever })),
    paths: paths.map(({ path, ...counts }) => ({ path: path ?? [], ...counts })),
    paywallCounts,
    paywallDays,
    firstPaywall: firstPaywall.map(({ median, ...row }) => ({ ...row, medianSeconds: median })),
  };
}
