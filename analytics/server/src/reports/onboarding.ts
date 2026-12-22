import { db } from "../db.js";
import { Prisma } from "../generated/prisma/client.js";
import { installFilter, periodFilter, type Filters } from "./filters.js";
import { funnelTables, strictFunnel, type Step } from "./funnel.js";

const screen = (step: string): Step => ({ key: step, event: "onboarding_step", params: { step } });

/** In the order the app shows them; a step is reached when its screen comes up. */
const steps: Step[] = [
  screen("welcome"),
  screen("features"),
  screen("privacy"),
  screen("photos"),
  screen("library"),
  screen("tour"),
  { key: "tour_completed", event: "tour_completed" },
  screen("paywall"),
  screen("notifications"),
  { key: "home", event: "onboarding_finished" },
  { key: "own_swipes", event: "swipe_started", params: { mode: "photos" } },
];

/** `s<n>` of a step, for the queries about what happened on it. */
const at = (key: string) => Prisma.raw(`s${steps.findIndex((step) => step.key === key)}`);

type Count = { key: string | null; count: number };

export async function onboardingReport(filters: Filters) {
  // People who came with Premium already on never see the paywall, so they'd look like a loss there.
  const cohort = Prisma.sql`
    SELECT i.id AS install_id FROM installs i
    WHERE ${installFilter(filters)} AND ${periodFilter(filters, Prisma.sql`i.first_seen_at`)}
      AND EXISTS (SELECT 1 FROM events e WHERE e.install_id = i.id AND e.name = 'onboarding_step')
      AND NOT EXISTS (SELECT 1 FROM events e WHERE e.install_id = i.id AND e.name = 'onboarding_paywall_skipped')`;
  const reached = funnelTables(cohort, steps);

  const [funnel, demos, access, accessLater, tourSwipes, tourDirections, tourCleanup, paywall, notifications, gift, people] =
    await Promise.all([
      strictFunnel(cohort, steps),

      db.$queryRaw<Count[]>`${reached}
        SELECT e.params->>'demo' AS key, count(DISTINCT s.install_id)::int AS count
        FROM ${at("features")} s JOIN events e ON e.install_id = s.install_id AND e.name = 'onboarding_demo_done' AND e.seq > s.seq
        GROUP BY 1`,

      // The first answer: what the prompt (or Settings) ended with.
      db.$queryRaw<Count[]>`${reached}
        SELECT a.status AS key, count(*)::int AS count
        FROM ${at("photos")} s LEFT JOIN LATERAL (
          SELECT e.params->>'status' AS status FROM events e
          WHERE e.install_id = s.install_id AND e.name = 'photo_access_answer' AND e.seq > s.seq ORDER BY e.seq LIMIT 1
        ) a ON true GROUP BY 1`,

      db.$queryRaw<[{ count: number }]>`${reached}
        SELECT count(DISTINCT s.install_id)::int AS count FROM ${at("library")} s
        JOIN events e ON e.install_id = s.install_id AND e.name = 'photo_access_answer' AND e.seq < s.seq
          AND e.params->>'status' = 'denied'`,

      db.$queryRaw<{ number: number; count: number }[]>`${reached}
        SELECT (e.params->>'number')::int AS number, count(DISTINCT s.install_id)::int AS count
        FROM ${at("tour")} s JOIN events e ON e.install_id = s.install_id AND e.name = 'tour_swipe' AND e.seq > s.seq
        GROUP BY 1 ORDER BY 1`,

      db.$queryRaw<Count[]>`${reached}
        SELECT e.params->>'direction' AS key, count(*)::int AS count
        FROM ${at("tour")} s JOIN events e ON e.install_id = s.install_id AND e.name = 'tour_swipe' AND e.seq > s.seq
        GROUP BY 1`,

      db.$queryRaw<[{ count: number }]>`${reached}
        SELECT count(DISTINCT s.install_id)::int AS count FROM ${at("tour_completed")} s
        JOIN events e ON e.install_id = s.install_id AND e.name = 'cleanup_done' AND e.params @> '{"tour": 1}'`,

      db.$queryRaw<Count[]>`${reached}
        SELECT CASE e.name WHEN 'paywall_step' THEN 'page_' || (e.params->>'step') ELSE e.name END AS key,
          count(DISTINCT s.install_id)::int AS count
        FROM ${at("paywall")} s JOIN events e ON e.install_id = s.install_id AND e.seq > s.seq
          AND e.name IN ('paywall_step', 'paywall_access_gate_shown', 'paywall_other_plans', 'premium_purchase_tapped',
            'premium_purchase_cancelled', 'premium_purchased')
          AND e.params->>'source' = 'onboarding'
        GROUP BY 1`,

      db.$queryRaw<Count[]>`${reached}
        SELECT a.answer AS key, count(*)::int AS count
        FROM ${at("notifications")} s LEFT JOIN LATERAL (
          SELECT e.params->>'answer' AS answer FROM events e
          WHERE e.install_id = s.install_id AND e.name = 'notifications_answer' AND e.seq > s.seq ORDER BY e.seq LIMIT 1
        ) a ON true GROUP BY 1`,

      db.$queryRaw<[{ count: number }]>`${reached}
        SELECT count(DISTINCT s.install_id)::int AS count FROM ${at("home")} s
        JOIN events e ON e.install_id = s.install_id AND e.name = 'swipe_gift_collected' AND e.seq > s.seq`,

      peopleByScenario(cohort),
    ]);

  const total = (test: (row: Person) => boolean) =>
    people.reduce((sum, row) => (test(row) ? sum + row.count : sum), 0);
  const scenario = (key: string, test: (row: Person) => boolean) => ({
    key,
    people: total(test),
    bought: total((row) => test(row) && row.bought),
    boughtInOnboarding: total((row) => test(row) && row.bought_in_onboarding),
  });

  return {
    funnel,
    // Everyone, whichever way they came — unlike the last steps of the funnel.
    totals: {
      started: total(() => true),
      finished: total((row) => row.finished),
      ownSwipes: total((row) => row.own_swipes),
      ownSwipesPastTour: total((row) => row.own_swipes) - (funnel.at(-1)?.reached ?? 0),
      bought: total((row) => row.bought),
      boughtInOnboarding: total((row) => row.bought_in_onboarding),
    },
    details: {
      demos,
      access,
      accessLater: accessLater[0].count,
      tourSwipes,
      tourDirections,
      tourCleanup: tourCleanup[0].count,
      paywall,
      notifications,
      gift: gift[0].count,
    },
    scenarios: [
      scenario("access_full", (row) => row.access === "full"),
      scenario("access_limited", (row) => row.access === "limited"),
      scenario("access_denied", (row) => row.access === "denied"),
      scenario("tour_done", (row) => row.tour_done),
      scenario("tour_not_done", (row) => !row.tour_done),
      scenario("tour_cleanup", (row) => row.tour_done && row.tour_cleanup),
      scenario("tour_no_cleanup", (row) => row.tour_done && !row.tour_cleanup),
      scenario("other_plans", (row) => row.saw_paywall && row.other_plans),
      scenario("no_other_plans", (row) => row.saw_paywall && !row.other_plans),
      scenario("notifications_on", (row) => row.notifications === "allowed"),
      scenario("notifications_off", (row) => row.notifications !== null && row.notifications !== "allowed"),
    ],
  };
}

interface Person {
  access: string | null;
  notifications: string | null;
  finished: boolean;
  tour_done: boolean;
  tour_cleanup: boolean;
  saw_paywall: boolean;
  other_plans: boolean;
  own_swipes: boolean;
  bought: boolean;
  bought_in_onboarding: boolean;
  /** People with this very combination. */
  count: number;
}

/** Everyone in the cohort by what they did, whatever the order. */
function peopleByScenario(cohort: Prisma.Sql) {
  return db.$queryRaw<Person[]>`
    WITH cohort AS (${cohort}), people AS (
      SELECT c.install_id,
        (array_agg(e.params->>'status' ORDER BY e.seq DESC) FILTER (WHERE e.name = 'photo_access_answer'))[1] AS access,
        (array_agg(e.params->>'answer' ORDER BY e.seq DESC) FILTER (WHERE e.name = 'notifications_answer'))[1] AS notifications,
        bool_or(e.name = 'onboarding_finished') AS finished,
        bool_or(e.name = 'tour_completed') AS tour_done,
        bool_or(e.name = 'cleanup_done' AND e.params @> '{"tour": 1}') AS tour_cleanup,
        bool_or(e.name = 'paywall_plans_shown' AND e.params->>'source' = 'onboarding') AS saw_paywall,
        bool_or(e.name = 'paywall_other_plans') AS other_plans,
        bool_or(e.name = 'swipe_started' AND e.params->>'mode' = 'photos') AS own_swipes,
        bool_or(e.name = 'premium_purchased') AS bought,
        bool_or(e.name = 'premium_purchased' AND e.params->>'source' = 'onboarding') AS bought_in_onboarding
      FROM cohort c JOIN events e USING (install_id) GROUP BY 1
    )
    SELECT access, notifications, finished, tour_done, tour_cleanup, saw_paywall, other_plans, own_swipes,
      bought, bought_in_onboarding, count(*)::int AS count
    FROM people GROUP BY 1, 2, 3, 4, 5, 6, 7, 8, 9, 10`;
}
