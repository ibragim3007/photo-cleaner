import { db } from "../db.js";
import { Prisma } from "../generated/prisma/client.js";

/** An event that means a step was reached. */
export interface Step {
  key: string;
  event: string;
  params?: Record<string, string | number>;
}

export interface FunnelStep {
  key: string;
  /** People who got here, having passed every step before, in order. Each counts once. */
  reached: number;
  /** Didn't make the next step, but turned up further on by another way. */
  bypassed: number;
  /** Left the app on this step, came back and went on. */
  returned: number;
  /** Seconds on screen until the next step, for those who made it. */
  medianSeconds: number | null;
  p90Seconds: number | null;
}

/** Event `e` is the one that means `step`. */
export function matches({ event, params }: Step): Prisma.Sql {
  return params
    ? Prisma.sql`(e.name = ${event} AND e.params @> ${JSON.stringify(params)}::jsonb)`
    : Prisma.sql`(e.name = ${event})`;
}

const table = (index: number) => Prisma.raw(`s${index}`);

/**
 * `WITH cohort AS (…), s0 AS (…), s1 AS (…) …`: `s<n>` holds who reached step n and when
 * (`install_id`, `seq`, `active`). Every step takes the first matching event after the step
 * before it, so nobody counts twice and nobody gets in past a missed step.
 */
export function funnelTables(cohort: Prisma.Sql, steps: Step[]): Prisma.Sql {
  const tables = steps.map((step, index) => {
    const source = index === 0 ? Prisma.sql`cohort` : table(index - 1);
    const after = index === 0 ? Prisma.empty : Prisma.sql`AND e.seq > p.seq`;
    return Prisma.sql`${table(index)} AS MATERIALIZED (
      SELECT p.install_id, n.seq, n.active FROM ${source} p CROSS JOIN LATERAL (
        SELECT e.seq, e.active_seconds AS active FROM events e
        WHERE e.install_id = p.install_id AND ${matches(step)} ${after}
        ORDER BY e.seq LIMIT 1
      ) n
    )`;
  });
  return Prisma.sql`WITH cohort AS (${cohort}), ${Prisma.join(tables, ", ")}`;
}

export async function strictFunnel(cohort: Prisma.Sql, steps: Step[]): Promise<FunnelStep[]> {
  const rows = steps.map((_, index) => {
    if (index === steps.length - 1) {
      return Prisma.sql`SELECT ${index}::int AS step, count(*)::int AS reached, 0 AS bypassed, 0 AS returned,
        NULL::float AS median, NULL::float AS p90 FROM ${table(index)}`;
    }
    const later = steps.slice(index + 2).map(matches);
    const bypassed = later.length
      ? Prisma.sql`count(*) FILTER (WHERE n.install_id IS NULL AND EXISTS (
          SELECT 1 FROM events e WHERE e.install_id = s.install_id AND e.seq > s.seq AND (${Prisma.join(later, " OR ")})
        ))::int`
      : Prisma.sql`0`;
    return Prisma.sql`SELECT ${index}::int AS step, count(*)::int AS reached, ${bypassed} AS bypassed,
        count(*) FILTER (WHERE n.install_id IS NOT NULL AND EXISTS (
          SELECT 1 FROM events e WHERE e.install_id = s.install_id AND e.name = 'app_background'
            AND e.seq > s.seq AND e.seq < n.seq
        ))::int AS returned,
        percentile_cont(0.5) WITHIN GROUP (ORDER BY n.active - s.active) AS median,
        percentile_cont(0.9) WITHIN GROUP (ORDER BY n.active - s.active) AS p90
      FROM ${table(index)} s LEFT JOIN ${table(index + 1)} n USING (install_id)`;
  });

  const result = await db.$queryRaw<
    { step: number; reached: number; bypassed: number; returned: number; median: number | null; p90: number | null }[]
  >`${funnelTables(cohort, steps)} ${Prisma.join(rows, " UNION ALL ")} ORDER BY step`;

  return result.map(({ step, median, p90, ...counts }) => ({
    key: steps[step]!.key,
    ...counts,
    medianSeconds: median,
    p90Seconds: p90,
  }));
}
