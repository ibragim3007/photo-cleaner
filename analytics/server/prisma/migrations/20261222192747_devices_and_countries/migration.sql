-- AlterTable
ALTER TABLE "installs" ADD COLUMN     "country" TEXT,
ADD COLUMN     "device_model" TEXT,
ADD COLUMN     "is_premium" BOOLEAN NOT NULL DEFAULT false,
ADD COLUMN     "language" TEXT,
ADD COLUMN     "last_seen_at" TIMESTAMPTZ(3);

-- Installs from before: what their locale and events tell. The same as `fromLocale` in ingest.ts.
UPDATE "installs" i SET
  "country" = upper(coalesce(substring("locale" from '[@;]rg=([a-zA-Z]{2})zzzz'), substring("locale" from '_([A-Z]{2})(?=@|_|$)'))),
  "language" = substring("locale" from '^([a-z]{2,3})(?=[-_@]|$)'),
  "is_premium" = EXISTS (SELECT 1 FROM "events" e WHERE e."install_id" = i."id" AND e."name" IN ('premium_purchased', 'premium_restored')),
  "last_seen_at" = greatest("first_seen_at", (SELECT max(e."occurred_at") FROM "events" e WHERE e."install_id" = i."id"));

ALTER TABLE "installs" ALTER COLUMN "last_seen_at" SET NOT NULL;

-- CreateIndex
CREATE INDEX "events_occurred_at_idx" ON "events"("occurred_at");

-- CreateIndex
CREATE INDEX "installs_environment_last_seen_at_idx" ON "installs"("environment", "last_seen_at");
