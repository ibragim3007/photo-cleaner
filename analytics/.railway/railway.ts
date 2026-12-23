import { defineRailway, project, service } from "railway/iac";

/** One service: the API, which also serves the built dashboard. Applied with `railway config apply`. */
export default defineRailway(() => {
  const dashboard = service("dashboard", {
    build: "npm run build",
    preDeploy: "npm run db:deploy -w server",
    start: "npm start -w server",
    healthcheck: "/api/health",
    healthcheckTimeout: 60,
    // Next to the database, which is in Frankfurt.
    replicas: { "europe-west4-drams3a": 1 },
  });

  return project("cleanme-analytics", {
    // Secrets are set on Railway and never come here.
    variables: { managed: false },
    resources: [dashboard],
  });
});
