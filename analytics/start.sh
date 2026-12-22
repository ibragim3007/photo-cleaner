#!/bin/bash
# Starts everything: packages, migrations, the server and the web app.
# Works from any folder. Ctrl+C stops it.
set -euo pipefail
cd "$(dirname "$0")"

[ -f server/.env ] || cp server/.env.example server/.env

if ! node --env-file=server/.env -e 'process.exit(process.env.DATABASE_URL ? 0 : 1)'; then
  echo "No database yet: put its PostgreSQL connection string into DATABASE_URL in analytics/server/.env" >&2
  exit 1
fi

echo "→ Packages and migrations…"
# Also regenerates the Prisma client (the server's postinstall).
npm install --no-audit --no-fund --loglevel=error
npm run --silent db:deploy -w server

echo "→ Dashboard: http://localhost:5173"
exec npm run --silent dev
