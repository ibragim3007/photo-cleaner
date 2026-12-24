import { db } from "../db.js";
import { deviceName } from "../devices.js";
import { Prisma } from "../generated/prisma/client.js";
import { installFilter, periodFilter, type Filters } from "./filters.js";

const listLimit = 300;

/** «Нравится ли вам CleanMe?» after a cleanup, and what those who answered "not really" wrote. */
export async function feedbackReport(filters: Filters) {
  const events = (names: string[]) => Prisma.sql`FROM events e JOIN installs i ON i.id = e.install_id
    WHERE e.name = ANY(${names}::text[]) AND ${installFilter(filters)} AND ${periodFilter(filters, Prisma.sql`e.occurred_at`)}`;

  const [totals, reasons, entries] = await Promise.all([
    db.$queryRaw<[{ shown: number; yes: number; no: number; later: number; sent: number; withText: number }]>`
      SELECT count(*) FILTER (WHERE e.name = 'review_question_shown')::int AS shown,
        count(*) FILTER (WHERE e.params->>'answer' = 'yes')::int AS yes,
        count(*) FILTER (WHERE e.params->>'answer' = 'no')::int AS no,
        count(*) FILTER (WHERE e.params->>'answer' = 'later')::int AS later,
        count(*) FILTER (WHERE e.name = 'feedback_sent')::int AS sent,
        count(*) FILTER (WHERE e.name = 'feedback_sent' AND e.params->>'text' <> '')::int AS "withText"
      ${events(["review_question_shown", "review_question_answered", "feedback_sent"])}`,
    db.$queryRaw<{ key: string; count: number }[]>`
      SELECT key, count(*)::int AS count
      FROM (SELECT e.id, e.params ${events(["feedback_sent"])}) f
      CROSS JOIN LATERAL (SELECT DISTINCT unnest(string_to_array(f.params->>'reasons', ',')) AS key) r
      WHERE key <> '' GROUP BY key ORDER BY count DESC, key`,
    db.$queryRaw<{
      id: string; installId: string; reasons: string[]; text: string | null; at: Date; version: string;
      model: string | null; country: string | null; isPremium: boolean;
    }[]>`
      SELECT e.id, i.id AS "installId", coalesce(string_to_array(nullif(e.params->>'reasons', ''), ','), '{}') AS reasons,
        nullif(e.params->>'text', '') AS text, e.occurred_at AS at, e.app_version AS version,
        i.device_model AS model, i.country, i.is_premium AS "isPremium"
      ${events(["feedback_sent"])} ORDER BY e.occurred_at DESC, e.id LIMIT ${listLimit}`,
  ]);
  return { totals: totals[0], reasons, entries: entries.map(({ model, ...row }) => ({ ...row, device: deviceName(model) })) };
}
