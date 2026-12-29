import { useState, type FormEvent } from 'react'
import { makeBudgetId } from '../../engine/budgets'
import { Sheet } from '../../components/shared/Sheet'
import { ErrorNote, Field, inputClass } from '../../components/shared/ui'
import { useBudgetStore } from '../../stores/useBudgetStore'
import type { Budget } from '../../types'
import { budgetSchema } from '../../types/schemas'
import { EXPENSE_CATEGORIES } from '../../utils/categories'
import { errorMessage } from '../../utils/errors'
import { parseRinggitToSen, senToInputValue } from '../../utils/money'

/** `editing` is a budget to change; null means adding a new one. */
export function BudgetForm({ editing, onClose }: { editing: Budget | null; onClose: () => void }) {
  const cycle = useBudgetStore((s) => s.state?.payCycle)
  const budgets = useBudgetStore((s) => s.budgets)
  const saveBudget = useBudgetStore((s) => s.saveBudget)
  const deleteBudget = useBudgetStore((s) => s.deleteBudget)

  const taken = new Set(budgets.filter((b) => b.payCycleId === cycle?.id).map((b) => b.category))
  const available = EXPENSE_CATEGORIES.filter((c) => !taken.has(c))

  const [category, setCategory] = useState<string>(editing?.category ?? available[0] ?? '')
  const [limit, setLimit] = useState(editing ? senToInputValue(editing.limit) : '')
  const [error, setError] = useState<string | null>(null)
  const [saving, setSaving] = useState(false)

  async function submit(event: FormEvent) {
    event.preventDefault()
    if (!cycle) return
    const sen = parseRinggitToSen(limit)
    if (sen === null || sen === 0) {
      setError('Enter a limit greater than zero, for example 300')
      return
    }
    const parsed = budgetSchema.safeParse({
      id: makeBudgetId(cycle.id, category),
      category,
      limit: sen,
      payCycleId: cycle.id,
    })
    if (!parsed.success) {
      setError(parsed.error.issues[0].message)
      return
    }
    setSaving(true)
    setError(null)
    try {
      await saveBudget(parsed.data)
      onClose()
    } catch (e) {
      setError(errorMessage(e))
      setSaving(false)
    }
  }

  async function remove() {
    if (!editing || !window.confirm(`Remove the ${editing.category} budget?`)) return
    try {
      await deleteBudget(editing.id)
      onClose()
    } catch (e) {
      setError(errorMessage(e))
    }
  }

  return (
    <Sheet label={editing ? `${editing.category} budget` : 'New budget'} onClose={onClose}>
      <form onSubmit={submit} className="space-y-4">
        {editing ? null : available.length === 0 ? (
          <p className="text-ink/60">Every category already has a budget this cycle.</p>
        ) : (
          <Field label="Category">
            <select className={inputClass} value={category} onChange={(e) => setCategory(e.target.value)}>
              {available.map((c) => (
                <option key={c}>{c}</option>
              ))}
            </select>
          </Field>
        )}

        <Field label="Limit for this cycle (RM)">
          <input
            className={inputClass}
            inputMode="decimal"
            placeholder="0.00"
            autoFocus
            value={limit}
            onChange={(e) => setLimit(e.target.value)}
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
          <button
            type="submit"
            disabled={saving || (!editing && available.length === 0)}
            className="flex-1 rounded-full bg-lime py-3 font-bold disabled:opacity-60"
          >
            {saving ? 'Saving...' : 'Save'}
          </button>
        </div>
      </form>
    </Sheet>
  )
}
