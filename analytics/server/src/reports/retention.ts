import { db } from "../db.js";
import { Prisma } from "../generated/prisma/client.js";
import { installFilter, local, type Filters } from "./filters.js";

const lastDay = 30;
const cohortWeeks = 8;

/**
 * `came`: a row per person and day N after the first one, for the days N that fell in the period and
 * are over; `returned` — whether they opened the app that very day. So day 30 is about those who
 * installed the app 30 days earlier, and there's a figure for it whatever the period.
 */
export function retentionTables(filters: Filters, days: number[]): Prisma.Sql {
  const today = Prisma.sql`${local(filters, Prisma.sql`now()`)}::date`;
  return Prisma.sql`people AS MATERIALIZED (
      SELECT i.id, i.country, ${local(filters, Prisma.sql`i.first_seen_at`)}::date AS day0 FROM installs i WHERE ${installFilter(filters)}
    ), came AS MATERIALIZED (
      SELECT p.id, p.country, n AS day, EXISTS (
        SELECT 1 FROM events e WHERE e.install_id = p.id
          AND e.occurred_at >= (p.day0 + n)::timestamp AT TIME ZONE ${filters.timeZone}::text
          AND e.occurred_at < (p.day0 + n + 1)::timestamp AT TIME ZONE ${filters.timeZone}::text
      ) AS returned
      FROM people p CROSS JOIN unnest(${days}::int[]) n
      WHERE p.day0 + n < ${today} ${filters.days ? Prisma.sql`AND p.day0 + n >= ${today} - ${filters.days}::int` : Prisma.empty}
    )`;
}

export async function retentionReport(filters: Filters) {
  const days = Array.from({ length: lastDay }, (_, index) => index + 1);
  const week = (moment: Prisma.Sql) => Prisma.sql`date_trunc('week', ${local(filters, moment)})::date`;

  const [curve, cohorts] = await Promise.all([
    db.$queryRaw<{ day: number; people: number; returned: number }[]>`WITH ${retentionTables(filters, days)}
      SELECT day, count(*)::int AS people, count(*) FILTER (WHERE returned)::int AS returned FROM came GROUP BY 1 ORDER BY 1`,

    // The last weeks, whatever the period.
    db.$queryRaw<{ week: string; people: number; after: number; returned: number }[]>`WITH people AS MATERIALIZED (
        SELECT i.id, ${week(Prisma.sql`i.first_seen_at`)} AS week FROM installs i WHERE ${installFilter(filters)}
      ), recent AS (
        SELECT * FROM people WHERE week > ${week(Prisma.sql`now()`)} - ${cohortWeeks * 7}::int
      ), sizes AS (
        SELECT week, count(*)::int AS people FROM recent GROUP BY 1
      ), active AS (
        SELECT r.week, (${week(Prisma.sql`e.occurred_at`)} - r.week) / 7 AS after, count(DISTINCT r.id)::int AS returned
        FROM recent r JOIN events e ON e.install_id = r.id GROUP BY 1, 2
      )
      SELECT to_char(s.week, 'YYYY-MM-DD') AS week, s.people, n AS after, coalesce(a.returned, 0) AS returned
      FROM sizes s CROSS JOIN LATERAL generate_series(0, (${week(Prisma.sql`now()`)} - s.week) / 7) n
      LEFT JOIN active a ON a.week = s.week AND a.after = n ORDER BY s.week, n`,
  ]);

  const weeks = new Map<string, { week: string; people: number; returned: number[] }>();
  for (const { week, people, returned } of cohorts) {
    const cohort = weeks.get(week) ?? { week, people, returned: [] };
    cohort.returned.push(returned);
    weeks.set(week, cohort);
  }
  return { curve, cohorts: [...weeks.values()] };
}
