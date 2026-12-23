import { z } from "zod";
import { db } from "../db.js";
import { Prisma } from "../generated/prisma/client.js";

function isTimeZone(name: string): boolean {
  try {
    new Intl.DateTimeFormat("en", { timeZone: name });
    return true;
  } catch {
    return false;
  }
}

export const filtersSchema = z.object({
  environment: z.enum(["appstore", "testflight", "debug", "demo"]),
  /** Calendar days up to and including today; without it — everything. */
  days: z.coerce.number().int().positive().max(3650).optional(),
  version: z.string().max(50).optional(),
  country: z.string().regex(/^[A-Z]{2}$/).optional(),
  /** Whose midnight days begin at: the time zone of whoever is looking. */
  timeZone: z.string().max(60).refine(isTimeZone).default("UTC"),
});

export type Filters = z.infer<typeof filtersSchema>;

/** Installs `i` of the chosen data source, app version and country. */
export function installFilter({ environment, version, country }: Filters): Prisma.Sql {
  return Prisma.sql`i.environment = ${environment}
    ${version ? Prisma.sql`AND i.app_version = ${version}` : Prisma.empty}
    ${country ? Prisma.sql`AND i.country = ${country}` : Prisma.empty}`;
}

/** `moment` on the clock of whoever is looking. */
export const local = ({ timeZone }: Filters, moment: Prisma.Sql) => Prisma.sql`(${moment} AT TIME ZONE ${timeZone}::text)`;

/** The moment local midnight was, `days` ago. */
export const midnight = ({ timeZone }: Filters, days: number) =>
  Prisma.sql`((date_trunc('day', now() AT TIME ZONE ${timeZone}::text) - make_interval(days => ${days}::int)) AT TIME ZONE ${timeZone}::text)`;

/** `column` falls into the chosen period. */
export function periodFilter(filters: Filters, column: Prisma.Sql): Prisma.Sql {
  return filters.days ? Prisma.sql`${column} >= ${midnight(filters, filters.days - 1)}` : Prisma.sql`true`;
}

/**
 * `now` or `before` — the same number of days just before the period, up to the same hour, so that
 * an unfinished day is compared with as much of an earlier one — or null for neither.
 */
export function periodName(filters: Filters, column: Prisma.Sql): Prisma.Sql {
  if (!filters.days) return Prisma.sql`'now'`;
  return Prisma.sql`CASE WHEN ${column} >= ${midnight(filters, filters.days - 1)} THEN 'now'
    WHEN ${column} >= ${midnight(filters, filters.days * 2 - 1)} AND ${column} < now() - make_interval(days => ${filters.days}::int) THEN 'before' END`;
}

/** What there is to choose from: data sources with their versions and countries. */
export async function filterOptions() {
  return db.$queryRaw<{ environment: string; installs: number; versions: string[]; countries: string[] }[]>`
    SELECT environment, count(*)::int AS installs,
      array_agg(DISTINCT app_version ORDER BY app_version DESC) AS versions,
      coalesce(array_agg(DISTINCT country) FILTER (WHERE country IS NOT NULL), '{}') AS countries
    FROM installs GROUP BY environment`;
}
