import { Router } from "express";
import { activityReport } from "./activity.js";
import { countriesReport } from "./countries.js";
import { feedbackReport } from "./feedback.js";
import { filterOptions, filtersSchema, type Filters } from "./filters.js";
import { homeReport } from "./home.js";
import { onboardingReport } from "./onboarding.js";
import { overviewReport } from "./overview.js";
import { paywallReport } from "./paywall.js";
import { peopleReport, peopleSchema } from "./people.js";
import { personReport } from "./person.js";
import { retentionReport } from "./retention.js";
import { subscriptionsReport } from "./subscriptions.js";

export const reports = Router();

reports.get("/filters", async (_req, res) => {
  res.json(await filterOptions());
});

reports.get("/people", async (req, res) => {
  const filters = peopleSchema.safeParse(req.query);
  if (filters.success) res.json(await peopleReport(filters.data));
  else res.status(400).json({ error: "invalid_request" });
});

reports.get("/people/:id", async (req, res) => {
  const person = await personReport(req.params.id);
  if (person) res.json(person);
  else res.status(404).json({ error: "not_found" });
});

const pages: Record<string, (filters: Filters) => Promise<unknown>> = {
  overview: overviewReport,
  activity: activityReport,
  retention: retentionReport,
  countries: countriesReport,
  onboarding: onboardingReport,
  home: homeReport,
  feedback: feedbackReport,
  paywall: paywallReport,
  subscriptions: subscriptionsReport,
};

for (const [name, report] of Object.entries(pages)) {
  reports.get(`/${name}`, async (req, res) => {
    const filters = filtersSchema.safeParse(req.query);
    if (!filters.success) {
      res.status(400).json({ error: "invalid_request" });
      return;
    }
    res.json(await report(filters.data));
  });
}
