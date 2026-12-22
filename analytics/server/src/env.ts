import { existsSync } from "node:fs";
import { z } from "zod";

if (existsSync(".env")) process.loadEnvFile(".env");

export const env = z
  .object({
    DATABASE_URL: z.url(),
    NODE_ENV: z.string().default("development"),
    PORT: z.coerce.number().int().positive().default(4000),
  })
  .parse(process.env);
