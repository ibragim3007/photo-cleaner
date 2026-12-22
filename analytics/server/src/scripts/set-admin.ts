// Creates an admin, or gives an existing one a new password and signs them out everywhere.
// npm run user:admin -w server -- <login>
import { createInterface } from "node:readline/promises";
import { Writable } from "node:stream";
import { db } from "../db.js";
import { hashPassword } from "../password.js";

const minPasswordLength = 12;

async function askPassword(): Promise<string> {
  process.stdout.write("Password: ");
  const silent = new Writable({ write: (_chunk, _encoding, done) => done() });
  const input = createInterface({ input: process.stdin, output: silent, terminal: process.stdin.isTTY });
  const password = await input.question("");
  input.close();
  process.stdout.write("\n");
  return password;
}

const login = process.argv[2]?.trim().toLowerCase();
if (!login) {
  console.error("Usage: npm run user:admin -w server -- <login>");
  process.exit(1);
}

const password = await askPassword();
if (password.length < minPasswordLength) {
  console.error(`The password needs at least ${minPasswordLength} characters.`);
  process.exit(1);
}

const passwordHash = await hashPassword(password);
await db.user.upsert({
  where: { login },
  create: { login, passwordHash, role: "ADMIN" },
  update: { passwordHash, role: "ADMIN", sessions: { deleteMany: {} } },
});
await db.$disconnect();
console.log(`Admin "${login}" is ready.`);
