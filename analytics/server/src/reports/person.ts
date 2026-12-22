import { db } from "../db.js";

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

  const [events, subscriptionEvents] = await Promise.all([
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
  ]);
  return { install, events, subscriptionEvents };
}
