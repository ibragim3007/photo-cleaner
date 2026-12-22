# Events

What the iOS app sends, and what the dashboard counts from it. The app's side is
`AppAnalytics.swift`, `OnboardingAnalytics.swift`, `HomeAnalytics.swift` and `PaywallAnalytics.swift`
in `photo-cleaner/Support/`; the same events also go to Firebase.

Every event carries the install (a random ID), the visit (`session_id`, a new one after 30 minutes
away), its number within the install (`seq`, the order the funnels rely on) and `active_seconds` —
how long the app has been on screen since it was installed. **Nothing about the library is sent**:
no photos, names, counts or sizes.

## The app

| Event | Parameters | When |
| --- | --- | --- |
| `session_start` | | launch, or back after 30+ minutes |
| `app_background` | | the app is put away |

## Onboarding

| Event | Parameters | When |
| --- | --- | --- |
| `onboarding_step` | `step`: `welcome` `features` `privacy` `photos` `library` `tour` `paywall` `notifications` | the step's screen comes up |
| `onboarding_demo_done` | `demo`: a mode | a demo is played through |
| `photo_access_answer` | `status`: `full` `limited` `denied`; `via`: `prompt` `settings`, `earlier` if it was already on | an answer about photo access |
| `tour_swipe` | `number`: 1–10; `direction` | a card of the ten is swiped |
| `tour_completed` | `swiped` | the ten are over |
| `onboarding_paywall_skipped` | | Premium was already on |
| `notifications_answer` | `answer`: `allowed` `denied` `skipped` | |
| `onboarding_finished` | | on to Home |

## Home

| Event | Parameters | When |
| --- | --- | --- |
| `home_shown` | `gift`: `welcome` `daily` `none` | Home comes up |
| `swipe_gift_collected` | `total`, `streak_day`, `welcome` | the gift is opened |
| `gift_closed` | `result`: `start` `closed`; `place`: `home` `swipe` | the opened gift is closed |
| `mode_opened` | `mode`; `from`: `tile` `recommendation` `gift` `notification` | |
| `home_action` | `action`: `settings` `vault` | |
| `premium_button_tap` | `hook` | |
| `swipe_started` | `mode`: `photos` `videos` | the first swipe on the screen, not in the ten |
| `swipe_limit_reached` | `mode`, `limit`, `welcome_day` | |
| `cleanup_done` | `count`, `tour`: 1 for the ten | photos or videos are deleted |

## Paywall

All have `source` (where it opened) and `paywall_id` (one per presentation). Purchase events also
have `plan`, `offering` and `place`: `page` `other_plans` `gift`.

| Event | When |
| --- | --- |
| `paywall_shown` | the paywall opened |
| `paywall_access_gate_shown` `paywall_access_granted` `paywall_access_gate_dismissed` | asked for full photo access instead of the plans |
| `paywall_step` | a page of the onboarding paywall: `step` is `found` `result` `plans` |
| `paywall_plans_shown` | the prices are on screen |
| `paywall_other_plans` | the full list of plans is opened |
| `premium_purchase_tapped` | the buy button |
| `premium_purchase_cancelled` | the App Store sheet is closed without paying |
| `premium_purchased` `premium_purchase_pending` `premium_purchase_failed` `premium_restored` | |
| `paywall_gift_shown` `paywall_gift_opened` `paywall_gift_expired` | the one-time month after closing |
| `paywall_dismissed` | closed without buying |

## Subscriptions

These don't come from the app but from RevenueCat's webhooks (`subscription_events`): purchases,
renewals, cancellations, expirations, billing issues and refunds. Transfers, tests and purchases shared
by a family member are dropped.

- A subscription belongs to the install that **bought** it. Renewals after a reinstall or «Удалить
  аккаунт» still count for the way that led to the purchase.
- Where it was bought is the `premium_purchase_tapped` nearest to it in time, so a purchase approved
  days later finds its paywall too.
- Revenue is in US dollars with refunds taken off; "после комиссии и налогов" uses RevenueCat's estimates.
- "Продлили" is out of the subscriptions whose first period is over.

## How the funnels count

- A person counts **once** on a step, and only after **every step before it**, in order.
- Someone who got to swiping on their own past the ten (no photo access, an empty library) counts in
  the "Свайпают сами" figure on top, but not in the funnel's last step.
- Someone who missed the next step but turned up later is "обошли", not "ушли".
- Time on a step is time on screen until the next one; the figures are the median and the 90th percentile.
- People who came with Premium already on are left out of the onboarding funnel.
- "Передумали на оплате": closed the App Store sheet and never bought within the period.
