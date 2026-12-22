import { z } from "zod";
import { db } from "../db.js";
import { Prisma } from "../generated/prisma/client.js";

export const filtersSchema = z.object({
  environment: z.enum(["appstore", "testflight", "debug", "demo"]),
  /** Whole days back from now; without it — everything. */
  days: z.coerce.number().int().positive().max(3650).optional(),
  version: z.string().max(50).optional(),
});

export type Filters = z.infer<typeof filtersSchema>;

/** Installs `i` of the chosen data source and app version. */
export function installFilter({ environment, version }: Filters): Prisma.Sql {
  return Prisma.sql`i.environment = ${environment} ${version ? Prisma.sql`AND i.app_version = ${version}` : Prisma.empty}`;
}

/** `column` falls into the chosen period. */
export function periodFilter({ days }: Filters, column: Prisma.Sql): Prisma.Sql {
  return days ? Prisma.sql`${column} >= now() - make_interval(days => ${days}::int)` : Prisma.sql`true`;
}

/** What there is to choose from: data sources with their versions. */
export async function filterOptions() {
  return db.$queryRaw<{ environment: string; installs: number; versions: string[] }[]>`
    SELECT environment, count(*)::int AS installs,
      array_agg(DISTINCT app_version ORDER BY app_version DESC) AS versions
    FROM installs GROUP BY environment`;
}
