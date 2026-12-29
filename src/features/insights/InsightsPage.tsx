import { useMemo } from 'react'
import { Card, SectionTitle } from '../../components/shared/ui'
import { generateInsights, weeklyComparison } from '../../engine/insights'
import { useBudgetStore } from '../../stores/useBudgetStore'
import { formatMYR } from '../../utils/money'
import { InsightCard } from './InsightCard'

export default function InsightsPage() {
  const state = useBudgetStore((s) => s.state)
  const snapshot = useBudgetStore((s) => s.snapshot)
  const forecast = useBudgetStore((s) => s.forecast)
  const budgets = useBudgetStore((s) => s.budgets)
  const goals = useBudgetStore((s) => s.goals)
  const todayLocal = useBudgetStore((s) => s.todayLocal)

  const insights = useMemo(
    () => (state && snapshot && forecast ? generateInsights({ state, snapshot, forecast, budgets, goals, todayLocal }) : []),
    [state, snapshot, forecast, budgets, goals, todayLocal],
  )
  const week = useMemo(() => weeklyComparison(state?.transactions ?? [], todayLocal), [state, todayLocal])

  if (!state || !snapshot) return null

  return (
    <section className="space-y-6">
      <div>
        <h1 className="text-3xl font-bold">Insights</h1>
        <p className="text-ink/60">What your recent spending is telling you</p>
      </div>

      {insights.length === 0 ? (
        <Card>
          <p className="font-medium">Nothing to flag right now.</p>
          <p className="mt-1 text-ink/60">
            Insights appear as you log spending. Week-on-week comparisons need two weeks of history.
          </p>
        </Card>
      ) : (
        <div className="space-y-3">
          {insights.map((i) => (
            <InsightCard key={i.id} insight={i} />
          ))}
        </div>
      )}

      <div>
        <SectionTitle title="Week on week" />
        <p className="mb-3 text-sm text-ink/60">
          The last 7 days before today, against the 7 before that. Bill payments are left out.
        </p>
        {!week.hasTwoWeeks ? (
          <p className="text-ink/60">Available once you have two weeks of history.</p>
        ) : week.categories.length === 0 ? (
          <p className="text-ink/60">No spending in either week.</p>
        ) : (
          <Card className="!p-0">
            <div className="grid grid-cols-[1fr_5.5rem_5.5rem] gap-x-2 px-5 py-3 text-sm text-ink/60">
              <span />
              <span className="text-right">Last 7 days</span>
              <span className="text-right">Before</span>
            </div>
            <div className="divide-y divide-ink/10">
              {week.categories.map((c) => (
                <div key={c.category} className="grid grid-cols-[1fr_5.5rem_5.5rem] gap-x-2 px-5 py-3">
                  <span className="font-medium">{c.category}</span>
                  <span className="text-right font-bold">{formatMYR(c.thisWeek)}</span>
                  <span className="text-right text-ink/60">{formatMYR(c.lastWeek)}</span>
                </div>
              ))}
              <div className="grid grid-cols-[1fr_5.5rem_5.5rem] gap-x-2 px-5 py-3 font-bold">
                <span>Total</span>
                <span className="text-right">{formatMYR(week.thisWeek)}</span>
                <span className="text-right text-ink/60">{formatMYR(week.lastWeek)}</span>
              </div>
            </div>
          </Card>
        )}
      </div>
    </section>
  )
}
