#!/bin/bash
# Week 5 Part 2: purchase simulator and Cool-Off Vault.
# Run from the budget-app project root: bash apply-week5-part2.sh
set -e
test -f package.json || { echo "Run this from the budget-app folder (no package.json here)."; exit 1; }

mkdir -p "src/app"
cat > "src/app/router.tsx" <<'__W5B_END__'
import { Navigate, Route, Routes } from 'react-router'
import AppShell from '../components/layout/AppShell'
import BudgetsPage from '../features/budgets/BudgetsPage'
import CommitmentsPage from '../features/commitments/CommitmentsPage'
import CyclePage from '../features/cycle/CyclePage'
import DashboardPage from '../features/dashboard/DashboardPage'
import GoalsPage from '../features/goals/GoalsPage'
import SimulatorPage from '../features/simulator/SimulatorPage'
import SettingsPage from '../features/settings/SettingsPage'
import TransactionsPage from '../features/transactions/TransactionsPage'

export function AppRoutes() {
  return (
    <Routes>
      <Route element={<AppShell />}>
        <Route index element={<DashboardPage />} />
        <Route path="transactions" element={<TransactionsPage />} />
        <Route path="budgets" element={<BudgetsPage />} />
        <Route path="goals" element={<GoalsPage />} />
        <Route path="bills" element={<CommitmentsPage />} />
        <Route path="cycle" element={<CyclePage />} />
        <Route path="think" element={<SimulatorPage />} />
        <Route path="settings" element={<SettingsPage />} />
        <Route path="*" element={<Navigate to="/" replace />} />
      </Route>
    </Routes>
  )
}
__W5B_END__
echo "wrote src/app/router.tsx"

mkdir -p "src/engine"
cat > "src/engine/holds.ts" <<'__W5B_END__'
import type { IsoTimestamp, Sen, WishlistHold } from '../types'

export interface SplitHolds {
  /** Still inside the 24 hours. The money is set aside. */
  active: WishlistHold[]
  /** The 24 hours have passed and no decision was made. The money is no longer set aside. */
  ready: WishlistHold[]
  /** Already decided: bought, skipped, or moved to a goal. Newest first. */
  resolved: WishlistHold[]
}

export function splitHolds(holds: WishlistHold[], nowIso: IsoTimestamp): SplitHolds {
  const nowMs = Date.parse(nowIso)
  const open = holds.filter((h) => h.status === 'holding')
  return {
    active: open.filter((h) => Date.parse(h.expiresAt) > nowMs).sort((a, b) => a.expiresAt.localeCompare(b.expiresAt)),
    ready: open.filter((h) => Date.parse(h.expiresAt) <= nowMs).sort((a, b) => a.expiresAt.localeCompare(b.expiresAt)),
    resolved: holds.filter((h) => h.status !== 'holding').sort((a, b) => b.createdAt.localeCompare(a.createdAt)),
  }
}

/** Whole hours left, rounded up, never below 1 while the hold is still active. */
export function hoursLeft(hold: WishlistHold, nowIso: IsoTimestamp): number {
  return Math.max(1, Math.ceil((Date.parse(hold.expiresAt) - Date.parse(nowIso)) / 3_600_000))
}

/** Money you chose not to spend, whether skipped outright or moved into a goal. */
export function amountNotSpent(holds: WishlistHold[]): Sen {
  return holds
    .filter((h) => h.status === 'skipped' || h.status === 'skipped_to_goal')
    .reduce((total, h) => total + h.amount, 0)
}
__W5B_END__
echo "wrote src/engine/holds.ts"

mkdir -p "src/engine"
cat > "src/engine/impulseGuardrail.ts" <<'__W5B_END__'
import type { BudgetSnapshot, IsoTimestamp, Sen, WishlistHold } from '../types'
import { assertPositiveSen } from '../utils/money'

export type GuardrailReason =
  | 'exceeds_percent_of_available'
  | 'exceeds_daily_allowance_multiple'
  | 'consumes_reserved_funds'

export interface GuardrailConfig {
  /** Trigger when the purchase is more than this percentage of available money. */
  maxPercentOfAvailable: number
  /** Trigger when the purchase is more than this many days of allowance. */
  maxAllowanceMultiple: number
}

export const DEFAULT_GUARDRAIL_CONFIG: GuardrailConfig = {
  maxPercentOfAvailable: 30,
  maxAllowanceMultiple: 2,
}

export interface GuardrailResult {
  triggered: boolean
  reasons: GuardrailReason[]
  /** A suggested 24-hour hold. The caller adds an `id` before saving it. */
  holdDraft?: Omit<WishlistHold, 'id'>
}

export const HOLD_DURATION_MS = 24 * 60 * 60 * 1000

/** Plain-language explanation for each reason, shown to the person. */
export function describeGuardrailReason(
  reason: GuardrailReason,
  config: GuardrailConfig = DEFAULT_GUARDRAIL_CONFIG,
): string {
  switch (reason) {
    case 'exceeds_percent_of_available':
      return `That is more than ${config.maxPercentOfAvailable}% of the money you have available.`
    case 'exceeds_daily_allowance_multiple':
      return `That is more than ${config.maxAllowanceMultiple} days of your daily allowance.`
    case 'consumes_reserved_funds':
      return 'That is more than you have available, so it would use money set aside for bills or savings.'
  }
}

/** A 24-hour hold, ready to save. The money is set aside until it expires or you decide. */
export function buildHold(input: {
  id: string
  itemName: string
  amount: Sen
  category: string
  nowIso: IsoTimestamp
}): WishlistHold {
  assertPositiveSen(input.amount)
  return {
    id: input.id,
    itemName: input.itemName,
    amount: input.amount,
    category: input.category,
    createdAt: input.nowIso,
    expiresAt: new Date(Date.parse(input.nowIso) + HOLD_DURATION_MS).toISOString(),
    status: 'holding',
  }
}

/**
 * Informs; never blocks. If it triggers, the caller may offer the user a 24-hour hold.
 * Category-budget and "unusually large for you" rules need history, so they come later.
 */
export function triggerImpulseGuardrail(
  snapshot: BudgetSnapshot,
  itemName: string,
  amount: Sen,
  nowIso: IsoTimestamp,
  config: GuardrailConfig = DEFAULT_GUARDRAIL_CONFIG,
): GuardrailResult {
  assertPositiveSen(amount)

  const reasons: GuardrailReason[] = []
  const { availableBalance, dailyAllowance } = snapshot

  // Integer maths only: amount/available > pct/100  becomes  amount*100 > available*pct
  if (
    availableBalance > 0 &&
    amount * 100 > availableBalance * config.maxPercentOfAvailable
  ) {
    reasons.push('exceeds_percent_of_available')
  }

  if (amount > dailyAllowance * config.maxAllowanceMultiple) {
    reasons.push('exceeds_daily_allowance_multiple')
  }

  if (amount > availableBalance) {
    reasons.push('consumes_reserved_funds')
  }

  if (reasons.length === 0) {
    return { triggered: false, reasons }
  }

  const expiresAt = new Date(Date.parse(nowIso) + HOLD_DURATION_MS).toISOString()
  return {
    triggered: true,
    reasons,
    holdDraft: {
      itemName,
      amount,
      createdAt: nowIso,
      expiresAt,
      status: 'holding',
    },
  }
}
__W5B_END__
echo "wrote src/engine/impulseGuardrail.ts"

mkdir -p "src/engine"
cat > "src/engine/savings.ts" <<'__W5B_END__'
import type { LocalDate, SavingsContribution, SavingsGoal, Sen } from '../types'
import { addDays, daysBetween } from '../utils/dates'
import { sum } from './transactionMath'

export interface GoalProgress {
  saved: Sen
  remaining: Sen
  percent: number // whole number, 100 once complete
  completed: boolean
  /** When the goal is reached if you keep saving at your pace so far. Null if unknown. */
  estimatedCompletion: LocalDate | null
  /** Per day, to reach the target date. Null without a target date or once complete. */
  requiredPerDay: Sen | null
  daysLeftToTarget: number | null
  /** Does your pace reach the target date? Null when there is nothing to judge yet. */
  onTrack: boolean | null
}

const MAX_ESTIMATE_DAYS = 3650 // beyond ten years is not a useful estimate
/** A pace from one or two days of saving is noise, so wait a week before estimating. */
export const MIN_DAYS_FOR_PACE = 7

export function calculateGoalProgress(
  goal: SavingsGoal,
  contributions: SavingsContribution[],
  todayLocal: LocalDate,
): GoalProgress {
  const mine = contributions.filter((c) => c.goalId === goal.id)
  const saved = Math.max(0, sum(mine.map((c) => c.amount)))
  const remaining = Math.max(0, goal.targetAmount - saved)
  const completed = remaining === 0
  const percent = completed ? 100 : Math.floor((saved * 100) / goal.targetAmount)

  // Pace: net amount saved divided by the days since the first contribution, counting today.
  let estimatedCompletion: LocalDate | null = null
  let paceKnown = false
  if (!completed && saved > 0 && mine.length > 0) {
    const firstDate = mine.reduce((min, c) => (c.date < min ? c.date : min), mine[0].date)
    const daysElapsed = Math.max(1, daysBetween(firstDate, todayLocal) + 1)
    paceKnown = daysElapsed >= MIN_DAYS_FOR_PACE
    const daysToGo = Math.ceil((remaining * daysElapsed) / saved)
    if (paceKnown && daysToGo <= MAX_ESTIMATE_DAYS) estimatedCompletion = addDays(todayLocal, daysToGo)
  }

  let requiredPerDay: Sen | null = null
  let daysLeftToTarget: number | null = null
  let onTrack: boolean | null = null

  if (goal.targetDate !== undefined) {
    daysLeftToTarget = daysBetween(todayLocal, goal.targetDate)
    if (completed) {
      onTrack = true
    } else {
      requiredPerDay = Math.ceil(remaining / Math.max(1, daysLeftToTarget))
      if (paceKnown) {
        onTrack = estimatedCompletion !== null && estimatedCompletion <= goal.targetDate
      }
    }
  }

  return {
    saved,
    remaining,
    percent,
    completed,
    estimatedCompletion,
    requiredPerDay,
    daysLeftToTarget,
    onTrack,
  }
}

export interface GoalSavingImpact {
  before: GoalProgress
  after: GoalProgress
  /** How many days earlier the goal finishes at your pace. Null until there is a pace to compare. */
  daysSooner: number | null
}

/** What would happen to a goal if `amount` went into it today. Pure: nothing is saved. */
export function goalImpactOfSaving(
  goal: SavingsGoal,
  contributions: SavingsContribution[],
  amount: Sen,
  todayLocal: LocalDate,
): GoalSavingImpact {
  const before = calculateGoalProgress(goal, contributions, todayLocal)
  const pretend: SavingsContribution = {
    id: 'simulated',
    goalId: goal.id,
    amount,
    date: todayLocal,
    createdAt: `${todayLocal}T00:00:00.000Z`,
  }
  const after = calculateGoalProgress(goal, [...contributions, pretend], todayLocal)
  const daysSooner =
    before.estimatedCompletion !== null && after.estimatedCompletion !== null
      ? daysBetween(after.estimatedCompletion, before.estimatedCompletion)
      : null
  return { before, after, daysSooner }
}
__W5B_END__
echo "wrote src/engine/savings.ts"

mkdir -p "src/features/dashboard"
cat > "src/features/dashboard/DashboardPage.tsx" <<'__W5B_END__'
import { useMemo } from 'react'
import { Link } from 'react-router'
import { CategoryIcon } from '../../components/shared/CategoryIcon'
import { Card, ProgressBar, SectionTitle } from '../../components/shared/ui'
import { calculateBudgetProgress } from '../../engine/budgets'
import { spendingByCategory } from '../../engine/categoryBreakdown'
import { useBudgetStore } from '../../stores/useBudgetStore'
import { useUiStore } from '../../stores/uiStore'
import { formatShortDate } from '../../utils/dates'
import { formatMYR } from '../../utils/money'
import { filterTransactions, EMPTY_FILTERS } from '../../utils/transactionFilters'
import { BUDGET_TONE } from '../budgets/BudgetsPage'
import { TransactionRow } from '../transactions/TransactionRow'

export default function DashboardPage() {
  const snapshot = useBudgetStore((s) => s.snapshot)
  const forecast = useBudgetStore((s) => s.forecast)
  const state = useBudgetStore((s) => s.state)
  const budgets = useBudgetStore((s) => s.budgets)
  const todayLocal = useBudgetStore((s) => s.todayLocal)
  const nowIso = useBudgetStore((s) => s.nowIso)
  const openEdit = useUiStore((s) => s.openEdit)

  const transactions = state?.transactions
  const cycle = state?.payCycle

  const categories = useMemo(
    () => (transactions && cycle ? spendingByCategory(transactions, cycle, todayLocal) : []),
    [transactions, cycle, todayLocal],
  )
  const budgetByCategory = useMemo(
    () =>
      new Map(
        (transactions && cycle
          ? calculateBudgetProgress(budgets, transactions, cycle, todayLocal)
          : []
        ).map((p) => [p.budget.category, p]),
      ),
    [budgets, transactions, cycle, todayLocal],
  )
  const recent = useMemo(
    () => filterTransactions(transactions ?? [], EMPTY_FILTERS).slice(0, 5),
    [transactions],
  )

  if (!snapshot || !forecast || !state || !cycle) return null

  const over = snapshot.remainingToday < 0
  const usedPct =
    snapshot.dailyAllowance > 0
      ? Math.round((snapshot.spentToday * 100) / snapshot.dailyAllowance)
      : snapshot.spentToday > 0
        ? 100
        : 0

  const upcoming = state.commitments
    .filter((c) => c.status === 'upcoming' && c.dueDate <= cycle.endDate)
    .sort((a, b) => a.dueDate.localeCompare(b.dueDate))

  const nowMs = Date.parse(nowIso)
  const holds = state.wishlistHolds.filter(
    (h) => h.status === 'holding' && Date.parse(h.expiresAt) > nowMs,
  )
  const readyCount = state.wishlistHolds.filter(
    (h) => h.status === 'holding' && Date.parse(h.expiresAt) <= nowMs,
  ).length

  const cycleEnded = todayLocal > cycle.endDate
  const categoryTotal = categories.reduce((sum, c) => sum + c.total, 0)
  const hasForecast = forecast.avgDaily7 > 0
  const overBudget = [...budgetByCategory.values()].filter((p) => p.status === 'over')

  return (
    <div className="space-y-6">
      {cycleEnded && (
        <p className="rounded-2xl bg-lime px-4 py-3 text-sm font-medium">
          Your pay cycle ended on {formatShortDate(cycle.endDate)}.{' '}
          <Link to="/cycle" className="underline">
            Start a new one
          </Link>
        </p>
      )}

      {readyCount > 0 && (
        <Link to="/think" className="block rounded-2xl bg-lime px-4 py-3 text-sm font-medium">
          {readyCount} item{readyCount === 1 ? ' is' : 's are'} ready to decide in your Cool-Off Vault
        </Link>
      )}

      {overBudget.length > 0 && (
        <Link to="/budgets" className="block rounded-2xl bg-alert/10 px-4 py-3 text-sm font-medium text-alert">
          Over budget: {overBudget.map((p) => p.budget.category).join(', ')}
        </Link>
      )}

      <section className="rounded-[2rem] bg-ink p-6 text-paper">
        <p className="text-paper/70">{over ? 'Over today\u2019s allowance by' : 'You can still spend today'}</p>
        <p className="mt-1 text-5xl font-bold tracking-tight">
          {formatMYR(Math.abs(snapshot.remainingToday))}
          <span className="ml-2 text-lg font-medium text-paper/50">
            / {formatMYR(snapshot.dailyAllowance)}
          </span>
        </p>
        <div className="mt-6">
          <ProgressBar value={usedPct} tone={over ? 'alert' : 'lime'} onDark />
        </div>
        <div className="mt-3 flex justify-between text-sm text-paper/70">
          <span>{formatMYR(snapshot.spentToday)} spent</span>
          <span className={over ? 'text-paper' : 'text-lime'}>{Math.max(0, usedPct)}% used</span>
          <span>
            {snapshot.remainingDays} day{snapshot.remainingDays === 1 ? '' : 's'} left
          </span>
        </div>
      </section>

      <div className="grid grid-cols-2 gap-3">
        <Card>
          <p className="text-sm text-ink/60">Available</p>
          <p className="mt-1 text-xl font-bold">{formatMYR(snapshot.availableBalance)}</p>
          <p className="mt-1 text-xs text-ink/60">
            after {formatMYR(snapshot.reservedAmount + snapshot.heldAmount + snapshot.savedAmount)} set aside
          </p>
        </Card>
        <Card>
          <p className="text-sm text-ink/60">End of cycle</p>
          {hasForecast ? (
            <>
              <p className={`mt-1 text-xl font-bold ${forecast.onTrack ? '' : 'text-alert'}`}>
                {formatMYR(forecast.projectedEndAvailable)}
              </p>
              <p className="mt-1 text-xs text-ink/60">
                {forecast.onTrack ? 'On track at your recent pace' : 'Short at your recent pace'}
              </p>
            </>
          ) : (
            <p className="mt-2 text-sm text-ink/60">Log a few days of spending to see a projection.</p>
          )}
        </Card>
      </div>

      <Link
        to="/think"
        className="flex items-center justify-between rounded-2xl border border-ink/10 bg-white px-4 py-3 font-medium"
      >
        <span>Thinking of buying something?</span>
        <span className="text-forest">Check it</span>
      </Link>

      <section>
        <SectionTitle
          title="Coming up"
          action={
            <Link to="/bills" className="font-medium text-forest">
              Bills
            </Link>
          }
        />
        {upcoming.length === 0 ? (
          <p className="text-ink/60">No commitments due this cycle.</p>
        ) : (
          <Card className="divide-y divide-ink/10 !py-2">
            {upcoming.map((c) => (
              <div key={c.id} className="flex items-center justify-between py-3">
                <div>
                  <p className="font-medium">{c.name}</p>
                  <p className={`text-sm ${c.dueDate < todayLocal ? 'text-alert' : 'text-ink/60'}`}>
                    {c.dueDate < todayLocal ? 'Overdue · ' : 'Due '}
                    {formatShortDate(c.dueDate)}
                  </p>
                </div>
                <p className="font-bold">{formatMYR(c.amount)}</p>
              </div>
            ))}
          </Card>
        )}
      </section>

      {holds.length > 0 && (
        <section>
          <SectionTitle
            title="Cooling off"
            action={
              <Link to="/think" className="font-medium text-forest">
                Vault
              </Link>
            }
          />
          <Card className="divide-y divide-ink/10 !py-2">
            {holds.map((h) => {
              const hoursLeft = Math.max(1, Math.ceil((Date.parse(h.expiresAt) - nowMs) / 3_600_000))
              return (
                <div key={h.id} className="flex items-center justify-between py-3">
                  <div>
                    <p className="font-medium">{h.itemName}</p>
                    <p className="text-sm text-ink/60">Decide in {hoursLeft}h</p>
                  </div>
                  <p className="font-bold">{formatMYR(h.amount)}</p>
                </div>
              )
            })}
          </Card>
        </section>
      )}

      <section>
        <SectionTitle title="Spending by category" />
        {categories.length === 0 ? (
          <p className="text-ink/60">Nothing spent yet this cycle.</p>
        ) : (
          <div className="space-y-4">
            {categories.map((c) => {
              const budget = budgetByCategory.get(c.category)
              return (
                <div key={c.category} className="flex items-center gap-3">
                  <CategoryIcon category={c.category} />
                  <div className="min-w-0 flex-1 space-y-1.5">
                    <div className="flex justify-between">
                      <span className="font-medium">{c.category}</span>
                      <span className="font-bold">{formatMYR(c.total)}</span>
                    </div>
                    {budget ? (
                      <>
                        <ProgressBar value={budget.percentUsed} tone={BUDGET_TONE[budget.status]} />
                        <p className={`text-xs ${budget.status === 'over' ? 'font-medium text-alert' : 'text-ink/60'}`}>
                          {budget.status === 'over'
                            ? `Over by ${formatMYR(-budget.remaining)}`
                            : `${formatMYR(budget.remaining)} left of ${formatMYR(budget.budget.limit)}`}
                        </p>
                      </>
                    ) : (
                      <ProgressBar value={(c.total * 100) / categoryTotal} tone="mantis" />
                    )}
                  </div>
                </div>
              )
            })}
          </div>
        )}
      </section>

      <section>
        <SectionTitle
          title="Recent"
          action={
            <Link to="/transactions" className="font-medium text-forest">
              See all
            </Link>
          }
        />
        {recent.length === 0 ? (
          <p className="text-ink/60">No transactions yet. Tap Add to record one.</p>
        ) : (
          <div className="divide-y divide-ink/10">
            {recent.map((t) => (
              <TransactionRow key={t.id} transaction={t} onClick={() => openEdit(t.id)} />
            ))}
          </div>
        )}
      </section>
    </div>
  )
}
__W5B_END__
echo "wrote src/features/dashboard/DashboardPage.tsx"

mkdir -p "src/features/settings"
cat > "src/features/settings/SettingsPage.tsx" <<'__W5B_END__'
import { useState } from 'react'
import { Link } from 'react-router'
import { Card, ErrorNote } from '../../components/shared/ui'
import { getRepository } from '../../repositories/RepositoryFactory'
import { eraseAllData } from '../../services/budgetService'
import { useBudgetStore } from '../../stores/useBudgetStore'
import { downloadBackup, readBackupFile } from '../../utils/backupFile'
import { errorMessage } from '../../utils/errors'

const buttonClass = 'rounded-full bg-ink px-5 py-3 font-medium text-paper'

export default function SettingsPage() {
  const profile = useBudgetStore((s) => s.profile)
  const load = useBudgetStore((s) => s.load)
  const [error, setError] = useState<string | null>(null)
  const [notice, setNotice] = useState<string | null>(null)

  async function run(action: () => Promise<void>) {
    setError(null)
    setNotice(null)
    try {
      await action()
    } catch (e) {
      setError(errorMessage(e))
    }
  }

  const exportData = () =>
    run(async () => {
      downloadBackup(await getRepository().exportBackup(new Date().toISOString()))
      setNotice('Backup downloaded. Keep it somewhere safe, not just on this device.')
    })

  const importData = (file: File) =>
    run(async () => {
      if (!window.confirm('Importing replaces ALL data on this device. Continue?')) return
      await getRepository().importBackup(await readBackupFile(file))
      await load()
      setNotice('Backup restored.')
    })

  const eraseData = () =>
    run(async () => {
      const sure = window.confirm('Erase ALL data on this device? Export a backup first. This cannot be undone.')
      if (!sure) return
      await eraseAllData(getRepository(), new Date().toISOString())
      await load() // with no data left, the app returns to the setup screen
    })

  return (
    <section className="space-y-5">
      <h1 className="text-3xl font-bold">Settings</h1>

      <Card className="divide-y divide-ink/10 !py-2">
        <Link to="/cycle" className="flex items-center justify-between py-3 font-medium">
          Pay cycle <span className="text-forest">Manage</span>
        </Link>
        <Link to="/think" className="flex items-center justify-between py-3 font-medium">
          Purchase check and Cool-Off Vault <span className="text-forest">Open</span>
        </Link>
        <Link to="/bills" className="flex items-center justify-between py-3 font-medium">
          Bills and subscriptions <span className="text-forest">Manage</span>
        </Link>
      </Card>

      <Card>
        <h2 className="font-bold">Profile</h2>
        <p className="mt-1 text-ink/60">
          {profile?.name ?? 'No name set'} · {profile?.currency ?? 'MYR'} · {profile?.timezone}
        </p>
      </Card>

      <Card className="space-y-3">
        <h2 className="font-bold">Backup</h2>
        <p className="text-sm text-ink/60">
          Your data lives only in this browser. Export a backup regularly, because clearing site data
          deletes everything.
        </p>
        <div className="flex flex-wrap gap-2">
          <button type="button" className={buttonClass} onClick={() => void exportData()}>
            Export backup
          </button>
          <label className={`${buttonClass} cursor-pointer`}>
            Import backup
            <input
              type="file"
              accept="application/json"
              className="hidden"
              onChange={(e) => {
                const file = e.target.files?.[0]
                if (file) void importData(file)
                e.target.value = ''
              }}
            />
          </label>
        </div>
      </Card>

      <Card className="space-y-3">
        <h2 className="font-bold text-alert">Danger zone</h2>
        <button
          type="button"
          onClick={() => void eraseData()}
          className="rounded-full border border-alert px-5 py-3 font-medium text-alert"
        >
          Erase all data
        </button>
      </Card>

      <ErrorNote message={error} />
      {notice && <p className="rounded-2xl bg-forest/10 px-4 py-3 text-sm text-forest">{notice}</p>}
    </section>
  )
}
__W5B_END__
echo "wrote src/features/settings/SettingsPage.tsx"

mkdir -p "src/features/simulator"
cat > "src/features/simulator/HoldDecisionSheet.tsx" <<'__W5B_END__'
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
__W5B_END__
echo "wrote src/features/simulator/HoldDecisionSheet.tsx"

mkdir -p "src/features/simulator"
cat > "src/features/simulator/SimulatorPage.tsx" <<'__W5B_END__'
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
__W5B_END__
echo "wrote src/features/simulator/SimulatorPage.tsx"

mkdir -p "src/features/transactions"
cat > "src/features/transactions/TransactionForm.tsx" <<'__W5B_END__'
import { useEffect, useState, type FormEvent } from 'react'
import { ErrorNote, Field, inputClass } from '../../components/shared/ui'
import { describeGuardrailReason, triggerImpulseGuardrail, type GuardrailReason } from '../../engine/impulseGuardrail'
import { useBudgetStore } from '../../stores/useBudgetStore'
import { useUiStore } from '../../stores/uiStore'
import type { Transaction } from '../../types'
import { transactionSchema } from '../../types/schemas'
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

  async function submit(event?: FormEvent, skipGuardrail = false) {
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

        <div className={warning !== null ? 'hidden' : 'flex gap-3'}>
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
__W5B_END__
echo "wrote src/features/transactions/TransactionForm.tsx"

mkdir -p "src/repositories"
cat > "src/repositories/BudgetRepository.ts" <<'__W5B_END__'
import type { BackupFile } from '../types/schemas'
import type {
  Account,
  Budget,
  BudgetState,
  Commitment,
  IsoTimestamp,
  LocalDate,
  PayCycle,
  RecurringCommitment,
  SavingsContribution,
  SavingsGoal,
  Transaction,
  UserProfile,
  WishlistHold,
} from '../types'

/** Everything that happens when a new pay cycle starts, applied together or not at all. */
export interface StartCycleInput {
  cycle: PayCycle
  /** The cycle that was still running, now ending the day before `cycle` starts. */
  previous?: PayCycle
  /** The allowance or pay received, recorded as income on the first day. */
  income?: Transaction
  /** Budgets carried over from the last cycle. */
  budgets: Budget[]
}

/** How a cool-off hold ends. The hold and its money movement are written together. */
export interface ResolveHoldInput {
  /** The hold with its final status (and goalId, if the money went to a goal). */
  hold: WishlistHold
  /** The expense to record when the item is bought. */
  transaction?: Transaction
  /** The savings contribution to record when the money goes to a goal. */
  contribution?: SavingsContribution
}

export interface TransactionFilter {
  from?: LocalDate // inclusive
  to?: LocalDate // inclusive
  category?: string
}

/**
 * The only way the rest of the app talks to storage. Today the implementation is IndexedDB;
 * later a Supabase version can sit behind the same interface without touching the engine or UI.
 *
 * Every `save` validates its input first and throws a ZodError if it is invalid.
 */
export interface BudgetRepository {
  getAccounts(): Promise<Account[]>
  saveAccount(account: Account): Promise<void>

  /** Oldest first. */
  getTransactions(filter?: TransactionFilter): Promise<Transaction[]>
  saveTransaction(transaction: Transaction): Promise<void>
  deleteTransaction(id: string): Promise<void>

  getCommitments(): Promise<Commitment[]>
  saveCommitment(commitment: Commitment): Promise<void>
  deleteCommitment(id: string): Promise<void>
  /** Records the payment and marks the commitment paid, all or nothing. */
  payCommitment(commitmentId: string, payment: Transaction): Promise<void>
  /** Adds or updates some commitments and removes others, as one step. */
  applyCommitmentChanges(changes: { upsert: Commitment[]; remove: string[] }): Promise<void>

  getRecurringCommitments(): Promise<RecurringCommitment[]>
  saveRecurringCommitment(recurring: RecurringCommitment): Promise<void>
  /** Removes the template and its unpaid bills together. Paid bills stay as history. */
  deleteRecurringCommitment(id: string): Promise<void>

  getWishlistHolds(): Promise<WishlistHold[]>
  saveWishlistHold(hold: WishlistHold): Promise<void>
  /** Ends a hold that is still `holding`, together with the expense or contribution it causes. */
  resolveHold(input: ResolveHoldInput): Promise<void>

  getBudgets(): Promise<Budget[]>
  saveBudget(budget: Budget): Promise<void>
  deleteBudget(id: string): Promise<void>

  getGoals(): Promise<SavingsGoal[]>
  saveGoal(goal: SavingsGoal): Promise<void>
  /** Removes the goal and all its contributions together, which frees the saved money. */
  deleteGoal(id: string): Promise<void>
  getContributions(): Promise<SavingsContribution[]>
  saveContribution(contribution: SavingsContribution): Promise<void>

  /** The cycle containing `todayLocal`, otherwise the most recent one that has started. */
  getPayCycle(todayLocal: LocalDate): Promise<PayCycle | undefined>
  savePayCycle(cycle: PayCycle): Promise<void>
  /** Every cycle, oldest first. */
  getPayCycles(): Promise<PayCycle[]>
  startCycle(input: StartCycleInput): Promise<void>

  getProfile(): Promise<UserProfile | undefined>
  saveProfile(profile: UserProfile): Promise<void>

  /** Everything the engine needs, or null if no pay cycle has been set up yet. */
  loadState(todayLocal: LocalDate): Promise<BudgetState | null>

  exportBackup(nowIso: IsoTimestamp): Promise<BackupFile>
  /** Replaces ALL existing data. The file is fully validated before anything is touched. */
  importBackup(raw: unknown): Promise<void>
}
__W5B_END__
echo "wrote src/repositories/BudgetRepository.ts"

mkdir -p "src/repositories"
cat > "src/repositories/LocalBudgetRepository.ts" <<'__W5B_END__'
import type { BudgetDatabase } from '../database/db'
import {
  accountSchema,
  backupSchema,
  budgetSchema,
  commitmentSchema,
  contributionSchema,
  payCycleSchema,
  recurringCommitmentSchema,
  savingsGoalSchema,
  transactionSchema,
  userProfileSchema,
  wishlistHoldSchema,
  type BackupFile,
} from '../types/schemas'
import type {
  Account,
  Budget,
  BudgetState,
  Commitment,
  IsoTimestamp,
  LocalDate,
  PayCycle,
  RecurringCommitment,
  SavingsContribution,
  SavingsGoal,
  Transaction,
  UserProfile,
  WishlistHold,
} from '../types'
import type { BudgetRepository, ResolveHoldInput, StartCycleInput, TransactionFilter } from './BudgetRepository'

const PROFILE_KEY = 'profile'

export class LocalBudgetRepository implements BudgetRepository {
  private readonly db: BudgetDatabase

  constructor(db: BudgetDatabase) {
    this.db = db
  }

  // Accounts

  getAccounts(): Promise<Account[]> {
    return this.db.accounts.toArray()
  }

  async saveAccount(account: Account): Promise<void> {
    await this.db.accounts.put(accountSchema.parse(account))
  }

  // Transactions

  async getTransactions(filter: TransactionFilter = {}): Promise<Transaction[]> {
    const rows = await this.db.transactions.orderBy('date').toArray()
    return rows
      .filter((t) => filter.from === undefined || t.date >= filter.from)
      .filter((t) => filter.to === undefined || t.date <= filter.to)
      .filter((t) => filter.category === undefined || t.category === filter.category)
  }

  async saveTransaction(transaction: Transaction): Promise<void> {
    await this.db.transactions.put(transactionSchema.parse(transaction))
  }

  async deleteTransaction(id: string): Promise<void> {
    await this.db.transactions.delete(id)
  }

  // Commitments

  getCommitments(): Promise<Commitment[]> {
    return this.db.commitments.toArray()
  }

  async saveCommitment(commitment: Commitment): Promise<void> {
    await this.db.commitments.put(commitmentSchema.parse(commitment))
  }

  async deleteCommitment(id: string): Promise<void> {
    await this.db.commitments.delete(id)
  }

  async applyCommitmentChanges(changes: { upsert: Commitment[]; remove: string[] }): Promise<void> {
    const upsert = changes.upsert.map((c) => commitmentSchema.parse(c)) // validate before writing
    await this.db.transaction('rw', this.db.commitments, async () => {
      await this.db.commitments.bulkDelete(changes.remove)
      await this.db.commitments.bulkPut(upsert)
    })
  }

  // Recurring commitments

  getRecurringCommitments(): Promise<RecurringCommitment[]> {
    return this.db.recurringCommitments.toArray()
  }

  async saveRecurringCommitment(recurring: RecurringCommitment): Promise<void> {
    await this.db.recurringCommitments.put(recurringCommitmentSchema.parse(recurring))
  }

  async deleteRecurringCommitment(id: string): Promise<void> {
    await this.db.transaction('rw', this.db.recurringCommitments, this.db.commitments, async () => {
      await this.db.commitments
        .filter((c) => c.recurringId === id && c.status === 'upcoming')
        .delete()
      await this.db.recurringCommitments.delete(id)
    })
  }

  async payCommitment(commitmentId: string, payment: Transaction): Promise<void> {
    const parsed = transactionSchema.parse({ ...payment, commitmentId })

    // One database transaction: if anything inside throws, every write inside is undone.
    await this.db.transaction('rw', this.db.commitments, this.db.transactions, async () => {
      const commitment = await this.db.commitments.get(commitmentId)
      if (!commitment) throw new Error(`Commitment ${commitmentId} not found`)
      if (commitment.status !== 'upcoming') {
        throw new Error(`Commitment ${commitmentId} is already ${commitment.status}`)
      }
      await this.db.transactions.put(parsed)
      await this.db.commitments.put({ ...commitment, status: 'paid' })
    })
  }

  // Wishlist holds

  getWishlistHolds(): Promise<WishlistHold[]> {
    return this.db.wishlistHolds.toArray()
  }

  async saveWishlistHold(hold: WishlistHold): Promise<void> {
    await this.db.wishlistHolds.put(wishlistHoldSchema.parse(hold))
  }

  async resolveHold(input: ResolveHoldInput): Promise<void> {
    const hold = wishlistHoldSchema.parse(input.hold)
    if (hold.status === 'holding') throw new Error('A resolved hold cannot still be holding')
    const transaction = input.transaction && transactionSchema.parse(input.transaction)
    const contribution = input.contribution && contributionSchema.parse(input.contribution)

    await this.db.transaction(
      'rw',
      this.db.wishlistHolds,
      this.db.transactions,
      this.db.savingsContributions,
      async () => {
        const existing = await this.db.wishlistHolds.get(hold.id)
        if (!existing) throw new Error(`Hold ${hold.id} not found`)
        if (existing.status !== 'holding') throw new Error(`Hold ${hold.id} is already ${existing.status}`)
        await this.db.wishlistHolds.put(hold)
        if (transaction) await this.db.transactions.put(transaction)
        if (contribution) await this.db.savingsContributions.put(contribution)
      },
    )
  }

  // Budgets

  getBudgets(): Promise<Budget[]> {
    return this.db.budgets.toArray()
  }

  async saveBudget(budget: Budget): Promise<void> {
    await this.db.budgets.put(budgetSchema.parse(budget))
  }

  async deleteBudget(id: string): Promise<void> {
    await this.db.budgets.delete(id)
  }

  // Savings goals

  getGoals(): Promise<SavingsGoal[]> {
    return this.db.savingsGoals.toArray()
  }

  async saveGoal(goal: SavingsGoal): Promise<void> {
    await this.db.savingsGoals.put(savingsGoalSchema.parse(goal))
  }

  async deleteGoal(id: string): Promise<void> {
    // Both deletes succeed together or neither happens, so money is never left allocated
    // to a goal that no longer exists.
    await this.db.transaction('rw', this.db.savingsGoals, this.db.savingsContributions, async () => {
      await this.db.savingsContributions.where('goalId').equals(id).delete()
      await this.db.savingsGoals.delete(id)
    })
  }

  getContributions(): Promise<SavingsContribution[]> {
    return this.db.savingsContributions.toArray()
  }

  async saveContribution(contribution: SavingsContribution): Promise<void> {
    await this.db.savingsContributions.put(contributionSchema.parse(contribution))
  }

  // Pay cycles

  async getPayCycle(todayLocal: LocalDate): Promise<PayCycle | undefined> {
    const cycles = await this.db.payCycles.orderBy('startDate').toArray()
    const current = cycles.find((c) => c.startDate <= todayLocal && todayLocal <= c.endDate)
    if (current) return current
    return cycles.filter((c) => c.startDate <= todayLocal).at(-1)
  }

  async savePayCycle(cycle: PayCycle): Promise<void> {
    await this.db.payCycles.put(payCycleSchema.parse(cycle))
  }

  getPayCycles(): Promise<PayCycle[]> {
    return this.db.payCycles.orderBy('startDate').toArray()
  }

  async startCycle(input: StartCycleInput): Promise<void> {
    // Validate everything first, then write it all in one step.
    const cycle = payCycleSchema.parse(input.cycle)
    const previous = input.previous && payCycleSchema.parse(input.previous)
    const income = input.income && transactionSchema.parse(input.income)
    const budgets = input.budgets.map((b) => budgetSchema.parse(b))

    await this.db.transaction('rw', this.db.payCycles, this.db.transactions, this.db.budgets, async () => {
      if (previous) await this.db.payCycles.put(previous)
      await this.db.payCycles.put(cycle)
      if (income) await this.db.transactions.put(income)
      await this.db.budgets.bulkPut(budgets)
    })
  }

  // Profile

  async getProfile(): Promise<UserProfile | undefined> {
    const row = await this.db.settings.get(PROFILE_KEY)
    return row === undefined ? undefined : userProfileSchema.parse(row.value)
  }

  async saveProfile(profile: UserProfile): Promise<void> {
    await this.db.settings.put({ key: PROFILE_KEY, value: userProfileSchema.parse(profile) })
  }

  // Engine input

  async loadState(todayLocal: LocalDate): Promise<BudgetState | null> {
    const [accounts, transactions, commitments, wishlistHolds, contributions, payCycle] =
      await Promise.all([
        this.getAccounts(),
        this.getTransactions(),
        this.getCommitments(),
        this.getWishlistHolds(),
        this.getContributions(),
        this.getPayCycle(todayLocal),
      ])
    if (payCycle === undefined) return null
    return { accounts, transactions, commitments, wishlistHolds, contributions, payCycle }
  }

  // Backup

  exportBackup(nowIso: IsoTimestamp): Promise<BackupFile> {
    // A read-only database transaction gives one consistent snapshot across all tables.
    return this.db.transaction('r', this.db.tables, async () => ({
      app: 'budget-app' as const,
      version: 1 as const,
      exportedAt: nowIso,
      data: {
        accounts: await this.db.accounts.toArray(),
        transactions: await this.db.transactions.toArray(),
        commitments: await this.db.commitments.toArray(),
        wishlistHolds: await this.db.wishlistHolds.toArray(),
        budgets: await this.db.budgets.toArray(),
        payCycles: await this.db.payCycles.toArray(),
        settings: await this.db.settings.toArray(),
        savingsGoals: await this.db.savingsGoals.toArray(),
        savingsContributions: await this.db.savingsContributions.toArray(),
        recurringCommitments: await this.db.recurringCommitments.toArray(),
      },
    }))
  }

  async importBackup(raw: unknown): Promise<void> {
    // Validate everything BEFORE deleting anything, so a bad file can never wipe good data.
    const { data } = backupSchema.parse(raw)

    await this.db.transaction('rw', this.db.tables, async () => {
      await Promise.all(this.db.tables.map((table) => table.clear()))
      await this.db.accounts.bulkPut(data.accounts)
      await this.db.transactions.bulkPut(data.transactions)
      await this.db.commitments.bulkPut(data.commitments)
      await this.db.wishlistHolds.bulkPut(data.wishlistHolds)
      await this.db.budgets.bulkPut(data.budgets)
      await this.db.payCycles.bulkPut(data.payCycles)
      await this.db.settings.bulkPut(data.settings)
      await this.db.savingsGoals.bulkPut(data.savingsGoals)
      await this.db.savingsContributions.bulkPut(data.savingsContributions)
      await this.db.recurringCommitments.bulkPut(data.recurringCommitments)
    })
  }
}
__W5B_END__
echo "wrote src/repositories/LocalBudgetRepository.ts"

mkdir -p "src/stores"
cat > "src/stores/budgetStore.ts" <<'__W5B_END__'
import { create } from 'zustand'
import { calculateSnapshot } from '../engine/calculateSnapshot'
import { copyBudgets, planCycleEdit, planNewCycle } from '../engine/cycles'
import { buildHold } from '../engine/impulseGuardrail'
import { planRecurringSync } from '../engine/recurrence'
import { calculateForecast, type Forecast } from '../engine/forecasting'
import type { BudgetRepository } from '../repositories/BudgetRepository'
import type {
  Budget,
  BudgetSnapshot,
  BudgetState,
  Commitment,
  IsoTimestamp,
  LocalDate,
  PayCycle,
  RecurringCommitment,
  SavingsContribution,
  SavingsGoal,
  Sen,
  Transaction,
  UserProfile,
  WishlistHold,
} from '../types'
import {
  accountSchema,
  contributionSchema,
  payCycleSchema,
  userProfileSchema,
} from '../types/schemas'
import { getTodayLocal } from '../utils/dates'
import { formatMYR } from '../utils/money'
import { sum } from '../engine/transactionMath'
import { EMPTY_FILTERS, type TransactionFilters } from '../utils/transactionFilters'
import { errorMessage } from '../utils/errors'

export const MAIN_ACCOUNT_ID = 'account-main'
export const DEFAULT_TIMEZONE = 'Asia/Kuala_Lumpur'

export interface SetupInput {
  name?: string
  openingBalance: Sen
  startDate: LocalDate
  endDate: LocalDate
}

export interface StartCycleInput {
  startDate: LocalDate
  endDate: LocalDate
  /** Allowance or pay received. 0 records nothing. */
  income: Sen
  copyBudgets: boolean
}

export type HoldOutcome =
  | { kind: 'purchased' }
  | { kind: 'skipped' }
  | { kind: 'goal'; goalId: string }

export interface BudgetStore {
  status: 'loading' | 'needs-setup' | 'ready' | 'error'
  error: string | null
  todayLocal: LocalDate
  nowIso: IsoTimestamp
  profile: UserProfile | null
  state: BudgetState | null
  snapshot: BudgetSnapshot | null
  forecast: Forecast | null
  budgets: Budget[]
  goals: SavingsGoal[]
  recurring: RecurringCommitment[]
  /** Every pay cycle, oldest first. */
  cycles: PayCycle[]
  filters: TransactionFilters

  /** Reads the database and recalculates everything. Safe to call as often as you like. */
  load: () => Promise<void>
  completeSetup: (input: SetupInput) => Promise<void>
  saveTransaction: (transaction: Transaction) => Promise<void>
  deleteTransaction: (id: string) => Promise<void>
  saveBudget: (budget: Budget) => Promise<void>
  deleteBudget: (id: string) => Promise<void>
  saveGoal: (goal: SavingsGoal) => Promise<void>
  deleteGoal: (id: string) => Promise<void>
  /** Positive adds to a goal, negative withdraws. Throws if the money is not there. */
  addContribution: (goalId: string, amount: Sen) => Promise<void>
  /** A one-off bill. Bills from a RecurringCommitment are managed through that instead. */
  saveCommitment: (commitment: Commitment) => Promise<void>
  deleteCommitment: (id: string) => Promise<void>
  /** Records today's payment for an upcoming bill and marks it paid, together. */
  payCommitment: (id: string) => Promise<void>
  skipCommitment: (id: string) => Promise<void>
  saveRecurring: (recurring: RecurringCommitment) => Promise<void>
  deleteRecurring: (id: string) => Promise<void>
  startCycle: (input: StartCycleInput) => Promise<void>
  editCycle: (changes: { endDate: LocalDate; income: Sen }) => Promise<void>
  /** Sets money aside for 24 hours. Cannot be more than is available. */
  createHold: (input: { itemName: string; amount: Sen; category: string }) => Promise<void>
  /** Ends a hold: buy the item, skip it, or move the money into a goal. */
  resolveHold: (id: string, outcome: HoldOutcome) => Promise<void>
  setFilters: (changes: Partial<TransactionFilters>) => void
  clearFilters: () => void
}

/**
 * The database stays the source of truth. This store only holds a calculated copy for the
 * screen, and every change is written to the database first and then recalculated from it.
 * `now` is injectable so tests can control the clock.
 */
export function createBudgetStore(repo: BudgetRepository, now: () => Date = () => new Date()) {
  return create<BudgetStore>()((set, get) => {
    async function recompute(): Promise<void> {
      const profile = (await repo.getProfile()) ?? null
      const date = now()
      const nowIso = date.toISOString()
      const todayLocal = getTodayLocal(profile?.timezone ?? DEFAULT_TIMEZONE, date)

      // Make sure every active recurring bill has its due dates for this cycle. Safe to repeat.
      const cycleNow = await repo.getPayCycle(todayLocal)
      if (cycleNow !== undefined) {
        const [templates, bills] = await Promise.all([repo.getRecurringCommitments(), repo.getCommitments()])
        const changes = planRecurringSync(templates, bills, cycleNow)
        if (changes.upsert.length > 0 || changes.remove.length > 0) await repo.applyCommitmentChanges(changes)
      }

      const state = await repo.loadState(todayLocal)
      if (state === null) {
        set({
          status: 'needs-setup',
          error: null,
          todayLocal,
          nowIso,
          profile,
          state: null,
          snapshot: null,
          forecast: null,
          budgets: [],
          goals: [],
          recurring: [],
          cycles: [],
        })
        return
      }

      const [budgets, goals, recurring, cycles] = await Promise.all([
        repo.getBudgets(),
        repo.getGoals(),
        repo.getRecurringCommitments(),
        repo.getPayCycles(),
      ])
      const snapshot = calculateSnapshot(state, todayLocal, nowIso)
      const forecast = calculateForecast(state.transactions, snapshot, todayLocal)
      set({
        status: 'ready',
        error: null,
        todayLocal,
        nowIso,
        profile,
        state,
        snapshot,
        forecast,
        budgets,
        goals,
        recurring,
        cycles,
      })
    }

    return {
      status: 'loading',
      error: null,
      todayLocal: '',
      nowIso: '',
      profile: null,
      state: null,
      snapshot: null,
      forecast: null,
      budgets: [],
      goals: [],
      recurring: [],
      cycles: [],
      filters: EMPTY_FILTERS,

      load: async () => {
        try {
          await recompute()
        } catch (e) {
          set({ status: 'error', error: errorMessage(e) })
        }
      },

      completeSetup: async (input) => {
        // Validate everything first, so a bad value can never leave a half-finished setup behind.
        const profile = userProfileSchema.parse({
          currency: 'MYR',
          timezone: DEFAULT_TIMEZONE,
          ...(input.name ? { name: input.name } : {}),
        })
        const account = accountSchema.parse({
          id: MAIN_ACCOUNT_ID,
          name: 'Main',
          openingBalance: input.openingBalance,
          createdAt: now().toISOString(),
        })
        const cycle = payCycleSchema.parse({
          id: `cycle-${input.startDate}`,
          startDate: input.startDate,
          endDate: input.endDate,
          income: 0,
        })

        await repo.saveProfile(profile)
        await repo.saveAccount(account)
        await repo.savePayCycle(cycle)
        await recompute()
      },

      // Errors are deliberately not caught here: the form that called this shows them.
      saveTransaction: async (transaction) => {
        await repo.saveTransaction(transaction)
        await recompute()
      },

      deleteTransaction: async (id) => {
        await repo.deleteTransaction(id)
        await recompute()
      },

      saveBudget: async (budget) => {
        await repo.saveBudget(budget)
        await recompute()
      },

      deleteBudget: async (id) => {
        await repo.deleteBudget(id)
        await recompute()
      },

      saveGoal: async (goal) => {
        await repo.saveGoal(goal)
        await recompute()
      },

      deleteGoal: async (id) => {
        await repo.deleteGoal(id)
        await recompute()
      },

      addContribution: async (goalId, amount) => {
        // Read fresh numbers from the database, not from whatever the screen last showed.
        await recompute()
        const { snapshot, state, goals, todayLocal, nowIso } = get()
        if (snapshot === null || state === null) throw new Error('Finish the setup first.')
        if (!goals.some((g) => g.id === goalId)) throw new Error('That goal no longer exists.')

        if (amount > snapshot.availableBalance) {
          throw new Error(`Only ${formatMYR(Math.max(0, snapshot.availableBalance))} is available to save.`)
        }
        const savedInGoal = sum(
          state.contributions.filter((c) => c.goalId === goalId).map((c) => c.amount),
        )
        if (amount < 0 && -amount > savedInGoal) {
          throw new Error(`Only ${formatMYR(savedInGoal)} is saved in this goal.`)
        }

        await repo.saveContribution(
          contributionSchema.parse({
            id: crypto.randomUUID(),
            goalId,
            amount,
            date: todayLocal,
            createdAt: nowIso,
          }),
        )
        await recompute()
      },

      saveCommitment: async (commitment) => {
        await repo.saveCommitment(commitment)
        await recompute()
      },

      deleteCommitment: async (id) => {
        await repo.deleteCommitment(id)
        await recompute()
      },

      payCommitment: async (id) => {
        await recompute() // work from the database, not from what the screen last showed
        const { state, todayLocal, nowIso } = get()
        const bill = state?.commitments.find((c) => c.id === id)
        if (state === null || bill === undefined) throw new Error('That bill no longer exists.')
        if (bill.status !== 'upcoming') throw new Error(`That bill is already ${bill.status}.`)
        await repo.payCommitment(id, {
          id: crypto.randomUUID(),
          accountId: state.accounts[0].id,
          amount: bill.amount,
          type: 'expense',
          category: bill.category,
          description: bill.name,
          date: todayLocal,
          createdAt: nowIso,
          commitmentId: id,
        })
        await recompute()
      },

      skipCommitment: async (id) => {
        const bill = get().state?.commitments.find((c) => c.id === id)
        if (bill === undefined) throw new Error('That bill no longer exists.')
        if (bill.status !== 'upcoming') throw new Error(`That bill is already ${bill.status}.`)
        await repo.saveCommitment({ ...bill, status: 'skipped' })
        await recompute()
      },

      saveRecurring: async (recurring) => {
        await repo.saveRecurringCommitment(recurring)
        await recompute() // generates or updates its bills
      },

      deleteRecurring: async (id) => {
        await repo.deleteRecurringCommitment(id)
        await recompute()
      },

      startCycle: async (input) => {
        const { state, nowIso } = get()
        if (state === null) throw new Error('Finish the setup first.')
        const cycles = await repo.getPayCycles()
        const plan = planNewCycle(cycles, input)
        if (!plan.ok) throw new Error(plan.error)

        const latest = cycles.at(-1)
        const budgets =
          input.copyBudgets && latest !== undefined
            ? copyBudgets(await repo.getBudgets(), latest.id, plan.cycle.id)
            : []
        const income =
          input.income > 0
            ? {
                id: crypto.randomUUID(),
                accountId: state.accounts[0].id,
                amount: input.income,
                type: 'income' as const,
                category: 'Allowance',
                description: 'Allowance',
                date: input.startDate,
                createdAt: nowIso,
              }
            : undefined

        await repo.startCycle({
          cycle: { ...plan.cycle, income: input.income },
          ...(plan.previous ? { previous: plan.previous } : {}),
          ...(income ? { income } : {}),
          budgets,
        })
        await recompute()
      },

      editCycle: async (changes) => {
        const { state } = get()
        if (state === null) throw new Error('Finish the setup first.')
        const plan = planCycleEdit(await repo.getPayCycles(), state.payCycle, changes)
        if (!plan.ok) throw new Error(plan.error)
        await repo.savePayCycle(plan.cycle)
        await recompute()
      },

      createHold: async ({ itemName, amount, category }) => {
        await recompute()
        const { snapshot, nowIso } = get()
        if (snapshot === null) throw new Error('Finish the setup first.')
        if (amount > snapshot.availableBalance) {
          throw new Error(`Only ${formatMYR(Math.max(0, snapshot.availableBalance))} is available to set aside.`)
        }
        await repo.saveWishlistHold(
          buildHold({ id: crypto.randomUUID(), itemName, amount, category, nowIso }),
        )
        await recompute()
      },

      resolveHold: async (id, outcome) => {
        await recompute()
        const { state, snapshot, goals, todayLocal, nowIso } = get()
        if (state === null || snapshot === null) throw new Error('Finish the setup first.')
        const hold = state.wishlistHolds.find((h) => h.id === id)
        if (hold === undefined) throw new Error('That item is no longer in the vault.')
        if (hold.status !== 'holding') throw new Error(`That item is already ${hold.status.replace('_', ' ')}.`)

        const base = { ...hold }
        let resolved: WishlistHold
        let transaction: Transaction | undefined
        let contribution: SavingsContribution | undefined

        if (outcome.kind === 'purchased') {
          resolved = { ...base, status: 'purchased' }
          transaction = {
            id: crypto.randomUUID(),
            accountId: state.accounts[0].id,
            amount: hold.amount,
            type: 'expense',
            category: hold.category ?? 'Shopping',
            description: hold.itemName,
            date: todayLocal,
            createdAt: nowIso,
          }
        } else if (outcome.kind === 'skipped') {
          resolved = { ...base, status: 'skipped' }
        } else {
          if (!goals.some((g) => g.id === outcome.goalId)) throw new Error('That goal no longer exists.')
          // While the hold is active its money is already set aside, so releasing it frees exactly this amount.
          const stillHeld = Date.parse(hold.expiresAt) > Date.parse(nowIso) ? hold.amount : 0
          if (hold.amount > snapshot.availableBalance + stillHeld) {
            throw new Error(`Only ${formatMYR(Math.max(0, snapshot.availableBalance + stillHeld))} is available to save.`)
          }
          resolved = { ...base, status: 'skipped_to_goal', goalId: outcome.goalId }
          contribution = {
            id: crypto.randomUUID(),
            goalId: outcome.goalId,
            amount: hold.amount,
            date: todayLocal,
            createdAt: nowIso,
          }
        }

        await repo.resolveHold({
          hold: resolved,
          ...(transaction ? { transaction } : {}),
          ...(contribution ? { contribution } : {}),
        })
        await recompute()
      },

      setFilters: (changes) => set((s) => ({ filters: { ...s.filters, ...changes } })),
      clearFilters: () => set({ filters: EMPTY_FILTERS }),
    }
  })
}
__W5B_END__
echo "wrote src/stores/budgetStore.ts"

mkdir -p "src/types"
cat > "src/types/index.ts" <<'__W5B_END__'
/** Integer sen. RM45.50 is 4550. Never a float. */
export type Sen = number
/** Local calendar date, 'YYYY-MM-DD', in the user's timezone. */
export type LocalDate = string
/** Full UTC timestamp, e.g. new Date().toISOString(). */
export type IsoTimestamp = string

export interface UserProfile {
  currency: 'MYR'
  timezone: string // 'Asia/Kuala_Lumpur'
  name?: string
}

export interface Account {
  id: string
  name: string
  openingBalance: Sen
  createdAt: IsoTimestamp
}

export interface Transaction {
  id: string
  accountId: string
  amount: Sen // always positive; `type` gives the direction
  type: 'income' | 'expense' | 'refund'
  category: string
  description: string
  date: LocalDate
  createdAt: IsoTimestamp
  /** Set when this expense pays a Commitment. Such payments are not discretionary spending. */
  commitmentId?: string
}

export interface Commitment {
  id: string
  name: string
  amount: Sen
  dueDate: LocalDate
  category: string
  status: 'upcoming' | 'paid' | 'skipped'
  /** Set when this bill was generated from a RecurringCommitment. */
  recurringId?: string
}

export type Frequency = 'weekly' | 'fortnightly' | 'monthly' | 'yearly'

/**
 * A bill that repeats, such as rent or a phone plan. It is a template: each due date becomes
 * its own Commitment, which is what the engine reserves money for and what you pay.
 */
export interface RecurringCommitment {
  id: string
  name: string
  amount: Sen
  category: string
  frequency: Frequency
  startDate: LocalDate // the first due date; later ones are counted from here
  active: boolean
  createdAt: IsoTimestamp
}

export interface Budget {
  id: string
  category: string
  limit: Sen
  payCycleId: string
}

/** Start and end are chosen by the user each cycle, which suits allowance-style income. */
export interface PayCycle {
  id: string
  startDate: LocalDate
  endDate: LocalDate // inclusive
  income: Sen // expected income for this cycle
}

export interface WishlistHold {
  id: string
  itemName: string
  amount: Sen
  createdAt: IsoTimestamp
  expiresAt: IsoTimestamp // createdAt + 24h
  /** `skipped` means decided not to buy; `skipped_to_goal` means the money went into a goal. */
  status: 'holding' | 'purchased' | 'skipped' | 'skipped_to_goal'
  goalId?: string
  /** The spending category if the item is bought. Defaults to Shopping. */
  category?: string
}

export interface SavingsGoal {
  id: string
  name: string
  targetAmount: Sen
  targetDate?: LocalDate
  createdAt: IsoTimestamp
}

/** Money moved into (positive) or back out of (negative) a goal. It stays in the account. */
export interface SavingsContribution {
  id: string
  goalId: string
  amount: Sen // non-zero; negative means a withdrawal
  date: LocalDate
  createdAt: IsoTimestamp
}

/** Everything the engine needs, handed to it by the caller. The engine never reads a database. */
export interface BudgetState {
  accounts: Account[]
  transactions: Transaction[]
  commitments: Commitment[]
  wishlistHolds: WishlistHold[]
  contributions: SavingsContribution[]
  payCycle: PayCycle
}

export interface BudgetSnapshot {
  currentBalance: Sen
  reservedAmount: Sen
  heldAmount: Sen // active 24-hour wishlist holds
  savedAmount: Sen // money set aside in savings goals
  availableBalance: Sen
  remainingDays: number
  dailyAllowance: Sen // target allowance at the start of today
  spentToday: Sen // discretionary spending logged on todayLocal
  remainingToday: Sen // dailyAllowance - spentToday
  totalSpent: Sen // all spending in the current cycle up to today
}
__W5B_END__
echo "wrote src/types/index.ts"

mkdir -p "src/types"
cat > "src/types/schemas.ts" <<'__W5B_END__'
import { z } from 'zod'
import type {
  Account,
  Budget,
  Commitment,
  RecurringCommitment,
  PayCycle,
  SavingsContribution,
  SavingsGoal,
  Transaction,
  UserProfile,
  WishlistHold,
} from './index'

/**
 * Runtime validation. TypeScript types vanish when the app runs, so anything that crosses a
 * boundary (a form, the database, an imported backup) is checked here first.
 */

const sen = z.number().int()
const positiveSen = sen.positive()
const nonEmpty = z.string().min(1)
const isoTimestamp = z.iso.datetime()

function isRealDate(value: string): boolean {
  const [y, m, d] = value.split('-').map(Number)
  const date = new Date(Date.UTC(y, m - 1, d))
  return date.getUTCFullYear() === y && date.getUTCMonth() === m - 1 && date.getUTCDate() === d
}

const localDate = z
  .string()
  .regex(/^\d{4}-\d{2}-\d{2}$/, 'Expected YYYY-MM-DD')
  .refine(isRealDate, 'Not a real calendar date')

export const userProfileSchema: z.ZodType<UserProfile> = z.object({
  currency: z.literal('MYR'),
  timezone: nonEmpty,
  name: nonEmpty.optional(),
})

export const accountSchema: z.ZodType<Account> = z.object({
  id: nonEmpty,
  name: nonEmpty,
  openingBalance: sen,
  createdAt: isoTimestamp,
})

export const transactionSchema: z.ZodType<Transaction> = z
  .object({
    id: nonEmpty,
    accountId: nonEmpty,
    amount: positiveSen,
    type: z.enum(['income', 'expense', 'refund']),
    category: nonEmpty,
    description: z.string(),
    date: localDate,
    createdAt: isoTimestamp,
    commitmentId: nonEmpty.optional(),
  })
  .refine((t) => t.commitmentId === undefined || t.type === 'expense', {
    message: 'Only an expense can pay a commitment',
    path: ['commitmentId'],
  })

export const commitmentSchema: z.ZodType<Commitment> = z.object({
  id: nonEmpty,
  name: nonEmpty,
  amount: positiveSen,
  dueDate: localDate,
  category: nonEmpty,
  status: z.enum(['upcoming', 'paid', 'skipped']),
  recurringId: nonEmpty.optional(),
})

export const recurringCommitmentSchema: z.ZodType<RecurringCommitment> = z.object({
  id: nonEmpty,
  name: nonEmpty,
  amount: positiveSen,
  category: nonEmpty,
  frequency: z.enum(['weekly', 'fortnightly', 'monthly', 'yearly']),
  startDate: localDate,
  active: z.boolean(),
  createdAt: isoTimestamp,
})

export const budgetSchema: z.ZodType<Budget> = z.object({
  id: nonEmpty,
  category: nonEmpty,
  limit: positiveSen,
  payCycleId: nonEmpty,
})

export const payCycleSchema: z.ZodType<PayCycle> = z
  .object({
    id: nonEmpty,
    startDate: localDate,
    endDate: localDate,
    income: sen.nonnegative(),
  })
  .refine((c) => c.endDate >= c.startDate, {
    message: 'End date cannot be before the start date',
    path: ['endDate'],
  })

export const wishlistHoldSchema: z.ZodType<WishlistHold> = z
  .object({
    id: nonEmpty,
    itemName: nonEmpty,
    amount: positiveSen,
    createdAt: isoTimestamp,
    expiresAt: isoTimestamp,
    status: z.enum(['holding', 'purchased', 'skipped', 'skipped_to_goal']),
    goalId: nonEmpty.optional(),
    category: nonEmpty.optional(),
  })
  .refine((h) => Date.parse(h.expiresAt) > Date.parse(h.createdAt), {
    message: 'A hold must expire after it is created',
    path: ['expiresAt'],
  })

export const savingsGoalSchema: z.ZodType<SavingsGoal> = z.object({
  id: nonEmpty,
  name: nonEmpty,
  targetAmount: positiveSen,
  targetDate: localDate.optional(),
  createdAt: isoTimestamp,
})

export const contributionSchema: z.ZodType<SavingsContribution> = z.object({
  id: nonEmpty,
  goalId: nonEmpty,
  amount: sen.refine((n) => n !== 0, 'Amount cannot be zero'),
  date: localDate,
  createdAt: isoTimestamp,
})

export const settingSchema = z.object({
  key: nonEmpty,
  value: z.unknown(),
})

/** The backup file. `version` lets a future release recognise and migrate old backups. */
export const backupSchema = z.object({
  app: z.literal('budget-app'),
  version: z.literal(1),
  exportedAt: isoTimestamp,
  data: z.object({
    accounts: z.array(accountSchema),
    transactions: z.array(transactionSchema),
    commitments: z.array(commitmentSchema),
    wishlistHolds: z.array(wishlistHoldSchema),
    budgets: z.array(budgetSchema),
    payCycles: z.array(payCycleSchema),
    settings: z.array(settingSchema),
    // Added in Week 4 Part 2. Older backup files do not have them, so they default to empty.
    savingsGoals: z.array(savingsGoalSchema).default([]),
    savingsContributions: z.array(contributionSchema).default([]),
    // Added in Week 5. Older backup files do not have it.
    recurringCommitments: z.array(recurringCommitmentSchema).default([]),
  }),
})

export type BackupFile = z.infer<typeof backupSchema>
__W5B_END__
echo "wrote src/types/schemas.ts"

mkdir -p "tests/integration"
cat > "tests/integration/coolOffVault.test.ts" <<'__W5B_END__'
import 'fake-indexeddb/auto'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { ZodError } from 'zod'
import { BudgetDatabase } from '../../src/database/db'
import { LocalBudgetRepository } from '../../src/repositories/LocalBudgetRepository'
import { createBudgetStore } from '../../src/stores/budgetStore'
import type { SavingsGoal } from '../../src/types'
import { buildHold } from '../../src/engine/impulseGuardrail'
import { NOW, tx } from '../unit/helpers'

let counter = 0
const opened: BudgetDatabase[] = []

async function ready(balance = 100_000) {
  const db = new BudgetDatabase(`vault-test-${++counter}`)
  opened.push(db)
  const repo = new LocalBudgetRepository(db)
  const clock = { current: new Date('2026-12-21T04:00:00.000Z') }
  const store = createBudgetStore(repo, () => clock.current)
  await store.getState().load()
  await store.getState().completeSetup({ name: 'Sam', openingBalance: balance, startDate: '2026-12-21', endDate: '2027-01-19' })
  return { db, repo, store, clock }
}

afterEach(async () => {
  vi.restoreAllMocks()
  for (const db of opened.splice(0)) await db.delete()
})

const goal: SavingsGoal = { id: 'g1', name: 'Laptop', targetAmount: 300_000, createdAt: NOW }
const phone = { itemName: 'Headphones', amount: 30_000, category: 'Shopping' }

describe('creating a hold', () => {
  it('sets the money aside and lowers the allowance', async () => {
    const { store } = await ready()
    await store.getState().createHold(phone)
    const s = store.getState().snapshot!
    expect(s.heldAmount).toBe(30_000)
    expect(s.availableBalance).toBe(70_000)
    expect(s.currentBalance).toBe(100_000) // nothing was spent
    expect(s.dailyAllowance).toBe(2_333) // RM700 over 30 days
  })

  it('cannot hold more than is available', async () => {
    const { store } = await ready()
    await expect(store.getState().createHold({ ...phone, amount: 100_001 })).rejects.toThrow(/available to set aside/)
    expect(store.getState().state!.wishlistHolds).toEqual([])
    await store.getState().createHold({ ...phone, amount: 100_000 }) // exactly everything is fine
    expect(store.getState().snapshot!.availableBalance).toBe(0)
  })

  it('counts already-held money, so two holds cannot exceed what you have', async () => {
    const { store } = await ready()
    await store.getState().createHold({ ...phone, amount: 80_000 })
    await expect(store.getState().createHold({ ...phone, amount: 30_000 })).rejects.toThrow(/Only RM200.00/)
  })

  it('releases the money by itself after 24 hours', async () => {
    const { store, clock } = await ready()
    await store.getState().createHold(phone)
    clock.current = new Date('2026-12-22T04:00:01.000Z') // just over a day later
    await store.getState().load()
    expect(store.getState().snapshot!.heldAmount).toBe(0)
    expect(store.getState().state!.wishlistHolds[0].status).toBe('holding') // still waiting for a decision
  })
})

describe('resolving a hold', () => {
  async function withHold() {
    const ctx = await ready()
    await ctx.store.getState().createHold(phone)
    return { ...ctx, id: ctx.store.getState().state!.wishlistHolds[0].id }
  }

  it('buying records the expense in the hold\'s category and releases the hold', async () => {
    const { store, id } = await withHold()
    await store.getState().resolveHold(id, { kind: 'purchased' })
    const s = store.getState()
    expect(s.state!.wishlistHolds[0].status).toBe('purchased')
    expect(s.state!.transactions).toHaveLength(1)
    expect(s.state!.transactions[0]).toMatchObject({ type: 'expense', amount: 30_000, category: 'Shopping', description: 'Headphones', date: '2026-12-21' })
    expect(s.snapshot!.heldAmount).toBe(0)
    expect(s.snapshot!.currentBalance).toBe(70_000)
    expect(s.snapshot!.availableBalance).toBe(70_000) // spent once, not held and spent
    expect(s.snapshot!.spentToday).toBe(30_000)
  })

  it('skipping frees the money and records nothing', async () => {
    const { store, id } = await withHold()
    await store.getState().resolveHold(id, { kind: 'skipped' })
    const s = store.getState()
    expect(s.state!.wishlistHolds[0].status).toBe('skipped')
    expect(s.state!.transactions).toEqual([])
    expect(s.snapshot!.availableBalance).toBe(100_000)
  })

  it('moving to a goal sets the money aside there instead, without spending it', async () => {
    const { store, id } = await withHold()
    await store.getState().saveGoal(goal)
    await store.getState().resolveHold(id, { kind: 'goal', goalId: 'g1' })
    const s = store.getState()
    expect(s.state!.wishlistHolds[0]).toMatchObject({ status: 'skipped_to_goal', goalId: 'g1' })
    expect(s.snapshot!.heldAmount).toBe(0)
    expect(s.snapshot!.savedAmount).toBe(30_000)
    expect(s.snapshot!.availableBalance).toBe(70_000) // the same RM300 stays out of reach, now in the goal
    expect(s.snapshot!.currentBalance).toBe(100_000)
  })

  it('moving an expired hold to a goal works too', async () => {
    const { store, id, clock } = await withHold()
    await store.getState().saveGoal(goal)
    clock.current = new Date('2026-12-23T04:00:00.000Z')
    await store.getState().resolveHold(id, { kind: 'goal', goalId: 'g1' })
    expect(store.getState().snapshot!.savedAmount).toBe(30_000)
  })

  it('refuses a goal that does not exist, leaving the hold untouched', async () => {
    const { store, id } = await withHold()
    await expect(store.getState().resolveHold(id, { kind: 'goal', goalId: 'nope' })).rejects.toThrow(/no longer exists/)
    expect(store.getState().state!.wishlistHolds[0].status).toBe('holding')
  })

  it('moves an active hold to a goal even when its money is all that is left', async () => {
    const { store, repo, id } = await withHold()
    await store.getState().saveGoal(goal)
    await store.getState().saveTransaction(tx({ type: 'expense', amount: 70_000, date: '2026-12-21', accountId: 'account-main' }))
    expect(store.getState().snapshot!.availableBalance).toBe(0) // only the held RM300 remains
    await store.getState().resolveHold(id, { kind: 'goal', goalId: 'g1' })
    expect(store.getState().snapshot!.savedAmount).toBe(30_000)
    expect(await repo.getContributions()).toHaveLength(1)
  })

  it('refuses to move an expired hold to a goal when the money has since been spent', async () => {
    const { store, repo, id, clock } = await withHold()
    await store.getState().saveGoal(goal)
    clock.current = new Date('2026-12-22T05:00:00.000Z') // the hold has expired, so its money is free
    await store.getState().saveTransaction(tx({ type: 'expense', amount: 90_000, date: '2026-12-22', accountId: 'account-main' }))
    expect(store.getState().snapshot!.availableBalance).toBe(10_000)
    await expect(store.getState().resolveHold(id, { kind: 'goal', goalId: 'g1' })).rejects.toThrow(/Only RM100.00 is available/)
    expect(store.getState().state!.wishlistHolds[0].status).toBe('holding')
    expect(await repo.getContributions()).toEqual([])
  })

  it('cannot be resolved twice', async () => {
    const { store, id } = await withHold()
    await store.getState().resolveHold(id, { kind: 'purchased' })
    await expect(store.getState().resolveHold(id, { kind: 'purchased' })).rejects.toThrow(/already purchased/)
    await expect(store.getState().resolveHold(id, { kind: 'skipped' })).rejects.toThrow(/already/)
    expect(store.getState().state!.transactions).toHaveLength(1) // not charged twice
  })

  it('refuses a hold that is not there', async () => {
    const { store } = await ready()
    await expect(store.getState().resolveHold('nope', { kind: 'skipped' })).rejects.toThrow(/no longer in the vault/)
  })

  it('is all or nothing: a failure writing the expense leaves the hold open', async () => {
    const { store, db, id } = await withHold()
    vi.spyOn(db.transactions, 'put').mockRejectedValueOnce(new Error('disk full'))
    await expect(store.getState().resolveHold(id, { kind: 'purchased' })).rejects.toThrow('disk full')
    await store.getState().load()
    expect(store.getState().state!.wishlistHolds[0].status).toBe('holding')
    expect(store.getState().state!.transactions).toEqual([])
  })
})

describe('repository.resolveHold', () => {
  it('rejects a hold that is still marked holding, and unknown holds', async () => {
    const { repo } = await ready()
    const h = buildHold({ id: 'h1', itemName: 'x', amount: 100, category: 'Shopping', nowIso: NOW })
    await repo.saveWishlistHold(h)
    await expect(repo.resolveHold({ hold: h })).rejects.toThrow(/still be holding/)
    await expect(repo.resolveHold({ hold: { ...h, id: 'zzz', status: 'skipped' } })).rejects.toThrow(/not found/)
    await expect(repo.resolveHold({ hold: { ...h, status: 'skipped' }, transaction: tx({ type: 'expense', amount: -5, date: '2026-12-21' }) })).rejects.toBeInstanceOf(ZodError)
    expect((await repo.getWishlistHolds())[0].status).toBe('holding')
  })
})
__W5B_END__
echo "wrote tests/integration/coolOffVault.test.ts"

mkdir -p "tests/unit"
cat > "tests/unit/holds.test.ts" <<'__W5B_END__'
import { describe, expect, it } from 'vitest'
import { amountNotSpent, hoursLeft, splitHolds } from '../../src/engine/holds'
import { buildHold, describeGuardrailReason, HOLD_DURATION_MS } from '../../src/engine/impulseGuardrail'
import { goalImpactOfSaving } from '../../src/engine/savings'
import type { SavingsContribution, SavingsGoal } from '../../src/types'
import { hold, NOW, TODAY } from './helpers'

// NOW is 04:00 UTC on 21 Dec. `hold()` defaults to created 02:00 and expiring 02:00 the next day.
describe('splitHolds', () => {
  it('separates active, ready to decide and resolved', () => {
    const active = hold({ amount: 100 })
    const ready = hold({ amount: 200, createdAt: '2026-12-19T02:00:00.000Z', expiresAt: '2026-12-20T02:00:00.000Z' })
    const bought = hold({ amount: 300, status: 'purchased' })
    const result = splitHolds([bought, ready, active], NOW)
    expect(result.active).toEqual([active])
    expect(result.ready).toEqual([ready])
    expect(result.resolved).toEqual([bought])
  })

  it('treats the exact expiry moment as expired', () => {
    const h = hold({ amount: 100, expiresAt: NOW })
    expect(splitHolds([h], NOW).ready).toEqual([h])
  })

  it('orders active holds by soonest expiry and resolved ones newest first', () => {
    const later = hold({ amount: 1, expiresAt: '2026-12-22T09:00:00.000Z' })
    const sooner = hold({ amount: 2, expiresAt: '2026-12-21T09:00:00.000Z' })
    expect(splitHolds([later, sooner], NOW).active).toEqual([sooner, later])
    const old = hold({ amount: 1, status: 'skipped', createdAt: '2026-12-01T00:00:00.000Z' })
    const recent = hold({ amount: 2, status: 'skipped', createdAt: '2026-12-10T00:00:00.000Z' })
    expect(splitHolds([old, recent], NOW).resolved).toEqual([recent, old])
  })
})

describe('hoursLeft', () => {
  it('rounds up and never shows less than one hour while active', () => {
    expect(hoursLeft(hold({ amount: 1, expiresAt: '2026-12-21T09:30:00.000Z' }), NOW)).toBe(6) // 5.5 hours
    expect(hoursLeft(hold({ amount: 1, expiresAt: '2026-12-21T04:05:00.000Z' }), NOW)).toBe(1)
  })
})

describe('amountNotSpent', () => {
  it('counts skipped items and money moved to goals, not purchases or open holds', () => {
    expect(
      amountNotSpent([
        hold({ amount: 1_000, status: 'skipped' }),
        hold({ amount: 2_000, status: 'skipped_to_goal' }),
        hold({ amount: 4_000, status: 'purchased' }),
        hold({ amount: 8_000, status: 'holding' }),
      ]),
    ).toBe(3_000)
  })
})

describe('buildHold', () => {
  it('expires exactly 24 hours later and starts as holding', () => {
    const h = buildHold({ id: 'h1', itemName: 'Headphones', amount: 25_000, category: 'Shopping', nowIso: NOW })
    expect(Date.parse(h.expiresAt) - Date.parse(h.createdAt)).toBe(HOLD_DURATION_MS)
    expect(h).toMatchObject({ status: 'holding', category: 'Shopping', amount: 25_000 })
  })
  it('rejects an amount that is not positive whole sen', () => {
    expect(() => buildHold({ id: 'h', itemName: 'x', amount: 0, category: 'Shopping', nowIso: NOW })).toThrow()
    expect(() => buildHold({ id: 'h', itemName: 'x', amount: 1.5, category: 'Shopping', nowIso: NOW })).toThrow()
  })
})

describe('describeGuardrailReason', () => {
  it('uses the configured limits in the wording', () => {
    expect(describeGuardrailReason('exceeds_percent_of_available')).toContain('30%')
    expect(describeGuardrailReason('exceeds_daily_allowance_multiple')).toContain('2 days')
    expect(describeGuardrailReason('exceeds_percent_of_available', { maxPercentOfAvailable: 10, maxAllowanceMultiple: 5 })).toContain('10%')
  })
})

describe('goalImpactOfSaving', () => {
  const goal: SavingsGoal = { id: 'g1', name: 'Laptop', targetAmount: 100_000, createdAt: NOW }
  const past: SavingsContribution = { id: 'c1', goalId: 'g1', amount: 10_000, date: '2026-12-11', createdAt: NOW }

  it('shows the percentage before and after, without saving anything', () => {
    const impact = goalImpactOfSaving(goal, [past], 20_000, TODAY)
    expect(impact.before.percent).toBe(10)
    expect(impact.after.percent).toBe(30)
    expect(impact.after.saved).toBe(30_000)
  })

  it('works out how many days sooner the goal finishes', () => {
    // History runs 11 to 21 Dec inclusive: 11 days, RM100 saved, so RM900 left takes
    // ceil(90,000 * 11 / 10,000) = 99 days. After adding RM200 it is RM300 over 11 days,
    // and RM700 left takes ceil(70,000 * 11 / 30,000) = 26 days.
    const impact = goalImpactOfSaving(goal, [past], 20_000, TODAY)
    expect(impact.daysSooner).toBe(99 - 26)
  })

  it('has no days figure when there is no pace to compare yet', () => {
    expect(goalImpactOfSaving(goal, [], 20_000, TODAY).daysSooner).toBeNull()
  })

  it('handles an amount that completes the goal', () => {
    const impact = goalImpactOfSaving(goal, [past], 90_000, TODAY)
    expect(impact.after).toMatchObject({ completed: true, percent: 100 })
    expect(impact.daysSooner).toBeNull()
  })
})
__W5B_END__
echo "wrote tests/unit/holds.test.ts"

mkdir -p docs
cat >> docs/financial-rules.md <<'__W5B_END__'

## Purchase check and Cool-Off Vault

- Parking an item sets its amount aside for 24 hours (a hold). A hold cannot be larger than the money available, so the same money is never promised twice.
- After 24 hours the money is released automatically. The item stays in the vault as "ready to decide" until you choose.
- Three outcomes: buy it (records an expense today in the item's category), skip it (records nothing), or move the money into a savings goal. Each happens together with the hold ending, or not at all, and a hold can only be resolved once.
- Moving to a goal needs the money to be genuinely free: an active hold already counts as set aside, an expired one needs enough available balance.
- The impulse guardrail only informs. It warns about a new expense dated today that is over 30% of available money, over 2 days of allowance, or more than is available. Past purchases and edits never trigger it, and "Save anyway" always works.
__W5B_END__
echo "appended purchase check rules to docs/financial-rules.md"