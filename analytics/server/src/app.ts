import express from "express";
import { auth, requireUser } from "./auth.js";
import { db } from "./db.js";

export const app = express();

app.disable("x-powered-by");
app.use(express.json());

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
