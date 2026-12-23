import { existsSync } from "node:fs";
import { fileURLToPath } from "node:url";
import express from "express";
import { auth, requireUser } from "./auth.js";
import { db } from "./db.js";
import { env } from "./env.js";
import { ingest } from "./ingest.js";
import { reports } from "./reports/index.js";
import { revenueCat } from "./revenuecat.js";

export const app = express();

app.disable("x-powered-by");

// Before the common body parser: event batches have a limit of their own.
app.use("/api/events", ingest);

app.use(express.json());

app.use("/api/revenuecat", revenueCat);

app.get("/api/health", async (_req, res) => {
  try {
    await db.$queryRaw`SELECT 1`;
    res.json({ status: "ok", database: "ok" });
  } catch (error) {
    console.error("Health check: the database is unreachable", error);
    res.status(503).json({ status: "error", database: "unreachable" });
  }
});

app.use("/api/auth", auth);

// Everything below needs a signed-in user.
app.use("/api", requireUser);
app.use("/api/reports", reports);

// The built dashboard, on the same address as the API. In development Vite serves it.
const web = fileURLToPath(new URL("../../web/dist", import.meta.url));
if (env.NODE_ENV === "production" && existsSync(web)) {
  app.use((_req, res, next) => {
    res.set({ "X-Frame-Options": "DENY", "X-Content-Type-Options": "nosniff", "X-Robots-Tag": "noindex", "Referrer-Policy": "same-origin" });
    next();
  });
  // Names of the built files change with their contents.
  app.use("/assets", express.static(`${web}/assets`, { immutable: true, maxAge: "1y" }));
  app.use(express.static(web));
}
