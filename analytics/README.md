# Analytics

Analytics for the iOS app: a React dashboard, a Node.js API and PostgreSQL.

- `server/` — Express + Prisma, http://localhost:4000
- `web/` — React + Vite, http://localhost:5173 (`/api` is proxied to the server)

## Run

Needs Node 22.12+ and a PostgreSQL database. Put its connection string into `DATABASE_URL`
in `server/.env` (git ignores this file), then from the repository root:

```bash
./analytics/start.sh
```

The database has to keep its time in UTC (`SHOW timezone`), as Aiven does: Prisma sends dates without a zone.

It installs packages, applies migrations and runs the server and the web app. Ctrl+C stops it.

## Users

The dashboard and the API (except `/api/health`, the app's events and the RevenueCat webhook) are open only to signed-in users. This creates
an admin or changes the password of an existing one; it asks for the password.
From the repository root:

```bash
npm --prefix analytics run user:admin -w server -- admin
```

## Data

The iOS app sends events to `/api/events`; what they are and how the funnels count them is in
[EVENTS.md](EVENTS.md). A Debug build sends to `http://localhost:4000`, which works from the
Simulator. The address for the released app is `AnalyticsConfig.endpoint` in
`photo-cleaner/Support/AppAnalytics.swift`; until it's filled in, the release sends nothing here.

### Subscriptions from RevenueCat

Renewals, cancellations, refunds and revenue come from RevenueCat's webhooks (its Pro plan). The app
writes its install to the customer attribute `analytics_install_id` and sends us RevenueCat's ID, so
either one is enough to tell whose subscription it is. Once the server is on the internet, in
RevenueCat → Integrations → Webhooks → Add new configuration:

- URL: `https://<server>/api/revenuecat/webhook`
- Authorization header: the value of `REVENUECAT_WEBHOOK_SECRET` from the server's environment
- Environment: both production and sandbox; purchases are told apart by the app's build

Events from before the webhook was turned on aren't sent.

### Sample people

To look at the dashboard with sample people (kept apart as "Демо-данные"), and to remove them:

```bash
npm --prefix analytics run demo -w server
npm --prefix analytics run demo -w server -- clear
```

## Deploy

It runs on Railway as one service: the server also gives out the built dashboard. The settings are in
[.railway/railway.ts](.railway/railway.ts); `DATABASE_URL`, `REVENUECAT_WEBHOOK_SECRET` and
`NODE_ENV=production` are the service's variables on Railway. In this folder, with the Railway CLI
(`railway link` first, on a new computer):

```bash
railway up --service dashboard   # the files as they are here; migrations run before the new version starts
railway config apply             # after a change in .railway/railway.ts
```

## Commands

Run these in `analytics/`.

| Command | What it does |
| --- | --- |
| `npm start` | the same as `start.sh` |
| `npm run dev` | only server and web, with reload |
| `npm run build` | production build of both |
| `npm run typecheck` | types in both |
| `npm test -w server` | the reports on made-up people; adds and removes them in `DATABASE_URL` |
| `npm run db:migrate` | create a migration after a schema change; use a development database, it can offer to reset the data |
| `npm run db:studio` | browse the database |

