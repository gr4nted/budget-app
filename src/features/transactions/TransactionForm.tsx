import { useEffect, useState, type FormEvent } from 'react'
import { ErrorNote, Field, inputClass } from '../../components/shared/ui'
import { describeGuardrailReason, triggerImpulseGuardrail, type GuardrailReason } from '../../engine/impulseGuardrail'
import { useBudgetStore } from '../../stores/useBudgetStore'
import { useUiStore } from '../../stores/uiStore'
import type { Transaction } from '../../types'
import { transactionSchema } from '../../types/schemas'
import { checkTransaction, type TransactionCheck } from '../../engine/transactionChecks'
import { categoriesFor } from '../../utils/categories'
import { errorMessage } from '../../utils/errors'
import { parseRinggitToSen, senToInputValue } from '../../utils/money'

const TYPES = [
  { value: 'expense', label: 'Expense' },
  { value: 'income', label: 'Income' },
  { value: 'refund', label: 'Refund' },
] as const

/** Renders nothing until opened. The `key` makes React start with fresh fields each time. */
export function TransactionForm() {
  const open = useUiStore((s) => s.formOpen)
  const editingId = useUiStore((s) => s.editingId)
  if (!open) return null
  return <FormSheet key={editingId ?? 'new'} editingId={editingId} />
}

function FormSheet({ editingId }: { editingId: string | null }) {
  const closeForm = useUiStore((s) => s.closeForm)
  const state = useBudgetStore((s) => s.state)
  const todayLocal = useBudgetStore((s) => s.todayLocal)
  const nowIso = useBudgetStore((s) => s.nowIso)
  const saveTransaction = useBudgetStore((s) => s.saveTransaction)
  const deleteTransaction = useBudgetStore((s) => s.deleteTransaction)
  const snapshot = useBudgetStore((s) => s.snapshot)
  const createHold = useBudgetStore((s) => s.createHold)

  const editing = state?.transactions.find((t) => t.id === editingId)

  const [type, setType] = useState<Transaction['type']>(editing?.type ?? 'expense')
  const [amount, setAmount] = useState(editing ? senToInputValue(editing.amount) : '')
  const [category, setCategory] = useState(editing?.category ?? categoriesFor('expense')[0])
  const [date, setDate] = useState(editing?.date ?? todayLocal)
  const [description, setDescription] = useState(editing?.description ?? '')
  const [error, setError] = useState<string | null>(null)
  const [saving, setSaving] = useState(false)
  // Set when a new expense today looks like an impulse buy, until the person decides.
  const [warning, setWarning] = useState<GuardrailReason[] | null>(null)
  // Set when the entry looks like a duplicate or has an odd date, until the person decides.
  const [checks, setChecks] = useState<TransactionCheck[] | null>(null)
  const [checksAccepted, setChecksAccepted] = useState(false)

  // A payment that settles a commitment must stay an expense.
  const typeLocked = editing?.commitmentId !== undefined

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => e.key === 'Escape' && closeForm()
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [closeForm])

  function changeType(next: Transaction['type']) {
    setType(next)
    if (!categoriesFor(next).includes(category)) setCategory(categoriesFor(next)[0])
  }

  async function submit(event?: FormEvent, skipGuardrail = false, acceptChecks = checksAccepted) {
    event?.preventDefault()
    const sen = parseRinggitToSen(amount)
    if (sen === null || sen === 0) {
      setError('Enter an amount greater than zero, for example 12.50')
      return
    }
    const accountId = editing?.accountId ?? state?.accounts[0]?.id
    if (accountId === undefined) {
      setError('No account found. Finish the setup first.')
      return
    }

    const candidate: Transaction = {
      id: editing?.id ?? crypto.randomUUID(),
      accountId,
      amount: sen,
      type,
      category,
      description: description.trim(),
      date,
      createdAt: editing?.createdAt ?? nowIso,
      ...(editing?.commitmentId ? { commitmentId: editing.commitmentId } : {}),
    }
    const parsed = transactionSchema.safeParse(candidate)
    if (!parsed.success) {
      setError(parsed.error.issues[0].message)
      return
    }

    // A quick look for duplicates and odd dates. It asks once and never blocks.
    if (!acceptChecks && state) {
      const found = checkTransaction(state.transactions, parsed.data, todayLocal, state.payCycle, editing?.date)
      if (found.length > 0) {
        setChecks(found)
        return
      }
    }

    // Only a new purchase made today is worth pausing on. Logging something already bought
    // earlier, or editing a record, never nags.
    if (!skipGuardrail && !editing && snapshot && type === 'expense' && date === todayLocal) {
      const guard = triggerImpulseGuardrail(snapshot, description.trim() || category, sen, nowIso)
      if (guard.triggered) {
        setWarning(guard.reasons)
        return
      }
    }

    setSaving(true)
    setError(null)
    try {
      await saveTransaction(parsed.data)
      closeForm()
    } catch (e) {
      setError(errorMessage(e))
      setSaving(false)
    }
  }

  async function park() {
    const sen = parseRinggitToSen(amount)
    if (sen === null || sen === 0) return
    setError(null)
    try {
      await createHold({ itemName: description.trim() || category, amount: sen, category })
      closeForm()
    } catch (e) {
      setError(errorMessage(e))
    }
  }

  async function remove() {
    if (!editing || !window.confirm('Delete this transaction?')) return
    try {
      await deleteTransaction(editing.id)
      closeForm()
    } catch (e) {
      setError(errorMessage(e))
    }
  }

  return (
    <div
      className="fixed inset-0 z-50 flex items-end justify-center bg-ink/50"
      onClick={(e) => e.target === e.currentTarget && closeForm()}
    >
      <form
        onSubmit={submit}
        role="dialog"
        aria-modal="true"
        aria-label={editing ? 'Edit transaction' : 'Add transaction'}
        className="max-h-[92dvh] w-full max-w-md space-y-4 overflow-y-auto rounded-t-[2rem] bg-paper p-6"
      >
        <h2 className="text-xl font-bold">{editing ? 'Edit transaction' : 'Add transaction'}</h2>

        {!typeLocked && (
          <div className="grid grid-cols-3 gap-1 rounded-full bg-ink/8 p-1" role="group" aria-label="Type">
            {TYPES.map((t) => (
              <button
                key={t.value}
                type="button"
                aria-pressed={type === t.value}
                onClick={() => changeType(t.value)}
                className={`rounded-full py-2 text-sm font-medium ${
                  type === t.value ? 'bg-ink text-paper' : ''
                }`}
              >
                {t.label}
              </button>
            ))}
          </div>
        )}

        <Field label="Amount (RM)">
          <input
            className={inputClass}
            inputMode="decimal"
            placeholder="0.00"
            autoFocus
            value={amount}
            onChange={(e) => setAmount(e.target.value)}
          />
        </Field>

        <div className="grid grid-cols-2 gap-3">
          <Field label="Category">
            <select className={inputClass} value={category} onChange={(e) => setCategory(e.target.value)}>
              {categoriesFor(type).map((c) => (
                <option key={c}>{c}</option>
              ))}
            </select>
          </Field>
          <Field label="Date">
            <input type="date" className={inputClass} value={date} onChange={(e) => setDate(e.target.value)} />
          </Field>
        </div>
        {date > todayLocal && (
          <p className="text-sm text-ink/60">This date is in the future, so it counts from that day.</p>
        )}

        <Field label="Description (optional)">
          <input
            className={inputClass}
            value={description}
            onChange={(e) => setDescription(e.target.value)}
          />
        </Field>

        <ErrorNote message={error} />

        {checks !== null && warning === null && (
          <div role="alert" className="space-y-3 rounded-2xl bg-ink/5 p-4">
            <p className="font-bold">Double-check this</p>
            <ul className="list-disc space-y-1 pl-5 text-sm">
              {checks.map((c) => (
                <li key={c.kind}>{c.message}</li>
              ))}
            </ul>
            <div className="grid gap-2">
              <button
                type="button"
                onClick={() => {
                  setChecksAccepted(true)
                  setChecks(null)
                  void submit(undefined, false, true)
                }}
                className="rounded-full bg-lime py-3 font-bold"
              >
                Save anyway
              </button>
              <button type="button" onClick={() => setChecks(null)} className="py-2 font-medium text-ink/60">
                Go back and edit
              </button>
            </div>
          </div>
        )}

        {warning !== null && (
          <div className="space-y-3 rounded-2xl bg-lime/40 p-4">
            <p className="font-bold">Worth a pause before you spend this</p>
            <ul className="list-disc space-y-1 pl-5 text-sm">
              {warning.map((r) => (
                <li key={r}>{describeGuardrailReason(r)}</li>
              ))}
            </ul>
            <p className="text-sm text-ink/70">
              Park it for 24 hours and the money is set aside. Tomorrow you decide whether you still want it.
            </p>
            <div className="grid gap-2">
              <button type="button" onClick={() => void park()} className="rounded-full bg-lime py-3 font-bold">
                Park it for 24 hours
              </button>
              <button
                type="button"
                onClick={() => void submit(undefined, true)}
                className="rounded-full border border-ink/20 py-3 font-medium"
              >
                Save anyway
              </button>
              <button type="button" onClick={() => setWarning(null)} className="py-2 font-medium text-ink/60">
                Go back and edit
              </button>
            </div>
          </div>
        )}

        <div className={warning !== null || checks !== null ? 'hidden' : 'flex gap-3'}>
          {editing && (
            <button
              type="button"
              onClick={() => void remove()}
              className="rounded-full border border-alert px-5 py-3 font-medium text-alert"
            >
              Delete
            </button>
          )}
          <button
            type="button"
            onClick={closeForm}
            className="rounded-full border border-ink/20 px-5 py-3 font-medium"
          >
            Cancel
          </button>
          <button
            type="submit"
            disabled={saving}
            className="flex-1 rounded-full bg-lime py-3 font-bold disabled:opacity-60"
          >
            {saving ? 'Saving...' : 'Save'}
          </button>
        </div>
      </form>
    </div>
  )
}
