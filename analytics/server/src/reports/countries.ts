import { db } from "../db.js";
import { Prisma } from "../generated/prisma/client.js";
import { installFilter, periodFilter, type Filters } from "./filters.js";
import { retentionTables } from "./retention.js";
import { visitFigures, visitTables, type VisitFigures } from "./visits.js";

type Returned = { people: number; returned: number };

export interface CountryRow extends VisitFigures {
  /** `null` — the region isn't known. */
  key: string | null;
  newPeople: number;
  /** People who bought Premium in the period. */
  bought: number;
  day1: Returned;
  day7: Returned;
}

/** Countries people opened the app from in the period. */
export async function countriesReport(filters: Filters) {
  const [visits, newPeople, buyers, retention] = await Promise.all([
    db.$queryRaw<({ key: string | null } & VisitFigures)[]>`WITH ${visitTables(filters)}
      SELECT v.country AS key, ${visitFigures} FROM visits v WHERE v.period = 'now' GROUP BY 1 ORDER BY 2 DESC, 3 DESC`,

    db.$queryRaw<{ key: string | null; count: number }[]>`
      SELECT i.country AS key, count(*)::int AS count FROM installs i
      WHERE ${installFilter(filters)} AND ${periodFilter(filters, Prisma.sql`i.first_seen_at`)} GROUP BY 1`,

    db.$queryRaw<{ key: string | null; count: number }[]>`
      SELECT i.country AS key, count(DISTINCT i.id)::int AS count FROM events e JOIN installs i ON i.id = e.install_id
      WHERE e.name = 'premium_purchased' AND ${installFilter(filters)} AND ${periodFilter(filters, Prisma.sql`e.occurred_at`)} GROUP BY 1`,

    db.$queryRaw<({ key: string | null; day: number } & Returned)[]>`WITH ${retentionTables(filters, [1, 7])}
      SELECT country AS key, day, count(*)::int AS people, count(*) FILTER (WHERE returned)::int AS returned FROM came GROUP BY 1, 2`,
  ]);

  const count = (rows: { key: string | null; count: number }[], key: string | null) => rows.find((row) => row.key === key)?.count ?? 0;
  const returned = (key: string | null, day: number): Returned => {
    const row = retention.find((item) => item.key === key && item.day === day);
    return { people: row?.people ?? 0, returned: row?.returned ?? 0 };
  };
  return {
    countries: visits.map((row): CountryRow => ({
      ...row, newPeople: count(newPeople, row.key), bought: count(buyers, row.key), day1: returned(row.key, 1), day7: returned(row.key, 7),
    })),
  };
}
