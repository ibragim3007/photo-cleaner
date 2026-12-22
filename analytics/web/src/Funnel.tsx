import type { ReactNode } from "react";
import { duration, number, percent, share } from "./format";
import { steps as texts } from "./labels";
import type { FunnelStep } from "./reports";
import { StepPicture } from "./StepPicture";

/** What happened between a step and the next one. */
export interface Passage {
  step: FunnelStep;
  next: number;
  /** Got here and went no further, by any way. */
  lost: number;
}

export function passages(funnel: FunnelStep[]): Passage[] {
  return funnel.slice(0, -1).map((step, index) => {
    const next = funnel[index + 1]?.reached ?? 0;
    return { step, next, lost: step.reached - next - step.bypassed };
  });
}

/** Where people give up and where they get stuck, among the steps one can actually leave on. */
export function weakSpots(ways: Passage[]) {
  const required = ways.filter((way) => !texts[way.step.key]?.stayed);
  return {
    loss: most(required, (way) => share(way.lost, way.step.reached)),
    slow: most(required, (way) => way.step.medianSeconds ?? 0),
  };
}

/** Steps one under another: the screen, how many got there, how long it took, how many left. */
export function Funnel({ funnel, details = {} }: { funnel: FunnelStep[]; details?: Record<string, ReactNode> }) {
  const start = funnel[0]?.reached ?? 0;
  const ways = passages(funnel);
  const { loss: worst, slow: slowest } = weakSpots(ways);

  return (
    <ol className="funnel">
      {funnel.map((step, index) => {
        const way = ways[index];
        const text = texts[step.key];
        return (
          <li key={step.key}>
            <StepPicture step={step.key} />
            <div className="step">
              <header>
                <h3>
                  <span className="step-number">{index + 1}</span> {text?.title ?? step.key}
                </h3>
                {way && way === worst && <span className="flag loss">▼ Самый большой отвал</span>}
                {way && way === slowest && <span className="flag slow">◷ Дольше всего</span>}
                <p>{text?.about}</p>
              </header>
              <div className="step-bar">
                <span className="bar-track">
                  <span className="bar-fill" style={{ width: `${share(step.reached, start) * 100}%` }} />
                </span>
                <strong>{number(step.reached)}</strong>
                <span>{percent(step.reached, start)} от начала</span>
              </div>
              {details[step.key] && <div className="step-details">{details[step.key]}</div>}
            </div>
            {way ? (
              <dl className="step-facts">
                <div>
                  <dt>Пошли дальше</dt>
                  <dd>{percent(way.next, step.reached)}</dd>
                </div>
                <div className={way === worst ? "is-worst" : undefined}>
                  <dt>{text?.stayed ?? "Ушли совсем"}</dt>
                  <dd>
                    {percent(way.lost, step.reached)} <small>{number(way.lost)}</small>
                  </dd>
                </div>
                {step.bypassed > 0 && (
                  <div>
                    <dt>Обошли следующий шаг</dt>
                    <dd>
                      {percent(step.bypassed, step.reached)} <small>{number(step.bypassed)}</small>
                    </dd>
                  </div>
                )}
                {step.returned > 0 && (
                  <div>
                    <dt>Выходили и вернулись</dt>
                    <dd>
                      {percent(step.returned, step.reached)} <small>{number(step.returned)}</small>
                    </dd>
                  </div>
                )}
                <div className={way === slowest ? "is-slowest" : undefined}>
                  <dt>Обычно проводят</dt>
                  <dd>{duration(step.medianSeconds)}</dd>
                </div>
                <div>
                  <dt>Каждый десятый дольше</dt>
                  <dd>{duration(step.p90Seconds)}</dd>
                </div>
              </dl>
            ) : (
              <p className="step-end">Последний шаг: сюда попали только те, кто прошёл все шаги выше по порядку.</p>
            )}
          </li>
        );
      })}
    </ol>
  );
}

export function most<T>(items: T[], value: (item: T) => number): T | undefined {
  let best: T | undefined;
  for (const item of items) if (value(item) > (best ? value(best) : 0)) best = item;
  return best;
}
