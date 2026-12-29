import { useMemo, useState } from 'react'
import { Card, SectionTitle } from '../../components/shared/ui'
import { spendingByCategory } from '../../engine/categoryBreakdown'
import { useBudgetStore } from '../../stores/useBudgetStore'
import { daysBetween, formatShortDate } from '../../utils/dates'
import { formatMYR } from '../../utils/money'
import { EditCycleForm, NewCycleForm } from './CycleForms'

export default function CyclePage() {
  const state = useBudgetStore((s) => s.state)
  const snapshot = useBudgetStore((s) => s.snapshot)
  const cycles = useBudgetStore((s) => s.cycles)
  const todayLocal = useBudgetStore((s) => s.todayLocal)
  const [sheet, setSheet] = useState<'new' | 'edit' | null>(null)

  const upcoming = state ? cycles.filter((c) => c.startDate > state.payCycle.startDate) : []
  const past = useMemo(() => {
    if (!state) return []
    return cycles
      .filter((c) => c.startDate < state.payCycle.startDate)
      .map((c) => ({
        cycle: c,
        spent: spendingByCategory(state.transactions, c, todayLocal).reduce((sum, row) => sum + row.total, 0),
      }))
      .reverse()
  }, [cycles, state, todayLocal])

  if (!state || !snapshot) return null
  const cycle = state.payCycle
  const ended = todayLocal > cycle.endDate

  return (
    <section className="space-y-6">
      <h1 className="text-3xl font-bold">Pay cycle</h1>

      <Card className="space-y-4">
        <div>
          <p className="text-sm text-ink/60">{ended ? 'Ended' : 'Current cycle'}</p>
          <p className="text-xl font-bold">
            {formatShortDate(cycle.startDate)} – {formatShortDate(cycle.endDate)}
          </p>
        </div>
        {ended ? (
          <p className="rounded-2xl bg-lime px-4 py-3 text-sm font-medium">
            This cycle has ended. Start a new one to get a fresh daily allowance.
          </p>
        ) : (
          <div className="grid grid-cols-2 gap-3 text-sm">
            <div>
              <p className="text-ink/60">Days left</p>
              <p className="text-lg font-bold">{snapshot.remainingDays}</p>
            </div>
            <div>
              <p className="text-ink/60">Daily allowance</p>
              <p className="text-lg font-bold">{formatMYR(snapshot.dailyAllowance)}</p>
            </div>
          </div>
        )}
        {cycle.income > 0 && <p className="text-sm text-ink/60">Expected income {formatMYR(cycle.income)}</p>}
        <div className="flex gap-3">
          <button type="button" onClick={() => setSheet('new')} className="flex-1 rounded-full bg-lime py-3 font-bold">
            Start new cycle
          </button>
          <button type="button" onClick={() => setSheet('edit')} className="rounded-full border border-ink/20 px-5 py-3 font-medium">
            Edit
          </button>
        </div>
      </Card>

      <p className="text-sm text-ink/60">
        Your balance carries over between cycles. A new cycle only changes how many days it is spread across.
      </p>

      {upcoming.length > 0 && (
        <div>
          <SectionTitle title="Next cycle" />
          <Card className="divide-y divide-ink/10 !py-2">
            {upcoming.map((c) => (
              <div key={c.id} className="flex items-center justify-between py-3">
                <div>
                  <p className="font-medium">
                    {formatShortDate(c.startDate)} – {formatShortDate(c.endDate)}
                  </p>
                  <p className="text-sm text-ink/60">
                    Starts in {daysBetween(todayLocal, c.startDate)} day{daysBetween(todayLocal, c.startDate) === 1 ? '' : 's'}
                    {c.income > 0 && ` · Income ${formatMYR(c.income)}`}
                  </p>
                </div>
              </div>
            ))}
          </Card>
        </div>
      )}

      {past.length > 0 && (
        <div>
          <SectionTitle title="Earlier cycles" />
          <Card className="divide-y divide-ink/10 !py-2">
            {past.map(({ cycle: c, spent }) => (
              <div key={c.id} className="flex items-center justify-between py-3">
                <div>
                  <p className="font-medium">
                    {formatShortDate(c.startDate)} – {formatShortDate(c.endDate)}
                  </p>
                  {c.income > 0 && <p className="text-sm text-ink/60">Income {formatMYR(c.income)}</p>}
                </div>
                <div className="text-right">
                  <p className="font-bold">{formatMYR(spent)}</p>
                  <p className="text-sm text-ink/60">spent</p>
                </div>
              </div>
            ))}
          </Card>
        </div>
      )}

      {sheet === 'new' && <NewCycleForm onClose={() => setSheet(null)} />}
      {sheet === 'edit' && <EditCycleForm onClose={() => setSheet(null)} />}
    </section>
  )
}
