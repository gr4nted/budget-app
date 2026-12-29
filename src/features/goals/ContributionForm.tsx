import { useState, type FormEvent } from 'react'
import { Sheet } from '../../components/shared/Sheet'
import { ErrorNote, Field, inputClass } from '../../components/shared/ui'
import { useBudgetStore } from '../../stores/useBudgetStore'
import type { SavingsGoal } from '../../types'
import { errorMessage } from '../../utils/errors'
import { formatMYR, parseRinggitToSen } from '../../utils/money'

export function ContributionForm({
  goal,
  saved,
  onClose,
}: {
  goal: SavingsGoal
  saved: number
  onClose: () => void
}) {
  const available = useBudgetStore((s) => s.snapshot?.availableBalance ?? 0)
  const addContribution = useBudgetStore((s) => s.addContribution)

  const [mode, setMode] = useState<'add' | 'withdraw'>('add')
  const [amount, setAmount] = useState('')
  const [error, setError] = useState<string | null>(null)
  const [saving, setSaving] = useState(false)

  async function submit(event: FormEvent) {
    event.preventDefault()
    const sen = parseRinggitToSen(amount)
    if (sen === null || sen === 0) {
      setError('Enter an amount greater than zero, for example 50')
      return
    }
    setSaving(true)
    setError(null)
    try {
      await addContribution(goal.id, mode === 'add' ? sen : -sen)
      onClose()
    } catch (e) {
      setError(errorMessage(e))
      setSaving(false)
    }
  }

  return (
    <Sheet label={goal.name} onClose={onClose}>
      <form onSubmit={submit} className="space-y-4">
        <div className="grid grid-cols-2 gap-1 rounded-full bg-ink/8 p-1" role="group" aria-label="Action">
          {(['add', 'withdraw'] as const).map((m) => (
            <button
              key={m}
              type="button"
              aria-pressed={mode === m}
              onClick={() => setMode(m)}
              className={`rounded-full py-2 text-sm font-medium ${mode === m ? 'bg-ink text-paper' : ''}`}
            >
              {m === 'add' ? 'Add to savings' : 'Withdraw'}
            </button>
          ))}
        </div>

        <Field
          label="Amount (RM)"
          hint={
            mode === 'add'
              ? `${formatMYR(available)} available to save`
              : `${formatMYR(saved)} saved in this goal`
          }
        >
          <input
            className={inputClass}
            inputMode="decimal"
            placeholder="0.00"
            autoFocus
            value={amount}
            onChange={(e) => setAmount(e.target.value)}
          />
        </Field>

        <ErrorNote message={error} />

        <div className="flex gap-3">
          <button type="button" onClick={onClose} className="rounded-full border border-ink/20 px-5 py-3 font-medium">
            Cancel
          </button>
          <button type="submit" disabled={saving} className="flex-1 rounded-full bg-lime py-3 font-bold disabled:opacity-60">
            {saving ? 'Saving...' : mode === 'add' ? 'Add' : 'Withdraw'}
          </button>
        </div>
      </form>
    </Sheet>
  )
}
