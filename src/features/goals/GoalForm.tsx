import { useState, type FormEvent } from 'react'
import { Sheet } from '../../components/shared/Sheet'
import { ErrorNote, Field, inputClass } from '../../components/shared/ui'
import { useBudgetStore } from '../../stores/useBudgetStore'
import type { SavingsGoal } from '../../types'
import { savingsGoalSchema } from '../../types/schemas'
import { errorMessage } from '../../utils/errors'
import { parseRinggitToSen, senToInputValue } from '../../utils/money'

export function GoalForm({ editing, onClose }: { editing: SavingsGoal | null; onClose: () => void }) {
  const todayLocal = useBudgetStore((s) => s.todayLocal)
  const nowIso = useBudgetStore((s) => s.nowIso)
  const saveGoal = useBudgetStore((s) => s.saveGoal)
  const deleteGoal = useBudgetStore((s) => s.deleteGoal)

  const [name, setName] = useState(editing?.name ?? '')
  const [target, setTarget] = useState(editing ? senToInputValue(editing.targetAmount) : '')
  const [targetDate, setTargetDate] = useState(editing?.targetDate ?? '')
  const [error, setError] = useState<string | null>(null)
  const [saving, setSaving] = useState(false)

  async function submit(event: FormEvent) {
    event.preventDefault()
    const sen = parseRinggitToSen(target)
    if (sen === null || sen === 0) {
      setError('Enter a target greater than zero, for example 3500')
      return
    }
    const parsed = savingsGoalSchema.safeParse({
      id: editing?.id ?? crypto.randomUUID(),
      name: name.trim(),
      targetAmount: sen,
      ...(targetDate ? { targetDate } : {}),
      createdAt: editing?.createdAt ?? nowIso,
    })
    if (!parsed.success) {
      setError(parsed.error.issues[0].message)
      return
    }
    setSaving(true)
    setError(null)
    try {
      await saveGoal(parsed.data)
      onClose()
    } catch (e) {
      setError(errorMessage(e))
      setSaving(false)
    }
  }

  async function remove() {
    if (
      !editing ||
      !window.confirm(`Delete "${editing.name}"? Anything saved in it goes back to your available balance.`)
    ) {
      return
    }
    try {
      await deleteGoal(editing.id)
      onClose()
    } catch (e) {
      setError(errorMessage(e))
    }
  }

  return (
    <Sheet label={editing ? 'Edit goal' : 'New savings goal'} onClose={onClose}>
      <form onSubmit={submit} className="space-y-4">
        <Field label="What are you saving for?">
          <input
            className={inputClass}
            placeholder="Laptop, trip, emergency fund"
            autoFocus
            value={name}
            onChange={(e) => setName(e.target.value)}
          />
        </Field>
        <Field label="Target (RM)">
          <input
            className={inputClass}
            inputMode="decimal"
            placeholder="0.00"
            value={target}
            onChange={(e) => setTarget(e.target.value)}
          />
        </Field>
        <Field label="Target date (optional)" hint="Adds a daily amount to aim for.">
          <input
            type="date"
            min={todayLocal}
            className={inputClass}
            value={targetDate}
            onChange={(e) => setTargetDate(e.target.value)}
          />
        </Field>

        <ErrorNote message={error} />

        <div className="flex gap-3">
          {editing && (
            <button
              type="button"
              onClick={() => void remove()}
              className="rounded-full border border-alert px-5 py-3 font-medium text-alert"
            >
              Delete
            </button>
          )}
          <button type="button" onClick={onClose} className="rounded-full border border-ink/20 px-5 py-3 font-medium">
            Cancel
          </button>
          <button type="submit" disabled={saving} className="flex-1 rounded-full bg-lime py-3 font-bold disabled:opacity-60">
            {saving ? 'Saving...' : 'Save'}
          </button>
        </div>
      </form>
    </Sheet>
  )
}
