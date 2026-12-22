import { existsSync } from "node:fs";
import { z } from "zod";

if (existsSync(".env")) process.loadEnvFile(".env");

export const env = z
  .object({
    DATABASE_URL: z.url(),
    NODE_ENV: z.string().default("development"),
    /** What RevenueCat sends in `Authorization`; without it webhooks are turned away. */
    REVENUECAT_WEBHOOK_SECRET: z.string().min(20).optional(),
    PORT: z.coerce.number().int().positive().default(4000),
  })
  .parse(process.env);
