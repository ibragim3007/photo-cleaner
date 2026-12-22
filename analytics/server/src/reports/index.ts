import { Router } from "express";
import { filterOptions, filtersSchema, type Filters } from "./filters.js";
import { homeReport } from "./home.js";
import { onboardingReport } from "./onboarding.js";
import { paywallReport } from "./paywall.js";
import { personReport } from "./person.js";
import { subscriptionsReport } from "./subscriptions.js";

export const reports = Router();

reports.get("/filters", async (_req, res) => {
  res.json(await filterOptions());
});

reports.get("/people/:id", async (req, res) => {
  const person = await personReport(req.params.id);
  if (person) res.json(person);
  else res.status(404).json({ error: "not_found" });
});

const pages: Record<string, (filters: Filters) => Promise<unknown>> = {
  onboarding: onboardingReport,
  home: homeReport,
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
