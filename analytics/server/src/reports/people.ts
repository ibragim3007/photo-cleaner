import { z } from "zod";
import { db } from "../db.js";
import { deviceName, modelsNamed } from "../devices.js";
import { Prisma } from "../generated/prisma/client.js";
import { filtersSchema, installFilter } from "./filters.js";

const pageSize = 50;

export const peopleSchema = filtersSchema.extend({
  plan: z.enum(["premium", "free"]).optional(),
  /** The beginning of an ID (ours or RevenueCat's) or a model's name. */
  search: z.string().trim().max(200).optional(),
  page: z.coerce.number().int().min(1).max(100_000).default(1),
});

function searchFilter(text: string | undefined): Prisma.Sql {
  if (!text) return Prisma.empty;
  const prefix = `${text.replace(/[\\%_]/g, "\\$&")}%`;
  return Prisma.sql`AND (i.id::text LIKE ${prefix.toLowerCase()} OR i.revenuecat_id ILIKE ${prefix}
    OR i.device_model ILIKE ${prefix} OR i.device_model = ANY(${modelsNamed(text)}::text[]))`;
}

/** Everyone, the latest to open the app first, page by page. */
export async function peopleReport(filters: z.infer<typeof peopleSchema>) {
  const { plan, page } = filters;
  const where = Prisma.sql`${installFilter(filters)}
    ${plan ? Prisma.sql`AND i.is_premium = ${plan === "premium"}` : Prisma.empty} ${searchFilter(filters.search)}`;

  const [total, people] = await Promise.all([
    db.$queryRaw<[{ count: number }]>`SELECT count(*)::int AS count FROM installs i WHERE ${where}`,
    db.$queryRaw<{
      id: string; model: string | null; isPremium: boolean; version: string; language: string | null; country: string | null;
      events: number; visits: number; firstSeenAt: Date; lastSeenAt: Date;
    }[]>`
      SELECT i.id, i.device_model AS model, i.is_premium AS "isPremium", coalesce(e.version, i.app_version) AS version, i.language, i.country,
        e.events, e.visits, i.first_seen_at AS "firstSeenAt", i.last_seen_at AS "lastSeenAt"
      FROM (SELECT * FROM installs i WHERE ${where} ORDER BY i.last_seen_at DESC, i.id LIMIT ${pageSize} OFFSET ${(page - 1) * pageSize}) i
      CROSS JOIN LATERAL (
        SELECT count(*)::int AS events, count(DISTINCT e.session_id)::int AS visits,
          (array_agg(e.app_version ORDER BY e.seq DESC))[1] AS version
        FROM events e WHERE e.install_id = i.id
      ) e ORDER BY i.last_seen_at DESC, i.id`,
  ]);
  return { total: total[0].count, pageSize, people: people.map(({ model, ...row }) => ({ ...row, device: deviceName(model) })) };
}
