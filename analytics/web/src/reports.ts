import { get } from "./api";

export type Environment = "appstore" | "testflight" | "debug" | "demo";

export interface Filters {
  environment: Environment;
  /** Days back from now; `null` — all the time there is. */
  days: number | null;
  version: string | null;
}

export interface FilterOption {
  environment: Environment;
  installs: number;
  versions: string[];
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
    firstSeenAt: string;
    revenueCatId: string | null;
  };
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

export interface Reports {
  onboarding: OnboardingReport;
  home: HomeReport;
  paywall: PaywallReport;
  subscriptions: SubscriptionsReport;
}

export const fetchPerson = (id: string) => get<PersonReport>(`/reports/people/${encodeURIComponent(id)}`);

export const fetchFilterOptions = () => get<FilterOption[]>("/reports/filters");

export function fetchReport<Page extends keyof Reports>(page: Page, filters: Filters): Promise<Reports[Page]> {
  const query = new URLSearchParams({ environment: filters.environment });
  if (filters.days) query.set("days", String(filters.days));
  if (filters.version) query.set("version", filters.version);
  return get(`/reports/${page}?${query}`);
}
