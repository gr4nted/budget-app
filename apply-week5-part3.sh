#!/bin/bash
# Week 5 Part 3: spending insights and alerts.
# Run from the budget-app project root: bash apply-week5-part3.sh
set -e
test -f package.json || { echo "Run this from the budget-app folder (no package.json here)."; exit 1; }

mkdir -p "src/app"
cat > "src/app/router.tsx" <<'__W5C_END__'
import { Navigate, Route, Routes } from 'react-router'
import AppShell from '../components/layout/AppShell'
import BudgetsPage from '../features/budgets/BudgetsPage'
import CommitmentsPage from '../features/commitments/CommitmentsPage'
import CyclePage from '../features/cycle/CyclePage'
import DashboardPage from '../features/dashboard/DashboardPage'
import GoalsPage from '../features/goals/GoalsPage'
import InsightsPage from '../features/insights/InsightsPage'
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
        <Route path="insights" element={<InsightsPage />} />
        <Route path="think" element={<SimulatorPage />} />
        <Route path="settings" element={<SettingsPage />} />
        <Route path="*" element={<Navigate to="/" replace />} />
      </Route>
    </Routes>
  )
}
__W5C_END__
echo "wrote src/app/router.tsx"

mkdir -p "src/engine"
cat > "src/engine/insights.ts" <<'__W5C_END__'
import type { Budget, BudgetSnapshot, BudgetState, LocalDate, SavingsGoal, Sen, Transaction } from '../types'
import { addDays, daysBetween, formatLongDate, formatShortDate } from '../utils/dates'
import { formatMYR } from '../utils/money'
import { calculateBudgetProgress } from './budgets'
import type { Forecast } from './forecasting'
import { calculateGoalProgress } from './savings'
import { isDiscretionary, spendEffect } from './transactionMath'

export type InsightSeverity = 'alert' | 'warning' | 'info' | 'good'

export interface Insight {
  /** Stable, so the screen can use it as a key and tests can find it. */
  id: string
  severity: InsightSeverity
  title: string
  detail: string
  /** Where tapping it should go. */
  to?: string
}

export interface InsightInput {
  state: BudgetState
  snapshot: BudgetSnapshot
  forecast: Forecast
  budgets: Budget[]
  goals: SavingsGoal[]
  todayLocal: LocalDate
}

/** A change smaller than this, in sen or percent, is noise rather than a pattern. */
export const MIN_CHANGE_SEN = 2_000 // RM20
export const MIN_CHANGE_PERCENT = 25
/** A bill due within this many days is worth mentioning. */
export const BILL_WARNING_DAYS = 3

const RANK: Record<InsightSeverity, number> = { alert: 0, warning: 1, info: 2, good: 3 }

export interface WeeklyComparison {
  /** Both weeks are covered by history. Without it a comparison would mislead. */
  hasTwoWeeks: boolean
  thisWeek: Sen
  lastWeek: Sen
  categories: { category: string; thisWeek: Sen; lastWeek: Sen }[]
}

/**
 * Discretionary spending over the 7 full days before today, against the 7 days before that.
 * Today is left out, like the forecast does, so a half-finished day does not skew the result.
 */
export function weeklyComparison(transactions: Transaction[], todayLocal: LocalDate): WeeklyComparison {
  const thisStart = addDays(todayLocal, -7)
  const thisEnd = addDays(todayLocal, -1)
  const lastStart = addDays(todayLocal, -14)
  const lastEnd = addDays(todayLocal, -8)

  let earliest: LocalDate | null = null
  const byCategory = new Map<string, { thisWeek: Sen; lastWeek: Sen }>()
  let thisWeek = 0
  let lastWeek = 0

  for (const t of transactions) {
    if (earliest === null || t.date < earliest) earliest = t.date
    if (!isDiscretionary(t)) continue
    const effect = spendEffect(t)
    if (effect === 0) continue
    const inThis = t.date >= thisStart && t.date <= thisEnd
    const inLast = t.date >= lastStart && t.date <= lastEnd
    if (!inThis && !inLast) continue
    const row = byCategory.get(t.category) ?? { thisWeek: 0, lastWeek: 0 }
    if (inThis) {
      row.thisWeek += effect
      thisWeek += effect
    } else {
      row.lastWeek += effect
      lastWeek += effect
    }
    byCategory.set(t.category, row)
  }

  return {
    hasTwoWeeks: earliest !== null && daysBetween(earliest, todayLocal) >= 14,
    thisWeek,
    lastWeek,
    categories: [...byCategory]
      .map(([category, v]) => ({ category, ...v }))
      .filter((c) => c.thisWeek > 0 || c.lastWeek > 0)
      .sort((a, b) => b.thisWeek - a.thisWeek || a.category.localeCompare(b.category)),
  }
}

/** Whole percent change from `from` to `to`. Only call with from > 0. */
function percentChange(from: Sen, to: Sen): number {
  return Math.round(((to - from) * 100) / from)
}

function plural(n: number, word: string): string {
  return `${n} ${word}${n === 1 ? '' : 's'}`
}

/**
 * Plain observations from real data, most urgent first. Pure: it reads nothing and saves nothing.
 * Each rule is deliberately quiet, so what does appear is worth reading.
 */
export function generateInsights(input: InsightInput): Insight[] {
  const { state, snapshot, forecast, budgets, goals, todayLocal } = input
  const insights: Insight[] = []

  // Bills that are late or about to be.
  const bills = state.commitments
    .filter((c) => c.status === 'upcoming' && daysBetween(todayLocal, c.dueDate) <= BILL_WARNING_DAYS)
    .sort((a, b) => a.dueDate.localeCompare(b.dueDate))
  for (const bill of bills) {
    const days = daysBetween(todayLocal, bill.dueDate)
    if (days < 0) {
      insights.push({
        id: `bill-overdue-${bill.id}`,
        severity: 'alert',
        title: `${bill.name} is overdue`,
        detail: `${formatMYR(bill.amount)} was due on ${formatShortDate(bill.dueDate)}.`,
        to: '/bills',
      })
    } else {
      insights.push({
        id: `bill-soon-${bill.id}`,
        severity: 'warning',
        title: days === 0 ? `${bill.name} is due today` : `${bill.name} is due in ${plural(days, 'day')}`,
        detail: `${formatMYR(bill.amount)} is already set aside for it.`,
        to: '/bills',
      })
    }
  }

  // Budgets: over the limit, or close to it.
  for (const p of calculateBudgetProgress(budgets, state.transactions, state.payCycle, todayLocal)) {
    if (p.status === 'over') {
      insights.push({
        id: `budget-over-${p.budget.category}`,
        severity: 'alert',
        title: `${p.budget.category} is over budget`,
        detail: `${formatMYR(p.spent)} spent of ${formatMYR(p.budget.limit)}, over by ${formatMYR(-p.remaining)}.`,
        to: '/budgets',
      })
    } else if (p.status === 'warning') {
      insights.push({
        id: `budget-near-${p.budget.category}`,
        severity: 'warning',
        title: `${p.budget.category} is at ${p.percentUsed}% of its budget`,
        detail: `${formatMYR(p.remaining)} left for the next ${plural(snapshot.remainingDays, 'day')}.`,
        to: '/budgets',
      })
    }
  }

  // Where the cycle is heading at the recent pace.
  if (forecast.avgDaily7 > 0) {
    if (!forecast.onTrack) {
      const shortfall = -forecast.projectedEndAvailable
      const daysLeft = Math.floor(Math.max(0, snapshot.availableBalance) / forecast.avgDaily7)
      const when =
        snapshot.availableBalance <= 0
          ? 'You have already used all your available money.'
          : `Your money runs out around ${formatLongDate(addDays(todayLocal, daysLeft))}.`
      insights.push({
        id: 'forecast-short',
        severity: 'alert',
        title: 'At this pace you will run short',
        detail: `${when} Keeping to about ${formatMYR(snapshot.dailyAllowance)} a day avoids a ${formatMYR(shortfall)} shortfall.`,
        to: '/',
      })
    } else if (snapshot.dailyAllowance > 0 && forecast.avgDaily7 * 100 <= snapshot.dailyAllowance * 80) {
      insights.push({
        id: 'forecast-under',
        severity: 'good',
        title: 'You are spending less than your allowance',
        detail: `About ${formatMYR(forecast.avgDaily7)} a day against an allowance of ${formatMYR(snapshot.dailyAllowance)}.`,
      })
    }
  }

  // Savings goals that need a faster pace to meet their date.
  for (const goal of goals) {
    const progress = calculateGoalProgress(goal, state.contributions, todayLocal)
    if (progress.onTrack === false && progress.requiredPerDay !== null && goal.targetDate !== undefined) {
      insights.push({
        id: `goal-behind-${goal.id}`,
        severity: 'warning',
        title: `${goal.name} is behind pace`,
        detail: `Saving ${formatMYR(progress.requiredPerDay)} a day would reach it by ${formatLongDate(goal.targetDate)}.`,
        to: '/goals',
      })
    }
  }

  // Week on week, once there are two full weeks to compare.
  const week = weeklyComparison(state.transactions, todayLocal)
  if (week.hasTwoWeeks && week.lastWeek > 0) {
    const diff = week.thisWeek - week.lastWeek
    const pct = percentChange(week.lastWeek, week.thisWeek)
    if (diff >= MIN_CHANGE_SEN && pct >= MIN_CHANGE_PERCENT) {
      insights.push({
        id: 'week-up',
        severity: 'warning',
        title: `Your daily spending is up ${pct}% on last week`,
        detail: `About ${formatMYR(Math.floor(week.thisWeek / 7))} a day, against ${formatMYR(Math.floor(week.lastWeek / 7))}.`,
        to: '/insights',
      })
    } else if (-diff >= MIN_CHANGE_SEN && -pct >= MIN_CHANGE_PERCENT) {
      insights.push({
        id: 'week-down',
        severity: 'good',
        title: `Your daily spending is down ${-pct}% on last week`,
        detail: `About ${formatMYR(Math.floor(week.thisWeek / 7))} a day, against ${formatMYR(Math.floor(week.lastWeek / 7))}.`,
        to: '/insights',
      })
    }
  }
  if (week.hasTwoWeeks) {
    const changes = week.categories
      .filter((c) => c.lastWeek > 0)
      .map((c) => ({ ...c, diff: c.thisWeek - c.lastWeek, pct: percentChange(c.lastWeek, c.thisWeek) }))
    const up = changes
      .filter((c) => c.diff >= MIN_CHANGE_SEN && c.pct >= MIN_CHANGE_PERCENT)
      .sort((a, b) => b.diff - a.diff || a.category.localeCompare(b.category))
      .slice(0, 2)
    for (const c of up) {
      insights.push({
        id: `category-up-${c.category}`,
        severity: 'info',
        title: `${c.category} is up ${c.pct}% on last week`,
        detail: `${formatMYR(c.thisWeek)} over the last 7 days, against ${formatMYR(c.lastWeek)} the week before.`,
        to: '/insights',
      })
    }
    const down = changes
      .filter((c) => -c.diff >= MIN_CHANGE_SEN && -c.pct >= MIN_CHANGE_PERCENT)
      .sort((a, b) => a.diff - b.diff || a.category.localeCompare(b.category))[0]
    if (down) {
      insights.push({
        id: `category-down-${down.category}`,
        severity: 'good',
        title: `${down.category} is down ${-down.pct}% on last week`,
        detail: `${formatMYR(down.thisWeek)} over the last 7 days, against ${formatMYR(down.lastWeek)} the week before.`,
        to: '/insights',
      })
    }
  }

  // Most urgent first. The sort is stable, so equal severities keep the order they were found in.
  return insights.sort((a, b) => RANK[a.severity] - RANK[b.severity])
}
__W5C_END__
echo "wrote src/engine/insights.ts"

mkdir -p "src/features/dashboard"
cat > "src/features/dashboard/DashboardPage.tsx" <<'__W5C_END__'
import { useMemo } from 'react'
import { Link } from 'react-router'
import { CategoryIcon } from '../../components/shared/CategoryIcon'
import { Card, ProgressBar, SectionTitle } from '../../components/shared/ui'
import { calculateBudgetProgress } from '../../engine/budgets'
import { spendingByCategory } from '../../engine/categoryBreakdown'
import { generateInsights } from '../../engine/insights'
import { useBudgetStore } from '../../stores/useBudgetStore'
import { useUiStore } from '../../stores/uiStore'
import { formatShortDate } from '../../utils/dates'
import { formatMYR } from '../../utils/money'
import { filterTransactions, EMPTY_FILTERS } from '../../utils/transactionFilters'
import { BUDGET_TONE } from '../budgets/BudgetsPage'
import { InsightCard } from '../insights/InsightCard'
import { TransactionRow } from '../transactions/TransactionRow'

const TOP_INSIGHTS = 3

export default function DashboardPage() {
  const snapshot = useBudgetStore((s) => s.snapshot)
  const forecast = useBudgetStore((s) => s.forecast)
  const state = useBudgetStore((s) => s.state)
  const budgets = useBudgetStore((s) => s.budgets)
  const goals = useBudgetStore((s) => s.goals)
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

  const insights = generateInsights({ state, snapshot, forecast, budgets, goals, todayLocal })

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

      {insights.length > 0 && (
        <section>
          <SectionTitle
            title="Insights"
            action={
              <Link to="/insights" className="font-medium text-forest">
                {insights.length > TOP_INSIGHTS ? `See all ${insights.length}` : 'Details'}
              </Link>
            }
          />
          <div className="space-y-3">
            {insights.slice(0, TOP_INSIGHTS).map((i) => (
              <InsightCard key={i.id} insight={i} />
            ))}
          </div>
        </section>
      )}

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
__W5C_END__
echo "wrote src/features/dashboard/DashboardPage.tsx"

mkdir -p "src/features/insights"
cat > "src/features/insights/InsightCard.tsx" <<'__W5C_END__'
import { CircleCheck, Info, TriangleAlert } from 'lucide-react'
import { Link } from 'react-router'
import type { Insight, InsightSeverity } from '../../engine/insights'

const STYLE: Record<InsightSeverity, { box: string; icon: string; Icon: typeof Info }> = {
  alert: { box: 'bg-alert/10', icon: 'text-alert', Icon: TriangleAlert },
  warning: { box: 'bg-lime/40', icon: 'text-ink', Icon: TriangleAlert },
  info: { box: 'bg-white border border-ink/10', icon: 'text-indigo', Icon: Info },
  good: { box: 'bg-mantis/30', icon: 'text-forest', Icon: CircleCheck },
}

export function InsightCard({ insight }: { insight: Insight }) {
  const { box, icon, Icon } = STYLE[insight.severity]
  const body = (
    <div className={`flex gap-3 rounded-2xl p-4 ${box}`}>
      <Icon className={`mt-0.5 size-5 shrink-0 ${icon}`} aria-hidden />
      <div className="min-w-0">
        <p className={`font-bold ${insight.severity === 'alert' ? 'text-alert' : ''}`}>{insight.title}</p>
        <p className="text-sm text-ink/70">{insight.detail}</p>
      </div>
    </div>
  )
  return insight.to ? (
    <Link to={insight.to} className="block">
      {body}
    </Link>
  ) : (
    body
  )
}
__W5C_END__
echo "wrote src/features/insights/InsightCard.tsx"

mkdir -p "src/features/insights"
cat > "src/features/insights/InsightsPage.tsx" <<'__W5C_END__'
import { useMemo } from 'react'
import { Card, SectionTitle } from '../../components/shared/ui'
import { generateInsights, weeklyComparison } from '../../engine/insights'
import { useBudgetStore } from '../../stores/useBudgetStore'
import { formatMYR } from '../../utils/money'
import { InsightCard } from './InsightCard'

export default function InsightsPage() {
  const state = useBudgetStore((s) => s.state)
  const snapshot = useBudgetStore((s) => s.snapshot)
  const forecast = useBudgetStore((s) => s.forecast)
  const budgets = useBudgetStore((s) => s.budgets)
  const goals = useBudgetStore((s) => s.goals)
  const todayLocal = useBudgetStore((s) => s.todayLocal)

  const insights = useMemo(
    () => (state && snapshot && forecast ? generateInsights({ state, snapshot, forecast, budgets, goals, todayLocal }) : []),
    [state, snapshot, forecast, budgets, goals, todayLocal],
  )
  const week = useMemo(() => weeklyComparison(state?.transactions ?? [], todayLocal), [state, todayLocal])

  if (!state || !snapshot) return null

  return (
    <section className="space-y-6">
      <div>
        <h1 className="text-3xl font-bold">Insights</h1>
        <p className="text-ink/60">What your recent spending is telling you</p>
      </div>

      {insights.length === 0 ? (
        <Card>
          <p className="font-medium">Nothing to flag right now.</p>
          <p className="mt-1 text-ink/60">
            Insights appear as you log spending. Week-on-week comparisons need two weeks of history.
          </p>
        </Card>
      ) : (
        <div className="space-y-3">
          {insights.map((i) => (
            <InsightCard key={i.id} insight={i} />
          ))}
        </div>
      )}

      <div>
        <SectionTitle title="Week on week" />
        <p className="mb-3 text-sm text-ink/60">
          The last 7 days before today, against the 7 before that. Bill payments are left out.
        </p>
        {!week.hasTwoWeeks ? (
          <p className="text-ink/60">Available once you have two weeks of history.</p>
        ) : week.categories.length === 0 ? (
          <p className="text-ink/60">No spending in either week.</p>
        ) : (
          <Card className="!p-0">
            <div className="grid grid-cols-[1fr_5.5rem_5.5rem] gap-x-2 px-5 py-3 text-sm text-ink/60">
              <span />
              <span className="text-right">Last 7 days</span>
              <span className="text-right">Before</span>
            </div>
            <div className="divide-y divide-ink/10">
              {week.categories.map((c) => (
                <div key={c.category} className="grid grid-cols-[1fr_5.5rem_5.5rem] gap-x-2 px-5 py-3">
                  <span className="font-medium">{c.category}</span>
                  <span className="text-right font-bold">{formatMYR(c.thisWeek)}</span>
                  <span className="text-right text-ink/60">{formatMYR(c.lastWeek)}</span>
                </div>
              ))}
              <div className="grid grid-cols-[1fr_5.5rem_5.5rem] gap-x-2 px-5 py-3 font-bold">
                <span>Total</span>
                <span className="text-right">{formatMYR(week.thisWeek)}</span>
                <span className="text-right text-ink/60">{formatMYR(week.lastWeek)}</span>
              </div>
            </div>
          </Card>
        )}
      </div>
    </section>
  )
}
__W5C_END__
echo "wrote src/features/insights/InsightsPage.tsx"

mkdir -p "src/features/settings"
cat > "src/features/settings/SettingsPage.tsx" <<'__W5C_END__'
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
        <Link to="/insights" className="flex items-center justify-between py-3 font-medium">
          Insights <span className="text-forest">Open</span>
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
__W5C_END__
echo "wrote src/features/settings/SettingsPage.tsx"

mkdir -p "tests/unit"
cat > "tests/unit/insights.test.ts" <<'__W5C_END__'
import { describe, expect, it } from 'vitest'
import { calculateSnapshot } from '../../src/engine/calculateSnapshot'
import { calculateForecast } from '../../src/engine/forecasting'
import { generateInsights, weeklyComparison, type Insight } from '../../src/engine/insights'
import type { Budget, BudgetState, Commitment, SavingsGoal, Transaction } from '../../src/types'
import { addDays } from '../../src/utils/dates'
import { commitment, makeState, NOW, tx, TODAY } from './helpers'

function run(
  over: Partial<BudgetState> = {},
  extra: { budgets?: Budget[]; goals?: SavingsGoal[] } = {},
): Insight[] {
  const state = makeState(over)
  const snapshot = calculateSnapshot(state, TODAY, NOW)
  const forecast = calculateForecast(state.transactions, snapshot, TODAY)
  return generateInsights({ state, snapshot, forecast, budgets: extra.budgets ?? [], goals: extra.goals ?? [], todayLocal: TODAY })
}
const ids = (list: Insight[]) => list.map((i) => i.id)
const byPrefix = (list: Insight[], prefix: string) => list.find((i) => i.id.startsWith(prefix))
/** Just the week-on-week insights. */
const trends = (list: Insight[]) => ids(list).filter((id) => id.startsWith('week') || id.startsWith('category'))

const expense = (amount: number, date: string, category = 'Food', over: Partial<Transaction> = {}) =>
  tx({ type: 'expense', amount, date, category, ...over })
/** An income entry that is never counted as spending, but marks how far back history goes. */
const history = (date: string) => tx({ type: 'income', amount: 1, date, category: 'Allowance' })

describe('weeklyComparison', () => {
  it('uses the 7 full days before today, and the 7 before that', () => {
    const week = weeklyComparison(
      [
        expense(1, addDays(TODAY, 0)), // today: left out
        expense(10, addDays(TODAY, -1)), // this week, newest day
        expense(100, addDays(TODAY, -7)), // this week, oldest day
        expense(1_000, addDays(TODAY, -8)), // last week, newest day
        expense(10_000, addDays(TODAY, -14)), // last week, oldest day
        expense(100_000, addDays(TODAY, -15)), // too old
      ],
      TODAY,
    )
    expect(week.thisWeek).toBe(110)
    expect(week.lastWeek).toBe(11_000)
  })

  it('needs history reaching back 14 days before it claims two weeks', () => {
    expect(weeklyComparison([history(addDays(TODAY, -14))], TODAY).hasTwoWeeks).toBe(true)
    expect(weeklyComparison([history(addDays(TODAY, -13))], TODAY).hasTwoWeeks).toBe(false)
    expect(weeklyComparison([], TODAY).hasTwoWeeks).toBe(false)
  })

  it('ignores bill payments and nets refunds', () => {
    const week = weeklyComparison(
      [
        expense(50_000, '2026-12-18', 'Bills', { commitmentId: 'cm-1' }),
        expense(16_000, '2026-12-18'),
        tx({ type: 'refund', amount: 6_000, date: '2026-12-19', category: 'Food' }),
      ],
      TODAY,
    )
    expect(week.thisWeek).toBe(10_000)
    expect(week.categories).toEqual([{ category: 'Food', thisWeek: 10_000, lastWeek: 0 }])
  })

  it('lists categories biggest this week first, ties A to Z', () => {
    const week = weeklyComparison(
      [expense(5, '2026-12-18', 'Transport'), expense(5, '2026-12-18', 'Food'), expense(9, '2026-12-18', 'Shopping')],
      TODAY,
    )
    expect(week.categories.map((c) => c.category)).toEqual(['Shopping', 'Food', 'Transport'])
  })
})

describe('quiet by default', () => {
  it('says nothing for a brand new budget', () => {
    expect(run()).toEqual([])
  })
})

describe('bills', () => {
  const bill = (over: Partial<Commitment>) => commitment({ amount: 50_000, ...over })

  it('flags an overdue bill as an alert', () => {
    const [i] = run({ commitments: [bill({ dueDate: '2026-12-18' })] })
    expect(i).toMatchObject({ severity: 'alert', title: 'Rent is overdue', to: '/bills' })
    expect(i.detail).toBe('RM500.00 was due on 18 Dec.')
  })

  it('warns when a bill is due today, tomorrow or within 3 days, not later', () => {
    const title = (days: number) =>
      byPrefix(run({ commitments: [bill({ dueDate: addDays(TODAY, days) })] }), 'bill-soon')?.title
    expect(title(0)).toBe('Rent is due today')
    expect(title(1)).toBe('Rent is due in 1 day')
    expect(title(3)).toBe('Rent is due in 3 days')
    expect(title(4)).toBeUndefined()
  })

  it('ignores bills that are paid or skipped', () => {
    for (const status of ['paid', 'skipped'] as const) {
      expect(run({ commitments: [bill({ dueDate: '2026-12-18', status })] })).toEqual([])
    }
  })
})

describe('budgets', () => {
  const food = (limit: number): Budget => ({ id: 'b1', category: 'Food', limit, payCycleId: 'c1' })
  const spendFood = (amount: number) => ({ transactions: [expense(amount, '2026-12-15')] })

  it('alerts when over budget, with the overspend', () => {
    const i = byPrefix(run(spendFood(12_000), { budgets: [food(10_000)] }), 'budget-over')
    expect(i).toMatchObject({ severity: 'alert', title: 'Food is over budget', to: '/budgets' })
    expect(i!.detail).toBe('RM120.00 spent of RM100.00, over by RM20.00.')
  })

  it('warns from 80% up to the limit', () => {
    const i = byPrefix(run(spendFood(8_500), { budgets: [food(10_000)] }), 'budget-near')
    expect(i).toMatchObject({ severity: 'warning', title: 'Food is at 85% of its budget' })
    expect(i!.detail).toBe('RM15.00 left for the next 20 days.')
    expect(byPrefix(run(spendFood(10_000), { budgets: [food(10_000)] }), 'budget-near')).toBeDefined() // used up, not over
  })

  it('says nothing below 80%, or for a budget from another cycle', () => {
    expect(byPrefix(run(spendFood(7_900), { budgets: [food(10_000)] }), 'budget-')).toBeUndefined()
    expect(byPrefix(run(spendFood(20_000), { budgets: [{ ...food(10_000), payCycleId: 'old' }] }), 'budget-')).toBeUndefined()
  })
})

describe('the cycle forecast', () => {
  const dailySpend = (amount: number) =>
    Array.from({ length: 7 }, (_, i) => expense(amount, addDays(TODAY, -(i + 1))))

  it('alerts when the recent pace will run out of money, and says when', () => {
    // RM1,000 left after a week of RM100 a day. At that pace it lasts 3 more days, but 20 remain.
    const i = byPrefix(run({ transactions: dailySpend(10_000), accounts: [{ id: 'a1', name: 'Main', openingBalance: 100_000, createdAt: NOW }] }), 'forecast-short')
    expect(i).toMatchObject({ severity: 'alert', title: 'At this pace you will run short' })
    // Spent 700, so RM300 is left: 3 days at RM100, so it runs out on 24 Dec.
    expect(i!.detail).toContain('around 24 Dec 2026')
    // Projected: 100 left today + 19 days x 100 = 2,000 needed against 300 available: RM1,700 short.
    expect(i!.detail).toContain('RM1,700.00 shortfall')
    expect(i!.detail).toContain('RM15.00 a day') // 300 / 20 days
  })

  it('says so plainly when the money is already gone', () => {
    const i = byPrefix(run({ transactions: dailySpend(10_000), accounts: [{ id: 'a1', name: 'Main', openingBalance: 70_000, createdAt: NOW }] }), 'forecast-short')
    expect(i!.detail).toContain('already used all your available money')
  })

  it('praises spending well under the allowance, but not when merely on track', () => {
    expect(ids(run({ transactions: dailySpend(1_000) }))).toContain('forecast-under')
    expect(ids(run({ transactions: dailySpend(10_000) }))).not.toContain('forecast-under')
  })

  it('says nothing about the forecast with no spending history', () => {
    expect(run()).toEqual([])
  })
})

describe('savings goals', () => {
  const goal = (over: Partial<SavingsGoal> = {}): SavingsGoal => ({
    id: 'g1', name: 'Laptop', targetAmount: 100_000, targetDate: '2026-12-31', createdAt: NOW, ...over,
  })
  const saved = (amount: number) => ({ contributions: [{ id: 'c1', goalId: 'g1', amount, date: '2026-12-11', createdAt: NOW }] })

  it('warns when the pace misses the target date, with the daily amount needed', () => {
    const i = byPrefix(run(saved(1_000), { goals: [goal()] }), 'goal-behind')
    expect(i).toMatchObject({ severity: 'warning', title: 'Laptop is behind pace', to: '/goals' })
    expect(i!.detail).toBe('Saving RM99.00 a day would reach it by 31 Dec 2026.') // RM990 over 10 days
  })

  it('says nothing when on track, without a date, or without a pace yet', () => {
    expect(byPrefix(run(saved(50_000), { goals: [goal({ targetDate: '2027-01-31' })] }), 'goal-')).toBeUndefined()
    expect(byPrefix(run(saved(1_000), { goals: [goal({ targetDate: undefined })] }), 'goal-')).toBeUndefined()
    expect(byPrefix(run({}, { goals: [goal()] }), 'goal-')).toBeUndefined()
  })
})

describe('week on week', () => {
  // `history` makes sure two full weeks are covered. Last week is 7 to 13 Dec, this week 14 to 20 Dec.
  const weeks = (lastWeek: Transaction[], thisWeek: Transaction[]) => ({
    transactions: [history('2026-12-07'), ...lastWeek, ...thisWeek],
  })

  it('flags a big rise overall and in the category', () => {
    const list = run(weeks([expense(10_000, '2026-12-10')], [expense(16_000, '2026-12-18')]))
    const up = list.find((i) => i.id === 'week-up')!
    expect(up).toMatchObject({ severity: 'warning', title: 'Your daily spending is up 60% on last week' })
    expect(up.detail).toBe('About RM22.85 a day, against RM14.28.') // floor(16,000 / 7) and floor(10,000 / 7)
    const cat = list.find((i) => i.id === 'category-up-Food')!
    expect(cat).toMatchObject({ severity: 'info', title: 'Food is up 60% on last week' })
    expect(cat.detail).toBe('RM160.00 over the last 7 days, against RM100.00 the week before.')
  })

  it('flags a big fall as good news', () => {
    const list = run(weeks([expense(20_000, '2026-12-10')], [expense(10_000, '2026-12-18')]))
    expect(list.find((i) => i.id === 'week-down')).toMatchObject({ severity: 'good', title: 'Your daily spending is down 50% on last week' })
    expect(ids(list)).toContain('category-down-Food')
  })

  it('ignores small changes: under 25%, or under RM20', () => {
    expect(trends(run(weeks([expense(10_000, '2026-12-10')], [expense(11_000, '2026-12-18')])))).toEqual([])
    // +200% but only RM10 more
    expect(trends(run(weeks([expense(500, '2026-12-10')], [expense(1_500, '2026-12-18')])))).toEqual([])
    // RM100 more but only +10%
    expect(trends(run(weeks([expense(100_000, '2026-12-10')], [expense(110_000, '2026-12-18')])))).toEqual([])
  })

  it('needs two weeks of history', () => {
    const list = run({ transactions: [expense(10_000, '2026-12-10'), expense(30_000, '2026-12-18')] })
    expect(trends(list)).toEqual([])
  })

  it('ignores bill payments, so rent does not look like a spending spike', () => {
    const list = run(weeks([expense(10_000, '2026-12-10')], [expense(10_000, '2026-12-18'), expense(80_000, '2026-12-19', 'Bills', { commitmentId: 'cm-1' })]))
    expect(trends(list)).toEqual([])
  })

  it('nets refunds against spending', () => {
    const refund = tx({ type: 'refund', amount: 6_000, date: '2026-12-19', category: 'Food' })
    const list = run(weeks([expense(10_000, '2026-12-10')], [expense(16_000, '2026-12-18'), refund]))
    expect(ids(list)).not.toContain('week-up')
  })

  it('does not compare a category that had no spending last week', () => {
    const list = run(weeks([expense(10_000, '2026-12-10')], [expense(10_000, '2026-12-18'), expense(50_000, '2026-12-18', 'Shopping')]))
    expect(ids(list)).not.toContain('category-up-Shopping')
  })

  it('names at most the two biggest rises', () => {
    const last = ['Food', 'Shopping', 'Transport'].map((c) => expense(10_000, '2026-12-10', c))
    const now = [expense(15_000, '2026-12-18', 'Food'), expense(30_000, '2026-12-18', 'Shopping'), expense(20_000, '2026-12-18', 'Transport')]
    const list = run(weeks(last, now))
    expect(ids(list).filter((i) => i.startsWith('category-up'))).toEqual(['category-up-Shopping', 'category-up-Transport'])
  })
})

describe('ordering', () => {
  it('puts alerts first, then warnings, info and good news', () => {
    const state = {
      commitments: [commitment({ amount: 50_000, dueDate: '2026-12-18' }), commitment({ amount: 20_000, dueDate: '2026-12-22' })],
      transactions: [history('2026-12-07'), expense(10_000, '2026-12-10'), expense(16_000, '2026-12-18'), expense(30_000, '2026-12-10', 'Shopping'), expense(10_000, '2026-12-18', 'Shopping')],
    }
    const severities = run(state).map((i) => i.severity)
    const rank = { alert: 0, warning: 1, info: 2, good: 3 }
    expect(severities.length).toBeGreaterThan(3)
    expect(severities).toEqual([...severities].sort((a, b) => rank[a] - rank[b]))
    expect(severities[0]).toBe('alert')
  })
})
__W5C_END__
echo "wrote tests/unit/insights.test.ts"

mkdir -p docs
cat >> docs/financial-rules.md <<'__W5C_END__'

## Insights and alerts

- Insights are observations computed from real data each time; nothing is stored. They are ranked alert, warning, info, good.
- Alerts: an overdue bill, a category over its budget, or a forecast that runs out of money before the cycle ends.
- Warnings: a bill due within 3 days, a budget at 80% or more, a goal behind the pace its target date needs, and daily spending up on last week.
- Week-on-week compares the 7 full days before today with the 7 before that. Today is left out, bill payments are left out, and refunds are netted off.
- A change only counts if it is at least 25% and at least RM20, and it needs 14 days of history. A category with no spending the week before is not compared.
- Home shows the three most urgent insights; the Insights page shows all of them and the week-on-week table.
__W5C_END__
echo "appended insight rules to docs/financial-rules.md"