import type { Request } from "express";
import { ipKeyGenerator } from "express-rate-limit";
import { env } from "./env.js";

/**
 * Whom a request counts for in the rate limits. On Railway connections come from its own machines, and
 * `X-Forwarded-For` ends with one of them, so the visitor is in `X-Real-IP`, which Railway writes itself.
 */
export function visitorKey(req: Request): string {
  const address = env.NODE_ENV === "production" ? req.get("x-real-ip") : undefined;
  return ipKeyGenerator(address ?? req.ip ?? "");
}
