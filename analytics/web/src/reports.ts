import { get } from "./api";

export type Environment = "appstore" | "testflight" | "debug" | "demo";

export interface Filters {
  environment: Environment;
  /** Days back from now; `null` — all the time there is. */
  days: number | null;
  version: string | null;
  /** `PL`. */
  country: string | null;
}

export interface FilterOption {
  environment: Environment;
  installs: number;
  versions: string[];
  countries: string[];
}

export interface FunnelStep {
  key: string;
  reached: number;
  bypassed: number;
  returned: number;
  medianSeconds: number | null;
  p90Seconds: number | null;
}

export interface Count {
  key: string | null;
  count: number;
}

export interface Scenario {
  key: string;
  people: number;
  bought: number;
  boughtInOnboarding: number;
}

/** Averages over visits. */
export interface VisitFigures {
  people: number;
  visits: number;
  seconds: number;
  medianSeconds: number;
  swipes: number;
  deleted: number;
  cleanups: number;
  swipedVisits: number;
  cleanedVisits: number;
  /** On screen in a day, for a person who opened the app that day. */
  secondsPerDay: number;
}

export interface VisitTotals extends VisitFigures {
  newPeople: number;
  premium: number;
  peoplePerDay: number;
}

export interface Bucket {
  /** Local time: `2026-12-22T00:00`. */
  at: string;
  people: number;
  newPeople: number;
  visits: number;
  secondsPerPerson: number;
  swipes: number;
  deleted: number;
  cleanups: number;
}

export interface OverTime {
  now: VisitTotals;
  /** As many days before the period; `null` when it's all the time there is. */
  before: VisitTotals | null;
  /** Days, or hours when the period is today. */
  buckets: Bucket[];
}

type Popular = { key: string; count: number; people: number };

export interface OverviewReport extends OverTime {
  live: { online: number; day: number; week: number; month: number };
  habit: { key: string; reached: number }[];
  purchase: { key: string; reached: number }[];
  modes: Popular[];
  events: Popular[];
  /** `weekday` 1 is Monday. */
  hours: { weekday: number; hour: number; visits: number }[];
  versions: Count[];
  languages: Count[];
  countries: Count[];
  devices: Count[];
}

export interface ActivityReport extends OverTime {
  groups: (VisitFigures & { key: "first" | "later" | "free" | "premium" })[];
  /** Visits from `from` up to the next one's. */
  distributions: Record<"seconds" | "swipes" | "deleted", { from: number; visits: number }[]>;
}

export interface RetentionReport {
  curve: { day: number; people: number; returned: number }[];
  /** `returned[n]` — active n weeks later; the last one is the current week. */
  cohorts: { week: string; people: number; returned: number[] }[];
}

export interface CountryRow extends VisitFigures {
  key: string | null;
  newPeople: number;
  bought: number;
  day1: { people: number; returned: number };
  day7: { people: number; returned: number };
}

export interface CountriesReport {
  countries: CountryRow[];
}

export interface PeopleQuery {
  plan: "premium" | "free" | null;
  search: string;
  page: number;
}

export interface PeopleReport {
  total: number;
  pageSize: number;
  people: {
    id: string;
    device: string | null;
    isPremium: boolean;
    version: string;
    language: string | null;
    country: string | null;
    events: number;
    visits: number;
    firstSeenAt: string;
    lastSeenAt: string;
  }[];
}

export interface OnboardingReport {
  funnel: FunnelStep[];
  totals: {
    started: number;
    finished: number;
    ownSwipes: number;
    ownSwipesPastTour: number;
    bought: number;
    boughtInOnboarding: number;
  };
  details: {
    demos: Count[];
    access: Count[];
    accessLater: number;
    tourSwipes: { number: number; count: number }[];
    tourDirections: Count[];
    tourCleanup: number;
    paywall: Count[];
    notifications: Count[];
    gift: number;
  };
  scenarios: Scenario[];
}

export interface HomeReport {
  totals: { people: number; swipedFirstVisit: number; returned: number; bought: number };
  funnel: FunnelStep[];
  giftTiming: Count[];
  afterGift: (Count & { swiped: number })[];
  firstActions: Count[];
  modes: { key: string; firstVisit: number; ever: number }[];
  paths: { path: string[]; count: number; bought: number }[];
  paywallCounts: { shows: number; people: number; bought: number }[];
  paywallDays: { day: number; shows: number; people: number }[];
  firstPaywall: { key: string; count: number; medianSeconds: number }[];
}

export interface PaywallCounts {
  shows: number;
  people: number;
  plans: number;
  tapped: number;
  cancelled: number;
  bought: number;
}

export interface PaywallReport {
  totals: PaywallCounts & { tappedPeople: number; cancelledPeople: number; changedMind: number; boughtPeople: number };
  sources: (PaywallCounts & { source: string })[];
  numbers: (PaywallCounts & { number: number })[];
  days: (PaywallCounts & { day: number })[];
  otherPlans: (PaywallCounts & { opened: boolean })[];
  outcomes: Count[];
  onboardingPages: { shows: number; found: number; result: number; plans: number; tapped: number; bought: number };
  gift: { shown: number; opened: number; bought: number; expired: number };
  gate: { gated: number; granted: number };
  moments: { key: string; count: number; medianSeconds: number }[];
  plans: { plan: string; place: string; tapped: number; bought: number }[];
  /** Distinct people by day. */
  dates: { at: string; people: number; bought: number }[];
}

export interface SubscriptionTotals {
  subscriptions: number;
  /** US dollars, refunds taken off. */
  revenue: number;
  proceeds: number;
  active: number;
  due: number;
  renewed: number;
  refunded: number;
  cancelled: number;
}

export interface SubscriptionsReport {
  totals: SubscriptionTotals;
  sources: (SubscriptionTotals & { key: string | null })[];
  moments: (SubscriptionTotals & { key: string })[];
  plans: (SubscriptionTotals & { key: string })[];
  endings: { key: string; count: number }[];
  recent: {
    installId: string;
    productId: string;
    source: string | null;
    boughtAt: string;
    renewals: number;
    revenue: number;
    active: boolean;
    cancelled: boolean;
    refunded: boolean;
  }[];
  /** Subscriptions RevenueCat told about that belong to nobody here. */
  unlinked: number;
}

export type EventParams = Record<string, string | number>;

export interface PersonReport {
  install: {
    id: string;
    environment: Environment;
    appVersion: string;
    osVersion: string;
    locale: string;
    language: string | null;
    country: string | null;
    device: string | null;
    isPremium: boolean;
    firstSeenAt: string;
    lastSeenAt: string;
    revenueCatId: string | null;
  };
  totals: { visits: number; seconds: number; swipes: number; deleted: number; cleanups: number };
  events: { id: string; name: string; params: EventParams; activeSeconds: number; occurredAt: string }[];
  subscriptionEvents: {
    id: string;
    type: string;
    productId: string;
    price: number | null;
    reason: string | null;
    occurredAt: string;
  }[];
}

export interface FeedbackReport {
  totals: { shown: number; yes: number; no: number; later: number; sent: number; withText: number };
  reasons: { key: string; count: number }[];
  /** The latest ones. */
  entries: {
    id: string; installId: string; reasons: string[]; text: string | null; at: string; version: string;
    device: string | null; country: string | null; isPremium: boolean;
  }[];
}

export interface Reports {
  overview: OverviewReport;
  activity: ActivityReport;
  retention: RetentionReport;
  countries: CountriesReport;
  onboarding: OnboardingReport;
  home: HomeReport;
  feedback: FeedbackReport;
  paywall: PaywallReport;
  subscriptions: SubscriptionsReport;
}

export const fetchPerson = (id: string) => get<PersonReport>(`/reports/people/${encodeURIComponent(id)}`);

export const fetchFilterOptions = () => get<FilterOption[]>("/reports/filters");

function filterQuery(filters: Filters): URLSearchParams {
  const query = new URLSearchParams({ environment: filters.environment, timeZone: Intl.DateTimeFormat().resolvedOptions().timeZone });
  if (filters.days) query.set("days", String(filters.days));
  if (filters.version) query.set("version", filters.version);
  if (filters.country) query.set("country", filters.country);
  return query;
}

export function fetchReport<Page extends keyof Reports>(page: Page, filters: Filters): Promise<Reports[Page]> {
  return get(`/reports/${page}?${filterQuery(filters)}`);
}

export function fetchPeople(filters: Filters, { plan, search, page }: PeopleQuery): Promise<PeopleReport> {
  const query = filterQuery(filters);
  query.set("page", String(page));
  if (plan) query.set("plan", plan);
  if (search) query.set("search", search);
  return get(`/reports/people?${query}`);
}
