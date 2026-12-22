import { app } from "./app.js";
import { db } from "./db.js";
import { env } from "./env.js";

const server = app.listen(env.PORT, (error) => {
  if (error) throw error;
  console.log(`API: http://localhost:${env.PORT}`);
});

for (const signal of ["SIGINT", "SIGTERM"] as const) {
  process.once(signal, () => {
    server.close(async () => {
      await db.$disconnect();
      process.exit(0);
    });
    server.closeIdleConnections();
  });
}
