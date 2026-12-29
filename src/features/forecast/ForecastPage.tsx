import { useMemo } from "react";
import { Card } from "../../components/shared/ui";
import {
  projectForecasts,
  type MethodForecast,
  type SpendingTrend,
} from "../../engine/forecastMethods";
import { useBudgetStore } from "../../stores/useBudgetStore";
import { formatShortDate } from "../../utils/dates";
import { formatMYR } from "../../utils/money";

function trendSentence(trend: SpendingTrend, perWeek: number): string {
  if (trend === "steady") return "Your daily spending has been steady lately.";
  return `Your daily spending is ${trend === "rising" ? "rising" : "falling"} by about ${formatMYR(Math.abs(perWeek))} a week.`;
}

function MethodCard({ m }: { m: MethodForecast }) {
  const short = m.projectedEndAvailable < 0;
  return (
    <Card>
      <div className="flex items-start justify-between gap-3">
        <div>
          <h2 className="font-bold">{m.label}</h2>
          <p className="text-sm text-ink/60">{m.description}</p>
        </div>
        <span
          className={`shrink-0 rounded-full px-3 py-1 text-sm font-medium ${
            m.onTrack ? "bg-mantis/30 text-forest" : "bg-alert/10 text-alert"
          }`}
        >
          {m.onTrack ? "On track" : "Short"}
        </span>
      </div>
      <p className="mt-3 text-sm text-ink/60">
        About {formatMYR(m.dailyEstimate)} a day
      </p>
      <p className={`text-2xl font-bold ${short ? "text-alert" : ""}`}>
        {short
          ? `Short by ${formatMYR(-m.projectedEndAvailable)}`
          : formatMYR(m.projectedEndAvailable)}
      </p>
      <p className="text-sm text-ink/60">
        {short ? "by the end of the cycle" : "left at the end of the cycle"}
        {m.runsOutOn
          ? ` · runs out around ${formatShortDate(m.runsOutOn)}`
          : ""}
      </p>
    </Card>
  );
}

export default function ForecastPage() {
  const state = useBudgetStore((s) => s.state);
  const snapshot = useBudgetStore((s) => s.snapshot);
  const todayLocal = useBudgetStore((s) => s.todayLocal);

  const set = useMemo(
    () =>
      state && snapshot
        ? projectForecasts(state.transactions, snapshot, todayLocal)
        : null,
    [state, snapshot, todayLocal],
  );

  if (!state || !snapshot || !set) return null;

  const ends = set.methods.map((m) => m.projectedEndAvailable);
  const low = Math.min(...ends);
  const high = Math.max(...ends);

  return (
    <section className="space-y-5">
      <div>
        <h1 className="text-3xl font-bold">Forecast</h1>
        <p className="text-ink/60">
          Where you could end up by {formatShortDate(state.payCycle.endDate)}
        </p>
      </div>

      {set.methods.length === 0 ? (
        <Card>
          <p className="font-medium">Not enough history yet.</p>
          <p className="mt-1 text-ink/60">
            Forecasts start once you have spending from at least one earlier
            day. Log a few days and come back.
          </p>
        </Card>
      ) : (
        <>
          <Card className="!bg-ink text-paper">
            <p className="text-sm text-paper/70">Likely end of cycle</p>
            <p
              className={`mt-1 text-3xl font-bold ${low < 0 ? "text-paper" : "text-lime"}`}
            >
              {low === high
                ? formatMYR(low)
                : `${formatMYR(low)} to ${formatMYR(high)}`}
            </p>
            <p className="mt-1 text-sm text-paper/70">
              Available money left, across {set.methods.length} ways of
              estimating. Based on {set.historyDays} day
              {set.historyDays === 1 ? "" : "s"} of history.
            </p>
          </Card>

          {set.trend && set.trendPerWeek !== null && (
            <p className="px-1 text-ink/80">
              {trendSentence(set.trend, set.trendPerWeek)}
            </p>
          )}

          <div className="space-y-3">
            {set.methods.map((m) => (
              <MethodCard key={m.id} m={m} />
            ))}
          </div>

          <p className="px-1 text-sm text-ink/60">
            Estimates use whole days before today and leave out bill payments,
            which are already set aside. They are guides, not promises. A big
            purchase or an unusual week will change them.
          </p>
        </>
      )}
    </section>
  );
}
