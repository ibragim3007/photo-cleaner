import { db } from "../db.js";
import { Prisma } from "../generated/prisma/client.js";
import type { Filters } from "./filters.js";
import { visitFigures, visitsOverTime, visitTables, type VisitFigures } from "./visits.js";

/** Where the columns of the distributions begin; the last has no end. */
const steps = {
  seconds: [0, 30, 60, 180, 300, 600, 1200],
  swipes: [0, 1, 10, 25, 50, 100, 150],
  deleted: [0, 1, 5, 10, 25, 50, 100],
};

/** What people do in one visit. */
export async function activityReport(filters: Filters) {
  const tables = Prisma.sql`WITH ${visitTables(filters)}`;
  const distribution = async (column: keyof typeof steps) => {
    const rows = await db.$queryRaw<{ step: number; visits: number }[]>`${tables}
      SELECT width_bucket(v.${Prisma.raw(column)}::float, ${steps[column]}::float[]) AS step, count(*)::int AS visits
      FROM visits v WHERE v.period = 'now' GROUP BY 1`;
    return steps[column].map((from, index) => ({ from, visits: rows.find((row) => row.step === index + 1)?.visits ?? 0 }));
  };

  const [overTime, groups, seconds, swipes, deleted] = await Promise.all([
    visitsOverTime(filters),
    db.$queryRaw<({ key: "first" | "later" | "free" | "premium" } & VisitFigures)[]>`${tables}
      SELECT g.key, ${visitFigures} FROM visits v
      CROSS JOIN LATERAL (VALUES (CASE WHEN v.is_first THEN 'first' ELSE 'later' END), (CASE WHEN v.is_premium THEN 'premium' ELSE 'free' END)) g(key)
      WHERE v.period = 'now' GROUP BY 1`,
    distribution("seconds"),
    distribution("swipes"),
    distribution("deleted"),
  ]);
  return { ...overTime, groups, distributions: { seconds, swipes, deleted } };
}
