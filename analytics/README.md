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

It installs packages, applies migrations and runs the server and the web app. Ctrl+C stops it.

## Users

The dashboard and the API (except `/api/health`) are open only to signed-in users. This creates
an admin or changes the password of an existing one; it asks for the password.
From the repository root:

```bash
npm --prefix analytics run user:admin -w server -- admin
```

## Commands

Run these in `analytics/`.

| Command | What it does |
| --- | --- |
| `npm start` | the same as `start.sh` |
| `npm run dev` | only server and web, with reload |
| `npm run build` | production build of both |
| `npm run typecheck` | types in both |
| `npm run db:migrate` | create a migration after a schema change; use a development database, it can offer to reset the data |
| `npm run db:studio` | browse the database |

On a server, migrations are applied with `npm run db:deploy -w server`.
