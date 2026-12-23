import { db } from "../db.js";
import { Prisma } from "../generated/prisma/client.js";
import { installFilter, local, midnight, periodFilter, periodName, type Filters } from "./filters.js";

/** The `count` of event `e`. The address for events is open, so it may be anything. */
const amount = Prisma.sql`(CASE WHEN jsonb_typeof(e.params->'count') = 'number' THEN greatest((e.params->>'count')::numeric, 0) END)`;

/** One row per visit: when it began, seconds on screen and what was done. Group by the visit. */
export const visitColumns = Prisma.sql`
  min(e.occurred_at) AS started_at,
  max(e.active_seconds) - min(e.active_seconds) AS seconds,
  (coalesce(sum(${amount}) FILTER (WHERE e.name = 'swipes_done'), 0) + count(*) FILTER (WHERE e.name = 'tour_swipe'))::float AS swipes,
  coalesce(sum(${amount}) FILTER (WHERE e.name = 'cleanup_done'), 0)::float AS deleted,
  count(*) FILTER (WHERE e.name = 'cleanup_done')::float AS cleanups`;

/**
 * `visits`: those begun in the period, with `period` — `now`, or `before` for the one it's compared
 * with. `is_first` is the person's very first visit.
 */
export function visitTables(filters: Filters): Prisma.Sql {
  // A day more, so that a visit begun before midnight isn't taken for a new one.
  const since = filters.days ? Prisma.sql`AND e.occurred_at >= ${midnight(filters, filters.days * 2)}` : Prisma.empty;
  return Prisma.sql`every AS (
      SELECT e.install_id, e.session_id, min(e.seq) = 1 AS is_first, i.country, i.is_premium, ${visitColumns}
      FROM events e JOIN installs i ON i.id = e.install_id WHERE ${installFilter(filters)} ${since}
      GROUP BY e.install_id, e.session_id, i.country, i.is_premium
    ), visits AS MATERIALIZED (
      SELECT * FROM (
        SELECT v.*, ${periodName(filters, Prisma.sql`v.started_at`)} AS period, ${local(filters, Prisma.sql`v.started_at`)} AS local_at FROM every v
      ) v WHERE period IS NOT NULL
    )`;
}

/** Averages over visits. */
export interface VisitFigures {
  people: number;
  visits: number;
  /** Of one visit. */
  seconds: number;
  medianSeconds: number;
  swipes: number;
  deleted: number;
  cleanups: number;
  /** Visits with at least one swipe or deletion. */
  swipedVisits: number;
  cleanedVisits: number;
  /** On screen in a day, for a person who opened the app that day. */
  secondsPerDay: number;
}

export const visitFigures = Prisma.sql`
  count(DISTINCT v.install_id)::int AS people,
  count(*)::int AS visits,
  coalesce(avg(v.seconds), 0)::float AS seconds,
  coalesce(percentile_cont(0.5) WITHIN GROUP (ORDER BY v.seconds), 0)::float AS "medianSeconds",
  coalesce(avg(v.swipes), 0)::float AS swipes,
  coalesce(avg(v.deleted), 0)::float AS deleted,
  coalesce(avg(v.cleanups), 0)::float AS cleanups,
  count(*) FILTER (WHERE v.swipes > 0)::int AS "swipedVisits",
  count(*) FILTER (WHERE v.cleanups > 0)::int AS "cleanedVisits",
  coalesce(sum(v.seconds) / nullif(count(DISTINCT (v.install_id, v.local_at::date)), 0), 0)::float AS "secondsPerDay"`;

export interface Totals extends VisitFigures {
  newPeople: number;
  /** Of `people`, as of now. */
  premium: number;
  /** On an average day. */
  peoplePerDay: number;
}

const nobody: Totals = {
  people: 0, visits: 0, seconds: 0, medianSeconds: 0, swipes: 0, deleted: 0, cleanups: 0, swipedVisits: 0, cleanedVisits: 0,
  secondsPerDay: 0, newPeople: 0, premium: 0, peoplePerDay: 0,
};

export interface Bucket {
  /** Local time without a zone: `2026-12-22T00:00`. */
  at: string;
  people: number;
  newPeople: number;
  visits: number;
  secondsPerPerson: number;
  swipes: number;
  deleted: number;
  cleanups: number;
}

/** The period in figures next to the one before it, and day by day (hour by hour for today). */
export async function visitsOverTime(filters: Filters) {
  const isToday = filters.days === 1;
  const unit = isToday ? "hour" : "day";
  const first = filters.days
    ? local(filters, midnight(filters, filters.days - 1))
    : Prisma.sql`(SELECT date_trunc('day', coalesce(min(local_at), now() AT TIME ZONE ${filters.timeZone}::text)) FROM visits)`;

  const [totals, newPeople, buckets] = await Promise.all([
    db.$queryRaw<(Omit<Totals, "newPeople"> & { period: "now" | "before" })[]>`WITH ${visitTables(filters)}
      SELECT v.period, ${visitFigures}, count(DISTINCT v.install_id) FILTER (WHERE v.is_premium)::int AS premium,
        -- Days when nobody came count too.
        (count(DISTINCT (v.install_id, v.local_at::date))::float / greatest(
          ${filters.days ?? null}::int, CASE WHEN ${!filters.days} THEN (SELECT max(local_at)::date - min(local_at)::date + 1 FROM visits) END, 1
        )) AS "peoplePerDay"
      FROM visits v GROUP BY 1`,

    db.$queryRaw<{ period: "now" | "before"; count: number }[]>`
      SELECT * FROM (SELECT ${periodName(filters, Prisma.sql`i.first_seen_at`)} AS period, count(*)::int AS count
        FROM installs i WHERE ${installFilter(filters)} GROUP BY 1) p WHERE period IS NOT NULL`,

    db.$queryRaw<Bucket[]>`WITH ${visitTables(filters)}, buckets AS (
        SELECT generate_series(${first}, now() AT TIME ZONE ${filters.timeZone}::text, ${`1 ${unit}`}::interval) AS at
      ), used AS (
        SELECT date_trunc(${unit}, v.local_at) AS at, count(DISTINCT v.install_id)::int AS people, count(*)::int AS visits,
          (sum(v.seconds) / count(DISTINCT v.install_id))::float AS seconds, avg(v.swipes)::float AS swipes,
          avg(v.deleted)::float AS deleted, avg(v.cleanups)::float AS cleanups
        FROM visits v WHERE v.period = 'now' GROUP BY 1
      ), came AS (
        SELECT date_trunc(${unit}, ${local(filters, Prisma.sql`i.first_seen_at`)}) AS at, count(*)::int AS people
        FROM installs i WHERE ${installFilter(filters)} AND ${periodFilter(filters, Prisma.sql`i.first_seen_at`)} GROUP BY 1
      )
      SELECT to_char(b.at, 'YYYY-MM-DD"T"HH24:MI') AS at, coalesce(u.people, 0) AS people, coalesce(c.people, 0) AS "newPeople",
        coalesce(u.visits, 0) AS visits, coalesce(u.seconds, 0) AS "secondsPerPerson", coalesce(u.swipes, 0) AS swipes,
        coalesce(u.deleted, 0) AS deleted, coalesce(u.cleanups, 0) AS cleanups
      FROM buckets b LEFT JOIN used u ON u.at = b.at LEFT JOIN came c ON c.at = b.at ORDER BY b.at`,
  ]);

  const of = (period: "now" | "before"): Totals => {
    const { period: _, ...figures } = totals.find((row) => row.period === period) ?? { ...nobody, period };
    return { ...figures, newPeople: newPeople.find((row) => row.period === period)?.count ?? 0 };
  };
  return { now: of("now"), before: filters.days ? of("before") : null, buckets };
}
