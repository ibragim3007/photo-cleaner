import type { ReactNode } from "react";

/** The screen of a step in a few shapes, to tell the steps apart at a glance. */
export function StepPicture({ step }: { step: string }) {
  return (
    <svg className="picture" viewBox="0 0 64 116" aria-hidden="true">
      <rect className="p-body" x="1.5" y="1.5" width="61" height="113" rx="12" />
      <rect className="p-ink" x="24" y="6" width="16" height="3.5" rx="1.75" />
      {screens[step]}
    </svg>
  );
}

const title = <rect className="p-ink" x="16" y="18" width="32" height="4" rx="2" />;
const button = <rect className="p-accent" x="10" y="98" width="44" height="9" rx="4.5" />;

const grid = (marked: number[] = []) =>
  Array.from({ length: 9 }, (_, index) => (
    <rect
      key={index}
      className={marked.includes(index) ? "p-accent" : "p-soft"}
      x={12 + (index % 3) * 14}
      y={32 + Math.floor(index / 3) * 14}
      width="12"
      height="12"
      rx="3"
    />
  ));

const box = (isOpen: boolean) => (
  <g>
    <rect className="p-accent" x="18" y="58" width="28" height="22" rx="3" />
    <rect className="p-strong" x="15" y={isOpen ? 38 : 51} width="34" height="8" rx="2.5" transform={isOpen ? "rotate(-14 32 42)" : undefined} />
    <rect className="p-paper" x="30" y="58" width="4" height="22" />
  </g>
);

const card = (
  <g>
    <rect className="p-soft" x="14" y="30" width="36" height="50" rx="6" />
    <path className="p-mid" d="M14 70 L28 52 L38 64 L44 58 L50 66 V74 a6 6 0 0 1 -6 6 H20 a6 6 0 0 1 -6 -6 Z" />
  </g>
);

const screens: Record<string, ReactNode> = {
  welcome: (
    <>
      <circle className="p-soft" cx="32" cy="50" r="19" />
      <path className="p-line" d="M24 50 l6 6 l11 -12" />
      <rect className="p-ink" x="14" y="80" width="36" height="4" rx="2" />
      {button}
    </>
  ),
  features: (
    <>
      <rect className="p-accent" x="10" y="15" width="13" height="2.5" rx="1.25" />
      <rect className="p-accent" x="25.5" y="15" width="13" height="2.5" rx="1.25" />
      <rect className="p-soft" x="41" y="15" width="13" height="2.5" rx="1.25" />
      {card}
      <path className="p-line" d="M24 92 h16 m-5 -5 l5 5 l-5 5" />
    </>
  ),
  privacy: (
    <>
      {title}
      <path className="p-soft" d="M32 32 l18 7 v14 c0 12 -8 20 -18 24 c-10 -4 -18 -12 -18 -24 v-14 Z" />
      <rect className="p-accent" x="24" y="50" width="16" height="13" rx="3" />
      <path className="p-line" d="M27.500 50 v-4 a4.500 4.500 0 0 1 9 0 v4" />
      {button}
    </>
  ),
  photos: (
    <>
      {grid()}
      <rect className="p-paper p-edge" x="10" y="44" width="44" height="34" rx="6" />
      <rect className="p-ink" x="17" y="51" width="30" height="3.500" rx="1.750" />
      <rect className="p-accent" x="16" y="60" width="32" height="5" rx="2.500" />
      <rect className="p-soft" x="16" y="68" width="32" height="5" rx="2.500" />
    </>
  ),
  library: (
    <>
      {title}
      <circle className="p-ring" cx="32" cy="52" r="17" />
      <path className="p-ring-fill" d="M32 35 a17 17 0 1 1 -16.200 11.800" />
      <rect className="p-soft" x="12" y="80" width="40" height="4" rx="2" />
      <rect className="p-soft" x="12" y="88" width="28" height="4" rx="2" />
    </>
  ),
  tour: (
    <>
      <rect className="p-soft" x="18" y="16" width="28" height="3" rx="1.500" />
      <rect className="p-accent" x="18" y="16" width="6" height="3" rx="1.500" />
      <g transform="rotate(-9 32 80)">{card}</g>
      <circle className="p-mid" cx="22" cy="98" r="6" />
      <circle className="p-accent" cx="42" cy="98" r="6" />
    </>
  ),
  tour_completed: (
    <>
      <rect className="p-accent" x="18" y="16" width="28" height="3" rx="1.500" />
      <circle className="p-accent" cx="32" cy="48" r="16" />
      <path className="p-line-paper" d="M25 48 l5 5 l9 -10" />
      <rect className="p-ink" x="16" y="74" width="32" height="4" rx="2" />
      <rect className="p-soft" x="20" y="82" width="24" height="4" rx="2" />
      {button}
    </>
  ),
  paywall: (
    <>
      {title}
      <path className="p-accent" d="M22 34 h20 l7 9 l-17 19 l-17 -19 Z" />
      <rect className="p-paper p-edge" x="10" y="72" width="44" height="18" rx="5" />
      <rect className="p-ink" x="15" y="79" width="16" height="3.500" rx="1.750" />
      <rect className="p-mid" x="38" y="79" width="11" height="3.500" rx="1.750" />
      {button}
    </>
  ),
  notifications: (
    <>
      <rect className="p-paper p-edge" x="9" y="18" width="46" height="14" rx="4" />
      <rect className="p-accent" x="12" y="21" width="8" height="8" rx="2" />
      <rect className="p-ink" x="24" y="23.500" width="24" height="3" rx="1.500" />
      <path className="p-accent" d="M32 44 a12 12 0 0 1 12 12 v9 l4 5 h-32 l4 -5 v-9 a12 12 0 0 1 12 -12 Z" />
      <circle className="p-strong" cx="32" cy="75" r="4" />
      {button}
    </>
  ),
  home: (
    <>
      <rect className="p-ink" x="10" y="17" width="26" height="4" rx="2" />
      <rect className="p-accent" x="10" y="27" width="44" height="22" rx="5" />
      {[0, 1, 2, 3].map((index) => (
        <rect key={index} className="p-soft" x={10 + (index % 2) * 23} y={54 + Math.floor(index / 2) * 24} width="21" height="21" rx="5" />
      ))}
    </>
  ),
  own_swipes: (
    <>
      <g transform="rotate(8 32 80)">{card}</g>
      <path className="p-line" d="M12 96 h40 m-6 -6 l6 6 l-6 6 M18 90 l-6 6 l6 6" />
    </>
  ),
  gift_seen: (
    <>
      <rect className="p-ink" x="10" y="17" width="26" height="4" rx="2" />
      {box(false)}
      <rect className="p-soft" x="14" y="90" width="36" height="4" rx="2" />
    </>
  ),
  gift_opened: (
    <>
      {box(true)}
      <path className="p-line" d="M32 20 v7 M18 24 l4 6 M46 24 l-4 6" />
      {button}
    </>
  ),
  swiped: (
    <>
      <g transform="rotate(-8 32 80)">{card}</g>
      <circle className="p-mid" cx="22" cy="98" r="6" />
      <circle className="p-accent" cx="42" cy="98" r="6" />
    </>
  ),
  limit: (
    <>
      <circle className="p-ring-full" cx="32" cy="46" r="17" />
      <path className="p-line" d="M32 36 v10 l7 5" />
      <rect className="p-ink" x="14" y="76" width="36" height="4" rx="2" />
      <rect className="p-soft" x="20" y="84" width="24" height="4" rx="2" />
    </>
  ),
};
