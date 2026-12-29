import { useState } from 'react'
import { Sheet } from '../../components/shared/Sheet'
import { ErrorNote, inputClass } from '../../components/shared/ui'
import { useBudgetStore } from '../../stores/useBudgetStore'
import type { HoldOutcome } from '../../stores/budgetStore'
import type { WishlistHold } from '../../types'
import { errorMessage } from '../../utils/errors'
import { formatMYR } from '../../utils/money'

/** The decision for one item in the vault: buy it, don't, or put the money towards a goal. */
export function HoldDecisionSheet({ hold, expired, onClose }: { hold: WishlistHold; expired: boolean; onClose: () => void }) {
  const goals = useBudgetStore((s) => s.goals)
  const resolveHold = useBudgetStore((s) => s.resolveHold)

  const [goalId, setGoalId] = useState(goals[0]?.id ?? '')
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)

  async function decide(outcome: HoldOutcome) {
    setBusy(true)
    setError(null)
    try {
      await resolveHold(hold.id, outcome)
      onClose()
    } catch (e) {
      setError(errorMessage(e))
      setBusy(false)
    }
  }

  return (
    <Sheet label={hold.itemName} onClose={onClose}>
      <div className="space-y-4">
        <div>
          <p className="text-3xl font-bold">{formatMYR(hold.amount)}</p>
          <p className="text-ink/60">
            {expired ? 'The 24 hours are up. Do you still want it?' : 'Still cooling off. You can decide now or wait.'}
          </p>
        </div>

        <ErrorNote message={error} />

        <button
          type="button"
          disabled={busy}
          onClick={() => void decide({ kind: 'purchased' })}
          className="w-full rounded-full bg-lime py-3 font-bold disabled:opacity-60"
        >
          Buy it
        </button>
        <button
          type="button"
          disabled={busy}
          onClick={() => void decide({ kind: 'skipped' })}
          className="w-full rounded-full border border-ink/20 py-3 font-medium disabled:opacity-60"
        >
          Don&apos;t buy it
        </button>

        <div className="space-y-2 rounded-2xl bg-white p-4">
          <p className="font-medium">Save the money instead</p>
          {goals.length === 0 ? (
            <p className="text-sm text-ink/60">Create a savings goal and you can move the money there.</p>
          ) : (
            <>
              <select
                className={inputClass}
                aria-label="Goal"
                value={goalId}
                onChange={(e) => setGoalId(e.target.value)}
              >
                {goals.map((g) => (
                  <option key={g.id} value={g.id}>
                    {g.name}
                  </option>
                ))}
              </select>
              <button
                type="button"
                disabled={busy || goalId === ''}
                onClick={() => void decide({ kind: 'goal', goalId })}
                className="w-full rounded-full bg-forest py-3 font-bold text-paper disabled:opacity-60"
              >
                Save it to this goal
              </button>
            </>
          )}
        </div>

        <button type="button" onClick={onClose} className="w-full py-2 font-medium text-ink/60">
          Decide later
        </button>
      </div>
    </Sheet>
  )
}
