import { db } from "../db.js";
import { deviceName } from "../devices.js";
import { Prisma } from "../generated/prisma/client.js";
import { installFilter, local, periodFilter, type Filters } from "./filters.js";
import { strictFunnel, type Step } from "./funnel.js";
import { visitsOverTime } from "./visits.js";

/** How a new person gets into the habit. */
const habitSteps: Step[] = [
  { key: "opened", event: "session_start" },
  { key: "finished", event: "onboarding_finished" },
  { key: "swiped", event: "swipe_started" },
  { key: "cleaned", event: "cleanup_done" },
  { key: "returned", event: "session_start" },
];

/** How a new person gets to paying, in onboarding or after it. */
const purchaseSteps: Step[] = [
  { key: "opened", event: "session_start" },
  { key: "plans", event: "paywall_plans_shown" },
  { key: "tapped", event: "premium_purchase_tapped" },
  { key: "bought", event: "premium_purchased" },
];

type Counted = { key: string | null; count: number };

export async function overviewReport(filters: Filters) {
  const inPeriod = periodFilter(filters, Prisma.sql`e.occurred_at`);
  const newcomers = Prisma.sql`SELECT i.id AS install_id FROM installs i
    WHERE ${installFilter(filters)} AND ${periodFilter(filters, Prisma.sql`i.first_seen_at`)}`;
  const active = Prisma.sql`WITH active AS MATERIALIZED (
    SELECT i.id, i.country, i.language, i.device_model, (array_agg(e.app_version ORDER BY e.seq DESC))[1] AS version
    FROM installs i JOIN events e ON e.install_id = i.id WHERE ${installFilter(filters)} AND ${inPeriod} GROUP BY i.id)`;

  const [visits, live, habit, purchase, modes, events, hours, breakdown] = await Promise.all([
    visitsOverTime(filters),

    // Whatever the period: the present moment.
    db.$queryRaw<[{ online: number; day: number; week: number; month: number }]>`
      SELECT count(*) FILTER (WHERE i.last_seen_at >= now() - interval '5 minutes')::int AS online,
        count(*) FILTER (WHERE i.last_seen_at >= now() - interval '1 day')::int AS day,
        count(*) FILTER (WHERE i.last_seen_at >= now() - interval '7 days')::int AS week,
        count(*)::int AS month
      FROM installs i WHERE ${installFilter(filters)} AND i.last_seen_at >= now() - interval '30 days'`,

    strictFunnel(newcomers, habitSteps),
    strictFunnel(newcomers, purchaseSteps),

    db.$queryRaw<{ key: string; count: number; people: number }[]>`
      SELECT e.params->>'mode' AS key, count(*)::int AS count, count(DISTINCT e.install_id)::int AS people
      FROM events e JOIN installs i ON i.id = e.install_id
      WHERE e.name = 'mode_opened' AND ${installFilter(filters)} AND ${inPeriod} GROUP BY 1 ORDER BY 2 DESC LIMIT 8`,

    db.$queryRaw<{ key: string; count: number; people: number }[]>`
      SELECT e.name AS key, count(*)::int AS count, count(DISTINCT e.install_id)::int AS people
      FROM events e JOIN installs i ON i.id = e.install_id
      WHERE e.name NOT IN ('session_start', 'app_background', 'swipes_done') AND ${installFilter(filters)} AND ${inPeriod}
      GROUP BY 1 ORDER BY 2 DESC LIMIT 8`,

    db.$queryRaw<{ weekday: number; hour: number; visits: number }[]>`
      SELECT extract(isodow FROM at)::int AS weekday, extract(hour FROM at)::int AS hour, count(*)::int AS visits FROM (
        SELECT ${local(filters, Prisma.sql`e.occurred_at`)} AS at FROM events e JOIN installs i ON i.id = e.install_id
        WHERE e.name = 'session_start' AND ${installFilter(filters)} AND ${inPeriod}
      ) starts GROUP BY 1, 2`,

    db.$queryRaw<(Counted & { kind: "version" | "language" | "country" | "device" })[]>`${active}
      SELECT 'version' AS kind, version AS key, count(*)::int AS count FROM active GROUP BY 2
      UNION ALL SELECT 'language', language, count(*)::int FROM active GROUP BY 2
      UNION ALL SELECT 'country', country, count(*)::int FROM active GROUP BY 2
      UNION ALL SELECT 'device', device_model, count(*)::int FROM active GROUP BY 2
      ORDER BY 3 DESC`,
  ]);

  const top = (kind: string, name = (key: string | null) => key) => {
    // Several identifiers may be one model.
    const counts = new Map<string | null, number>();
    for (const row of breakdown) if (row.kind === kind) counts.set(name(row.key), (counts.get(name(row.key)) ?? 0) + row.count);
    return [...counts].map(([key, count]) => ({ key, count })).sort((a, b) => b.count - a.count).slice(0, 6);
  };
  return {
    ...visits,
    live: live[0],
    habit: habit.map(({ key, reached }) => ({ key, reached })),
    purchase: purchase.map(({ key, reached }) => ({ key, reached })),
    modes,
    events,
    hours,
    versions: top("version"),
    languages: top("language"),
    countries: top("country"),
    devices: top("device", deviceName),
  };
}
