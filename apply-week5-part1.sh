#!/bin/bash
# Week 5 Part 1: pay cycles and recurring bills.
# Run from the budget-app project root: bash apply-week5-part1.sh
set -e
test -f package.json || { echo "Run this from the budget-app folder (no package.json here)."; exit 1; }

mkdir -p "src/app"
cat > "src/app/router.tsx" <<'__W5_END__'
import { Navigate, Route, Routes } from 'react-router'
import AppShell from '../components/layout/AppShell'
import BudgetsPage from '../features/budgets/BudgetsPage'
import CommitmentsPage from '../features/commitments/CommitmentsPage'
import CyclePage from '../features/cycle/CyclePage'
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
        <Route path="bills" element={<CommitmentsPage />} />
        <Route path="cycle" element={<CyclePage />} />
        <Route path="settings" element={<SettingsPage />} />
        <Route path="*" element={<Navigate to="/" replace />} />
      </Route>
    </Routes>
  )
}
__W5_END__
echo "wrote src/app/router.tsx"

mkdir -p "src/components/layout"
cat > "src/components/layout/AppShell.tsx" <<'__W5_END__'
import { CirclePlus, House, ReceiptText, Target, Wallet } from 'lucide-react'
import { Link, NavLink, Outlet } from 'react-router'
import { TransactionForm } from '../../features/transactions/TransactionForm'
import { useBudgetStore } from '../../stores/useBudgetStore'
import { useUiStore } from '../../stores/uiStore'
import { formatShortDate, getGreeting } from '../../utils/dates'

const NAV = [
  { to: '/', label: 'Home', Icon: House, end: true },
  { to: '/transactions', label: 'Activity', Icon: ReceiptText, end: false },
] as const

const NAV_AFTER = [
  { to: '/budgets', label: 'Budgets', Icon: Wallet, end: false },
  { to: '/goals', label: 'Goals', Icon: Target, end: false },
] as const

const linkClass = ({ isActive }: { isActive: boolean }) =>
  `flex flex-1 flex-col items-center gap-1 py-3 text-xs font-medium ${
    isActive ? 'text-forest' : 'text-ink/50'
  }`

export default function AppShell() {
  const profile = useBudgetStore((s) => s.profile)
  const nowIso = useBudgetStore((s) => s.nowIso)
  const cycle = useBudgetStore((s) => s.state?.payCycle)
  const openAdd = useUiStore((s) => s.openAdd)

  const name = profile?.name
  const greeting = getGreeting(new Date(nowIso), profile?.timezone)

  return (
    <div className="mx-auto min-h-dvh max-w-md pb-28">
      <header className="flex items-center justify-between px-6 pb-4 pt-8">
        <div>
          <p className="text-ink/60">{greeting}</p>
          {name && <p className="text-xl font-bold">{name}</p>}
        </div>
        <div className="flex items-center gap-3">
          {cycle && (
            <Link to="/cycle" aria-label="Pay cycle" className="text-sm text-ink/60 underline decoration-ink/20 underline-offset-4">
              {formatShortDate(cycle.startDate)} – {formatShortDate(cycle.endDate)}
            </Link>
          )}
          <Link
            to="/settings"
            aria-label="Settings"
            className="flex size-11 items-center justify-center rounded-full bg-mantis text-lg font-bold"
          >
            {(name ?? 'You').charAt(0).toUpperCase()}
          </Link>
        </div>
      </header>

      <main className="px-6">
        <Outlet />
      </main>

      <nav
        aria-label="Main"
        className="fixed inset-x-0 bottom-0 border-t border-ink/10 bg-paper/95 backdrop-blur"
      >
        <div className="mx-auto flex max-w-md items-end px-2">
          {NAV.map(({ to, label, Icon, end }) => (
            <NavLink key={to} to={to} end={end} className={linkClass}>
              <Icon className="size-6" aria-hidden />
              {label}
            </NavLink>
          ))}
          <button
            type="button"
            onClick={openAdd}
            className="flex flex-1 flex-col items-center gap-1 py-3 text-xs font-medium text-ink/50"
          >
            <CirclePlus className="size-6" aria-hidden />
            Add
          </button>
          {NAV_AFTER.map(({ to, label, Icon, end }) => (
            <NavLink key={to} to={to} end={end} className={linkClass}>
              <Icon className="size-6" aria-hidden />
              {label}
            </NavLink>
          ))}
        </div>
      </nav>

      <TransactionForm />
    </div>
  )
}
__W5_END__
echo "wrote src/components/layout/AppShell.tsx"

mkdir -p "src/database"
cat > "src/database/db.ts" <<'__W5_END__'
import Dexie, { type EntityTable } from 'dexie'
import type {
  Account,
  Budget,
  Commitment,
  PayCycle,
  RecurringCommitment,
  SavingsContribution,
  SavingsGoal,
  Transaction,
  WishlistHold,
} from '../types'
import { DEFAULT_DB_NAME, STORES_V1, STORES_V2, STORES_V3, type Setting } from './schema'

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
  recurringCommitments!: EntityTable<RecurringCommitment, 'id'>

  constructor(name: string = DEFAULT_DB_NAME) {
    super(name)
    this.version(1).stores(STORES_V1)
    // Browsers that already have version 1 upgrade automatically and keep all their data.
    this.version(2).stores(STORES_V2)
    this.version(3).stores(STORES_V3)
  }
}
__W5_END__
echo "wrote src/database/db.ts"

mkdir -p "src/database"
cat > "src/database/schema.ts" <<'__W5_END__'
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

/** Version 3 adds recurring bills. Existing browsers upgrade automatically. */
export const STORES_V3 = {
  recurringCommitments: 'id, active',
}
__W5_END__
echo "wrote src/database/schema.ts"

mkdir -p "src/engine"
cat > "src/engine/budgets.ts" <<'__W5_END__'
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

/** One budget per category per cycle, so the id is predictable and saving twice just updates it. */
export function makeBudgetId(cycleId: string, category: string): string {
  return `budget-${cycleId}-${category}`
}
__W5_END__
echo "wrote src/engine/budgets.ts"

mkdir -p "src/engine"
cat > "src/engine/cycles.ts" <<'__W5_END__'
import type { Budget, LocalDate, PayCycle, Sen } from '../types'
import { addDays, addMonths, daysBetween } from '../utils/dates'
import { makeBudgetId } from './budgets'

export type CyclePreset = 'weekly' | 'fortnightly' | 'monthly' | 'custom'

/** The last day of a cycle that starts on `start`. Custom has no rule, so it returns null. */
export function presetEndDate(start: LocalDate, preset: CyclePreset): LocalDate | null {
  switch (preset) {
    case 'weekly':
      return addDays(start, 6)
    case 'fortnightly':
      return addDays(start, 13)
    case 'monthly':
      return addDays(addMonths(start, 1), -1)
    case 'custom':
      return null
  }
}

/** The day after the previous cycle ends, with the same shape (weekly, monthly or same length). */
export function suggestNextCycle(previous: PayCycle): { startDate: LocalDate; endDate: LocalDate } {
  const startDate = addDays(previous.endDate, 1)
  const isMonthly = previous.endDate === presetEndDate(previous.startDate, 'monthly')
  const endDate = isMonthly
    ? (presetEndDate(startDate, 'monthly') as LocalDate)
    : addDays(startDate, daysBetween(previous.startDate, previous.endDate))
  return { startDate, endDate }
}

export type CyclePlan =
  | { ok: true; cycle: PayCycle; previous?: PayCycle }
  | { ok: false; error: string }

/**
 * Starting a cycle. If the latest cycle is still running on the new start date it is shortened
 * to end the day before, so cycles never overlap and past spending stays with the right cycle.
 */
export function planNewCycle(
  existing: PayCycle[],
  input: { startDate: LocalDate; endDate: LocalDate; income: Sen },
): CyclePlan {
  if (input.endDate < input.startDate) return { ok: false, error: 'The end date must be on or after the start date.' }
  const latest = [...existing].sort((a, b) => a.startDate.localeCompare(b.startDate)).at(-1)
  if (latest !== undefined && input.startDate <= latest.startDate) {
    return { ok: false, error: 'The new cycle must start after your current one starts.' }
  }
  const cycle: PayCycle = {
    id: `cycle-${input.startDate}`,
    startDate: input.startDate,
    endDate: input.endDate,
    income: input.income,
  }
  if (latest !== undefined && latest.endDate >= input.startDate) {
    return { ok: true, cycle, previous: { ...latest, endDate: addDays(input.startDate, -1) } }
  }
  return { ok: true, cycle }
}

export type CycleEditPlan = { ok: true; cycle: PayCycle } | { ok: false; error: string }

/** Changing the end date or expected income of a cycle that already exists. */
export function planCycleEdit(
  existing: PayCycle[],
  cycle: PayCycle,
  changes: { endDate: LocalDate; income: Sen },
): CycleEditPlan {
  if (changes.endDate < cycle.startDate) return { ok: false, error: 'The end date must be on or after the start date.' }
  const next = existing
    .filter((c) => c.startDate > cycle.startDate)
    .sort((a, b) => a.startDate.localeCompare(b.startDate))[0]
  if (next !== undefined && changes.endDate >= next.startDate) {
    return { ok: false, error: 'This would overlap the next cycle, which starts on that date or earlier.' }
  }
  return { ok: true, cycle: { ...cycle, endDate: changes.endDate, income: changes.income } }
}

/** The previous cycle's budgets, re-created for the new cycle. */
export function copyBudgets(budgets: Budget[], fromCycleId: string, toCycleId: string): Budget[] {
  return budgets
    .filter((b) => b.payCycleId === fromCycleId)
    .map((b) => ({ ...b, id: makeBudgetId(toCycleId, b.category), payCycleId: toCycleId }))
}
__W5_END__
echo "wrote src/engine/cycles.ts"

mkdir -p "src/engine"
cat > "src/engine/recurrence.ts" <<'__W5_END__'
import type { Commitment, Frequency, LocalDate, PayCycle, RecurringCommitment } from '../types'
import { addDays, addMonths } from '../utils/dates'

const MAX_STEPS = 5000 // far more than any real bill; stops a bad date from looping forever

/** The nth due date (0 is the start date). */
export function occurrenceDate(start: LocalDate, frequency: Frequency, n: number): LocalDate {
  switch (frequency) {
    case 'weekly':
      return addDays(start, 7 * n)
    case 'fortnightly':
      return addDays(start, 14 * n)
    case 'monthly':
      return addMonths(start, n)
    case 'yearly':
      return addMonths(start, 12 * n)
  }
}

/** Every due date from `from` to `to`, both inclusive. */
export function occurrencesBetween(
  start: LocalDate,
  frequency: Frequency,
  from: LocalDate,
  to: LocalDate,
): LocalDate[] {
  const dates: LocalDate[] = []
  for (let n = 0; n < MAX_STEPS; n++) {
    const date = occurrenceDate(start, frequency, n)
    if (date > to) break
    if (date >= from) dates.push(date)
  }
  return dates
}

/** The first due date on or after `todayLocal`. */
export function nextDueDate(template: RecurringCommitment, todayLocal: LocalDate): LocalDate {
  for (let n = 0; n < MAX_STEPS; n++) {
    const date = occurrenceDate(template.startDate, template.frequency, n)
    if (date >= todayLocal) return date
  }
  return template.startDate
}

/** Predictable, so generating the same bill twice just finds it already there. */
export function commitmentIdFor(recurringId: string, dueDate: LocalDate): string {
  return `${recurringId}-${dueDate}`
}

export interface CommitmentChanges {
  upsert: Commitment[]
  remove: string[]
}

/**
 * Works out what must change so the stored bills match the templates:
 * - every active template gets a bill for each due date inside the cycle;
 * - unpaid bills follow their template when its name, amount or category changes;
 * - unpaid bills that no longer belong (paused or deleted template, moved start date) go.
 * Paid and skipped bills are history and are never touched.
 */
export function planRecurringSync(
  templates: RecurringCommitment[],
  existing: Commitment[],
  cycle: PayCycle,
): CommitmentChanges {
  const byId = new Map(templates.map((t) => [t.id, t]))
  const existingIds = new Set(existing.map((c) => c.id))
  const upsert: Commitment[] = []
  const remove: string[] = []

  for (const bill of existing) {
    if (bill.recurringId === undefined || bill.status !== 'upcoming') continue
    const template = byId.get(bill.recurringId)
    const stillDue =
      template !== undefined &&
      template.active &&
      occurrencesBetween(template.startDate, template.frequency, bill.dueDate, bill.dueDate).length === 1
    if (!stillDue) {
      remove.push(bill.id)
    } else if (
      bill.name !== template.name ||
      bill.amount !== template.amount ||
      bill.category !== template.category
    ) {
      upsert.push({ ...bill, name: template.name, amount: template.amount, category: template.category })
    }
  }

  for (const template of templates) {
    if (!template.active) continue
    const dates = occurrencesBetween(template.startDate, template.frequency, cycle.startDate, cycle.endDate)
    for (const dueDate of dates) {
      const id = commitmentIdFor(template.id, dueDate)
      if (existingIds.has(id)) continue
      upsert.push({
        id,
        name: template.name,
        amount: template.amount,
        dueDate,
        category: template.category,
        status: 'upcoming',
        recurringId: template.id,
      })
    }
  }

  return { upsert, remove }
}
__W5_END__
echo "wrote src/engine/recurrence.ts"

mkdir -p "src/features/budgets"
cat > "src/features/budgets/BudgetForm.tsx" <<'__W5_END__'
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
__W5_END__
echo "wrote src/features/budgets/BudgetForm.tsx"

mkdir -p "src/features/commitments"
cat > "src/features/commitments/CommitmentForm.tsx" <<'__W5_END__'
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
__W5_END__
echo "wrote src/features/commitments/CommitmentForm.tsx"

mkdir -p "src/features/commitments"
cat > "src/features/commitments/CommitmentsPage.tsx" <<'__W5_END__'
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
__W5_END__
echo "wrote src/features/commitments/CommitmentsPage.tsx"

mkdir -p "src/features/cycle"
cat > "src/features/cycle/CycleForms.tsx" <<'__W5_END__'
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
__W5_END__
echo "wrote src/features/cycle/CycleForms.tsx"

mkdir -p "src/features/cycle"
cat > "src/features/cycle/CyclePage.tsx" <<'__W5_END__'
import { useMemo, useState } from 'react'
import { Card, SectionTitle } from '../../components/shared/ui'
import { spendingByCategory } from '../../engine/categoryBreakdown'
import { useBudgetStore } from '../../stores/useBudgetStore'
import { daysBetween, formatShortDate } from '../../utils/dates'
import { formatMYR } from '../../utils/money'
import { EditCycleForm, NewCycleForm } from './CycleForms'

export default function CyclePage() {
  const state = useBudgetStore((s) => s.state)
  const snapshot = useBudgetStore((s) => s.snapshot)
  const cycles = useBudgetStore((s) => s.cycles)
  const todayLocal = useBudgetStore((s) => s.todayLocal)
  const [sheet, setSheet] = useState<'new' | 'edit' | null>(null)

  const upcoming = state ? cycles.filter((c) => c.startDate > state.payCycle.startDate) : []
  const past = useMemo(() => {
    if (!state) return []
    return cycles
      .filter((c) => c.startDate < state.payCycle.startDate)
      .map((c) => ({
        cycle: c,
        spent: spendingByCategory(state.transactions, c, todayLocal).reduce((sum, row) => sum + row.total, 0),
      }))
      .reverse()
  }, [cycles, state, todayLocal])

  if (!state || !snapshot) return null
  const cycle = state.payCycle
  const ended = todayLocal > cycle.endDate

  return (
    <section className="space-y-6">
      <h1 className="text-3xl font-bold">Pay cycle</h1>

      <Card className="space-y-4">
        <div>
          <p className="text-sm text-ink/60">{ended ? 'Ended' : 'Current cycle'}</p>
          <p className="text-xl font-bold">
            {formatShortDate(cycle.startDate)} – {formatShortDate(cycle.endDate)}
          </p>
        </div>
        {ended ? (
          <p className="rounded-2xl bg-lime px-4 py-3 text-sm font-medium">
            This cycle has ended. Start a new one to get a fresh daily allowance.
          </p>
        ) : (
          <div className="grid grid-cols-2 gap-3 text-sm">
            <div>
              <p className="text-ink/60">Days left</p>
              <p className="text-lg font-bold">{snapshot.remainingDays}</p>
            </div>
            <div>
              <p className="text-ink/60">Daily allowance</p>
              <p className="text-lg font-bold">{formatMYR(snapshot.dailyAllowance)}</p>
            </div>
          </div>
        )}
        {cycle.income > 0 && <p className="text-sm text-ink/60">Expected income {formatMYR(cycle.income)}</p>}
        <div className="flex gap-3">
          <button type="button" onClick={() => setSheet('new')} className="flex-1 rounded-full bg-lime py-3 font-bold">
            Start new cycle
          </button>
          <button type="button" onClick={() => setSheet('edit')} className="rounded-full border border-ink/20 px-5 py-3 font-medium">
            Edit
          </button>
        </div>
      </Card>

      <p className="text-sm text-ink/60">
        Your balance carries over between cycles. A new cycle only changes how many days it is spread across.
      </p>

      {upcoming.length > 0 && (
        <div>
          <SectionTitle title="Next cycle" />
          <Card className="divide-y divide-ink/10 !py-2">
            {upcoming.map((c) => (
              <div key={c.id} className="flex items-center justify-between py-3">
                <div>
                  <p className="font-medium">
                    {formatShortDate(c.startDate)} – {formatShortDate(c.endDate)}
                  </p>
                  <p className="text-sm text-ink/60">
                    Starts in {daysBetween(todayLocal, c.startDate)} day{daysBetween(todayLocal, c.startDate) === 1 ? '' : 's'}
                    {c.income > 0 && ` · Income ${formatMYR(c.income)}`}
                  </p>
                </div>
              </div>
            ))}
          </Card>
        </div>
      )}

      {past.length > 0 && (
        <div>
          <SectionTitle title="Earlier cycles" />
          <Card className="divide-y divide-ink/10 !py-2">
            {past.map(({ cycle: c, spent }) => (
              <div key={c.id} className="flex items-center justify-between py-3">
                <div>
                  <p className="font-medium">
                    {formatShortDate(c.startDate)} – {formatShortDate(c.endDate)}
                  </p>
                  {c.income > 0 && <p className="text-sm text-ink/60">Income {formatMYR(c.income)}</p>}
                </div>
                <div className="text-right">
                  <p className="font-bold">{formatMYR(spent)}</p>
                  <p className="text-sm text-ink/60">spent</p>
                </div>
              </div>
            ))}
          </Card>
        </div>
      )}

      {sheet === 'new' && <NewCycleForm onClose={() => setSheet(null)} />}
      {sheet === 'edit' && <EditCycleForm onClose={() => setSheet(null)} />}
    </section>
  )
}
__W5_END__
echo "wrote src/features/cycle/CyclePage.tsx"

mkdir -p "src/features/dashboard"
cat > "src/features/dashboard/DashboardPage.tsx" <<'__W5_END__'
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
          Your pay cycle ended on {formatShortDate(cycle.endDate)}.{' '}
          <Link to="/cycle" className="underline">
            Start a new one
          </Link>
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
__W5_END__
echo "wrote src/features/dashboard/DashboardPage.tsx"

mkdir -p "src/features/settings"
cat > "src/features/settings/SettingsPage.tsx" <<'__W5_END__'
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
__W5_END__
echo "wrote src/features/settings/SettingsPage.tsx"

mkdir -p "src/repositories"
cat > "src/repositories/BudgetRepository.ts" <<'__W5_END__'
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
__W5_END__
echo "wrote src/repositories/BudgetRepository.ts"

mkdir -p "src/repositories"
cat > "src/repositories/LocalBudgetRepository.ts" <<'__W5_END__'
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
import type { BudgetRepository, StartCycleInput, TransactionFilter } from './BudgetRepository'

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
__W5_END__
echo "wrote src/repositories/LocalBudgetRepository.ts"

mkdir -p "src/services"
cat > "src/services/budgetService.ts" <<'__W5_END__'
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
      recurringCommitments: [],
    },
  })
}
__W5_END__
echo "wrote src/services/budgetService.ts"

mkdir -p "src/stores"
cat > "src/stores/budgetStore.ts" <<'__W5_END__'
import { create } from 'zustand'
import { calculateSnapshot } from '../engine/calculateSnapshot'
import { copyBudgets, planCycleEdit, planNewCycle } from '../engine/cycles'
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

export interface StartCycleInput {
  startDate: LocalDate
  endDate: LocalDate
  /** Allowance or pay received. 0 records nothing. */
  income: Sen
  copyBudgets: boolean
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

      setFilters: (changes) => set((s) => ({ filters: { ...s.filters, ...changes } })),
      clearFilters: () => set({ filters: EMPTY_FILTERS }),
    }
  })
}
__W5_END__
echo "wrote src/stores/budgetStore.ts"

mkdir -p "src/types"
cat > "src/types/index.ts" <<'__W5_END__'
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
__W5_END__
echo "wrote src/types/index.ts"

mkdir -p "src/types"
cat > "src/types/schemas.ts" <<'__W5_END__'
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
    // Added in Week 5. Older backup files do not have it.
    recurringCommitments: z.array(recurringCommitmentSchema).default([]),
  }),
})

export type BackupFile = z.infer<typeof backupSchema>
__W5_END__
echo "wrote src/types/schemas.ts"

mkdir -p "src/utils"
cat > "src/utils/dates.ts" <<'__W5_END__'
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

/**
 * Adds whole months, keeping the day of the month where it exists and otherwise using the last
 * day (31 Jan + 1 month is 28 Feb). Always count from the original date, never from a clamped
 * one, so a bill due on the 31st returns to the 31st in March.
 */
export function addMonths(date: LocalDate, months: number): LocalDate {
  const [y, m, d] = date.split('-').map(Number)
  const index = y * 12 + (m - 1) + months
  const year = Math.floor(index / 12)
  const month = index % 12
  const lastDay = new Date(Date.UTC(year, month + 1, 0)).getUTCDate()
  const pad = (n: number, width = 2) => String(n).padStart(width, '0')
  return `${pad(year, 4)}-${pad(month + 1)}-${pad(Math.min(d, lastDay))}`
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
__W5_END__
echo "wrote src/utils/dates.ts"

mkdir -p "tests/integration"
cat > "tests/integration/billsAndCycles.test.ts" <<'__W5_END__'
import 'fake-indexeddb/auto'
import Dexie from 'dexie'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { ZodError } from 'zod'
import { BudgetDatabase } from '../../src/database/db'
import { STORES_V1, STORES_V2 } from '../../src/database/schema'
import { LocalBudgetRepository } from '../../src/repositories/LocalBudgetRepository'
import { eraseAllData } from '../../src/services/budgetService'
import { createBudgetStore } from '../../src/stores/budgetStore'
import type { Commitment, RecurringCommitment } from '../../src/types'
import { NOW, tx } from '../unit/helpers'

let counter = 0
const opened: BudgetDatabase[] = []
const names: string[] = []

function freshDb(name = `bills-test-${++counter}`) {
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

const recurring = (over: Partial<RecurringCommitment> = {}): RecurringCommitment => ({
  id: 'r1',
  name: 'Rent',
  amount: 40_000,
  category: 'Bills',
  frequency: 'monthly',
  startDate: '2026-12-25',
  active: true,
  createdAt: NOW,
  ...over,
})

/** Store at 21 Dec 2026, MYT, with RM1,000 and a cycle of 21 Dec to 19 Jan. */
async function ready(balance = 100_000) {
  const { db, repo } = freshDb()
  const clock = { current: new Date('2026-12-21T04:00:00.000Z') }
  const store = createBudgetStore(repo, () => clock.current)
  await store.getState().load()
  await store.getState().completeSetup({ name: 'Sam', openingBalance: balance, startDate: '2026-12-21', endDate: '2027-01-19' })
  return { db, repo, store, clock }
}

describe('recurring commitments in the repository', () => {
  it('saves, updates and rejects bad data', async () => {
    const { repo } = freshDb()
    await repo.saveRecurringCommitment(recurring())
    await repo.saveRecurringCommitment(recurring({ amount: 45_000 }))
    expect((await repo.getRecurringCommitments()).map((r) => r.amount)).toEqual([45_000])
    await expect(repo.saveRecurringCommitment(recurring({ amount: 0 }))).rejects.toBeInstanceOf(ZodError)
    await expect(repo.saveRecurringCommitment(recurring({ frequency: 'daily' as never }))).rejects.toBeInstanceOf(ZodError)
  })

  it('deleting a template removes its unpaid bills but keeps paid history and other bills', async () => {
    const { repo } = freshDb()
    const bill = (id: string, over: Partial<Commitment>): Commitment => ({
      id, name: 'Rent', amount: 40_000, dueDate: '2026-12-25', category: 'Bills', status: 'upcoming', ...over,
    })
    await repo.saveRecurringCommitment(recurring())
    await repo.saveCommitment(bill('b-unpaid', { recurringId: 'r1' }))
    await repo.saveCommitment(bill('b-paid', { recurringId: 'r1', status: 'paid' }))
    await repo.saveCommitment(bill('b-other', { recurringId: 'r2' }))
    await repo.saveCommitment(bill('b-oneoff', {}))
    await repo.deleteRecurringCommitment('r1')
    expect((await repo.getCommitments()).map((c) => c.id).sort()).toEqual(['b-oneoff', 'b-other', 'b-paid'])
    expect(await repo.getRecurringCommitments()).toEqual([])
  })

  it('applyCommitmentChanges is all or nothing', async () => {
    const { repo } = freshDb()
    const ok: Commitment = { id: 'a', name: 'A', amount: 100, dueDate: '2026-12-25', category: 'Bills', status: 'upcoming' }
    await repo.saveCommitment(ok)
    const bad = { ...ok, id: 'b', amount: -5 }
    await expect(repo.applyCommitmentChanges({ upsert: [bad], remove: ['a'] })).rejects.toBeInstanceOf(ZodError)
    expect((await repo.getCommitments()).map((c) => c.id)).toEqual(['a']) // the removal did not happen either
  })
})

describe('starting a cycle in the repository', () => {
  const base = { id: 'cycle-2027-01-20', startDate: '2027-01-20', endDate: '2027-02-18', income: 0 }

  it('is all or nothing', async () => {
    const { repo, db } = freshDb()
    await repo.savePayCycle({ id: 'cycle-2026-12-21', startDate: '2026-12-21', endDate: '2027-01-19', income: 0 })
    vi.spyOn(db.budgets, 'bulkPut').mockRejectedValueOnce(new Error('disk full'))
    await expect(
      repo.startCycle({
        cycle: base,
        previous: { id: 'cycle-2026-12-21', startDate: '2026-12-21', endDate: '2027-01-10', income: 0 },
        income: tx({ type: 'income', amount: 10_000, date: '2027-01-20' }),
        budgets: [{ id: 'budget-x-Food', category: 'Food', limit: 1_000, payCycleId: base.id }],
      }),
    ).rejects.toThrow('disk full')
    const cycles = await repo.getPayCycles()
    expect(cycles.map((c) => c.id)).toEqual(['cycle-2026-12-21'])
    expect(cycles[0].endDate).toBe('2027-01-19') // the old cycle was not shortened
    expect(await repo.getTransactions()).toEqual([])
  })

  it('writes the cycle, the shortened previous one, the income and the budgets together', async () => {
    const { repo } = freshDb()
    await repo.savePayCycle({ id: 'cycle-2026-12-21', startDate: '2026-12-21', endDate: '2027-01-19', income: 0 })
    await repo.startCycle({
      cycle: base,
      previous: { id: 'cycle-2026-12-21', startDate: '2026-12-21', endDate: '2027-01-19', income: 0 },
      income: tx({ type: 'income', amount: 10_000, date: '2027-01-20' }),
      budgets: [{ id: 'budget-x-Food', category: 'Food', limit: 1_000, payCycleId: base.id }],
    })
    expect(await repo.getPayCycles()).toHaveLength(2)
    expect(await repo.getTransactions()).toHaveLength(1)
    expect(await repo.getBudgets()).toHaveLength(1)
  })
})

describe('backup and upgrade', () => {
  it('round-trips recurring commitments, and still imports a backup without them', async () => {
    const source = freshDb()
    await source.repo.saveRecurringCommitment(recurring())
    const backup = JSON.parse(JSON.stringify(await source.repo.exportBackup(NOW)))
    const target = freshDb()
    await target.repo.importBackup(backup)
    expect(await target.repo.getRecurringCommitments()).toEqual([recurring()])

    delete backup.data.recurringCommitments
    await target.repo.importBackup(backup)
    expect(await target.repo.getRecurringCommitments()).toEqual([])
  })

  it('upgrades a version 2 database and keeps its goals and transactions', async () => {
    const name = `upgrade-v2-${++counter}`
    names.push(name)
    const old = new Dexie(name)
    old.version(1).stores(STORES_V1)
    old.version(2).stores(STORES_V2)
    await old.table('transactions').put(tx({ type: 'expense', amount: 1_234, date: '2026-12-21' }))
    await old.table('savingsGoals').put({ id: 'g1', name: 'Laptop', targetAmount: 100_000, createdAt: NOW })
    old.close()

    const { repo } = freshDb(name)
    expect(await repo.getTransactions()).toHaveLength(1)
    expect(await repo.getGoals()).toHaveLength(1)
    await repo.saveRecurringCommitment(recurring())
    expect(await repo.getRecurringCommitments()).toHaveLength(1)
  })
})

describe('store: recurring bills', () => {
  it('generates this cycle\'s bill and reserves it, lowering the allowance', async () => {
    const { store } = await ready()
    expect(store.getState().snapshot!.dailyAllowance).toBe(3_333)
    await store.getState().saveRecurring(recurring())
    const s = store.getState()
    expect(s.state!.commitments.map((c) => c.dueDate)).toEqual(['2026-12-25']) // 25 Jan is after the cycle
    expect(s.snapshot!.reservedAmount).toBe(40_000)
    expect(s.snapshot!.availableBalance).toBe(60_000)
    expect(s.snapshot!.dailyAllowance).toBe(2_000) // RM600 over 30 days
  })

  it('paying a bill records a non-discretionary expense and releases the reservation', async () => {
    const { store } = await ready()
    await store.getState().saveRecurring(recurring())
    const id = store.getState().state!.commitments[0].id
    await store.getState().payCommitment(id)
    const s = store.getState()
    expect(s.state!.commitments[0].status).toBe('paid')
    expect(s.state!.transactions).toHaveLength(1)
    expect(s.state!.transactions[0]).toMatchObject({ type: 'expense', amount: 40_000, category: 'Bills', commitmentId: id })
    expect(s.snapshot!.reservedAmount).toBe(0)
    expect(s.snapshot!.currentBalance).toBe(60_000)
    expect(s.snapshot!.spentToday).toBe(0) // a bill is not today's discretionary spending
    // Reloading must not bring the paid bill back.
    await store.getState().load()
    expect(store.getState().state!.commitments).toHaveLength(1)
  })

  it('cannot pay a bill twice', async () => {
    const { store } = await ready()
    await store.getState().saveRecurring(recurring())
    const id = store.getState().state!.commitments[0].id
    await store.getState().payCommitment(id)
    await expect(store.getState().payCommitment(id)).rejects.toThrow(/already paid/)
    expect(store.getState().state!.transactions).toHaveLength(1)
  })

  it('skipping releases the money without recording spending', async () => {
    const { store } = await ready()
    await store.getState().saveRecurring(recurring())
    await store.getState().skipCommitment(store.getState().state!.commitments[0].id)
    expect(store.getState().snapshot!.reservedAmount).toBe(0)
    expect(store.getState().state!.transactions).toEqual([])
  })

  it('pausing removes the unpaid bill, and resuming brings it back', async () => {
    const { store } = await ready()
    await store.getState().saveRecurring(recurring())
    await store.getState().saveRecurring(recurring({ active: false }))
    expect(store.getState().state!.commitments).toEqual([])
    await store.getState().saveRecurring(recurring({ active: true }))
    expect(store.getState().state!.commitments).toHaveLength(1)
  })

  it('editing the amount updates the unpaid bill', async () => {
    const { store } = await ready()
    await store.getState().saveRecurring(recurring())
    await store.getState().saveRecurring(recurring({ amount: 50_000 }))
    expect(store.getState().snapshot!.reservedAmount).toBe(50_000)
  })

  it('deleting the template frees the reservation', async () => {
    const { store } = await ready()
    await store.getState().saveRecurring(recurring())
    await store.getState().deleteRecurring('r1')
    expect(store.getState().state!.commitments).toEqual([])
    expect(store.getState().snapshot!.reservedAmount).toBe(0)
  })

  it('a one-off bill can be added, edited and deleted', async () => {
    const { store } = await ready()
    const fee: Commitment = { id: 'fee', name: 'Library fine', amount: 2_000, dueDate: '2026-12-30', category: 'Others', status: 'upcoming' }
    await store.getState().saveCommitment(fee)
    expect(store.getState().snapshot!.reservedAmount).toBe(2_000)
    await store.getState().saveCommitment({ ...fee, amount: 3_000 })
    expect(store.getState().snapshot!.reservedAmount).toBe(3_000)
    await store.getState().deleteCommitment('fee')
    expect(store.getState().snapshot!.reservedAmount).toBe(0)
  })

  it('generates bills for a new cycle once that cycle is the current one', async () => {
    const { store, clock } = await ready()
    await store.getState().saveRecurring(recurring())
    await store.getState().startCycle({ startDate: '2026-12-26', endDate: '2027-01-25', income: 0, copyBudgets: false })
    // Still 21 Dec: the running cycle now ends on the 25th, so only December's bill belongs to it.
    expect(store.getState().state!.commitments.map((c) => c.dueDate)).toEqual(['2026-12-25'])

    clock.current = new Date('2026-12-26T04:00:00.000Z')
    await store.getState().load()
    const dates = store.getState().state!.commitments.map((c) => c.dueDate).sort()
    expect(dates).toEqual(['2026-12-25', '2027-01-25']) // the unpaid December bill stays overdue; January joins
  })
})

describe('store: pay cycles', () => {
  it('starting a cycle recalculates the allowance, shortening the running one', async () => {
    const { store, clock } = await ready()
    clock.current = new Date('2027-01-19T04:00:00.000Z') // last day of the first cycle
    await store.getState().load()
    expect(store.getState().snapshot!.remainingDays).toBe(1)

    await store.getState().startCycle({ startDate: '2027-01-20', endDate: '2027-02-18', income: 0, copyBudgets: false })
    clock.current = new Date('2027-01-20T04:00:00.000Z')
    await store.getState().load()
    const s = store.getState()
    expect(s.state!.payCycle.startDate).toBe('2027-01-20')
    expect(s.snapshot!.remainingDays).toBe(30)
    expect(s.cycles).toHaveLength(2)
    expect(s.snapshot!.dailyAllowance).toBe(3_333) // balance carries over: RM1,000 over 30 days
  })

  it('records the allowance as income, which counts from the cycle\'s first day', async () => {
    const { store, clock } = await ready()
    await store.getState().startCycle({ startDate: '2026-12-22', endDate: '2027-01-20', income: 50_000, copyBudgets: false })
    // Today is still 21 Dec: the running cycle was shortened, and the income is dated tomorrow.
    expect(store.getState().state!.payCycle.endDate).toBe('2026-12-21')
    expect(store.getState().snapshot!.currentBalance).toBe(100_000)
    expect(store.getState().cycles.at(-1)!.income).toBe(50_000)

    clock.current = new Date('2026-12-22T04:00:00.000Z')
    await store.getState().load()
    expect(store.getState().state!.payCycle.startDate).toBe('2026-12-22')
    expect(store.getState().snapshot!.currentBalance).toBe(150_000)
  })

  it('copies budgets to the new cycle when asked', async () => {
    const { store, repo } = await ready()
    const cycleId = store.getState().state!.payCycle.id
    await store.getState().saveBudget({ id: `budget-${cycleId}-Food`, category: 'Food', limit: 30_000, payCycleId: cycleId })
    await store.getState().startCycle({ startDate: '2027-01-20', endDate: '2027-02-18', income: 0, copyBudgets: true })
    const budgets = await repo.getBudgets()
    expect(budgets.map((b) => [b.payCycleId, b.category, b.limit]).sort()).toEqual([
      ['cycle-2026-12-21', 'Food', 30_000],
      ['cycle-2027-01-20', 'Food', 30_000],
    ])
  })

  it('does not copy budgets when not asked', async () => {
    const { store, repo } = await ready()
    const cycleId = store.getState().state!.payCycle.id
    await store.getState().saveBudget({ id: `budget-${cycleId}-Food`, category: 'Food', limit: 30_000, payCycleId: cycleId })
    await store.getState().startCycle({ startDate: '2027-01-20', endDate: '2027-02-18', income: 0, copyBudgets: false })
    expect(await repo.getBudgets()).toHaveLength(1)
  })

  it('rejects an invalid new cycle and changes nothing', async () => {
    const { store, repo } = await ready()
    await expect(
      store.getState().startCycle({ startDate: '2026-12-21', endDate: '2027-02-18', income: 0, copyBudgets: false }),
    ).rejects.toThrow(/start after/)
    expect(await repo.getPayCycles()).toHaveLength(1)
  })

  it('editing the end date recalculates the allowance', async () => {
    const { store } = await ready()
    await store.getState().editCycle({ endDate: '2027-01-04', income: 0 }) // 15 days
    expect(store.getState().snapshot!.remainingDays).toBe(15)
    expect(store.getState().snapshot!.dailyAllowance).toBe(6_666)
    await expect(store.getState().editCycle({ endDate: '2026-12-01', income: 0 })).rejects.toThrow(/on or after/)
  })

  it('erasing everything clears bills and cycles too', async () => {
    const { store, repo } = await ready()
    await store.getState().saveRecurring(recurring())
    await eraseAllData(repo, NOW)
    await store.getState().load()
    expect(store.getState().status).toBe('needs-setup')
    expect(await repo.getRecurringCommitments()).toEqual([])
    expect(await repo.getCommitments()).toEqual([])
    expect(await repo.getPayCycles()).toEqual([])
  })
})
__W5_END__
echo "wrote tests/integration/billsAndCycles.test.ts"

mkdir -p "tests/unit"
cat > "tests/unit/cycles.test.ts" <<'__W5_END__'
import { describe, expect, it } from 'vitest'
import { copyBudgets, planCycleEdit, planNewCycle, presetEndDate, suggestNextCycle } from '../../src/engine/cycles'
import type { Budget, PayCycle } from '../../src/types'

const cycle = (start: string, end: string): PayCycle => ({ id: `cycle-${start}`, startDate: start, endDate: end, income: 0 })

describe('presetEndDate', () => {
  it('weekly and fortnightly include the start day', () => {
    expect(presetEndDate('2026-12-22', 'weekly')).toBe('2026-12-28')
    expect(presetEndDate('2026-12-22', 'fortnightly')).toBe('2027-01-04')
  })
  it('monthly ends the day before the same date next month', () => {
    expect(presetEndDate('2026-12-25', 'monthly')).toBe('2027-01-24')
    expect(presetEndDate('2026-12-01', 'monthly')).toBe('2026-12-31')
    expect(presetEndDate('2027-01-31', 'monthly')).toBe('2027-02-27')
  })
  it('custom has no rule', () => {
    expect(presetEndDate('2026-12-22', 'custom')).toBeNull()
  })
})

describe('suggestNextCycle', () => {
  it('follows on from a monthly cycle with another month', () => {
    expect(suggestNextCycle(cycle('2026-12-25', '2027-01-24'))).toEqual({ startDate: '2027-01-25', endDate: '2027-02-24' })
  })
  it('repeats the length of any other cycle', () => {
    expect(suggestNextCycle(cycle('2026-12-22', '2026-12-28'))).toEqual({ startDate: '2026-12-29', endDate: '2027-01-04' })
    expect(suggestNextCycle(cycle('2026-12-21', '2027-01-19'))).toEqual({ startDate: '2027-01-20', endDate: '2027-02-18' })
  })
})

describe('planNewCycle', () => {
  const input = { startDate: '2027-01-20', endDate: '2027-02-18', income: 50_000 }

  it('adds a cycle after the last one, leaving it alone when it has already ended', () => {
    const plan = planNewCycle([cycle('2026-12-21', '2027-01-19')], input)
    expect(plan).toEqual({ ok: true, cycle: { id: 'cycle-2027-01-20', startDate: '2027-01-20', endDate: '2027-02-18', income: 50_000 } })
  })

  it('shortens the running cycle to end the day before, so cycles never overlap', () => {
    const plan = planNewCycle([cycle('2026-12-21', '2027-01-19')], { ...input, startDate: '2027-01-10', endDate: '2027-02-09' })
    expect(plan.ok && plan.previous).toEqual({ ...cycle('2026-12-21', '2027-01-09') })
  })

  it('works for the very first cycle', () => {
    expect(planNewCycle([], input).ok).toBe(true)
  })

  it('rejects an end before the start', () => {
    expect(planNewCycle([], { ...input, endDate: '2027-01-01' })).toMatchObject({ ok: false })
  })

  it('rejects a start on or before the latest cycle starts', () => {
    const existing = [cycle('2026-12-21', '2027-01-19')]
    expect(planNewCycle(existing, { ...input, startDate: '2026-12-21' })).toMatchObject({ ok: false })
    expect(planNewCycle(existing, { ...input, startDate: '2026-12-01' })).toMatchObject({ ok: false })
  })

  it('allows a one-day cycle', () => {
    expect(planNewCycle([], { ...input, endDate: input.startDate }).ok).toBe(true)
  })
})

describe('planCycleEdit', () => {
  const a = cycle('2026-12-01', '2026-12-31')
  const b = cycle('2027-01-01', '2027-01-31')

  it('changes the end date and income', () => {
    expect(planCycleEdit([a, b], b, { endDate: '2027-02-10', income: 9_000 })).toEqual({ ok: true, cycle: { ...b, endDate: '2027-02-10', income: 9_000 } })
  })
  it('rejects an end before the start', () => {
    expect(planCycleEdit([a, b], b, { endDate: '2026-12-31', income: 0 })).toMatchObject({ ok: false })
  })
  it('rejects overlapping the next cycle, and allows ending the day before it', () => {
    expect(planCycleEdit([a, b], a, { endDate: '2027-01-01', income: 0 })).toMatchObject({ ok: false })
    expect(planCycleEdit([a, b], a, { endDate: '2026-12-31', income: 0 }).ok).toBe(true)
  })
})

describe('copyBudgets', () => {
  const budgets: Budget[] = [
    { id: 'budget-old-Food', category: 'Food', limit: 30_000, payCycleId: 'old' },
    { id: 'budget-other-Bills', category: 'Bills', limit: 5_000, payCycleId: 'other' },
  ]
  it('copies only the given cycle, with new ids', () => {
    expect(copyBudgets(budgets, 'old', 'new')).toEqual([{ id: 'budget-new-Food', category: 'Food', limit: 30_000, payCycleId: 'new' }])
  })
})
__W5_END__
echo "wrote tests/unit/cycles.test.ts"

mkdir -p "tests/unit"
cat > "tests/unit/recurrence.test.ts" <<'__W5_END__'
import { describe, expect, it } from 'vitest'
import {
  commitmentIdFor,
  nextDueDate,
  occurrenceDate,
  occurrencesBetween,
  planRecurringSync,
} from '../../src/engine/recurrence'
import type { Commitment, PayCycle, RecurringCommitment } from '../../src/types'
import { addMonths } from '../../src/utils/dates'

const template = (over: Partial<RecurringCommitment> = {}): RecurringCommitment => ({
  id: 'r1',
  name: 'Rent',
  amount: 80_000,
  category: 'Bills',
  frequency: 'monthly',
  startDate: '2026-10-25',
  active: true,
  createdAt: '2026-10-01T00:00:00.000Z',
  ...over,
})
const cycle: PayCycle = { id: 'c1', startDate: '2026-12-22', endDate: '2027-01-20', income: 0 }
const bill = (over: Partial<Commitment> = {}): Commitment => ({
  id: 'r1-2026-12-25',
  name: 'Rent',
  amount: 80_000,
  dueDate: '2026-12-25',
  category: 'Bills',
  status: 'upcoming',
  recurringId: 'r1',
  ...over,
})

describe('addMonths', () => {
  it('keeps the day, and uses the last day of a shorter month', () => {
    expect(addMonths('2026-01-15', 1)).toBe('2026-02-15')
    expect(addMonths('2026-01-31', 1)).toBe('2026-02-28')
    expect(addMonths('2028-01-31', 1)).toBe('2028-02-29') // leap year
    expect(addMonths('2026-01-31', 3)).toBe('2026-04-30')
  })
  it('counts from the original date, so the 31st comes back', () => {
    expect(addMonths('2026-01-31', 2)).toBe('2026-03-31')
  })
  it('crosses years in both directions', () => {
    expect(addMonths('2026-11-30', 3)).toBe('2027-02-28')
    expect(addMonths('2026-01-10', 12)).toBe('2027-01-10')
    expect(addMonths('2026-01-10', -1)).toBe('2025-12-10')
  })
})

describe('occurrenceDate', () => {
  it('steps by frequency', () => {
    expect(occurrenceDate('2026-12-01', 'weekly', 2)).toBe('2026-12-15')
    expect(occurrenceDate('2026-12-01', 'fortnightly', 2)).toBe('2026-12-29')
    expect(occurrenceDate('2026-12-01', 'monthly', 2)).toBe('2027-02-01')
    expect(occurrenceDate('2028-02-29', 'yearly', 1)).toBe('2029-02-28')
  })
})

describe('occurrencesBetween', () => {
  it('lists due dates inside the range, ends included', () => {
    expect(occurrencesBetween('2026-12-01', 'weekly', '2026-12-08', '2026-12-22')).toEqual([
      '2026-12-08',
      '2026-12-15',
      '2026-12-22',
    ])
  })
  it('starts at the start date, never before it', () => {
    expect(occurrencesBetween('2026-12-25', 'monthly', '2026-01-01', '2027-02-28')).toEqual([
      '2026-12-25',
      '2027-01-25',
      '2027-02-25',
    ])
  })
  it('is empty when nothing falls in the range', () => {
    expect(occurrencesBetween('2026-12-25', 'monthly', '2026-12-26', '2027-01-24')).toEqual([])
  })
})

describe('nextDueDate', () => {
  it('is today when due today, otherwise the next one after', () => {
    expect(nextDueDate(template(), '2026-12-25')).toBe('2026-12-25')
    expect(nextDueDate(template(), '2026-12-26')).toBe('2027-01-25')
  })
  it('is the start date for a bill that has not begun', () => {
    expect(nextDueDate(template({ startDate: '2027-03-01' }), '2026-12-22')).toBe('2027-03-01')
  })
})

describe('planRecurringSync', () => {
  it('creates a bill for each due date in the cycle, with predictable ids', () => {
    const { upsert, remove } = planRecurringSync([template()], [], cycle)
    expect(remove).toEqual([])
    // 25 Jan is after the cycle ends on 20 Jan, so only December's bill belongs to this cycle.
    expect(upsert.map((c) => [c.id, c.dueDate, c.status])).toEqual([
      [commitmentIdFor('r1', '2026-12-25'), '2026-12-25', 'upcoming'],
    ])
    expect(upsert[0].recurringId).toBe('r1')
  })

  it('creates several bills when a weekly bill repeats inside the cycle', () => {
    const { upsert } = planRecurringSync([template({ frequency: 'weekly', startDate: '2026-12-23' })], [], cycle)
    expect(upsert.map((c) => c.dueDate)).toEqual(['2026-12-23', '2026-12-30', '2027-01-06', '2027-01-13', '2027-01-20'])
  })

  it('does nothing when run again, so repeating it is safe', () => {
    const first = planRecurringSync([template()], [], cycle)
    expect(planRecurringSync([template()], first.upsert, cycle)).toEqual({ upsert: [], remove: [] })
  })

  it('never recreates a bill that was paid or skipped', () => {
    for (const status of ['paid', 'skipped'] as const) {
      expect(planRecurringSync([template()], [bill({ status })], cycle)).toEqual({ upsert: [], remove: [] })
    }
  })

  it('does not generate for a paused template, and removes its unpaid bills', () => {
    const paused = template({ active: false })
    expect(planRecurringSync([paused], [], cycle).upsert).toEqual([])
    expect(planRecurringSync([paused], [bill()], cycle).remove).toEqual([bill().id])
  })

  it('keeps paid history even when the template is paused', () => {
    expect(planRecurringSync([template({ active: false })], [bill({ status: 'paid' })], cycle).remove).toEqual([])
  })

  it('updates unpaid bills when the template changes, but not paid ones', () => {
    const edited = template({ name: 'Rent (new)', amount: 90_000 })
    const { upsert } = planRecurringSync([edited], [bill()], cycle)
    expect(upsert).toEqual([bill({ name: 'Rent (new)', amount: 90_000 })])
    expect(planRecurringSync([edited], [bill({ status: 'paid' })], cycle).upsert).toEqual([])
  })

  it('removes an unpaid bill that no longer matches a due date, then creates the right one', () => {
    const moved = template({ startDate: '2026-10-28' })
    const { upsert, remove } = planRecurringSync([moved], [bill()], cycle)
    expect(remove).toEqual([bill().id])
    expect(upsert.map((c) => c.dueDate)).toEqual(['2026-12-28'])
  })

  it('keeps an overdue unpaid bill from an earlier cycle', () => {
    const overdue = bill({ id: 'r1-2026-11-25', dueDate: '2026-11-25' })
    expect(planRecurringSync([template()], [overdue], cycle).remove).toEqual([])
  })

  it('removes unpaid bills whose template was deleted', () => {
    expect(planRecurringSync([], [bill()], cycle).remove).toEqual([bill().id])
  })

  it('leaves one-off bills alone', () => {
    const oneOff: Commitment = { id: 'x', name: 'Fine', amount: 1_000, dueDate: '2026-12-30', category: 'Others', status: 'upcoming' }
    expect(planRecurringSync([], [oneOff], cycle)).toEqual({ upsert: [], remove: [] })
  })
})
__W5_END__
echo "wrote tests/unit/recurrence.test.ts"

mkdir -p docs
cat >> docs/financial-rules.md <<'__W5_END__'

## Pay cycles

- A cycle has a start date, an end date (inclusive) and optional income. The balance carries over between cycles; a new cycle only changes how many days the balance is spread across.
- Starting a cycle while another is still running shortens the running one to end the day before. Cycles never overlap.
- A new cycle must start after the latest cycle's start date.
- Allowance entered when starting a cycle is recorded as income dated the cycle's first day, and counts from that day.

## Bills and recurring commitments

- A recurring bill is a template. Each due date inside the current cycle becomes its own commitment (id = template id + due date), so generating twice never duplicates.
- Unpaid commitments are reserved if due on or before the cycle end. Paid and skipped ones are history and are never regenerated.
- Pausing or deleting a template removes its unpaid commitments. Editing it updates them.
- Monthly and yearly dates count from the first due date, so a bill due on the 31st falls on the last day of shorter months and returns to the 31st.
- Paying a bill records an expense dated today, linked to the bill, which is not counted as discretionary spending.
__W5_END__
echo "appended pay cycle and bill rules to docs/financial-rules.md