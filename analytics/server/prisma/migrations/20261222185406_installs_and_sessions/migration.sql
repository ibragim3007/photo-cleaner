/*
  Warnings:

  - Added the required column `active_seconds` to the `events` table without a default value. This is not possible if the table is not empty.
  - Added the required column `app_version` to the `events` table without a default value. This is not possible if the table is not empty.
  - Added the required column `install_id` to the `events` table without a default value. This is not possible if the table is not empty.
  - Added the required column `seq` to the `events` table without a default value. This is not possible if the table is not empty.
  - Added the required column `session_id` to the `events` table without a default value. This is not possible if the table is not empty.

*/
-- AlterTable
ALTER TABLE "events" ADD COLUMN     "active_seconds" DOUBLE PRECISION NOT NULL,
ADD COLUMN     "app_version" TEXT NOT NULL,
ADD COLUMN     "install_id" UUID NOT NULL,
ADD COLUMN     "seq" INTEGER NOT NULL,
ADD COLUMN     "session_id" UUID NOT NULL;

-- CreateTable
CREATE TABLE "installs" (
    "id" UUID NOT NULL,
    "environment" TEXT NOT NULL,
    "app_version" TEXT NOT NULL,
    "os_version" TEXT NOT NULL,
    "locale" TEXT NOT NULL,
    "first_seen_at" TIMESTAMPTZ(3) NOT NULL,

    CONSTRAINT "installs_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE INDEX "installs_environment_first_seen_at_idx" ON "installs"("environment", "first_seen_at");

-- CreateIndex
CREATE INDEX "events_install_id_name_seq_idx" ON "events"("install_id", "name", "seq");

-- AddForeignKey
ALTER TABLE "events" ADD CONSTRAINT "events_install_id_fkey" FOREIGN KEY ("install_id") REFERENCES "installs"("id") ON DELETE CASCADE ON UPDATE CASCADE;
