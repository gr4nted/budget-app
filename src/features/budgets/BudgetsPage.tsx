import { Plus } from 'lucide-react'
import { useMemo, useState } from 'react'
import { CategoryIcon } from '../../components/shared/CategoryIcon'
import { Card, ProgressBar } from '../../components/shared/ui'
import { calculateBudgetProgress, summariseBudgets, type BudgetProgress } from '../../engine/budgets'
import { useBudgetStore } from '../../stores/useBudgetStore'
import type { Budget } from '../../types'
import { formatShortDate } from '../../utils/dates'
import { formatMYR } from '../../utils/money'
import { BudgetForm } from './BudgetForm'

export const BUDGET_TONE = { ok: 'mantis', warning: 'lime', over: 'alert' } as const

export default function BudgetsPage() {
  const state = useBudgetStore((s) => s.state)
  const budgets = useBudgetStore((s) => s.budgets)
  const todayLocal = useBudgetStore((s) => s.todayLocal)
  // `false` is closed, `null` is a new budget, a Budget is an edit.
  const [sheet, setSheet] = useState<Budget | null | false>(false)

  const cycle = state?.payCycle
  const progress = useMemo(
    () => (state && cycle ? calculateBudgetProgress(budgets, state.transactions, cycle, todayLocal) : []),
    [budgets, state, cycle, todayLocal],
  )
  if (!cycle) return null
  const summary = summariseBudgets(progress)

  return (
    <section className="space-y-5">
      <div className="flex items-start justify-between">
        <div>
          <h1 className="text-3xl font-bold">Budgets</h1>
          <p className="text-ink/60">
            {formatShortDate(cycle.startDate)} to {formatShortDate(cycle.endDate)}
          </p>
        </div>
        <button
          type="button"
          onClick={() => setSheet(null)}
          className="flex items-center gap-1 rounded-full bg-lime px-4 py-2 font-bold"
        >
          <Plus className="size-4" aria-hidden /> New
        </button>
      </div>

      {progress.length > 0 && (
        <div className="rounded-[2rem] bg-ink p-6 text-paper">
          <p className="text-paper/70">Spent of budgeted</p>
          <p className="mt-1 text-4xl font-bold tracking-tight">
            {formatMYR(summary.totalSpent)}
            <span className="ml-2 text-lg font-medium text-paper/50">/ {formatMYR(summary.totalLimit)}</span>
          </p>
          <div className="mt-5">
            <ProgressBar value={summary.percentUsed} tone={summary.percentUsed > 100 ? 'alert' : 'lime'} onDark />
          </div>
          <p className="mt-3 text-sm text-paper/70">
            {summary.overCount > 0
              ? `${summary.overCount} categor${summary.overCount === 1 ? 'y is' : 'ies are'} over budget`
              : `${summary.percentUsed}% used`}
          </p>
        </div>
      )}

      {progress.length === 0 ? (
        <Card>
          <p className="font-medium">No budgets for this cycle yet.</p>
          <p className="mt-1 text-ink/60">
            Set a limit for a category such as Food, and you will see how much of it is used.
          </p>
        </Card>
      ) : (
        <div className="space-y-3">
          {progress.map((p) => (
            <BudgetRow key={p.budget.id} progress={p} onClick={() => setSheet(p.budget)} />
          ))}
        </div>
      )}

      {sheet !== false && <BudgetForm key={sheet?.id ?? 'new'} editing={sheet} onClose={() => setSheet(false)} />}
    </section>
  )
}

function BudgetRow({ progress: p, onClick }: { progress: BudgetProgress; onClick: () => void }) {
  return (
    <button type="button" onClick={onClick} className="block w-full text-left">
      <Card className="flex items-center gap-3 !p-4">
        <CategoryIcon category={p.budget.category} />
        <div className="min-w-0 flex-1 space-y-1.5">
          <div className="flex justify-between gap-2">
            <span className="font-medium">{p.budget.category}</span>
            <span className="font-bold">{formatMYR(p.spent)}</span>
          </div>
          <ProgressBar value={p.percentUsed} tone={BUDGET_TONE[p.status]} />
          <p className={`text-sm ${p.status === 'over' ? 'font-medium text-alert' : 'text-ink/60'}`}>
            {p.status === 'over'
              ? `Over by ${formatMYR(-p.remaining)} of ${formatMYR(p.budget.limit)}`
              : `${formatMYR(p.remaining)} left of ${formatMYR(p.budget.limit)}`}
          </p>
        </div>
      </Card>
    </button>
  )
}
