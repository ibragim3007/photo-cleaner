import { existsSync } from "node:fs";
import { defineConfig } from "prisma/config";

if (existsSync(".env")) process.loadEnvFile(".env");

export default defineConfig({
  schema: "prisma/schema.prisma",
  migrations: { path: "prisma/migrations" },
  // Not `env()`: that throws when the variable is missing, and `prisma generate`
  // has to work without a database (on a fresh `npm install`).
  datasource: { url: process.env.DATABASE_URL ?? "" },
});
