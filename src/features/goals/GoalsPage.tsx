import { Plus } from 'lucide-react'
import { useMemo, useState } from 'react'
import { ProgressRing } from '../../components/shared/ProgressRing'
import { Card } from '../../components/shared/ui'
import { calculateGoalProgress } from '../../engine/savings'
import { useBudgetStore } from '../../stores/useBudgetStore'
import type { SavingsGoal } from '../../types'
import { formatLongDate } from '../../utils/dates'
import { formatMYR } from '../../utils/money'
import { ContributionForm } from './ContributionForm'
import { GoalForm } from './GoalForm'

export default function GoalsPage() {
  const goals = useBudgetStore((s) => s.goals)
  const contributions = useBudgetStore((s) => s.state?.contributions)
  const available = useBudgetStore((s) => s.snapshot?.availableBalance ?? 0)
  const todayLocal = useBudgetStore((s) => s.todayLocal)

  // `false` is closed, `null` is a new goal, a goal is an edit.
  const [editSheet, setEditSheet] = useState<SavingsGoal | null | false>(false)
  const [saveSheet, setSaveSheet] = useState<SavingsGoal | null>(null)

  const cards = useMemo(
    () =>
      goals.map((goal) => ({
        goal,
        progress: calculateGoalProgress(goal, contributions ?? [], todayLocal),
      })),
    [goals, contributions, todayLocal],
  )
  const savedFor = saveSheet ? (cards.find((c) => c.goal.id === saveSheet.id)?.progress.saved ?? 0) : 0

  return (
    <section className="space-y-5">
      <div className="flex items-start justify-between">
        <div>
          <h1 className="text-3xl font-bold">Savings goals</h1>
          <p className="text-ink/60">Track your progress toward each goal</p>
        </div>
        <button
          type="button"
          onClick={() => setEditSheet(null)}
          className="flex items-center gap-1 rounded-full bg-lime px-4 py-2 font-bold"
        >
          <Plus className="size-4" aria-hidden /> New
        </button>
      </div>

      <p className="text-sm text-ink/60">{formatMYR(available)} available to save</p>

      {cards.length === 0 ? (
        <Card>
          <p className="font-medium">No goals yet.</p>
          <p className="mt-1 text-ink/60">
            Money you save is set aside, so the daily allowance on your home screen does not count it.
          </p>
        </Card>
      ) : (
        cards.map(({ goal, progress: p }) => (
          <Card key={goal.id} className="space-y-4">
            <div className="flex items-center gap-4">
              <ProgressRing percent={p.percent} complete={p.completed}>
                {p.percent}%
              </ProgressRing>
              <div className="min-w-0 flex-1">
                <div className="flex items-start justify-between gap-2">
                  <h2 className="truncate text-lg font-bold">{goal.name}</h2>
                  <button
                    type="button"
                    onClick={() => setEditSheet(goal)}
                    className="shrink-0 text-sm font-medium text-forest"
                    aria-label={`Edit ${goal.name}`}
                  >
                    Edit
                  </button>
                </div>
                <div className="mt-1 flex gap-6 text-sm">
                  <div>
                    <p className="text-ink/60">Saved</p>
                    <p className="font-bold">{formatMYR(p.saved)}</p>
                  </div>
                  <div>
                    <p className="text-ink/60">Goal</p>
                    <p className="font-bold">{formatMYR(goal.targetAmount)}</p>
                  </div>
                </div>
              </div>
            </div>

            <div className="space-y-0.5 text-sm text-ink/60">
              {p.completed ? (
                <p className="font-medium text-forest">Goal reached</p>
              ) : p.estimatedCompletion ? (
                <p>At this pace, done by {formatLongDate(p.estimatedCompletion)}</p>
              ) : p.saved > 0 ? (
                <p>An estimate appears after a week of saving</p>
              ) : (
                <p>Add some savings to start tracking your pace</p>
              )}
              {goal.targetDate && !p.completed && (
                <p className={p.onTrack === false ? 'text-alert' : undefined}>
                  Target {formatLongDate(goal.targetDate)}
                  {p.requiredPerDay !== null && ` · ${formatMYR(p.requiredPerDay)} a day needed`}
                  {p.onTrack === false && ' · behind pace'}
                </p>
              )}
            </div>

            <button
              type="button"
              onClick={() => setSaveSheet(goal)}
              className="w-full rounded-full bg-lime py-3 font-bold"
            >
              {p.completed ? 'Add or withdraw' : 'Add to savings'}
            </button>
          </Card>
        ))
      )}

      {editSheet !== false && (
        <GoalForm key={editSheet?.id ?? 'new'} editing={editSheet} onClose={() => setEditSheet(false)} />
      )}
      {saveSheet && <ContributionForm key={saveSheet.id} goal={saveSheet} saved={savedFor} onClose={() => setSaveSheet(null)} />}
    </section>
  )
}
