import { useState, type FormEvent } from 'react'
import { Sheet } from '../../components/shared/Sheet'
import { ErrorNote, Field, inputClass } from '../../components/shared/ui'
import { useBudgetStore } from '../../stores/useBudgetStore'
import type { Commitment, Frequency, RecurringCommitment } from '../../types'
import { commitmentSchema, recurringCommitmentSchema } from '../../types/schemas'
import { EXPENSE_CATEGORIES } from '../../utils/categories'
import { errorMessage } from '../../utils/errors'
import { parseRinggitToSen, senToInputValue } from '../../utils/money'

export type BillEdit =
  | { kind: 'recurring'; item: RecurringCommitment }
  | { kind: 'oneoff'; item: Commitment }

export const FREQUENCY_LABEL: Record<Frequency, string> = {
  weekly: 'Every week',
  fortnightly: 'Every 2 weeks',
  monthly: 'Every month',
  yearly: 'Every year',
}

type Repeat = 'once' | Frequency

/** `editing` null means a new bill. Each bill is either a one-off or a repeating template. */
export function CommitmentForm({ editing, onClose }: { editing: BillEdit | null; onClose: () => void }) {
  const todayLocal = useBudgetStore((s) => s.todayLocal)
  const nowIso = useBudgetStore((s) => s.nowIso)
  const saveCommitment = useBudgetStore((s) => s.saveCommitment)
  const deleteCommitment = useBudgetStore((s) => s.deleteCommitment)
  const saveRecurring = useBudgetStore((s) => s.saveRecurring)
  const deleteRecurring = useBudgetStore((s) => s.deleteRecurring)

  const isRecurring = editing?.kind === 'recurring'
  const isOneOff = editing?.kind === 'oneoff'

  const [name, setName] = useState(editing?.item.name ?? '')
  const [amount, setAmount] = useState(editing ? senToInputValue(editing.item.amount) : '')
  const [category, setCategory] = useState<string>(editing?.item.category ?? 'Bills')
  const [date, setDate] = useState(
    editing?.kind === 'recurring' ? editing.item.startDate : editing?.kind === 'oneoff' ? editing.item.dueDate : todayLocal,
  )
  const [repeat, setRepeat] = useState<Repeat>(editing?.kind === 'recurring' ? editing.item.frequency : 'monthly')
  const [active, setActive] = useState(editing?.kind === 'recurring' ? editing.item.active : true)
  const [error, setError] = useState<string | null>(null)
  const [saving, setSaving] = useState(false)

  // A bill's type is fixed once it exists: a one-off stays a one-off, a template stays repeating.
  const canChooseRepeat = editing === null || isRecurring
  const options: Repeat[] = isRecurring
    ? ['weekly', 'fortnightly', 'monthly', 'yearly']
    : ['once', 'weekly', 'fortnightly', 'monthly', 'yearly']
  const effectiveRepeat: Repeat = isOneOff ? 'once' : repeat

  async function submit(event: FormEvent) {
    event.preventDefault()
    const sen = parseRinggitToSen(amount)
    if (sen === null || sen === 0) {
      setError('Enter an amount greater than zero, for example 1200')
      return
    }

    setSaving(true)
    setError(null)
    try {
      if (effectiveRepeat === 'once') {
        const parsed = commitmentSchema.safeParse({
          ...(isOneOff ? editing.item : {}),
          id: isOneOff ? editing.item.id : crypto.randomUUID(),
          name: name.trim(),
          amount: sen,
          dueDate: date,
          category,
          status: 'upcoming',
        })
        if (!parsed.success) throw new Error(parsed.error.issues[0].message)
        await saveCommitment(parsed.data)
      } else {
        const parsed = recurringCommitmentSchema.safeParse({
          id: isRecurring ? editing.item.id : crypto.randomUUID(),
          name: name.trim(),
          amount: sen,
          category,
          frequency: effectiveRepeat,
          startDate: date,
          active,
          createdAt: isRecurring ? editing.item.createdAt : nowIso,
        })
        if (!parsed.success) throw new Error(parsed.error.issues[0].message)
        await saveRecurring(parsed.data)
      }
      onClose()
    } catch (e) {
      setError(errorMessage(e))
      setSaving(false)
    }
  }

  async function remove() {
    if (!editing) return
    const message = isRecurring
      ? `Delete "${editing.item.name}"? Its unpaid bills are removed. Bills you already paid stay in Activity.`
      : `Delete "${editing.item.name}"?`
    if (!window.confirm(message)) return
    try {
      if (editing.kind === 'recurring') await deleteRecurring(editing.item.id)
      else await deleteCommitment(editing.item.id)
      onClose()
    } catch (e) {
      setError(errorMessage(e))
    }
  }

  const title = editing ? `Edit ${editing.item.name}` : 'New bill'

  return (
    <Sheet label={title} onClose={onClose}>
      <form onSubmit={submit} className="space-y-4">
        <Field label="Name">
          <input
            className={inputClass}
            placeholder="Rent, phone plan, Netflix"
            autoFocus
            value={name}
            onChange={(e) => setName(e.target.value)}
          />
        </Field>

        <div className="grid grid-cols-2 gap-3">
          <Field label="Amount (RM)">
            <input
              className={inputClass}
              inputMode="decimal"
              placeholder="0.00"
              value={amount}
              onChange={(e) => setAmount(e.target.value)}
            />
          </Field>
          <Field label="Category">
            <select className={inputClass} value={category} onChange={(e) => setCategory(e.target.value)}>
              {EXPENSE_CATEGORIES.map((c) => (
                <option key={c}>{c}</option>
              ))}
            </select>
          </Field>
        </div>

        {canChooseRepeat && (
          <Field label="Repeats">
            <select className={inputClass} value={repeat} onChange={(e) => setRepeat(e.target.value as Repeat)}>
              {options.map((o) => (
                <option key={o} value={o}>
                  {o === 'once' ? 'Does not repeat' : FREQUENCY_LABEL[o]}
                </option>
              ))}
            </select>
          </Field>
        )}

        <Field
          label={effectiveRepeat === 'once' ? 'Due date' : 'First due date'}
          hint={effectiveRepeat === 'once' ? undefined : 'Later due dates are counted from this one.'}
        >
          <input type="date" className={inputClass} value={date} onChange={(e) => setDate(e.target.value)} />
        </Field>

        {isRecurring && (
          <label className="flex items-center gap-3">
            <input
              type="checkbox"
              className="size-5 accent-forest"
              checked={active}
              onChange={(e) => setActive(e.target.checked)}
            />
            <span>
              <span className="font-medium">Active</span>
              <span className="block text-sm text-ink/60">Untick to pause. Unpaid bills are removed until you resume.</span>
            </span>
          </label>
        )}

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
