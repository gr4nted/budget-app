import { useState, type FormEvent } from 'react'
import { Sheet } from '../../components/shared/Sheet'
import { ErrorNote, Field, inputClass } from '../../components/shared/ui'
import { presetEndDate, suggestNextCycle, type CyclePreset } from '../../engine/cycles'
import { useBudgetStore } from '../../stores/useBudgetStore'
import { addDays, daysBetween, formatLongDate } from '../../utils/dates'
import { errorMessage } from '../../utils/errors'
import { parseRinggitToSen, senToInputValue } from '../../utils/money'

const PRESETS: { value: CyclePreset; label: string }[] = [
  { value: 'weekly', label: 'Weekly' },
  { value: 'fortnightly', label: '2 weeks' },
  { value: 'monthly', label: 'Monthly' },
  { value: 'custom', label: 'Custom' },
]

export function NewCycleForm({ onClose }: { onClose: () => void }) {
  const current = useBudgetStore((s) => s.state?.payCycle)
  const budgets = useBudgetStore((s) => s.budgets)
  const startCycle = useBudgetStore((s) => s.startCycle)

  const suggestion = current ? suggestNextCycle(current) : null
  const hasBudgets = budgets.some((b) => b.payCycleId === current?.id)

  const [preset, setPreset] = useState<CyclePreset>('custom')
  const [start, setStart] = useState(suggestion?.startDate ?? '')
  const [end, setEnd] = useState(suggestion?.endDate ?? '')
  const [income, setIncome] = useState('')
  const [copy, setCopy] = useState(hasBudgets)
  const [error, setError] = useState<string | null>(null)
  const [saving, setSaving] = useState(false)

  function choosePreset(next: CyclePreset) {
    setPreset(next)
    const computed = start ? presetEndDate(start, next) : null
    if (computed) setEnd(computed)
  }

  function changeStart(value: string) {
    setStart(value)
    const computed = value ? presetEndDate(value, preset) : null
    if (computed) setEnd(computed)
  }

  const valid = start !== '' && end !== '' && end >= start
  const length = valid ? daysBetween(start, end) + 1 : null
  const overlaps = current !== undefined && valid && start <= current.endDate && start > current.startDate

  async function submit(event: FormEvent) {
    event.preventDefault()
    let sen = 0
    if (income.trim() !== '') {
      const parsed = parseRinggitToSen(income)
      if (parsed === null) {
        setError('Enter the allowance as an amount, for example 800, or leave it empty')
        return
      }
      sen = parsed
    }
    setSaving(true)
    setError(null)
    try {
      await startCycle({ startDate: start, endDate: end, income: sen, copyBudgets: copy })
      onClose()
    } catch (e) {
      setError(errorMessage(e))
      setSaving(false)
    }
  }

  return (
    <Sheet label="Start a new cycle" onClose={onClose}>
      <form onSubmit={submit} className="space-y-4">
        <div className="grid grid-cols-4 gap-1 rounded-full bg-ink/8 p-1" role="group" aria-label="Length">
          {PRESETS.map((p) => (
            <button
              key={p.value}
              type="button"
              aria-pressed={preset === p.value}
              onClick={() => choosePreset(p.value)}
              className={`rounded-full py-2 text-sm font-medium ${preset === p.value ? 'bg-ink text-paper' : ''}`}
            >
              {p.label}
            </button>
          ))}
        </div>

        <div className="grid grid-cols-2 gap-3">
          <Field label="Starts">
            <input type="date" className={inputClass} value={start} onChange={(e) => changeStart(e.target.value)} />
          </Field>
          <Field label="Ends">
            <input
              type="date"
              className={inputClass}
              value={end}
              onChange={(e) => {
                setEnd(e.target.value)
                setPreset('custom')
              }}
            />
          </Field>
        </div>
        {length !== null && (
          <p className="text-sm text-ink/60">
            {length} day{length === 1 ? '' : 's'}.
            {overlaps && current && ` Your current cycle will end on ${formatLongDate(addDays(start, -1))}.`}
          </p>
        )}

        <Field label="Allowance or pay received (optional)" hint="Recorded as income on the first day, so your balance goes up.">
          <input
            className={inputClass}
            inputMode="decimal"
            placeholder="0.00"
            value={income}
            onChange={(e) => setIncome(e.target.value)}
          />
        </Field>

        {hasBudgets && (
          <label className="flex items-center gap-3">
            <input type="checkbox" className="size-5 accent-forest" checked={copy} onChange={(e) => setCopy(e.target.checked)} />
            <span className="font-medium">Copy this cycle&apos;s budgets</span>
          </label>
        )}

        <ErrorNote message={error} />

        <div className="flex gap-3">
          <button type="button" onClick={onClose} className="rounded-full border border-ink/20 px-5 py-3 font-medium">
            Cancel
          </button>
          <button type="submit" disabled={saving || !valid} className="flex-1 rounded-full bg-lime py-3 font-bold disabled:opacity-60">
            {saving ? 'Starting...' : 'Start cycle'}
          </button>
        </div>
      </form>
    </Sheet>
  )
}

export function EditCycleForm({ onClose }: { onClose: () => void }) {
  const current = useBudgetStore((s) => s.state?.payCycle)
  const editCycle = useBudgetStore((s) => s.editCycle)

  const [end, setEnd] = useState(current?.endDate ?? '')
  const [income, setIncome] = useState(current && current.income > 0 ? senToInputValue(current.income) : '')
  const [error, setError] = useState<string | null>(null)
  const [saving, setSaving] = useState(false)

  async function submit(event: FormEvent) {
    event.preventDefault()
    let sen = 0
    if (income.trim() !== '') {
      const parsed = parseRinggitToSen(income)
      if (parsed === null) {
        setError('Enter the income as an amount, for example 800, or leave it empty')
        return
      }
      sen = parsed
    }
    setSaving(true)
    setError(null)
    try {
      await editCycle({ endDate: end, income: sen })
      onClose()
    } catch (e) {
      setError(errorMessage(e))
      setSaving(false)
    }
  }

  return (
    <Sheet label="Edit this cycle" onClose={onClose}>
      <form onSubmit={submit} className="space-y-4">
        <Field label="Ends" hint="Your daily allowance is recalculated for the new length.">
          <input type="date" className={inputClass} value={end} onChange={(e) => setEnd(e.target.value)} />
        </Field>
        <Field label="Expected income for this cycle (RM)" hint="For your records. It does not change your balance.">
          <input
            className={inputClass}
            inputMode="decimal"
            placeholder="0.00"
            value={income}
            onChange={(e) => setIncome(e.target.value)}
          />
        </Field>
        <ErrorNote message={error} />
        <div className="flex gap-3">
          <button type="button" onClick={onClose} className="rounded-full border border-ink/20 px-5 py-3 font-medium">
            Cancel
          </button>
          <button type="submit" disabled={saving || end === ''} className="flex-1 rounded-full bg-lime py-3 font-bold disabled:opacity-60">
            {saving ? 'Saving...' : 'Save'}
          </button>
        </div>
      </form>
    </Sheet>
  )
}
