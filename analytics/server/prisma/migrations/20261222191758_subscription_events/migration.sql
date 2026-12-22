-- AlterTable
ALTER TABLE "installs" ADD COLUMN     "revenuecat_id" TEXT;

-- CreateTable
CREATE TABLE "subscription_events" (
    "id" TEXT NOT NULL,
    "type" TEXT NOT NULL,
    "environment" TEXT NOT NULL,
    "user_ids" TEXT[],
    "install_id" UUID,
    "original_transaction_id" TEXT NOT NULL,
    "product_id" TEXT NOT NULL,
    "period_type" TEXT,
    "price" DOUBLE PRECISION,
    "take_home" DOUBLE PRECISION,
    "reason" TEXT,
    "country" TEXT,
    "purchased_at" TIMESTAMPTZ(3),
    "expires_at" TIMESTAMPTZ(3),
    "occurred_at" TIMESTAMPTZ(3) NOT NULL,
    "received_at" TIMESTAMPTZ(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "subscription_events_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE INDEX "subscription_events_original_transaction_id_occurred_at_idx" ON "subscription_events"("original_transaction_id", "occurred_at");

-- CreateIndex
CREATE INDEX "installs_revenuecat_id_idx" ON "installs"("revenuecat_id");
