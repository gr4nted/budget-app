#!/bin/bash
# Week 6 Part 3: financial health indicators (five separate measures, no single score).
# Run from the budget-app project root: bash apply-week6-part3.sh
set -e
test -f package.json || { echo "Run this from the budget-app folder (no package.json here)."; exit 1; }

mkdir -p "src/app"
cat > "src/app/router.tsx" <<'__W6C_END__'
import { lazy, Suspense } from 'react'
import { Navigate, Route, Routes } from 'react-router'
import AppShell from '../components/layout/AppShell'
import BudgetsPage from '../features/budgets/BudgetsPage'
import CommitmentsPage from '../features/commitments/CommitmentsPage'
import CyclePage from '../features/cycle/CyclePage'
import DashboardPage from '../features/dashboard/DashboardPage'
import ForecastPage from '../features/forecast/ForecastPage'
import HealthPage from '../features/health/HealthPage'
import GoalsPage from '../features/goals/GoalsPage'
import InsightsPage from '../features/insights/InsightsPage'
import SimulatorPage from '../features/simulator/SimulatorPage'
import SettingsPage from '../features/settings/SettingsPage'
import TransactionsPage from '../features/transactions/TransactionsPage'

// Recharts is large, so the analytics screen is only downloaded when it is opened.
const AnalyticsPage = lazy(() => import('../features/analytics/AnalyticsPage'))

export function AppRoutes() {
  return (
    <Routes>
      <Route element={<AppShell />}>
        <Route index element={<DashboardPage />} />
        <Route path="analytics" element={
            <Suspense fallback={null}>
              <AnalyticsPage />
            </Suspense>
          } />
        <Route path="transactions" element={<TransactionsPage />} />
        <Route path="budgets" element={<BudgetsPage />} />
        <Route path="goals" element={<GoalsPage />} />
        <Route path="bills" element={<CommitmentsPage />} />
        <Route path="cycle" element={<CyclePage />} />
        <Route path="health" element={<HealthPage />} />
        <Route path="forecast" element={<ForecastPage />} />
        <Route path="insights" element={<InsightsPage />} />
        <Route path="think" element={<SimulatorPage />} />
        <Route path="settings" element={<SettingsPage />} />
        <Route path="*" element={<Navigate to="/" replace />} />
      </Route>
    </Routes>
  )
}
__W6C_END__

mkdir -p "src/engine"
cat > "src/engine/healthIndicators.ts" <<'__W6C_END__'
import type { Budget, BudgetSnapshot, BudgetState, LocalDate, SavingsGoal, Sen } from '../types'
import { daysBetween, formatShortDate } from '../utils/dates'
import { formatMYR } from '../utils/money'
import { calculateBudgetProgress, WARNING_PERCENT } from './budgets'
import { dailySpendingSeries, projectForecasts } from './forecastMethods'
import { calculateGoalProgress } from './savings'

/**
 * Five separate measures of how things are going. There is deliberately no combined score:
 * one number would hide which part needs attention, and the weights would be a guess.
 * Each indicator stands alone with a status, a plain headline and one line of detail.
 */

/** 'unknown' means there is not enough data to judge, which is different from fine. */
export type HealthStatus = 'good' | 'watch' | 'concern' | 'unknown'

export type HealthId = 'consistency' | 'budgets' | 'savings' | 'coverage' | 'projection'

export interface HealthIndicator {
  id: HealthId
  title: string
  status: HealthStatus
  headline: string
  detail: string
  /** The screen with more on this measure. */
  link: { to: string; label: string }
}

export interface HealthInput {
  state: BudgetState
  snapshot: BudgetSnapshot
  budgets: Budget[]
  goals: SavingsGoal[]
  todayLocal: LocalDate
}

/** Need a week of spending to say whether it is steady. */
export const MIN_CONSISTENCY_DAYS = 7
export const CONSISTENCY_WINDOW = 14
/** Spread (standard deviation) up to this share of the average day counts as steady. */
export const CONSISTENCY_LIMIT = 1

function listNames(names: string[]): string {
  if (names.length <= 1) return names.join('')
  return `${names.slice(0, -1).join(', ')} and ${names[names.length - 1]}`
}

function plural(n: number, one: string, many: string): string {
  return n === 1 ? one : many
}

/** How steady daily spending has been, from whole days before today. Never worse than 'watch'. */
export function spendingConsistency({ state, todayLocal }: HealthInput): HealthIndicator {
  const base = { id: 'consistency', title: 'Spending consistency', link: { to: '/analytics', label: 'Analytics' } } as const
  const earliest = state.transactions.reduce<LocalDate | null>(
    (min, t) => (t.date <= todayLocal && (min === null || t.date < min) ? t.date : min),
    null,
  )
  const historyDays = earliest === null ? 0 : daysBetween(earliest, todayLocal)
  if (historyDays < MIN_CONSISTENCY_DAYS) {
    return {
      ...base,
      status: 'unknown',
      headline: 'Not enough history yet',
      detail: `It needs at least ${MIN_CONSISTENCY_DAYS} days of spending to say how steady it is.`,
    }
  }

  const days = Math.min(CONSISTENCY_WINDOW, historyDays)
  const series = dailySpendingSeries(state.transactions, todayLocal, days)
  const total = series.reduce((n, v) => n + v, 0)
  if (total <= 0) {
    return { ...base, status: 'unknown', headline: 'No spending to measure', detail: `You have not spent anything in the last ${days} days.` }
  }

  const mean = total / days
  const spread = Math.sqrt(series.reduce((n, v) => n + (v - mean) ** 2, 0) / days)
  if (spread <= mean * CONSISTENCY_LIMIT) {
    return {
      ...base,
      status: 'good',
      headline: 'Steady',
      detail: `Your daily spending stays fairly close to its ${formatMYR(Math.round(mean))} average over the last ${days} days.`,
    }
  }
  const biggest = Math.max(...series)
  return {
    ...base,
    status: 'watch',
    headline: 'Uneven',
    detail: `Your biggest day was ${formatMYR(biggest)}, ${Math.round((biggest * 100) / total)}% of the last ${days} days of spending. Spreading purchases out makes planning easier.`,
  }
}

/** How this cycle's budgets are holding up. */
export function budgetAdherence({ state, budgets, todayLocal }: HealthInput): HealthIndicator {
  const base = { id: 'budgets', title: 'Budget adherence', link: { to: '/budgets', label: 'Budgets' } } as const
  const progress = calculateBudgetProgress(budgets, state.transactions, state.payCycle, todayLocal)
  if (progress.length === 0) {
    return { ...base, status: 'unknown', headline: 'No budgets set', detail: 'Set a budget for this cycle to see how closely you stick to it.' }
  }

  const n = progress.length
  const over = progress.filter((p) => p.status === 'over')
  const warning = progress.filter((p) => p.status === 'warning')
  if (over.length > 0) {
    const names = listNames(over.map((p) => p.budget.category))
    return {
      ...base,
      status: over.length * 2 >= n ? 'concern' : 'watch',
      headline: `${over.length} of ${n} over budget`,
      detail: `${names} ${plural(over.length, 'is', 'are')} over ${plural(over.length, 'its', 'their')} limit.`,
    }
  }
  if (warning.length > 0) {
    const names = listNames(warning.map((p) => p.budget.category))
    return {
      ...base,
      status: 'watch',
      headline: `${warning.length} close to the limit`,
      detail: `${names} ${plural(warning.length, 'is', 'are')} at ${WARNING_PERCENT}% or more of ${plural(warning.length, 'its', 'their')} limit.`,
    }
  }
  return {
    ...base,
    status: 'good',
    headline: n === 1 ? 'Within budget' : `All ${n} budgets on track`,
    detail: `None has reached ${WARNING_PERCENT}% of its limit.`,
  }
}

/** Overall progress toward goals, and whether any are behind pace for their target date. */
export function savingsProgress({ state, goals, todayLocal }: HealthInput): HealthIndicator {
  const base = { id: 'savings', title: 'Savings progress', link: { to: '/goals', label: 'Goals' } } as const
  if (goals.length === 0) {
    return { ...base, status: 'unknown', headline: 'No savings goals', detail: 'Create a goal to track your progress.' }
  }

  let saved = 0
  let target = 0
  let judged = 0
  const behind: string[] = []
  for (const goal of goals) {
    const p = calculateGoalProgress(goal, state.contributions, todayLocal)
    saved += Math.min(p.saved, goal.targetAmount) // extra beyond a target should not hide a shortfall elsewhere
    target += goal.targetAmount
    if (p.completed || p.onTrack === true) judged++
    else if (p.onTrack === false) {
      judged++
      behind.push(goal.name)
    }
  }
  const headline = `${Math.floor((saved * 100) / target)}% saved so far`

  if (behind.length > 0) {
    return {
      ...base,
      status: behind.length === judged ? 'concern' : 'watch',
      headline,
      detail: `${listNames(behind)} ${plural(behind.length, 'is', 'are')} behind pace for ${plural(behind.length, 'its', 'their')} target date.`,
    }
  }
  if (judged === 0) {
    return {
      ...base,
      status: 'unknown',
      headline,
      detail: 'Whether you are on pace shows after a week of saving toward a goal that has a target date.',
    }
  }
  return { ...base, status: 'good', headline, detail: 'Every goal that can be judged is complete or on pace.' }
}

/** Can the money you have cover the bills still due this cycle? */
export function commitmentCoverage({ state, snapshot, todayLocal }: HealthInput): HealthIndicator {
  const base = { id: 'coverage', title: 'Bill coverage', link: { to: '/bills', label: 'Bills' } } as const
  const reserved = snapshot.reservedAmount
  const overdue = state.commitments.filter((c) => c.status === 'upcoming' && c.dueDate < todayLocal).length
  const overdueNote = overdue > 0 ? ` ${overdue} ${plural(overdue, 'bill is', 'bills are')} overdue.` : ''

  if (reserved === 0) {
    return { ...base, status: 'good', headline: 'No bills due this cycle', detail: 'Nothing is set aside for bills right now.' }
  }

  // What you could put toward bills: the balance, less what is held or saved for goals.
  const funds: Sen = snapshot.currentBalance - snapshot.heldAmount - snapshot.savedAmount
  const due = formatShortDate(state.payCycle.endDate)
  const facts = `You have ${formatMYR(funds)} for ${formatMYR(reserved)} of bills due by ${due}.${overdueNote}`

  if (funds < reserved) {
    return {
      ...base,
      status: 'concern',
      headline: `Short by ${formatMYR(reserved - funds)}`,
      detail: `Bills due by ${due} come to ${formatMYR(reserved)}, and you have ${formatMYR(Math.max(0, funds))} available for them after goals and holds.${overdueNote}`,
    }
  }
  if (funds * 2 < reserved * 3) {
    return { ...base, status: 'watch', headline: 'Covered, with little to spare', detail: facts }
  }
  if (overdue > 0) {
    return { ...base, status: 'watch', headline: 'Covered, but a bill is overdue', detail: facts }
  }
  return { ...base, status: 'good', headline: 'Bills covered', detail: facts }
}

function money(sen: Sen): string {
  return formatMYR(Math.abs(sen))
}

/** Where the forecasts say you finish the cycle. */
export function projectedCashPosition({ state, snapshot, todayLocal }: HealthInput): HealthIndicator {
  const base = { id: 'projection', title: 'Projected cash position', link: { to: '/forecast', label: 'Forecast' } } as const
  const { methods } = projectForecasts(state.transactions, snapshot, todayLocal)
  if (methods.length === 0) {
    return { ...base, status: 'unknown', headline: 'No forecast yet', detail: 'It needs spending from at least one earlier day.' }
  }

  const ends = methods.map((m) => m.projectedEndAvailable)
  const low = Math.min(...ends)
  const high = Math.max(...ends)
  const onTrack = methods.filter((m) => m.onTrack).length
  const earliestRunOut = methods
    .map((m) => m.runsOutOn)
    .filter((d): d is LocalDate => d !== null)
    .sort()[0]

  let headline: string
  if (low >= 0) headline = low === high ? `About ${money(low)} left` : `About ${money(low)} to ${money(high)} left`
  else if (high < 0) headline = low === high ? `About ${money(low)} short` : `About ${money(high)} to ${money(low)} short`
  else headline = `Between ${money(low)} short and ${money(high)} left`

  if (onTrack === methods.length) {
    return { ...base, status: 'good', headline, detail: 'Every estimate ends the cycle with money to spare.' }
  }
  const when = earliestRunOut ? ` Money runs out around ${formatShortDate(earliestRunOut)} at the earliest.` : ''
  if (onTrack === 0) {
    return { ...base, status: 'concern', headline, detail: `Every estimate runs out of money before the cycle ends.${when}` }
  }
  return { ...base, status: 'watch', headline, detail: `Some estimates run out of money before the cycle ends.${when}` }
}

/** The five indicators in a fixed order. */
export function healthIndicators(input: HealthInput): HealthIndicator[] {
  return [
    spendingConsistency(input),
    budgetAdherence(input),
    savingsProgress(input),
    commitmentCoverage(input),
    projectedCashPosition(input),
  ]
}

/** How many indicators are worth a look. 'unknown' is not counted: it means no data, not a problem. */
export function attentionCount(indicators: HealthIndicator[]): number {
  return indicators.filter((i) => i.status === 'watch' || i.status === 'concern').length
}
__W6C_END__

mkdir -p "src/features/dashboard"
cat > "src/features/dashboard/DashboardPage.tsx" <<'__W6C_END__'
import { useMemo } from 'react'
import { Link } from 'react-router'
import { CategoryIcon } from '../../components/shared/CategoryIcon'
import { Card, ProgressBar, SectionTitle } from '../../components/shared/ui'
import { calculateBudgetProgress } from '../../engine/budgets'
import { spendingByCategory } from '../../engine/categoryBreakdown'
import { attentionCount, healthIndicators } from '../../engine/healthIndicators'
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
  const needAttention = attentionCount(healthIndicators({ state, snapshot, budgets, goals, todayLocal }))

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
        <Link to="/forecast" className="block">
          <Card className="h-full">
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
        </Link>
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
        to="/health"
        className="flex items-center justify-between rounded-2xl border border-ink/10 bg-white px-4 py-3 font-medium"
      >
        <span>Financial health</span>
        <span className="text-forest">{needAttention === 0 ? 'All clear' : `${needAttention} to look at`}</span>
      </Link>

      <Link
        to="/analytics"
        className="flex items-center justify-between rounded-2xl border border-ink/10 bg-white px-4 py-3 font-medium"
      >
        <span>See where your money goes</span>
        <span className="text-forest">Analytics</span>
      </Link>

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
__W6C_END__

mkdir -p "src/features/health"
cat > "src/features/health/HealthPage.tsx" <<'__W6C_END__'
import { CircleCheck, CircleHelp, OctagonAlert, TriangleAlert } from 'lucide-react'
import { useMemo } from 'react'
import { Link } from 'react-router'
import { Card } from '../../components/shared/ui'
import { attentionCount, healthIndicators, type HealthStatus } from '../../engine/healthIndicators'
import { useBudgetStore } from '../../stores/useBudgetStore'

/** Each status has an icon and a word, so it never depends on colour alone. */
const STATUS = {
  good: { label: 'Looking good', Icon: CircleCheck, badge: 'bg-mantis/30 text-forest' },
  watch: { label: 'Keep an eye on it', Icon: TriangleAlert, badge: 'bg-lime/60 text-ink' },
  concern: { label: 'Needs attention', Icon: OctagonAlert, badge: 'bg-alert/10 text-alert' },
  unknown: { label: 'Not enough data', Icon: CircleHelp, badge: 'bg-ink/10 text-ink/70' },
} as const satisfies Record<HealthStatus, { label: string; Icon: unknown; badge: string }>

export default function HealthPage() {
  const state = useBudgetStore((s) => s.state)
  const snapshot = useBudgetStore((s) => s.snapshot)
  const budgets = useBudgetStore((s) => s.budgets)
  const goals = useBudgetStore((s) => s.goals)
  const todayLocal = useBudgetStore((s) => s.todayLocal)

  const indicators = useMemo(
    () => (state && snapshot ? healthIndicators({ state, snapshot, budgets, goals, todayLocal }) : null),
    [state, snapshot, budgets, goals, todayLocal],
  )
  if (!indicators) return null

  const attention = attentionCount(indicators)

  return (
    <section className="space-y-5">
      <div>
        <h1 className="text-3xl font-bold">Financial health</h1>
        <p className="text-ink/60">
          {attention === 0 ? 'Nothing needs attention right now.' : `${attention} of 5 worth a look.`}
        </p>
      </div>

      <div className="space-y-3">
        {indicators.map((i) => {
          const s = STATUS[i.status]
          return (
            <Card key={i.id}>
              <div className="flex items-start justify-between gap-3">
                <h2 className="font-bold">{i.title}</h2>
                <span className={`inline-flex shrink-0 items-center gap-1.5 rounded-full px-3 py-1 text-sm font-medium ${s.badge}`}>
                  <s.Icon aria-hidden className="size-4" />
                  {s.label}
                </span>
              </div>
              <p className="mt-3 text-xl font-bold">{i.headline}</p>
              <p className="mt-1 text-ink/70">{i.detail}</p>
              <Link to={i.link.to} className="mt-3 inline-block text-sm font-medium text-forest">
                {i.link.label}
              </Link>
            </Card>
          )
        })}
      </div>

      <p className="px-1 text-sm text-ink/60">
        These are five separate measures. There is no single score, because one number would hide which part needs
        attention. {'\u201C'}Not enough data{'\u201D'} means it is too early to judge, not that something is wrong.
      </p>
    </section>
  )
}
__W6C_END__

mkdir -p "src/features/settings"
cat > "src/features/settings/SettingsPage.tsx" <<'__W6C_END__'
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
        <Link to="/health" className="flex items-center justify-between py-3 font-medium">
          Financial health <span className="text-forest">Open</span>
        </Link>
        <Link to="/analytics" className="flex items-center justify-between py-3 font-medium">
          Analytics <span className="text-forest">Open</span>
        </Link>
        <Link to="/forecast" className="flex items-center justify-between py-3 font-medium">
          Forecast <span className="text-forest">Open</span>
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
__W6C_END__

mkdir -p "tests/unit"
cat > "tests/unit/healthIndicators.test.ts" <<'__W6C_END__'
import { describe, expect, it } from 'vitest'
import { calculateSnapshot } from '../../src/engine/calculateSnapshot'
import {
  attentionCount,
  budgetAdherence,
  commitmentCoverage,
  healthIndicators,
  projectedCashPosition,
  savingsProgress,
  spendingConsistency,
  type HealthInput,
} from '../../src/engine/healthIndicators'
import type { Budget, BudgetState, SavingsContribution, SavingsGoal } from '../../src/types'
import { addDays, formatShortDate } from '../../src/utils/dates'
import { commitment, hold, makeState, NOW, tx, TODAY } from './helpers'

// makeState: RM2,500 opening balance, cycle c1 from 2026-12-10 to 2027-01-09. TODAY is 2026-12-21.
const spend = (amount: number, date: string, over = {}) => tx({ type: 'expense', amount, date, ...over })
const ago = (n: number) => addDays(TODAY, -n)

function input(
  overrides: Partial<BudgetState> = {},
  extra: { budgets?: Budget[]; goals?: SavingsGoal[] } = {},
): HealthInput {
  const state = makeState(overrides)
  return { state, snapshot: calculateSnapshot(state, TODAY, NOW), budgets: extra.budgets ?? [], goals: extra.goals ?? [], todayLocal: TODAY }
}

describe('spendingConsistency', () => {
  it('needs a week of history', () => {
    const none = spendingConsistency(input())
    expect(none.status).toBe('unknown')
    expect(none.headline).toBe('Not enough history yet')
    const six = Array.from({ length: 6 }, (_, i) => spend(1_000, ago(i + 1)))
    expect(spendingConsistency(input({ transactions: six })).status).toBe('unknown')
  })

  it('calls an even week steady, ignoring bill payments', () => {
    const week = Array.from({ length: 7 }, (_, i) => spend(1_000, ago(i + 1)))
    const bill = spend(50_000, ago(3), { commitmentId: 'cm-1' })
    const r = spendingConsistency(input({ transactions: [...week, bill] }))
    expect(r.status).toBe('good')
    expect(r.headline).toBe('Steady')
    expect(r.detail).toContain('RM10.00 average over the last 7 days')
  })

  it('calls one huge day among quiet ones uneven', () => {
    // Mean 1,000, spread sqrt(6,000,000) = 2,449, well over the mean. The income only sets the first day.
    const txs = [tx({ type: 'income', amount: 1_000, date: ago(7) }), spend(7_000, ago(1))]
    const r = spendingConsistency(input({ transactions: txs }))
    expect(r.status).toBe('watch')
    expect(r.headline).toBe('Uneven')
    expect(r.detail).toContain('Your biggest day was RM70.00, 100% of the last 7 days of spending.')
  })

  it('looks at no more than the last 14 days', () => {
    const recent = Array.from({ length: 14 }, (_, i) => spend(1_400, ago(i + 1)))
    const old = spend(99_999, ago(20)) // before the window
    const r = spendingConsistency(input({ transactions: [...recent, old] }))
    expect(r.status).toBe('good')
    expect(r.detail).toContain('RM14.00 average over the last 14 days')
  })

  it('has nothing to measure when no money was spent', () => {
    const r = spendingConsistency(input({ transactions: [tx({ type: 'income', amount: 5_000, date: ago(8) })] }))
    expect(r.status).toBe('unknown')
    expect(r.headline).toBe('No spending to measure')
    expect(r.detail).toContain('last 8 days')
  })
})

describe('budgetAdherence', () => {
  const budget = (category: string, limit: number): Budget => ({ id: `b-${category}`, category, limit, payCycleId: 'c1' })
  const run = (budgets: Budget[], txs = [] as ReturnType<typeof spend>[]) =>
    budgetAdherence(input({ transactions: txs }, { budgets }))

  it('has nothing to judge without budgets for this cycle', () => {
    expect(run([]).status).toBe('unknown')
    const old: Budget = { ...budget('Food', 10_000), payCycleId: 'earlier' }
    expect(run([old]).headline).toBe('No budgets set')
  })

  it('is good when nothing is close to a limit', () => {
    const one = run([budget('Food', 10_000)], [spend(2_000, ago(1))])
    expect(one.status).toBe('good')
    expect(one.headline).toBe('Within budget')
    const two = run([budget('Food', 10_000), budget('Transport', 5_000)], [spend(1_000, ago(1)), spend(500, ago(1), { category: 'Transport' })])
    expect(two.headline).toBe('All 2 budgets on track')
    expect(two.detail).toBe('None has reached 80% of its limit.')
  })

  it('asks you to watch a budget at 85%', () => {
    const r = run([budget('Food', 10_000)], [spend(8_500, ago(1))])
    expect(r.status).toBe('watch')
    expect(r.headline).toBe('1 close to the limit')
    expect(r.detail).toBe('Food is at 80% or more of its limit.')
  })

  it('watches when a minority of budgets are over, and is concerned at half or more', () => {
    const three = [budget('Food', 10_000), budget('Transport', 10_000), budget('Shopping', 10_000)]
    const one = run(three, [spend(12_000, ago(1))])
    expect(one.status).toBe('watch')
    expect(one.headline).toBe('1 of 3 over budget')
    expect(one.detail).toBe('Food is over its limit.')

    const two = run(three, [spend(12_000, ago(1)), spend(15_000, ago(1), { category: 'Shopping' })])
    expect(two.status).toBe('concern')
    expect(two.headline).toBe('2 of 3 over budget')
    expect(two.detail).toBe('Shopping and Food are over their limit.') // most used first

    const half = run([budget('Food', 10_000), budget('Transport', 10_000)], [spend(12_000, ago(1))])
    expect(half.status).toBe('concern') // 1 of 2
  })
})

describe('savingsProgress', () => {
  const goal = (over: Partial<SavingsGoal> = {}): SavingsGoal => ({
    id: 'g1',
    name: 'Laptop',
    targetAmount: 100_000,
    createdAt: '2026-12-01T00:00:00.000Z',
    ...over,
  })
  let n = 0
  const put = (amount: number, date: string, goalId = 'g1'): SavingsContribution => ({
    id: `sc${++n}`,
    goalId,
    amount,
    date,
    createdAt: '2026-12-01T00:00:00.000Z',
  })
  const run = (goals: SavingsGoal[], contributions: SavingsContribution[]) => savingsProgress(input({ contributions }, { goals }))

  it('has nothing to judge without goals', () => {
    expect(run([], []).status).toBe('unknown')
  })

  it('shows progress but cannot judge pace without a target date', () => {
    const r = run([goal()], [put(25_000, ago(1))])
    expect(r.headline).toBe('25% saved so far')
    expect(r.status).toBe('unknown')
  })

  it('is good when the pace reaches the target date', () => {
    // 7,000 saved over 7 days: 93,000 left at 1,000 a day is 93 days. The target date is in 100.
    const r = run([goal({ targetDate: addDays(TODAY, 100) })], [put(7_000, ago(6))])
    expect(r.status).toBe('good')
    expect(r.headline).toBe('7% saved so far')
  })

  it('is a concern when the only goal is behind', () => {
    const r = run([goal({ targetDate: addDays(TODAY, 30) })], [put(7_000, ago(6))]) // needs 93 days, has 30
    expect(r.status).toBe('concern')
    expect(r.detail).toBe('Laptop is behind pace for its target date.')
  })

  it('is a watch when one goal is behind and another is fine', () => {
    const goals = [goal({ targetDate: addDays(TODAY, 30) }), goal({ id: 'g2', name: 'Trip', targetDate: addDays(TODAY, 100) })]
    const r = run(goals, [put(7_000, ago(6)), put(7_000, ago(6), 'g2')])
    expect(r.status).toBe('watch')
    expect(r.headline).toBe('7% saved so far') // 14,000 of 200,000
    expect(r.detail).toBe('Laptop is behind pace for its target date.')
  })

  it('counts a finished goal as fine', () => {
    const r = run([goal()], [put(100_000, ago(1))])
    expect(r.status).toBe('good')
    expect(r.headline).toBe('100% saved so far')
  })
})

describe('commitmentCoverage', () => {
  const run = (overrides: Partial<BudgetState>) => commitmentCoverage(input(overrides))
  const due = formatShortDate('2027-01-09')
  const save = (amount: number): SavingsContribution => ({ id: 'sc', goalId: 'g1', amount, date: ago(1), createdAt: '2026-12-01T00:00:00.000Z' })

  it('is fine with no bills left to pay, including paid, skipped and later ones', () => {
    expect(run({}).headline).toBe('No bills due this cycle')
    const out = [commitment({ amount: 100_000, status: 'paid' }), commitment({ amount: 100_000, dueDate: '2027-02-01' })]
    expect(run({ commitments: out }).status).toBe('good')
  })

  it('is good when you have at least one and a half times what the bills need', () => {
    const r = run({ commitments: [commitment({ amount: 100_000 })] }) // RM2,500 against RM1,000
    expect(r.status).toBe('good')
    expect(r.headline).toBe('Bills covered')
    expect(r.detail).toBe(`You have RM2,500.00 for RM1,000.00 of bills due by ${due}.`)
  })

  it('treats exactly 1.5 times as good and a sen below as little to spare', () => {
    const bills = [commitment({ amount: 100_000 })]
    expect(run({ commitments: bills, contributions: [save(100_000)] }).status).toBe('good') // 150,000 funds
    expect(run({ commitments: bills, contributions: [save(100_001)] }).status).toBe('watch') // 149,999
  })

  it('watches when covered with little to spare', () => {
    const r = run({ commitments: [commitment({ amount: 200_000 })] }) // 250,000 against 200,000
    expect(r.status).toBe('watch')
    expect(r.headline).toBe('Covered, with little to spare')
  })

  it('is a concern when the bills are more than you have', () => {
    const r = run({ commitments: [commitment({ amount: 300_000 })] })
    expect(r.status).toBe('concern')
    expect(r.headline).toBe('Short by RM500.00')
    expect(r.detail).toBe(`Bills due by ${due} come to RM3,000.00, and you have RM2,500.00 available for them after goals and holds.`)
  })

  it('does not count money held for a wishlist item as available for bills', () => {
    const r = run({ commitments: [commitment({ amount: 100_000 })], wishlistHolds: [hold({ amount: 200_000 })] })
    expect(r.status).toBe('concern') // 50,000 left against 100,000 of bills
    expect(r.headline).toBe('Short by RM500.00')
  })

  it('mentions an overdue bill, and flags it even when covered', () => {
    const r = run({ commitments: [commitment({ amount: 100_000, dueDate: '2026-12-20' })] })
    expect(r.status).toBe('watch')
    expect(r.headline).toBe('Covered, but a bill is overdue')
    expect(r.detail).toContain('1 bill is overdue.')
  })
})

describe('projectedCashPosition', () => {
  // A rising week (RM10, 15 ... 40). With RM2,325 available the three estimates end at
  // RM1,825.00 (rolling), RM1,725.00 (weighted) and RM475.00 (trend).
  const rising = Array.from({ length: 7 }, (_, i) => spend(1_000 + 500 * i, ago(7 - i)))
  const run = (overrides: Partial<BudgetState>) => projectedCashPosition(input({ transactions: rising, ...overrides }))

  it('has no forecast without history', () => {
    const r = projectedCashPosition(input())
    expect(r.status).toBe('unknown')
    expect(r.headline).toBe('No forecast yet')
  })

  it('is good when every estimate leaves money', () => {
    const r = run({})
    expect(r.status).toBe('good')
    expect(r.headline).toBe('About RM475.00 to RM1,825.00 left')
    expect(r.detail).toBe('Every estimate ends the cycle with money to spare.')
  })

  it('gives one figure when the estimates agree', () => {
    const flat = Array.from({ length: 3 }, (_, i) => spend(1_000, ago(i + 1)))
    const r = projectedCashPosition(input({ transactions: flat })) // 247,000 less 20 days of 1,000
    expect(r.headline).toBe('About RM2,270.00 left')
  })

  it('watches when only some estimates run out', () => {
    // A RM1,000 hold leaves RM1,325 available: rolling ends RM825 up, weighted RM725 up, trend RM525 short.
    const r = run({ wishlistHolds: [hold({ amount: 100_000 })] })
    expect(r.status).toBe('watch')
    expect(r.headline).toBe('Between RM525.00 short and RM825.00 left')
    // The trend's running total first passes 132,500 on its 17th day.
    expect(r.detail).toBe(`Some estimates run out of money before the cycle ends. Money runs out around ${formatShortDate(addDays(TODAY, 16))} at the earliest.`)
  })

  it('is a concern when every estimate runs out', () => {
    // A RM2,000 hold leaves RM325: the trend passes it on its 6th day, before the other two.
    const r = run({ wishlistHolds: [hold({ amount: 200_000 })] })
    expect(r.status).toBe('concern')
    expect(r.headline).toBe('About RM175.00 to RM1,525.00 short')
    expect(r.detail).toBe(`Every estimate runs out of money before the cycle ends. Money runs out around ${formatShortDate(addDays(TODAY, 5))} at the earliest.`)
  })
})

describe('healthIndicators', () => {
  it('returns the five measures in a fixed order, with no combined score', () => {
    const result = healthIndicators(input())
    expect(result.map((i) => i.id)).toEqual(['consistency', 'budgets', 'savings', 'coverage', 'projection'])
    expect(result.map((i) => i.status)).toEqual(['unknown', 'unknown', 'unknown', 'good', 'unknown'])
    expect(Object.keys(result[0]).sort()).toEqual(['detail', 'headline', 'id', 'link', 'status', 'title'])
  })

  it('counts only watch and concern as needing attention', () => {
    const make = (status: 'good' | 'watch' | 'concern' | 'unknown') => ({ ...healthIndicators(input())[0], status })
    expect(attentionCount([make('good'), make('unknown')])).toBe(0)
    expect(attentionCount([make('watch'), make('concern'), make('good'), make('unknown')])).toBe(2)
  })
})
__W6C_END__

mkdir -p docs
cat >> docs/financial-rules.md <<'__W6C_END__'

## Financial health indicators

- Five separate measures, each with a status of good, watch, concern or unknown. There is deliberately no combined score: one number would hide which part needs attention, and the weights would be a guess.
- Unknown means too early to judge. It is never counted as a problem.
- Spending consistency: the spread of daily spending (standard deviation) over the last 14 full days, at least 7 days of history needed. Steady if the spread is no more than the average day, otherwise uneven. It never goes above "watch". Bill payments are left out.
- Budget adherence: this cycle's budgets only. Good if none has reached 80% of its limit, watch if some are at 80% or more or a minority are over, concern if half or more are over.
- Savings progress: percent saved across all goals (savings beyond a goal's target are not counted). Goals are judged on pace only once there is a week of saving and a target date. Watch if some judged goals are behind, concern if all of them are.
- Bill coverage: balance less holds and goal savings, compared with the bills still due by the end of the cycle. Good at 1.5 times the bills or more, watch from 1 to under 1.5, concern below 1. An overdue bill makes an otherwise good result a watch.
- Projected cash position: the three forecast methods. Good if all end the cycle with money, watch if some run out, concern if all do.
__W6C_END__
echo "appended health rules to docs/financial-rules.md"