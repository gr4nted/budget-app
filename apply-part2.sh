#!/bin/bash
# Week 4 Part 2: Budgets and Savings Goals.
# Run from the budget-app project root: bash apply-part2.sh
set -e
test -f package.json || { echo "Run this from the budget-app folder (no package.json here)."; exit 1; }

mkdir -p "src/app"
cat > "src/app/router.tsx" <<'__PART2_END__'
import { Navigate, Route, Routes } from 'react-router'
import AppShell from '../components/layout/AppShell'
import BudgetsPage from '../features/budgets/BudgetsPage'
import DashboardPage from '../features/dashboard/DashboardPage'
import GoalsPage from '../features/goals/GoalsPage'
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
        <Route path="settings" element={<SettingsPage />} />
        <Route path="*" element={<Navigate to="/" replace />} />
      </Route>
    </Routes>
  )
}
__PART2_END__
echo "wrote src/app/router.tsx"

mkdir -p "src/components/shared"
cat > "src/components/shared/ProgressRing.tsx" <<'__PART2_END__'
import type { ReactNode } from 'react'

/** A circular progress indicator. Lime while saving, forest once the goal is complete. */
export function ProgressRing({
  percent,
  complete = false,
  size = 88,
  children,
}: {
  percent: number // 0 to 100, clamped
  complete?: boolean
  size?: number
  children?: ReactNode
}) {
  const stroke = 9
  const radius = (size - stroke) / 2
  const circumference = 2 * Math.PI * radius
  const clamped = Math.min(100, Math.max(0, percent))

  return (
    <div
      role="progressbar"
      aria-valuemin={0}
      aria-valuemax={100}
      aria-valuenow={Math.round(clamped)}
      className="relative shrink-0"
      style={{ width: size, height: size }}
    >
      <svg width={size} height={size} className="-rotate-90" aria-hidden>
        <circle cx={size / 2} cy={size / 2} r={radius} fill="none" strokeWidth={stroke} className="stroke-ink/10" />
        <circle
          cx={size / 2}
          cy={size / 2}
          r={radius}
          fill="none"
          strokeWidth={stroke}
          strokeLinecap="round"
          strokeDasharray={circumference}
          strokeDashoffset={circumference * (1 - clamped / 100)}
          className={complete ? 'stroke-forest' : 'stroke-lime'}
        />
      </svg>
      <div className="absolute inset-0 flex items-center justify-center text-sm font-bold">{children}</div>
    </div>
  )
}
__PART2_END__
echo "wrote src/components/shared/ProgressRing.tsx"

mkdir -p "src/components/shared"
cat > "src/components/shared/Sheet.tsx" <<'__PART2_END__'
import { useEffect, type ReactNode } from 'react'

/** A bottom sheet: dark overlay, Escape or a tap outside closes it. */
export function Sheet({
  label,
  onClose,
  children,
}: {
  label: string
  onClose: () => void
  children: ReactNode
}) {
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => e.key === 'Escape' && onClose()
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [onClose])

  return (
    <div
      className="fixed inset-0 z-50 flex items-end justify-center bg-ink/50"
      onClick={(e) => e.target === e.currentTarget && onClose()}
    >
      <div
        role="dialog"
        aria-modal="true"
        aria-label={label}
        className="max-h-[92dvh] w-full max-w-md space-y-4 overflow-y-auto rounded-t-[2rem] bg-paper p-6"
      >
        <h2 className="text-xl font-bold">{label}</h2>
        {children}
      </div>
    </div>
  )
}
__PART2_END__
echo "wrote src/components/shared/Sheet.tsx"

mkdir -p "src/database"
cat > "src/database/db.ts" <<'__PART2_END__'
import Dexie, { type EntityTable } from 'dexie'
import type {
  Account,
  Budget,
  Commitment,
  PayCycle,
  SavingsContribution,
  SavingsGoal,
  Transaction,
  WishlistHold,
} from '../types'
import { DEFAULT_DB_NAME, STORES_V1, STORES_V2, type Setting } from './schema'

export class BudgetDatabase extends Dexie {
  accounts!: EntityTable<Account, 'id'>
  transactions!: EntityTable<Transaction, 'id'>
  commitments!: EntityTable<Commitment, 'id'>
  wishlistHolds!: EntityTable<WishlistHold, 'id'>
  budgets!: EntityTable<Budget, 'id'>
  payCycles!: EntityTable<PayCycle, 'id'>
  settings!: EntityTable<Setting, 'key'>
  savingsGoals!: EntityTable<SavingsGoal, 'id'>
  savingsContributions!: EntityTable<SavingsContribution, 'id'>

  constructor(name: string = DEFAULT_DB_NAME) {
    super(name)
    this.version(1).stores(STORES_V1)
    // Browsers that already have version 1 upgrade automatically and keep all their data.
    this.version(2).stores(STORES_V2)
  }
}
__PART2_END__
echo "wrote src/database/db.ts"

mkdir -p "src/database"
cat > "src/database/schema.ts" <<'__PART2_END__'
/** A row in the key/value `settings` table, e.g. { key: 'profile', value: {...} }. */
export interface Setting {
  key: string
  value: unknown
}

export const DEFAULT_DB_NAME = 'BudgetDatabase'

/**
 * Only the first field is the primary key. The others are indexes, which make lookups
 * by that field fast. Fields that are not listed are still stored; they just are not indexed.
 *
 * NEVER edit a released version. To change the shape, add the next version below it.
 */
export const STORES_V1 = {
  accounts: 'id',
  transactions: 'id, date, category, accountId',
  commitments: 'id, dueDate, status',
  wishlistHolds: 'id, status, expiresAt',
  budgets: 'id, payCycleId, category',
  payCycles: 'id, startDate',
  settings: 'key',
}

/** Version 2 only lists what it adds. Dexie carries the version 1 tables over unchanged. */
export const STORES_V2 = {
  savingsGoals: 'id',
  savingsContributions: 'id, goalId, date',
}
__PART2_END__
echo "wrote src/database/schema.ts"

mkdir -p "src/engine"
cat > "src/engine/budgets.ts" <<'__PART2_END__'
import type { Budget, LocalDate, PayCycle, Sen, Transaction } from '../types'
import { spendingByCategory } from './categoryBreakdown'

/** 'warning' starts at 80% used. 'over' means spent more than the limit. */
export type BudgetStatus = 'ok' | 'warning' | 'over'

export const WARNING_PERCENT = 80

export interface BudgetProgress {
  budget: Budget
  spent: Sen
  remaining: Sen // negative when over
  percentUsed: number // whole number, not capped at 100
  status: BudgetStatus
}

export interface BudgetSummary {
  totalLimit: Sen
  totalSpent: Sen
  percentUsed: number
  overCount: number
}

/**
 * Progress for the budgets that belong to this cycle, most used first.
 * Spending is net of refunds and includes bill payments, like the category breakdown.
 */
export function calculateBudgetProgress(
  budgets: Budget[],
  transactions: Transaction[],
  cycle: PayCycle,
  todayLocal: LocalDate,
): BudgetProgress[] {
  const spentByCategory = new Map(
    spendingByCategory(transactions, cycle, todayLocal).map((c) => [c.category, c.total]),
  )

  return budgets
    .filter((b) => b.payCycleId === cycle.id)
    .map((budget) => {
      const spent = spentByCategory.get(budget.category) ?? 0
      const percentUsed = Math.floor((spent * 100) / budget.limit)
      const status: BudgetStatus =
        spent > budget.limit ? 'over' : percentUsed >= WARNING_PERCENT ? 'warning' : 'ok'
      return { budget, spent, remaining: budget.limit - spent, percentUsed, status }
    })
    .sort(
      (a, b) =>
        b.percentUsed - a.percentUsed || a.budget.category.localeCompare(b.budget.category),
    )
}

export function summariseBudgets(progress: BudgetProgress[]): BudgetSummary {
  const totalLimit = progress.reduce((sum, p) => sum + p.budget.limit, 0)
  const totalSpent = progress.reduce((sum, p) => sum + p.spent, 0)
  return {
    totalLimit,
    totalSpent,
    percentUsed: totalLimit === 0 ? 0 : Math.floor((totalSpent * 100) / totalLimit),
    overCount: progress.filter((p) => p.status === 'over').length,
  }
}
__PART2_END__
echo "wrote src/engine/budgets.ts"

mkdir -p "src/engine"
cat > "src/engine/calculateSnapshot.ts" <<'__PART2_END__'
import type {
  BudgetSnapshot,
  BudgetState,
  IsoTimestamp,
  LocalDate,
} from '../types'
import { daysBetween } from '../utils/dates'
import {
  balanceEffect,
  isDiscretionary,
  spendEffect,
  sum,
} from './transactionMath'

/**
 * Pure and deterministic: the same inputs always give the same output.
 * `todayLocal` says which day it is; `nowIso` is only used to decide whether a hold has expired.
 */
export function calculateSnapshot(
  state: BudgetState,
  todayLocal: LocalDate,
  nowIso: IsoTimestamp,
): BudgetSnapshot {
  const { payCycle } = state

  // Transactions dated after today have not happened yet.
  const counted = state.transactions.filter((t) => t.date <= todayLocal)

  const openingTotal = sum(state.accounts.map((a) => a.openingBalance))
  const currentBalance = openingTotal + sum(counted.map(balanceEffect))

  const reservedAmount = sum(
    state.commitments
      .filter((c) => c.status === 'upcoming' && c.dueDate <= payCycle.endDate)
      .map((c) => c.amount),
  )

  const nowMs = Date.parse(nowIso)
  const heldAmount = sum(
    state.wishlistHolds
      .filter((h) => h.status === 'holding' && Date.parse(h.expiresAt) > nowMs)
      .map((h) => h.amount),
  )

  // Money set aside for goals stays in the account but is no longer free to spend.
  const savedAmount = sum(state.contributions.map((c) => c.amount))

  const availableBalance = currentBalance - reservedAmount - heldAmount - savedAmount

  // End date is inclusive, and the floor of 1 prevents dividing by zero.
  const remainingDays = Math.max(1, daysBetween(todayLocal, payCycle.endDate) + 1)

  const spentToday = sum(
    counted
      .filter((t) => t.date === todayLocal && isDiscretionary(t))
      .map(spendEffect),
  )

  // Add today's spending back so the allowance is fixed at the start of the day
  // and does not shrink as the day goes on.
  const startOfDayAvailable = availableBalance + spentToday
  const dailyAllowance = Math.max(
    0,
    Math.floor(startOfDayAvailable / remainingDays),
  )
  const remainingToday = dailyAllowance - spentToday

  const totalSpent = sum(
    counted
      .filter((t) => t.date >= payCycle.startDate && t.date <= payCycle.endDate)
      .map(spendEffect),
  )

  return {
    currentBalance,
    reservedAmount,
    heldAmount,
    savedAmount,
    availableBalance,
    remainingDays,
    dailyAllowance,
    spentToday,
    remainingToday,
    totalSpent,
  }
}
__PART2_END__
echo "wrote src/engine/calculateSnapshot.ts"

mkdir -p "src/engine"
cat > "src/engine/savings.ts" <<'__PART2_END__'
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
__PART2_END__
echo "wrote src/engine/savings.ts"

mkdir -p "src/features/budgets"
cat > "src/features/budgets/BudgetForm.tsx" <<'__PART2_END__'
import { useState, type FormEvent } from 'react'
import { Sheet } from '../../components/shared/Sheet'
import { ErrorNote, Field, inputClass } from '../../components/shared/ui'
import { useBudgetStore } from '../../stores/useBudgetStore'
import type { Budget } from '../../types'
import { budgetSchema } from '../../types/schemas'
import { EXPENSE_CATEGORIES } from '../../utils/categories'
import { errorMessage } from '../../utils/errors'
import { parseRinggitToSen, senToInputValue } from '../../utils/money'

/** One budget per category per cycle, so the id is predictable and saving twice just updates it. */
export function budgetId(cycleId: string, category: string): string {
  return `budget-${cycleId}-${category}`
}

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
      id: budgetId(cycle.id, category),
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
__PART2_END__
echo "wrote src/features/budgets/BudgetForm.tsx"

mkdir -p "src/features/budgets"
cat > "src/features/budgets/BudgetsPage.tsx" <<'__PART2_END__'
import { Plus } from 'lucide-react'
import { useMemo, useState } from 'react'
import { CategoryIcon } from '../../components/shared/CategoryIcon'
import { Card, ProgressBar } from '../../components/shared/ui'
import { calculateBudgetProgress, summariseBudgets, type BudgetProgress } from '../../engine/budgets'
import { useBudgetStore } from '../../stores/useBudgetStore'
import type { Budget } from '../../types'
import { formatShortDate } from '../../utils/dates'
import { formatMYR } from '../../utils/money'
import { BudgetForm } from './BudgetForm'

export const BUDGET_TONE = { ok: 'mantis', warning: 'lime', over: 'alert' } as const

export default function BudgetsPage() {
  const state = useBudgetStore((s) => s.state)
  const budgets = useBudgetStore((s) => s.budgets)
  const todayLocal = useBudgetStore((s) => s.todayLocal)
  // `false` is closed, `null` is a new budget, a Budget is an edit.
  const [sheet, setSheet] = useState<Budget | null | false>(false)

  const cycle = state?.payCycle
  const progress = useMemo(
    () => (state && cycle ? calculateBudgetProgress(budgets, state.transactions, cycle, todayLocal) : []),
    [budgets, state, cycle, todayLocal],
  )
  if (!cycle) return null
  const summary = summariseBudgets(progress)

  return (
    <section className="space-y-5">
      <div className="flex items-start justify-between">
        <div>
          <h1 className="text-3xl font-bold">Budgets</h1>
          <p className="text-ink/60">
            {formatShortDate(cycle.startDate)} to {formatShortDate(cycle.endDate)}
          </p>
        </div>
        <button
          type="button"
          onClick={() => setSheet(null)}
          className="flex items-center gap-1 rounded-full bg-lime px-4 py-2 font-bold"
        >
          <Plus className="size-4" aria-hidden /> New
        </button>
      </div>

      {progress.length > 0 && (
        <div className="rounded-[2rem] bg-ink p-6 text-paper">
          <p className="text-paper/70">Spent of budgeted</p>
          <p className="mt-1 text-4xl font-bold tracking-tight">
            {formatMYR(summary.totalSpent)}
            <span className="ml-2 text-lg font-medium text-paper/50">/ {formatMYR(summary.totalLimit)}</span>
          </p>
          <div className="mt-5">
            <ProgressBar value={summary.percentUsed} tone={summary.percentUsed > 100 ? 'alert' : 'lime'} onDark />
          </div>
          <p className="mt-3 text-sm text-paper/70">
            {summary.overCount > 0
              ? `${summary.overCount} categor${summary.overCount === 1 ? 'y is' : 'ies are'} over budget`
              : `${summary.percentUsed}% used`}
          </p>
        </div>
      )}

      {progress.length === 0 ? (
        <Card>
          <p className="font-medium">No budgets for this cycle yet.</p>
          <p className="mt-1 text-ink/60">
            Set a limit for a category such as Food, and you will see how much of it is used.
          </p>
        </Card>
      ) : (
        <div className="space-y-3">
          {progress.map((p) => (
            <BudgetRow key={p.budget.id} progress={p} onClick={() => setSheet(p.budget)} />
          ))}
        </div>
      )}

      {sheet !== false && <BudgetForm key={sheet?.id ?? 'new'} editing={sheet} onClose={() => setSheet(false)} />}
    </section>
  )
}

function BudgetRow({ progress: p, onClick }: { progress: BudgetProgress; onClick: () => void }) {
  return (
    <button type="button" onClick={onClick} className="block w-full text-left">
      <Card className="flex items-center gap-3 !p-4">
        <CategoryIcon category={p.budget.category} />
        <div className="min-w-0 flex-1 space-y-1.5">
          <div className="flex justify-between gap-2">
            <span className="font-medium">{p.budget.category}</span>
            <span className="font-bold">{formatMYR(p.spent)}</span>
          </div>
          <ProgressBar value={p.percentUsed} tone={BUDGET_TONE[p.status]} />
          <p className={`text-sm ${p.status === 'over' ? 'font-medium text-alert' : 'text-ink/60'}`}>
            {p.status === 'over'
              ? `Over by ${formatMYR(-p.remaining)} of ${formatMYR(p.budget.limit)}`
              : `${formatMYR(p.remaining)} left of ${formatMYR(p.budget.limit)}`}
          </p>
        </div>
      </Card>
    </button>
  )
}
__PART2_END__
echo "wrote src/features/budgets/BudgetsPage.tsx"

mkdir -p "src/features/dashboard"
cat > "src/features/dashboard/DashboardPage.tsx" <<'__PART2_END__'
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

  const cycleEnded = todayLocal > cycle.endDate
  const categoryTotal = categories.reduce((sum, c) => sum + c.total, 0)
  const hasForecast = forecast.avgDaily7 > 0
  const overBudget = [...budgetByCategory.values()].filter((p) => p.status === 'over')

  return (
    <div className="space-y-6">
      {cycleEnded && (
        <p className="rounded-2xl bg-lime px-4 py-3 text-sm font-medium">
          Your pay cycle ended on {formatShortDate(cycle.endDate)}. Pay-cycle management arrives
          in Week 6.
        </p>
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

      <section>
        <SectionTitle title="Coming up" />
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
          <SectionTitle title="Cooling off" />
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
__PART2_END__
echo "wrote src/features/dashboard/DashboardPage.tsx"

mkdir -p "src/features/goals"
cat > "src/features/goals/ContributionForm.tsx" <<'__PART2_END__'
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
__PART2_END__
echo "wrote src/features/goals/ContributionForm.tsx"

mkdir -p "src/features/goals"
cat > "src/features/goals/GoalForm.tsx" <<'__PART2_END__'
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
__PART2_END__
echo "wrote src/features/goals/GoalForm.tsx"

mkdir -p "src/features/goals"
cat > "src/features/goals/GoalsPage.tsx" <<'__PART2_END__'
import { Plus } from 'lucide-react'
import { useMemo, useState } from 'react'
import { ProgressRing } from '../../components/shared/ProgressRing'
import { Card } from '../../components/shared/ui'
import { calculateGoalProgress } from '../../engine/savings'
import { useBudgetStore } from '../../stores/useBudgetStore'
import type { SavingsGoal } from '../../types'
import { formatLongDate } from '../../utils/dates'
import { formatMYR } from '../../utils/money'
import { ContributionForm } from './ContributionForm'
import { GoalForm } from './GoalForm'

export default function GoalsPage() {
  const goals = useBudgetStore((s) => s.goals)
  const contributions = useBudgetStore((s) => s.state?.contributions)
  const available = useBudgetStore((s) => s.snapshot?.availableBalance ?? 0)
  const todayLocal = useBudgetStore((s) => s.todayLocal)

  // `false` is closed, `null` is a new goal, a goal is an edit.
  const [editSheet, setEditSheet] = useState<SavingsGoal | null | false>(false)
  const [saveSheet, setSaveSheet] = useState<SavingsGoal | null>(null)

  const cards = useMemo(
    () =>
      goals.map((goal) => ({
        goal,
        progress: calculateGoalProgress(goal, contributions ?? [], todayLocal),
      })),
    [goals, contributions, todayLocal],
  )
  const savedFor = saveSheet ? (cards.find((c) => c.goal.id === saveSheet.id)?.progress.saved ?? 0) : 0

  return (
    <section className="space-y-5">
      <div className="flex items-start justify-between">
        <div>
          <h1 className="text-3xl font-bold">Savings goals</h1>
          <p className="text-ink/60">Track your progress toward each goal</p>
        </div>
        <button
          type="button"
          onClick={() => setEditSheet(null)}
          className="flex items-center gap-1 rounded-full bg-lime px-4 py-2 font-bold"
        >
          <Plus className="size-4" aria-hidden /> New
        </button>
      </div>

      <p className="text-sm text-ink/60">{formatMYR(available)} available to save</p>

      {cards.length === 0 ? (
        <Card>
          <p className="font-medium">No goals yet.</p>
          <p className="mt-1 text-ink/60">
            Money you save is set aside, so the daily allowance on your home screen does not count it.
          </p>
        </Card>
      ) : (
        cards.map(({ goal, progress: p }) => (
          <Card key={goal.id} className="space-y-4">
            <div className="flex items-center gap-4">
              <ProgressRing percent={p.percent} complete={p.completed}>
                {p.percent}%
              </ProgressRing>
              <div className="min-w-0 flex-1">
                <div className="flex items-start justify-between gap-2">
                  <h2 className="truncate text-lg font-bold">{goal.name}</h2>
                  <button
                    type="button"
                    onClick={() => setEditSheet(goal)}
                    className="shrink-0 text-sm font-medium text-forest"
                    aria-label={`Edit ${goal.name}`}
                  >
                    Edit
                  </button>
                </div>
                <div className="mt-1 flex gap-6 text-sm">
                  <div>
                    <p className="text-ink/60">Saved</p>
                    <p className="font-bold">{formatMYR(p.saved)}</p>
                  </div>
                  <div>
                    <p className="text-ink/60">Goal</p>
                    <p className="font-bold">{formatMYR(goal.targetAmount)}</p>
                  </div>
                </div>
              </div>
            </div>

            <div className="space-y-0.5 text-sm text-ink/60">
              {p.completed ? (
                <p className="font-medium text-forest">Goal reached</p>
              ) : p.estimatedCompletion ? (
                <p>At this pace, done by {formatLongDate(p.estimatedCompletion)}</p>
              ) : p.saved > 0 ? (
                <p>An estimate appears after a week of saving</p>
              ) : (
                <p>Add some savings to start tracking your pace</p>
              )}
              {goal.targetDate && !p.completed && (
                <p className={p.onTrack === false ? 'text-alert' : undefined}>
                  Target {formatLongDate(goal.targetDate)}
                  {p.requiredPerDay !== null && ` · ${formatMYR(p.requiredPerDay)} a day needed`}
                  {p.onTrack === false && ' · behind pace'}
                </p>
              )}
            </div>

            <button
              type="button"
              onClick={() => setSaveSheet(goal)}
              className="w-full rounded-full bg-lime py-3 font-bold"
            >
              {p.completed ? 'Add or withdraw' : 'Add to savings'}
            </button>
          </Card>
        ))
      )}

      {editSheet !== false && (
        <GoalForm key={editSheet?.id ?? 'new'} editing={editSheet} onClose={() => setEditSheet(false)} />
      )}
      {saveSheet && <ContributionForm key={saveSheet.id} goal={saveSheet} saved={savedFor} onClose={() => setSaveSheet(null)} />}
    </section>
  )
}
__PART2_END__
echo "wrote src/features/goals/GoalsPage.tsx"

mkdir -p "src/repositories"
cat > "src/repositories/BudgetRepository.ts" <<'__PART2_END__'
import type { BackupFile } from '../types/schemas'
import type {
  Account,
  Budget,
  BudgetState,
  Commitment,
  IsoTimestamp,
  LocalDate,
  PayCycle,
  SavingsContribution,
  SavingsGoal,
  Transaction,
  UserProfile,
  WishlistHold,
} from '../types'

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
  /** Records the payment and marks the commitment paid, all or nothing. */
  payCommitment(commitmentId: string, payment: Transaction): Promise<void>

  getWishlistHolds(): Promise<WishlistHold[]>
  saveWishlistHold(hold: WishlistHold): Promise<void>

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

  getProfile(): Promise<UserProfile | undefined>
  saveProfile(profile: UserProfile): Promise<void>

  /** Everything the engine needs, or null if no pay cycle has been set up yet. */
  loadState(todayLocal: LocalDate): Promise<BudgetState | null>

  exportBackup(nowIso: IsoTimestamp): Promise<BackupFile>
  /** Replaces ALL existing data. The file is fully validated before anything is touched. */
  importBackup(raw: unknown): Promise<void>
}
__PART2_END__
echo "wrote src/repositories/BudgetRepository.ts"

mkdir -p "src/repositories"
cat > "src/repositories/LocalBudgetRepository.ts" <<'__PART2_END__'
import type { BudgetDatabase } from '../database/db'
import {
  accountSchema,
  backupSchema,
  budgetSchema,
  commitmentSchema,
  contributionSchema,
  payCycleSchema,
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
  SavingsContribution,
  SavingsGoal,
  Transaction,
  UserProfile,
  WishlistHold,
} from '../types'
import type { BudgetRepository, TransactionFilter } from './BudgetRepository'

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
    })
  }
}
__PART2_END__
echo "wrote src/repositories/LocalBudgetRepository.ts"

mkdir -p "src/services"
cat > "src/services/budgetService.ts" <<'__PART2_END__'
import { calculateSnapshot } from '../engine/calculateSnapshot'
import type { BudgetRepository } from '../repositories/BudgetRepository'
import type { BudgetSnapshot, IsoTimestamp, LocalDate, Transaction } from '../types'

/** Reads the stored data and runs the engine on it. Null until a pay cycle exists. */
export async function getSnapshot(
  repo: BudgetRepository,
  todayLocal: LocalDate,
  nowIso: IsoTimestamp,
): Promise<BudgetSnapshot | null> {
  const state = await repo.loadState(todayLocal)
  return state === null ? null : calculateSnapshot(state, todayLocal, nowIso)
}

/** Validate, save, then recalculate: the flow from the roadmap's Phase 3 diagram. */
export async function addTransaction(
  repo: BudgetRepository,
  transaction: Transaction,
  todayLocal: LocalDate,
  nowIso: IsoTimestamp,
): Promise<BudgetSnapshot | null> {
  await repo.saveTransaction(transaction)
  return getSnapshot(repo, todayLocal, nowIso)
}

/** Wipes everything by importing an empty backup, which already runs as one all-or-nothing step. */
export async function eraseAllData(repo: BudgetRepository, nowIso: IsoTimestamp): Promise<void> {
  await repo.importBackup({
    app: 'budget-app',
    version: 1,
    exportedAt: nowIso,
    data: {
      accounts: [],
      transactions: [],
      commitments: [],
      wishlistHolds: [],
      budgets: [],
      payCycles: [],
      settings: [],
      savingsGoals: [],
      savingsContributions: [],
    },
  })
}
__PART2_END__
echo "wrote src/services/budgetService.ts"

mkdir -p "src/stores"
cat > "src/stores/budgetStore.ts" <<'__PART2_END__'
import { create } from 'zustand'
import { calculateSnapshot } from '../engine/calculateSnapshot'
import { calculateForecast, type Forecast } from '../engine/forecasting'
import type { BudgetRepository } from '../repositories/BudgetRepository'
import type {
  Budget,
  BudgetSnapshot,
  BudgetState,
  IsoTimestamp,
  LocalDate,
  SavingsGoal,
  Sen,
  Transaction,
  UserProfile,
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
        })
        return
      }

      const [budgets, goals] = await Promise.all([repo.getBudgets(), repo.getGoals()])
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

      setFilters: (changes) => set((s) => ({ filters: { ...s.filters, ...changes } })),
      clearFilters: () => set({ filters: EMPTY_FILTERS }),
    }
  })
}
__PART2_END__
echo "wrote src/stores/budgetStore.ts"

mkdir -p "src/types"
cat > "src/types/index.ts" <<'__PART2_END__'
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
  status: 'holding' | 'purchased' | 'skipped_to_goal'
  goalId?: string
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
__PART2_END__
echo "wrote src/types/index.ts"

mkdir -p "src/types"
cat > "src/types/schemas.ts" <<'__PART2_END__'
import { z } from 'zod'
import type {
  Account,
  Budget,
  Commitment,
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
    status: z.enum(['holding', 'purchased', 'skipped_to_goal']),
    goalId: nonEmpty.optional(),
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
  }),
})

export type BackupFile = z.infer<typeof backupSchema>
__PART2_END__
echo "wrote src/types/schemas.ts"

mkdir -p "src/utils"
cat > "src/utils/dates.ts" <<'__PART2_END__'
import type { LocalDate } from '../types'

const MS_PER_DAY = 86_400_000

/** The only place that reads the clock. The engine receives the result as an argument. */
export function getTodayLocal(
  timeZone = 'Asia/Kuala_Lumpur',
  now: Date = new Date(),
): LocalDate {
  const parts = new Intl.DateTimeFormat('en-US', {
    timeZone,
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  }).formatToParts(now)

  const get = (type: Intl.DateTimeFormatPartTypes) =>
    parts.find((p) => p.type === type)!.value

  return `${get('year')}-${get('month')}-${get('day')}`
}

/** 'YYYY-MM-DD' to a UTC-midnight timestamp. Pure: no clock, no local timezone. */
function toUtcMs(date: LocalDate): number {
  const [y, m, d] = date.split('-').map(Number)
  return Date.UTC(y, m - 1, d)
}

/** Whole days from `from` to `to`. Positive when `to` is later. */
export function daysBetween(from: LocalDate, to: LocalDate): number {
  return Math.round((toUtcMs(to) - toUtcMs(from)) / MS_PER_DAY)
}

export function addDays(date: LocalDate, days: number): LocalDate {
  return new Date(toUtcMs(date) + days * MS_PER_DAY).toISOString().slice(0, 10)
}

export function isWeekend(date: LocalDate): boolean {
  const day = new Date(toUtcMs(date)).getUTCDay() // 0 = Sunday, 6 = Saturday
  return day === 0 || day === 6
}

const WEEKDAYS = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat']
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']

function dateParts(date: LocalDate) {
  const [y, m, d] = date.split('-').map(Number)
  return {
    day: d,
    month: MONTHS[m - 1],
    weekday: WEEKDAYS[new Date(Date.UTC(y, m - 1, d)).getUTCDay()],
  }
}

/** '2026-12-21' becomes '21 Dec'. */
export function formatShortDate(date: LocalDate): string {
  const { day, month } = dateParts(date)
  return `${day} ${month}`
}

/** 'Today', 'Yesterday', or e.g. 'Sun 20 Dec'. */
export function formatDayHeading(date: LocalDate, todayLocal: LocalDate): string {
  if (date === todayLocal) return 'Today'
  if (date === addDays(todayLocal, -1)) return 'Yesterday'
  const { weekday, day, month } = dateParts(date)
  return `${weekday} ${day} ${month}`
}

/** Based on the hour in the user's timezone, not the device's. */
export function getGreeting(now: Date, timeZone = 'Asia/Kuala_Lumpur'): string {
  const hour = Number(
    new Intl.DateTimeFormat('en-US', { timeZone, hour: 'numeric', hourCycle: 'h23' }).format(now),
  )
  if (hour < 12) return 'Good morning'
  if (hour < 18) return 'Good afternoon'
  return 'Good evening'
}

/** '2027-01-09' becomes '9 Jan 2027'. For dates that may be in another year. */
export function formatLongDate(date: LocalDate): string {
  return `${formatShortDate(date)} ${date.slice(0, 4)}`
}
__PART2_END__
echo "wrote src/utils/dates.ts"

mkdir -p "tests/integration"
cat > "tests/integration/budgetsAndGoals.test.ts" <<'__PART2_END__'
import 'fake-indexeddb/auto'
import Dexie from 'dexie'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { ZodError } from 'zod'
import { BudgetDatabase } from '../../src/database/db'
import { STORES_V1 } from '../../src/database/schema'
import { LocalBudgetRepository } from '../../src/repositories/LocalBudgetRepository'
import { eraseAllData } from '../../src/services/budgetService'
import { createBudgetStore } from '../../src/stores/budgetStore'
import type { Budget, SavingsContribution, SavingsGoal } from '../../src/types'
import { makeState, NOW, tx, TODAY } from '../unit/helpers'

let counter = 0
const opened: BudgetDatabase[] = []
const names: string[] = []

function freshDb(name = `goals-test-${++counter}`) {
  const db = new BudgetDatabase(name)
  opened.push(db)
  names.push(name)
  return { db, name, repo: new LocalBudgetRepository(db) }
}

afterEach(async () => {
  vi.restoreAllMocks()
  for (const db of opened.splice(0)) await db.delete()
  for (const name of names.splice(0)) await Dexie.delete(name)
})

const goal = (over: Partial<SavingsGoal> = {}): SavingsGoal => ({
  id: 'g1',
  name: 'Laptop',
  targetAmount: 100_000,
  createdAt: NOW,
  ...over,
})
let n = 0
const contribution = (over: Partial<SavingsContribution> = {}): SavingsContribution => ({
  id: `c${++n}`,
  goalId: 'g1',
  amount: 5_000,
  date: TODAY,
  createdAt: NOW,
  ...over,
})
const budget = (over: Partial<Budget> = {}): Budget => ({
  id: 'budget-c1-Food',
  category: 'Food',
  limit: 30_000,
  payCycleId: 'c1',
  ...over,
})

describe('budgets in the repository', () => {
  it('saves, updates (same id) and deletes', async () => {
    const { repo } = freshDb()
    await repo.saveBudget(budget())
    await repo.saveBudget(budget({ limit: 40_000 }))
    expect(await repo.getBudgets()).toEqual([budget({ limit: 40_000 })])
    await repo.deleteBudget('budget-c1-Food')
    expect(await repo.getBudgets()).toEqual([])
  })

  it('rejects a zero limit', async () => {
    const { repo } = freshDb()
    await expect(repo.saveBudget(budget({ limit: 0 }))).rejects.toBeInstanceOf(ZodError)
  })
})

describe('goals in the repository', () => {
  it('saves, updates and lists goals and contributions', async () => {
    const { repo } = freshDb()
    await repo.saveGoal(goal())
    await repo.saveGoal(goal({ name: 'New laptop' }))
    await repo.saveContribution(contribution())
    expect((await repo.getGoals()).map((g) => g.name)).toEqual(['New laptop'])
    expect(await repo.getContributions()).toHaveLength(1)
  })

  it('rejects bad data', async () => {
    const { repo } = freshDb()
    await expect(repo.saveGoal(goal({ targetAmount: 0 }))).rejects.toBeInstanceOf(ZodError)
    await expect(repo.saveContribution(contribution({ amount: 0 }))).rejects.toBeInstanceOf(ZodError)
    await expect(repo.saveContribution(contribution({ amount: 10.5 }))).rejects.toBeInstanceOf(ZodError)
  })

  it('deleting a goal also deletes its contributions, and only its own', async () => {
    const { repo } = freshDb()
    await repo.saveGoal(goal())
    await repo.saveGoal(goal({ id: 'g2', name: 'Trip' }))
    await repo.saveContribution(contribution())
    await repo.saveContribution(contribution({ goalId: 'g2' }))
    await repo.deleteGoal('g1')
    expect((await repo.getGoals()).map((g) => g.id)).toEqual(['g2'])
    expect((await repo.getContributions()).map((c) => c.goalId)).toEqual(['g2'])
  })

  it('deleting a goal is all or nothing', async () => {
    const { repo, db } = freshDb()
    await repo.saveGoal(goal())
    await repo.saveContribution(contribution())
    // Make the second step fail, after the contributions were already deleted inside the transaction.
    vi.spyOn(db.savingsGoals, 'delete').mockRejectedValueOnce(new Error('disk full'))
    await expect(repo.deleteGoal('g1')).rejects.toThrow('disk full')
    expect(await repo.getGoals()).toHaveLength(1)
    expect(await repo.getContributions()).toHaveLength(1) // rolled back, not lost
  })

  it('includes contributions when loading the engine state', async () => {
    const { repo } = freshDb()
    const base = makeState()
    await repo.saveAccount(base.accounts[0])
    await repo.savePayCycle(base.payCycle)
    await repo.saveContribution(contribution({ amount: 7_000 }))
    const loaded = await repo.loadState(TODAY)
    expect(loaded?.contributions.map((c) => c.amount)).toEqual([7_000])
  })
})

describe('backup with goals', () => {
  it('round-trips budgets, goals and contributions', async () => {
    const source = freshDb()
    await source.repo.saveBudget(budget())
    await source.repo.saveGoal(goal())
    await source.repo.saveContribution(contribution())
    const backup = JSON.parse(JSON.stringify(await source.repo.exportBackup(NOW)))

    const target = freshDb()
    await target.repo.importBackup(backup)
    expect(await target.repo.getBudgets()).toHaveLength(1)
    expect(await target.repo.getGoals()).toEqual([goal()])
    expect(await target.repo.getContributions()).toHaveLength(1)
  })

  it('still imports a backup made before goals existed', async () => {
    const { repo } = freshDb()
    await repo.saveGoal(goal()) // should be replaced by the import
    await repo.importBackup({
      app: 'budget-app',
      version: 1,
      exportedAt: NOW,
      data: {
        accounts: [],
        transactions: [],
        commitments: [],
        wishlistHolds: [],
        budgets: [],
        payCycles: [],
        settings: [],
        // no savingsGoals or savingsContributions: this is the old format
      },
    })
    expect(await repo.getGoals()).toEqual([])
    expect(await repo.getContributions()).toEqual([])
  })
})

describe('database upgrade from version 1', () => {
  it('keeps existing data and adds the new tables', async () => {
    const name = `upgrade-${++counter}`
    names.push(name)

    // The database exactly as it was before Part 2.
    const old = new Dexie(name)
    old.version(1).stores(STORES_V1)
    await old.table('transactions').put(tx({ type: 'expense', amount: 1_234, date: TODAY }))
    old.close()

    const { repo } = freshDb(name)
    expect(await repo.getTransactions()).toHaveLength(1)
    await repo.saveGoal(goal())
    await repo.saveContribution(contribution())
    expect(await repo.getGoals()).toHaveLength(1)
    expect((await repo.getTransactions())[0].amount).toBe(1_234)
  })
})

describe('store: budgets and goals', () => {
  async function ready(balance = 100_000) {
    const { db, repo } = freshDb()
    const store = createBudgetStore(repo, () => new Date('2026-12-21T04:00:00.000Z'))
    await store.getState().load()
    await store.getState().completeSetup({
      name: 'Sam',
      openingBalance: balance,
      startDate: '2026-12-21',
      endDate: '2027-01-19',
    })
    return { db, repo, store }
  }

  it('saves and removes a budget, and loads it again', async () => {
    const { store, repo } = await ready()
    const cycleId = store.getState().state!.payCycle.id
    await store.getState().saveBudget(budget({ payCycleId: cycleId }))
    expect(store.getState().budgets).toHaveLength(1)

    const reloaded = createBudgetStore(repo, () => new Date('2026-12-21T04:00:00.000Z'))
    await reloaded.getState().load()
    expect(reloaded.getState().budgets).toHaveLength(1)

    await store.getState().deleteBudget('budget-c1-Food')
    expect(store.getState().budgets).toEqual([])
  })

  it('saving lowers what is available but not the balance', async () => {
    const { store } = await ready()
    await store.getState().saveGoal(goal())
    await store.getState().addContribution('g1', 30_000)
    const s = store.getState().snapshot!
    expect(s.currentBalance).toBe(100_000)
    expect(s.savedAmount).toBe(30_000)
    expect(s.availableBalance).toBe(70_000)
    expect(s.dailyAllowance).toBe(2_333) // RM700 / 30 days
  })

  it('cannot save more than is available', async () => {
    const { store } = await ready()
    await store.getState().saveGoal(goal())
    await expect(store.getState().addContribution('g1', 100_001)).rejects.toThrow(/available to save/)
    expect(store.getState().snapshot!.savedAmount).toBe(0)
    // Saving exactly everything that is available is allowed.
    await store.getState().addContribution('g1', 100_000)
    expect(store.getState().snapshot!.availableBalance).toBe(0)
  })

  it('cannot withdraw more than that goal holds, and a withdrawal gives the money back', async () => {
    const { store } = await ready()
    await store.getState().saveGoal(goal())
    await store.getState().saveGoal(goal({ id: 'g2', name: 'Trip' }))
    await store.getState().addContribution('g1', 10_000)
    await store.getState().addContribution('g2', 50_000)

    // g1 holds only RM100, even though RM500 sits in the other goal.
    await expect(store.getState().addContribution('g1', -20_000)).rejects.toThrow()
    await store.getState().addContribution('g1', -4_000)
    expect(store.getState().snapshot!.savedAmount).toBe(56_000)
    expect(store.getState().snapshot!.availableBalance).toBe(44_000)
  })

  it('refuses a contribution to a goal that does not exist', async () => {
    const { store } = await ready()
    await expect(store.getState().addContribution('nope', 1_000)).rejects.toThrow(/no longer exists/)
  })

  it('deleting a goal frees the money it held', async () => {
    const { store } = await ready()
    await store.getState().saveGoal(goal())
    await store.getState().addContribution('g1', 25_000)
    await store.getState().deleteGoal('g1')
    expect(store.getState().goals).toEqual([])
    expect(store.getState().snapshot!.availableBalance).toBe(100_000)
  })

  it('erasing all data clears budgets and goals too', async () => {
    const { store, repo } = await ready()
    await store.getState().saveGoal(goal())
    await store.getState().addContribution('g1', 1_000)
    await store.getState().saveBudget(budget())
    await eraseAllData(repo, NOW)
    expect(await repo.getGoals()).toEqual([])
    expect(await repo.getContributions()).toEqual([])
    expect(await repo.getBudgets()).toEqual([])
    await store.getState().load()
    expect(store.getState().status).toBe('needs-setup')
    expect(store.getState().goals).toEqual([])
    expect(store.getState().budgets).toEqual([])
  })
})
__PART2_END__
echo "wrote tests/integration/budgetsAndGoals.test.ts"

mkdir -p "tests/unit"
cat > "tests/unit/budgets.test.ts" <<'__PART2_END__'
import { describe, it, expect } from 'vitest'
import { calculateBudgetProgress, summariseBudgets } from '../../src/engine/budgets'
import type { Budget } from '../../src/types'
import { makeState, tx, TODAY } from './helpers'

const cycle = makeState().payCycle // id 'c1', 10 Dec to 9 Jan
const budget = (category: string, limit: number, payCycleId = 'c1'): Budget => ({
  id: `b-${category}`,
  category,
  limit,
  payCycleId,
})

describe('calculateBudgetProgress', () => {
  it('reports spent, remaining and percent used', () => {
    const [food] = calculateBudgetProgress(
      [budget('Food', 60_000)],
      [tx({ type: 'expense', amount: 48_000, date: '2026-12-15', category: 'Food' })],
      cycle,
      TODAY,
    )
    expect(food).toMatchObject({ spent: 48_000, remaining: 12_000, percentUsed: 80, status: 'warning' })
  })

  it('is ok below 80%, warning from 80% to exactly 100%, and over beyond the limit', () => {
    const run = (spent: number) =>
      calculateBudgetProgress(
        [budget('Food', 10_000)],
        [tx({ type: 'expense', amount: spent, date: '2026-12-15', category: 'Food' })],
        cycle,
        TODAY,
      )[0]
    expect(run(7_900).status).toBe('ok')
    expect(run(8_000).status).toBe('warning')
    expect(run(10_000).status).toBe('warning') // used up, but not over
    expect(run(10_001).status).toBe('over')
    expect(run(15_000)).toMatchObject({ percentUsed: 150, remaining: -5_000 })
  })

  it('treats a category with no spending as 0% used', () => {
    const [p] = calculateBudgetProgress([budget('Food', 10_000)], [], cycle, TODAY)
    expect(p).toMatchObject({ spent: 0, percentUsed: 0, status: 'ok' })
  })

  it('nets refunds off spending', () => {
    const [p] = calculateBudgetProgress(
      [budget('Shopping', 20_000)],
      [
        tx({ type: 'expense', amount: 15_000, date: '2026-12-15', category: 'Shopping' }),
        tx({ type: 'refund', amount: 5_000, date: '2026-12-16', category: 'Shopping' }),
      ],
      cycle,
      TODAY,
    )
    expect(p.spent).toBe(10_000)
  })

  it('only counts spending inside the cycle', () => {
    const [p] = calculateBudgetProgress(
      [budget('Food', 10_000)],
      [
        tx({ type: 'expense', amount: 9_000, date: '2026-12-01', category: 'Food' }), // earlier cycle
        tx({ type: 'expense', amount: 1_000, date: '2026-12-20', category: 'Food' }),
      ],
      cycle,
      TODAY,
    )
    expect(p.spent).toBe(1_000)
  })

  it('ignores budgets that belong to a different cycle', () => {
    const result = calculateBudgetProgress(
      [budget('Food', 10_000), budget('Bills', 5_000, 'older-cycle')],
      [],
      cycle,
      TODAY,
    )
    expect(result.map((p) => p.budget.category)).toEqual(['Food'])
  })

  it('lists the most used budget first, ties A to Z', () => {
    const result = calculateBudgetProgress(
      [budget('Transport', 10_000), budget('Food', 10_000), budget('Bills', 10_000)],
      [
        tx({ type: 'expense', amount: 9_000, date: '2026-12-15', category: 'Transport' }),
        tx({ type: 'expense', amount: 2_000, date: '2026-12-15', category: 'Food' }),
        tx({ type: 'expense', amount: 2_000, date: '2026-12-15', category: 'Bills' }),
      ],
      cycle,
      TODAY,
    )
    expect(result.map((p) => p.budget.category)).toEqual(['Transport', 'Bills', 'Food'])
  })
})

describe('summariseBudgets', () => {
  it('totals the limits and spending, and counts budgets that are over', () => {
    const progress = calculateBudgetProgress(
      [budget('Food', 10_000), budget('Bills', 10_000)],
      [
        tx({ type: 'expense', amount: 12_000, date: '2026-12-15', category: 'Food' }),
        tx({ type: 'expense', amount: 3_000, date: '2026-12-15', category: 'Bills' }),
      ],
      cycle,
      TODAY,
    )
    expect(summariseBudgets(progress)).toEqual({
      totalLimit: 20_000,
      totalSpent: 15_000,
      percentUsed: 75,
      overCount: 1,
    })
  })

  it('handles no budgets', () => {
    expect(summariseBudgets([])).toEqual({ totalLimit: 0, totalSpent: 0, percentUsed: 0, overCount: 0 })
  })
})
__PART2_END__
echo "wrote tests/unit/budgets.test.ts"

mkdir -p "tests/unit"
cat > "tests/unit/helpers.ts" <<'__PART2_END__'
import type { BudgetState, Commitment, Transaction, WishlistHold } from '../../src/types'

export const TODAY = '2026-12-21' // a Monday
export const NOW = '2026-12-21T04:00:00.000Z' // noon in Malaysia

let counter = 0
const nextId = (prefix: string) => `${prefix}-${++counter}`

/** One account with RM2,500, and a cycle with exactly 20 days left (today to 9 Jan inclusive). */
export function makeState(overrides: Partial<BudgetState> = {}): BudgetState {
  return {
    accounts: [
      { id: 'a1', name: 'Main', openingBalance: 250_000, createdAt: '2026-12-01T00:00:00.000Z' },
    ],
    transactions: [],
    commitments: [],
    wishlistHolds: [],
    contributions: [],
    payCycle: { id: 'c1', startDate: '2026-12-10', endDate: '2027-01-09', income: 0 },
    ...overrides,
  }
}

export function tx(
  o: Pick<Transaction, 'type' | 'amount' | 'date'> & Partial<Transaction>,
): Transaction {
  return {
    id: nextId('tx'),
    accountId: 'a1',
    category: 'Food',
    description: '',
    createdAt: '2026-12-01T00:00:00.000Z',
    ...o,
  }
}

export function commitment(o: Partial<Commitment> & Pick<Commitment, 'amount'>): Commitment {
  return {
    id: nextId('cm'),
    name: 'Rent',
    dueDate: '2026-12-25',
    category: 'Bills',
    status: 'upcoming',
    ...o,
  }
}

export function hold(o: Partial<WishlistHold> & Pick<WishlistHold, 'amount'>): WishlistHold {
  return {
    id: nextId('wh'),
    itemName: 'Headphones',
    createdAt: '2026-12-21T02:00:00.000Z',
    expiresAt: '2026-12-22T02:00:00.000Z',
    status: 'holding',
    ...o,
  }
}
__PART2_END__
echo "wrote tests/unit/helpers.ts"

mkdir -p "tests/unit"
cat > "tests/unit/savings.test.ts" <<'__PART2_END__'
import { describe, it, expect } from 'vitest'
import { calculateGoalProgress, MIN_DAYS_FOR_PACE } from '../../src/engine/savings'
import { calculateSnapshot } from '../../src/engine/calculateSnapshot'
import type { SavingsContribution, SavingsGoal } from '../../src/types'
import { makeState, NOW, TODAY } from './helpers'

const goal = (over: Partial<SavingsGoal> = {}): SavingsGoal => ({
  id: 'g1',
  name: 'Laptop',
  targetAmount: 100_000,
  createdAt: '2026-12-01T00:00:00.000Z',
  ...over,
})
let n = 0
const put = (amount: number, date: string, goalId = 'g1'): SavingsContribution => ({
  id: `c${++n}`,
  goalId,
  amount,
  date,
  createdAt: '2026-12-01T00:00:00.000Z',
})

describe('calculateGoalProgress', () => {
  it('starts at zero with nothing to estimate', () => {
    expect(calculateGoalProgress(goal(), [], TODAY)).toEqual({
      saved: 0,
      remaining: 100_000,
      percent: 0,
      completed: false,
      estimatedCompletion: null,
      requiredPerDay: null,
      daysLeftToTarget: null,
      onTrack: null,
    })
  })

  it('adds contributions, floors the percent and ignores other goals', () => {
    const p = calculateGoalProgress(
      goal(),
      [put(30_000, TODAY), put(12_345, TODAY), put(99_999, TODAY, 'someone-else')],
      TODAY,
    )
    expect(p).toMatchObject({ saved: 42_345, remaining: 57_655, percent: 42, completed: false })
  })

  it('nets withdrawals off and never goes below zero', () => {
    expect(calculateGoalProgress(goal(), [put(10_000, TODAY), put(-4_000, TODAY)], TODAY).saved).toBe(6_000)
    expect(calculateGoalProgress(goal(), [put(1_000, TODAY), put(-5_000, TODAY)], TODAY).saved).toBe(0)
  })

  it('completes at the target and stays at 100% when over-saved', () => {
    const p = calculateGoalProgress(goal(), [put(100_000, TODAY)], TODAY)
    expect(p).toMatchObject({ completed: true, percent: 100, remaining: 0, estimatedCompletion: null })
    expect(calculateGoalProgress(goal(), [put(120_000, TODAY)], TODAY).percent).toBe(100)
  })

  it('estimates completion from the pace so far', () => {
    // RM250 saved over 10 days (12 to 21 Dec inclusive) is RM25 a day; RM750 left is 30 more days.
    const p = calculateGoalProgress(goal(), [put(25_000, '2026-12-12')], TODAY)
    expect(p.estimatedCompletion).toBe('2027-01-20')
  })

  it('rounds the estimate up, so it never promises too early', () => {
    // RM100 over 10 days (RM10 a day). RM900 left is exactly 90 days; RM900.01 left needs a 91st.
    const week = [put(10_000, '2026-12-12')]
    expect(calculateGoalProgress(goal(), week, TODAY).estimatedCompletion).toBe('2027-03-21')
    const slightly = calculateGoalProgress(goal({ targetAmount: 100_001 }), week, TODAY)
    expect(slightly.estimatedCompletion).toBe('2027-03-22')
  })

  it('does not estimate from less than a week of saving', () => {
    const justStarted = [put(50_000, TODAY)]
    expect(calculateGoalProgress(goal(), justStarted, TODAY).estimatedCompletion).toBeNull()
    // The week boundary: day 6 is too early, day 7 is the first estimate.
    expect(calculateGoalProgress(goal(), [put(10_000, '2026-12-16')], TODAY).estimatedCompletion).toBeNull()
    expect(calculateGoalProgress(goal(), [put(10_000, '2026-12-15')], TODAY).estimatedCompletion).not.toBeNull()
    expect(MIN_DAYS_FOR_PACE).toBe(7)
  })

  it('gives no estimate when the pace is too slow to mean anything', () => {
    expect(calculateGoalProgress(goal({ targetAmount: 100_000_000 }), [put(1, '2026-12-01')], TODAY).estimatedCompletion).toBeNull()
  })

  describe('with a target date', () => {
    it('works out the daily amount needed, rounded up', () => {
      const p = calculateGoalProgress(goal({ targetDate: '2027-01-20' }), [put(20_000, TODAY)], TODAY)
      expect(p.daysLeftToTarget).toBe(30)
      expect(p.requiredPerDay).toBe(Math.ceil(80_000 / 30))
    })

    it('is on track when the pace reaches the date, and off track when it does not', () => {
      const fast = calculateGoalProgress(goal({ targetDate: '2027-03-01' }), [put(50_000, '2026-12-12')], TODAY)
      expect(fast.onTrack).toBe(true)
      const slow = calculateGoalProgress(goal({ targetDate: '2026-12-31' }), [put(1_000, '2026-12-12')], TODAY)
      expect(slow.onTrack).toBe(false)
    })

    it('has no verdict before anything is saved, or before a week of pace exists', () => {
      expect(calculateGoalProgress(goal({ targetDate: '2027-03-01' }), [], TODAY).onTrack).toBeNull()
      expect(calculateGoalProgress(goal({ targetDate: '2027-03-01' }), [put(1_000, TODAY)], TODAY).onTrack).toBeNull()
    })

    it('treats a past date as needing the whole remainder today', () => {
      const p = calculateGoalProgress(goal({ targetDate: '2026-12-01' }), [put(20_000, TODAY)], TODAY)
      expect(p.requiredPerDay).toBe(80_000)
    })

    it('is on track once complete', () => {
      const p = calculateGoalProgress(goal({ targetDate: '2027-03-01' }), [put(100_000, TODAY)], TODAY)
      expect(p).toMatchObject({ onTrack: true, requiredPerDay: null })
    })
  })
})

describe('savings and the snapshot', () => {
  it('takes saved money out of what is available, without touching the balance', () => {
    const state = makeState({ contributions: [put(30_000, TODAY)] })
    const s = calculateSnapshot(state, TODAY, NOW)
    expect(s.currentBalance).toBe(250_000)
    expect(s.savedAmount).toBe(30_000)
    expect(s.availableBalance).toBe(220_000)
    expect(s.dailyAllowance).toBe(11_000) // RM2,200 over 20 days
  })

  it('gives the money back when it is withdrawn', () => {
    const state = makeState({ contributions: [put(30_000, TODAY), put(-30_000, TODAY)] })
    const s = calculateSnapshot(state, TODAY, NOW)
    expect(s.savedAmount).toBe(0)
    expect(s.availableBalance).toBe(250_000)
  })
})
__PART2_END__
echo "wrote tests/unit/savings.test.ts"

mkdir -p docs
cat >> docs/financial-rules.md <<'__PART2_END__'

## Savings goals

- Money put into a goal is set aside. It does not change the account balance, so it can never be spent twice.
- available = balance - reserved commitments - cooling-off holds - saved in goals.
- Withdrawing from a goal gives the money back. A goal can only be withdrawn from up to what it holds.
- Deleting a goal deletes its contributions in the same database transaction, so the money returns to available.
- A completion estimate needs at least 7 days of saving history; before that no estimate or on-track verdict is shown.

## Budgets

- One budget per expense category per pay cycle.
- Status: ok below 80% used, warning from 80% up to the limit, over once spending is above the limit.
- Spending counts expenses minus refunds dated inside the cycle and not after today.
__PART2_END__
echo "appended savings and budget rules to docs/financial-rules.md"