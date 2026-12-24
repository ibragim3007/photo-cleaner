import type { ReactNode } from "react";

const shapes = {
  overview: <><path d="M3 13V9.5M8 13V3M13 13V7" /></>,
  activity: <path d="M1.5 8.5h3l2-5.5 3 10 2-4.5h3" />,
  retention: <><path d="M13.2 6A5.6 5.6 0 1 0 13.6 9" /><path d="M13.8 2.6V6h-3.4" /></>,
  countries: <><circle cx="8" cy="8" r="6" /><path d="M2 8h12M8 2c2.2 1.8 2.8 3.8 2.8 6S10.2 12.2 8 14C5.8 12.2 5.2 10.2 5.2 8S5.8 3.8 8 2Z" /></>,
  people: <><circle cx="8" cy="5.2" r="2.7" /><path d="M2.8 13.8c.5-2.9 2.5-4.3 5.2-4.3s4.7 1.4 5.2 4.3" /></>,
  onboarding: <path d="M2 3h12l-4.5 5.5v4L6.5 14V8.5Z" />,
  home: <path d="M2.5 7.2 8 2.5l5.5 4.7v6.3h-3.8V9.8H6.3v3.7H2.5Z" />,
  feedback: <><path d="M2.5 3h11v8H8l-3.2 2.6V11H2.5Z" /><path d="M5.2 6h5.6M5.2 8.3h3.4" /></>,
  paywall: <><rect x="1.8" y="3.5" width="12.4" height="9" rx="2" /><path d="M1.8 6.8h12.4M4.5 10h2.5" /></>,
  subscriptions: <><path d="M12.8 6.5A5 5 0 0 0 3.5 6M3.2 9.5a5 5 0 0 0 9.3.5" /><path d="M3.2 2.8V6h3.2M12.8 13.2V10H9.6" /></>,
  refresh: <><path d="M13.2 6A5.6 5.6 0 1 0 13.6 9" /><path d="M13.8 2.6V6h-3.4" /></>,
  exit: <path d="M6.5 2.5h-4v11h4M10 5l3 3-3 3M13 8H6" />,
} satisfies Record<string, ReactNode>;

export type IconName = keyof typeof shapes;

export function Icon({ name }: { name: IconName }) {
  return (
    <svg className="icon" viewBox="0 0 16 16" aria-hidden="true">
      {shapes[name]}
    </svg>
  );
}
