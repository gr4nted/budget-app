import { Plus } from 'lucide-react'
import { useState } from 'react'
import { CategoryIcon } from '../../components/shared/CategoryIcon'
import { Card, ErrorNote, SectionTitle } from '../../components/shared/ui'
import { nextDueDate } from '../../engine/recurrence'
import { useBudgetStore } from '../../stores/useBudgetStore'
import type { Commitment } from '../../types'
import { formatShortDate } from '../../utils/dates'
import { errorMessage } from '../../utils/errors'
import { formatMYR } from '../../utils/money'
import { CommitmentForm, FREQUENCY_LABEL, type BillEdit } from './CommitmentForm'

export default function CommitmentsPage() {
  const state = useBudgetStore((s) => s.state)
  const snapshot = useBudgetStore((s) => s.snapshot)
  const recurring = useBudgetStore((s) => s.recurring)
  const todayLocal = useBudgetStore((s) => s.todayLocal)
  const payCommitment = useBudgetStore((s) => s.payCommitment)
  const skipCommitment = useBudgetStore((s) => s.skipCommitment)

  // `false` is closed, `null` is a new bill, otherwise the bill being edited.
  const [sheet, setSheet] = useState<BillEdit | null | false>(false)
  const [error, setError] = useState<string | null>(null)

  if (!state || !snapshot) return null
  const cycle = state.payCycle
  const upcoming = state.commitments
    .filter((c) => c.status === 'upcoming')
    .sort((a, b) => a.dueDate.localeCompare(b.dueDate))

  async function act(run: () => Promise<void>) {
    setError(null)
    try {
      await run()
    } catch (e) {
      setError(errorMessage(e))
    }
  }

  function pay(bill: Commitment) {
    if (!window.confirm(`Pay ${bill.name} (${formatMYR(bill.amount)}) now? It is recorded as an expense today.`)) return
    void act(() => payCommitment(bill.id))
  }

  function skip(bill: Commitment) {
    if (!window.confirm(`Skip ${bill.name}? No payment is recorded and the money is released.`)) return
    void act(() => skipCommitment(bill.id))
  }

  function edit(bill: Commitment) {
    const template = recurring.find((r) => r.id === bill.recurringId)
    setSheet(template ? { kind: 'recurring', item: template } : { kind: 'oneoff', item: bill })
  }

  return (
    <section className="space-y-6">
      <div className="flex items-start justify-between">
        <div>
          <h1 className="text-3xl font-bold">Bills</h1>
          <p className="text-ink/60">{formatMYR(snapshot.reservedAmount)} set aside this cycle</p>
        </div>
        <button
          type="button"
          onClick={() => setSheet(null)}
          className="flex items-center gap-1 rounded-full bg-lime px-4 py-2 font-bold"
        >
          <Plus className="size-4" aria-hidden /> New
        </button>
      </div>

      <ErrorNote message={error} />

      <div>
        <SectionTitle title="Upcoming" />
        {upcoming.length === 0 ? (
          <Card>
            <p className="font-medium">Nothing due.</p>
            <p className="mt-1 text-ink/60">
              Add rent, a phone plan or a subscription. The money is set aside so your daily allowance stays honest.
            </p>
          </Card>
        ) : (
          <div className="space-y-3">
            {upcoming.map((bill) => {
              const overdue = bill.dueDate < todayLocal
              const later = bill.dueDate > cycle.endDate
              return (
                <Card key={bill.id} className="space-y-3 !p-4">
                  <div className="flex items-center gap-3">
                    <CategoryIcon category={bill.category} />
                    <div className="min-w-0 flex-1">
                      <p className="truncate font-medium">{bill.name}</p>
                      <p className={`text-sm ${overdue ? 'font-medium text-alert' : 'text-ink/60'}`}>
                        {overdue ? 'Overdue · ' : 'Due '}
                        {formatShortDate(bill.dueDate)}
                        {later && ' · set aside from next cycle'}
                      </p>
                    </div>
                    <p className="font-bold">{formatMYR(bill.amount)}</p>
                  </div>
                  <div className="flex gap-2">
                    <button type="button" onClick={() => pay(bill)} className="flex-1 rounded-full bg-lime py-2 font-bold">
                      Pay
                    </button>
                    <button
                      type="button"
                      onClick={() => skip(bill)}
                      className="rounded-full border border-ink/20 px-4 py-2 font-medium"
                    >
                      Skip
                    </button>
                    <button
                      type="button"
                      onClick={() => edit(bill)}
                      aria-label={`Edit ${bill.name}`}
                      className="rounded-full px-3 py-2 font-medium text-forest"
                    >
                      Edit
                    </button>
                  </div>
                </Card>
              )
            })}
          </div>
        )}
      </div>

      {recurring.length > 0 && (
        <div>
          <SectionTitle title="Repeating" />
          <Card className="divide-y divide-ink/10 !py-2">
            {recurring.map((r) => (
              <button
                key={r.id}
                type="button"
                onClick={() => setSheet({ kind: 'recurring', item: r })}
                className="flex w-full items-center justify-between gap-3 py-3 text-left"
              >
                <div className="min-w-0">
                  <p className="truncate font-medium">{r.name}</p>
                  <p className="text-sm text-ink/60">
                    {FREQUENCY_LABEL[r.frequency]}
                    {r.active ? ` · next ${formatShortDate(nextDueDate(r, todayLocal))}` : ' · paused'}
                  </p>
                </div>
                <p className={`font-bold ${r.active ? '' : 'text-ink/40'}`}>{formatMYR(r.amount)}</p>
              </button>
            ))}
          </Card>
        </div>
      )}

      {sheet !== false && (
        <CommitmentForm key={sheet ? sheet.item.id : 'new'} editing={sheet} onClose={() => setSheet(false)} />
      )}
    </section>
  )
}
