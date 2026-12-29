import { useMemo, useState } from 'react'
import { Card, ErrorNote, Field, SectionTitle, inputClass } from '../../components/shared/ui'
import { amountNotSpent, hoursLeft, splitHolds } from '../../engine/holds'
import { describeGuardrailReason, triggerImpulseGuardrail } from '../../engine/impulseGuardrail'
import { goalImpactOfSaving } from '../../engine/savings'
import { simulatePurchase } from '../../engine/simulatePurchase'
import { useBudgetStore } from '../../stores/useBudgetStore'
import type { WishlistHold } from '../../types'
import { EXPENSE_CATEGORIES } from '../../utils/categories'
import { formatLongDate, formatShortDate } from '../../utils/dates'
import { errorMessage } from '../../utils/errors'
import { formatMYR, parseRinggitToSen } from '../../utils/money'
import { HoldDecisionSheet } from './HoldDecisionSheet'

const OUTCOME_LABEL: Record<WishlistHold['status'], string> = {
  holding: 'Waiting',
  purchased: 'Bought',
  skipped: 'Skipped',
  skipped_to_goal: 'Saved instead',
}

export default function SimulatorPage() {
  const state = useBudgetStore((s) => s.state)
  const snapshot = useBudgetStore((s) => s.snapshot)
  const goals = useBudgetStore((s) => s.goals)
  const todayLocal = useBudgetStore((s) => s.todayLocal)
  const nowIso = useBudgetStore((s) => s.nowIso)
  const createHold = useBudgetStore((s) => s.createHold)
  const saveTransaction = useBudgetStore((s) => s.saveTransaction)

  const [name, setName] = useState('')
  const [amount, setAmount] = useState('')
  const [category, setCategory] = useState('Shopping')
  const [goalId, setGoalId] = useState('')
  const [error, setError] = useState<string | null>(null)
  const [notice, setNotice] = useState<string | null>(null)
  const [deciding, setDeciding] = useState<{ hold: WishlistHold; expired: boolean } | null>(null)

  const holds = useMemo(() => splitHolds(state?.wishlistHolds ?? [], nowIso), [state, nowIso])
  if (!state || !snapshot) return null

  const sen = parseRinggitToSen(amount)
  const valid = sen !== null && sen > 0
  const itemName = name.trim() || 'Something I want'
  const sim = valid ? simulatePurchase(snapshot, sen) : null
  const guard = valid ? triggerImpulseGuardrail(snapshot, itemName, sen, nowIso) : null
  const goal = goals.find((g) => g.id === goalId)
  const impact = valid && goal ? goalImpactOfSaving(goal, state.contributions, sen, todayLocal) : null
  const canHold = valid && sen <= snapshot.availableBalance

  function reset() {
    setName('')
    setAmount('')
  }

  async function run(action: () => Promise<void>, done: string) {
    setError(null)
    setNotice(null)
    try {
      await action()
      reset()
      setNotice(done)
    } catch (e) {
      setError(errorMessage(e))
    }
  }

  const park = () =>
    run(() => createHold({ itemName, amount: sen!, category }), `${itemName} is in the vault for 24 hours.`)
  const buy = () =>
    run(
      () =>
        saveTransaction({
          id: crypto.randomUUID(),
          accountId: state.accounts[0].id,
          amount: sen!,
          type: 'expense',
          category,
          description: itemName,
          date: todayLocal,
          createdAt: nowIso,
        }),
      `Recorded ${itemName}.`,
    )

  const triggered = guard?.triggered === true
  const primary = 'rounded-full bg-lime py-3 font-bold disabled:opacity-50'
  const secondary = 'rounded-full border border-ink/20 py-3 font-medium disabled:opacity-50'

  return (
    <section className="space-y-6">
      <div>
        <h1 className="text-3xl font-bold">Think first</h1>
        <p className="text-ink/60">See what a purchase does before you make it.</p>
      </div>

      <Card className="space-y-4">
        <Field label="What is it?">
          <input
            className={inputClass}
            placeholder="Headphones, concert ticket"
            value={name}
            onChange={(e) => setName(e.target.value)}
          />
        </Field>
        <div className="grid grid-cols-2 gap-3">
          <Field label="Price (RM)">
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
        {goals.length > 0 && (
          <Field label="Compare with saving it for (optional)">
            <select className={inputClass} value={goalId} onChange={(e) => setGoalId(e.target.value)}>
              <option value="">No goal</option>
              {goals.map((g) => (
                <option key={g.id} value={g.id}>
                  {g.name}
                </option>
              ))}
            </select>
          </Field>
        )}
      </Card>

      {notice && <p className="rounded-2xl bg-mantis/30 px-4 py-3 text-sm font-medium">{notice}</p>}
      <ErrorNote message={error} />

      {amount.trim() !== '' && !valid && (
        <p className="text-sm text-alert">Enter the price as an amount, for example 249.90</p>
      )}

      {sim && guard && (
        <>
          <Card className="space-y-3">
            <h2 className="text-lg font-bold">If you buy it</h2>
            <Row label="Available after" value={formatMYR(sim.availableAfter)} bad={sim.availableAfter < 0} />
            <Row
              label="Daily allowance"
              value={`${formatMYR(snapshot.dailyAllowance)} → ${formatMYR(sim.revisedDailyAllowance)}`}
            />
            <Row
              label="Today"
              value={
                sim.exceedsRemainingToday
                  ? `${formatMYR(-sim.remainingTodayAfter)} over`
                  : `${formatMYR(sim.remainingTodayAfter)} left`
              }
              bad={sim.exceedsRemainingToday}
            />
            {sim.overdrawsBalance && (
              <p className="rounded-xl bg-alert/10 px-3 py-2 text-sm text-alert">
                That is more than the money in your account.
              </p>
            )}
          </Card>

          {triggered ? (
            <Card className="space-y-2 !bg-lime/40">
              <h2 className="text-lg font-bold">Worth waiting on</h2>
              <ul className="list-disc space-y-1 pl-5 text-sm">
                {guard.reasons.map((r) => (
                  <li key={r}>{describeGuardrailReason(r)}</li>
                ))}
              </ul>
              <p className="text-sm text-ink/70">
                Park it for 24 hours. The money is set aside, and tomorrow you decide with a clear head.
              </p>
            </Card>
          ) : (
            <p className="rounded-2xl bg-mantis/30 px-4 py-3 text-sm font-medium">This is within your usual limits.</p>
          )}

          {impact && goal && (
            <Card className="space-y-1">
              <h2 className="text-lg font-bold">Or put it towards {goal.name}</h2>
              <p>
                {impact.before.percent}% → <span className="font-bold">{impact.after.percent}%</span>
                {impact.after.completed && ' · goal reached'}
              </p>
              {impact.daysSooner !== null && impact.daysSooner > 0 && impact.after.estimatedCompletion && (
                <p className="text-sm text-ink/60">
                  {impact.daysSooner} day{impact.daysSooner === 1 ? '' : 's'} sooner, around{' '}
                  {formatLongDate(impact.after.estimatedCompletion)}.
                </p>
              )}
            </Card>
          )}

          <div className="grid gap-3">
            <button
              type="button"
              disabled={!canHold}
              onClick={() => void park()}
              className={triggered ? primary : secondary}
            >
              Park it for 24 hours
            </button>
            {!canHold && (
              <p className="-mt-1 text-center text-sm text-ink/60">
                More than you have available, so there is nothing to set aside.
              </p>
            )}
            <button type="button" onClick={() => void buy()} className={triggered ? secondary : primary}>
              {triggered ? 'Buy anyway' : 'Record purchase'}
            </button>
          </div>
        </>
      )}

      <div className="space-y-4">
        <SectionTitle title="Cool-Off Vault" />

        {holds.ready.length > 0 && (
          <div className="space-y-2">
            <h3 className="font-medium">Ready to decide</h3>
            {holds.ready.map((h) => (
              <HoldRow
                key={h.id}
                hold={h}
                caption="24 hours passed. Still want it?"
                onDecide={() => setDeciding({ hold: h, expired: true })}
                highlight
              />
            ))}
          </div>
        )}

        {holds.active.length > 0 && (
          <div className="space-y-2">
            <h3 className="font-medium">Cooling off</h3>
            {holds.active.map((h) => (
              <HoldRow
                key={h.id}
                hold={h}
                caption={`Decide in ${hoursLeft(h, nowIso)}h`}
                onDecide={() => setDeciding({ hold: h, expired: false })}
              />
            ))}
          </div>
        )}

        {holds.ready.length === 0 && holds.active.length === 0 && (
          <p className="text-ink/60">Nothing waiting. Items you park for 24 hours show up here.</p>
        )}

        {holds.resolved.length > 0 && (
          <div>
            <h3 className="mb-1 font-medium">Past decisions</h3>
            {amountNotSpent(holds.resolved) > 0 && (
              <p className="mb-2 text-sm text-ink/60">
                You chose not to spend {formatMYR(amountNotSpent(holds.resolved))}.
              </p>
            )}
            <Card className="divide-y divide-ink/10 !py-2">
              {holds.resolved.slice(0, 8).map((h) => (
                <div key={h.id} className="flex items-center justify-between py-3">
                  <div className="min-w-0">
                    <p className="truncate font-medium">{h.itemName}</p>
                    <p className="text-sm text-ink/60">
                      {OUTCOME_LABEL[h.status]} · {formatShortDate(h.createdAt.slice(0, 10))}
                    </p>
                  </div>
                  <p className="font-bold">{formatMYR(h.amount)}</p>
                </div>
              ))}
            </Card>
          </div>
        )}
      </div>

      {deciding && (
        <HoldDecisionSheet
          key={deciding.hold.id}
          hold={deciding.hold}
          expired={deciding.expired}
          onClose={() => setDeciding(null)}
        />
      )}
    </section>
  )
}

function Row({ label, value, bad = false }: { label: string; value: string; bad?: boolean }) {
  return (
    <div className="flex justify-between gap-3">
      <span className="text-ink/60">{label}</span>
      <span className={`text-right font-bold ${bad ? 'text-alert' : ''}`}>{value}</span>
    </div>
  )
}

function HoldRow({
  hold,
  caption,
  onDecide,
  highlight = false,
}: {
  hold: WishlistHold
  caption: string
  onDecide: () => void
  highlight?: boolean
}) {
  return (
    <Card className={`flex items-center justify-between gap-3 !p-4 ${highlight ? '!bg-lime/40' : ''}`}>
      <div className="min-w-0">
        <p className="truncate font-medium">{hold.itemName}</p>
        <p className="text-sm text-ink/60">
          {formatMYR(hold.amount)} · {caption}
        </p>
      </div>
      <button type="button" onClick={onDecide} className="shrink-0 rounded-full bg-ink px-4 py-2 font-medium text-paper">
        Decide
      </button>
    </Card>
  )
}
