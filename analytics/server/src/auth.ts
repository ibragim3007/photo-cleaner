import { createHash, randomBytes } from "node:crypto";
import { Router, type CookieOptions, type Request, type RequestHandler } from "express";
import { rateLimit } from "express-rate-limit";
import { z } from "zod";
import { db } from "./db.js";
import { env } from "./env.js";
import { hashPassword, verifyPassword } from "./password.js";
import { visitorKey } from "./visitor.js";

const cookieName = "analytics_session";
const sessionLifetime = 30 * 24 * 60 * 60 * 1000;
const cookieOptions: CookieOptions = {
  httpOnly: true,
  sameSite: "strict",
  secure: env.NODE_ENV === "production",
  path: "/",
};

const credentials = z.object({
  login: z.string().trim().toLowerCase().min(1).max(100),
  password: z.string().min(1).max(200),
});

/** Checked when the login doesn't exist, so the answer takes as long as for a real one. */
const decoyHash = hashPassword(randomBytes(16).toString("hex"));

const hashToken = (token: string) => createHash("sha256").update(token).digest("hex");

function sessionToken(req: Request): string | undefined {
  const prefix = `${cookieName}=`;
  return req.headers.cookie
    ?.split("; ")
    .find((cookie) => cookie.startsWith(prefix))
    ?.slice(prefix.length);
}

/** Lets only signed-in users through; the user is in `res.locals.user`. */
export const requireUser: RequestHandler = async (req, res, next) => {
  const token = sessionToken(req);
  const session = token
    ? await db.session.findUnique({
        where: { tokenHash: hashToken(token), expiresAt: { gt: new Date() } },
        select: { user: { select: { id: true, login: true, role: true } } },
      })
    : null;
  if (!session) {
    res.status(401).json({ error: "unauthorized" });
    return;
  }
  res.locals.user = session.user;
  next();
};

const loginLimit = rateLimit({
  windowMs: 15 * 60 * 1000,
  limit: 10,
  skipSuccessfulRequests: true,
  keyGenerator: visitorKey,
  standardHeaders: true,
  legacyHeaders: false,
  message: { error: "too_many_attempts" },
});

export const auth = Router();

auth.post("/login", loginLimit, async (req, res) => {
  const input = credentials.safeParse(req.body);
  if (!input.success) {
    res.status(400).json({ error: "invalid_request" });
    return;
  }

  const user = await db.user.findUnique({ where: { login: input.data.login } });
  const matches = await verifyPassword(input.data.password, user?.passwordHash ?? (await decoyHash));
  if (!user || !matches) {
    res.status(401).json({ error: "wrong_credentials" });
    return;
  }

  const token = randomBytes(32).toString("base64url");
  const now = Date.now();
  await db.$transaction([
    db.session.deleteMany({ where: { expiresAt: { lte: new Date(now) } } }),
    db.session.create({
      data: { tokenHash: hashToken(token), userId: user.id, expiresAt: new Date(now + sessionLifetime) },
    }),
  ]);
  res.cookie(cookieName, token, { ...cookieOptions, maxAge: sessionLifetime });
  res.json({ login: user.login, role: user.role });
});

auth.post("/logout", async (req, res) => {
  const token = sessionToken(req);
  if (token) await db.session.deleteMany({ where: { tokenHash: hashToken(token) } });
  res.clearCookie(cookieName, cookieOptions);
  res.status(204).end();
});

auth.get("/me", requireUser, (_req, res) => {
  const { login, role } = res.locals.user;
  res.json({ login, role });
});
