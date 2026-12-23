import { db } from "../db.js";
import { deviceName } from "../devices.js";
import { visitColumns } from "./visits.js";

const eventLimit = 1000;

/** Everything about one person: `id` is the install, or their ID in RevenueCat. */
export async function personReport(id: string) {
  const isInstall = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(id);
  // One RevenueCat customer may have several installs; the latest is the one in use.
  const install = await db.install.findFirst({
    where: isInstall ? { id } : { revenueCatId: id },
    orderBy: { firstSeenAt: "desc" },
  });
  if (!install) return null;

  const [events, subscriptionEvents, totals] = await Promise.all([
    db.event.findMany({
      where: { installId: install.id },
      orderBy: { seq: "desc" },
      take: eventLimit,
      select: { id: true, name: true, params: true, activeSeconds: true, occurredAt: true },
    }),
    db.subscriptionEvent.findMany({
      where: {
        OR: [{ installId: install.id }, ...(install.revenueCatId ? [{ userIds: { has: install.revenueCatId } }] : [])],
      },
      orderBy: { occurredAt: "desc" },
      select: { id: true, type: true, productId: true, price: true, reason: true, expiresAt: true, occurredAt: true },
    }),
    db.$queryRaw<[{ visits: number; seconds: number; swipes: number; deleted: number; cleanups: number }]>`
      SELECT count(*)::int AS visits, coalesce(sum(seconds), 0)::float AS seconds, coalesce(sum(swipes), 0)::float AS swipes,
        coalesce(sum(deleted), 0)::float AS deleted, coalesce(sum(cleanups), 0)::float AS cleanups
      FROM (SELECT ${visitColumns} FROM events e WHERE e.install_id = ${install.id}::uuid GROUP BY e.session_id) v`,
  ]);
  const { deviceModel, ...rest } = install;
  return { install: { ...rest, device: deviceName(deviceModel) }, totals: totals[0], events, subscriptionEvents };
}
