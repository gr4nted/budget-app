#!/bin/bash
# Week 6 Part 1: forecasting methods and the Forecast screen.
# Run from the budget-app project root: bash apply-week6-part1.sh
set -e
test -f package.json || { echo "Run this from the budget-app folder (no package.json here)."; exit 1; }

mkdir -p "src/app"
cat > "src/app/router.tsx" <<'__W6A_END__'
import { Navigate, Route, Routes } from 'react-router'
import AppShell from '../components/layout/AppShell'
import BudgetsPage from '../features/budgets/BudgetsPage'
import CommitmentsPage from '../features/commitments/CommitmentsPage'
import CyclePage from '../features/cycle/CyclePage'
import DashboardPage from '../features/dashboard/DashboardPage'
import ForecastPage from '../features/forecast/ForecastPage'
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
        <Route path="forecast" element={<ForecastPage />} />
        <Route path="insights" element={<InsightsPage />} />
        <Route path="think" element={<SimulatorPage />} />
        <Route path="settings" element={<SettingsPage />} />
        <Route path="*" element={<Navigate to="/" replace />} />
      </Route>
    </Routes>
  )
}
__W6A_END__

mkdir -p "src/engine"
cat > "src/engine/forecastMethods.ts" <<'__W6A_END__'
import type { BudgetSnapshot, LocalDate, Sen, Transaction } from '../types'
import { addDays, daysBetween } from '../utils/dates'
import { isDiscretionary, spendEffect, sum } from './transactionMath'

export type ForecastMethodId = 'rolling' | 'weighted' | 'trend'

export interface MethodForecast {
  id: ForecastMethodId
  label: string
  /** One line on how it works, for the screen. */
  description: string
  /** Expected discretionary spending for a typical day from here on. */
  dailyEstimate: Sen
  /** Expected spending from now until the end of the cycle. */
  projectedRemainingSpend: Sen
  /** Available money at the end of the cycle if spending follows this method. */
  projectedEndAvailable: Sen
  onTrack: boolean
  /** The first day the money runs out, or null if it lasts to the end of the cycle. */
  runsOutOn: LocalDate | null
}

export type SpendingTrend = 'rising' | 'falling' | 'steady'

export interface ForecastSet {
  /** Whole days between the first transaction and today. */
  historyDays: number
  /** Empty when there is no history to learn from. */
  methods: MethodForecast[]
  /** Needs at least MIN_TREND_DAYS of history, otherwise null. */
  trend: SpendingTrend | null
  /** How much the daily spending is changing each week, in sen (negative when falling). */
  trendPerWeek: Sen | null
}

export const ROLLING_WINDOW = 7
export const TREND_WINDOW = 14
export const MIN_TREND_DAYS = 7
/** A weekly change smaller than this share of the average day is called steady. */
const TREND_THRESHOLD = 0.25

/**
 * Discretionary spending on each of the `windowDays` full days before today, oldest first.
 * Days with no spending count as 0. Bill payments are left out and refunds are netted off.
 */
export function dailySpendingSeries(
  transactions: Transaction[],
  todayLocal: LocalDate,
  windowDays: number,
): Sen[] {
  const dates = Array.from({ length: windowDays }, (_, i) => addDays(todayLocal, -(windowDays - i)))
  const totals = new Map(dates.map((d) => [d, 0]))
  for (const t of transactions) {
    if (!isDiscretionary(t) || !totals.has(t.date)) continue
    totals.set(t.date, totals.get(t.date)! + spendEffect(t))
  }
  return dates.map((d) => totals.get(d)!)
}

/** The plain average, rounded down to a whole sen. */
export function rollingAverage(series: Sen[]): Sen {
  return series.length === 0 ? 0 : Math.floor(sum(series) / series.length)
}

/** Recent days count more: the newest day has weight n, the oldest has weight 1. */
export function weightedMovingAverage(series: Sen[]): Sen {
  if (series.length === 0) return 0
  const weighted = series.reduce((total, value, i) => total + value * (i + 1), 0)
  const weights = (series.length * (series.length + 1)) / 2
  return Math.floor(weighted / weights)
}

/** Least-squares line through the series, with x = 0 for the oldest day. Null below 2 points. */
export function linearTrend(series: Sen[]): { slope: number; intercept: number } | null {
  const n = series.length
  if (n < 2) return null
  const sumX = (n * (n - 1)) / 2
  const sumXX = ((n - 1) * n * (2 * n - 1)) / 6
  const sumY = sum(series)
  const sumXY = series.reduce((total, y, x) => total + x * y, 0)
  const slope = (n * sumXY - sumX * sumY) / (n * sumXX - sumX * sumX)
  return { slope, intercept: (sumY - slope * sumX) / n }
}

/** Turns a per-day expectation into the cycle-end picture. `expected(k)`: k = 0 is today. */
function project(
  snapshot: BudgetSnapshot,
  todayLocal: LocalDate,
  expected: (k: number) => number,
): Pick<MethodForecast, 'projectedRemainingSpend' | 'projectedEndAvailable' | 'onTrack' | 'runsOutOn'> {
  // Today is partly spent already, so only the unspent part of a typical day is still to come.
  const perDay: Sen[] = []
  for (let k = 0; k < snapshot.remainingDays; k++) {
    const expectedSpend = Math.max(0, Math.round(expected(k)))
    perDay.push(k === 0 ? Math.max(0, expectedSpend - snapshot.spentToday) : expectedSpend)
  }

  let cumulative = 0
  let runsOutOn: LocalDate | null = null
  for (let k = 0; k < perDay.length; k++) {
    cumulative += perDay[k]
    if (runsOutOn === null && cumulative > snapshot.availableBalance) runsOutOn = addDays(todayLocal, k)
  }
  const projectedEndAvailable = snapshot.availableBalance - cumulative
  return {
    projectedRemainingSpend: cumulative,
    projectedEndAvailable,
    onTrack: projectedEndAvailable >= 0,
    runsOutOn,
  }
}

/**
 * Three ways of guessing the rest of the cycle, so the answer is a range rather than one number.
 * Pure: the caller passes the snapshot and today's date.
 */
export function projectForecasts(
  transactions: Transaction[],
  snapshot: BudgetSnapshot,
  todayLocal: LocalDate,
): ForecastSet {
  const earliest = transactions.reduce<LocalDate | null>(
    (min, t) => (min === null || t.date < min ? t.date : min),
    null,
  )
  const historyDays = earliest === null ? 0 : Math.max(0, daysBetween(earliest, todayLocal))
  if (historyDays === 0) return { historyDays, methods: [], trend: null, trendPerWeek: null }

  const methods: MethodForecast[] = []

  // A new user with 3 days of history is averaged over 3 days, not padded with zeros.
  const recent = dailySpendingSeries(transactions, todayLocal, Math.min(ROLLING_WINDOW, historyDays))
  const rolling = rollingAverage(recent)
  methods.push({
    id: 'rolling',
    label: 'Rolling average',
    description: 'Your typical day over the last week.',
    dailyEstimate: rolling,
    ...project(snapshot, todayLocal, () => rolling),
  })

  const weighted = weightedMovingAverage(recent)
  methods.push({
    id: 'weighted',
    label: 'Weighted average',
    description: 'Like the average, but recent days count more.',
    dailyEstimate: weighted,
    ...project(snapshot, todayLocal, () => weighted),
  })

  let trend: SpendingTrend | null = null
  let trendPerWeek: Sen | null = null
  if (historyDays >= MIN_TREND_DAYS) {
    const window = dailySpendingSeries(transactions, todayLocal, Math.min(TREND_WINDOW, historyDays))
    const line = linearTrend(window)!
    const n = window.length
    const weekly = line.slope * 7
    const mean = sum(window) / n
    trendPerWeek = Math.round(weekly)
    trend = mean > 0 && Math.abs(weekly) >= mean * TREND_THRESHOLD ? (weekly > 0 ? 'rising' : 'falling') : 'steady'
    // Today sits at x = n, the day after the newest day in the window.
    const at = (k: number) => line.intercept + line.slope * (n + k)
    methods.push({
      id: 'trend',
      label: 'Linear trend',
      description: 'Follows whether your daily spending is rising or falling.',
      dailyEstimate: Math.max(0, Math.round(at(0))),
      ...project(snapshot, todayLocal, at),
    })
  }

  return { historyDays, methods, trend, trendPerWeek }
}
__W6A_END__

mkdir -p "src/features/dashboard"
cat > "src/features/dashboard/DashboardPage.tsx" <<'__W6A_END__'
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
__W6A_END__

mkdir -p "src/features/forecast"
cat > "src/features/forecast/ForecastPage.tsx" <<'__W6A_END__'
import { useMemo } from "react";
import { Card } from "../../components/shared/ui";
import {
  projectForecasts,
  type MethodForecast,
  type SpendingTrend,
} from "../../engine/forecastMethods";
import { useBudgetStore } from "../../stores/useBudgetStore";
import { formatShortDate } from "../../utils/dates";
import { formatMYR } from "../../utils/money";

function trendSentence(trend: SpendingTrend, perWeek: number): string {
  if (trend === "steady") return "Your daily spending has been steady lately.";
  return `Your daily spending is ${trend === "rising" ? "rising" : "falling"} by about ${formatMYR(Math.abs(perWeek))} a week.`;
}

function MethodCard({ m }: { m: MethodForecast }) {
  const short = m.projectedEndAvailable < 0;
  return (
    <Card>
      <div className="flex items-start justify-between gap-3">
        <div>
          <h2 className="font-bold">{m.label}</h2>
          <p className="text-sm text-ink/60">{m.description}</p>
        </div>
        <span
          className={`shrink-0 rounded-full px-3 py-1 text-sm font-medium ${
            m.onTrack ? "bg-mantis/30 text-forest" : "bg-alert/10 text-alert"
          }`}
        >
          {m.onTrack ? "On track" : "Short"}
        </span>
      </div>
      <p className="mt-3 text-sm text-ink/60">
        About {formatMYR(m.dailyEstimate)} a day
      </p>
      <p className={`text-2xl font-bold ${short ? "text-alert" : ""}`}>
        {short
          ? `Short by ${formatMYR(-m.projectedEndAvailable)}`
          : formatMYR(m.projectedEndAvailable)}
      </p>
      <p className="text-sm text-ink/60">
        {short ? "by the end of the cycle" : "left at the end of the cycle"}
        {m.runsOutOn
          ? ` · runs out around ${formatShortDate(m.runsOutOn)}`
          : ""}
      </p>
    </Card>
  );
}

export default function ForecastPage() {
  const state = useBudgetStore((s) => s.state);
  const snapshot = useBudgetStore((s) => s.snapshot);
  const todayLocal = useBudgetStore((s) => s.todayLocal);

  const set = useMemo(
    () =>
      state && snapshot
        ? projectForecasts(state.transactions, snapshot, todayLocal)
        : null,
    [state, snapshot, todayLocal],
  );

  if (!state || !snapshot || !set) return null;

  const ends = set.methods.map((m) => m.projectedEndAvailable);
  const low = Math.min(...ends);
  const high = Math.max(...ends);

  return (
    <section className="space-y-5">
      <div>
        <h1 className="text-3xl font-bold">Forecast</h1>
        <p className="text-ink/60">
          Where you could end up by {formatShortDate(state.payCycle.endDate)}
        </p>
      </div>

      {set.methods.length === 0 ? (
        <Card>
          <p className="font-medium">Not enough history yet.</p>
          <p className="mt-1 text-ink/60">
            Forecasts start once you have spending from at least one earlier
            day. Log a few days and come back.
          </p>
        </Card>
      ) : (
        <>
          <Card className="!bg-ink text-paper">
            <p className="text-sm text-paper/70">Likely end of cycle</p>
            <p
              className={`mt-1 text-3xl font-bold ${low < 0 ? "text-paper" : "text-lime"}`}
            >
              {low === high
                ? formatMYR(low)
                : `${formatMYR(low)} to ${formatMYR(high)}`}
            </p>
            <p className="mt-1 text-sm text-paper/70">
              Available money left, across {set.methods.length} ways of
              estimating. Based on {set.historyDays} day
              {set.historyDays === 1 ? "" : "s"} of history.
            </p>
          </Card>

          {set.trend && set.trendPerWeek !== null && (
            <p className="px-1 text-ink/80">
              {trendSentence(set.trend, set.trendPerWeek)}
            </p>
          )}

          <div className="space-y-3">
            {set.methods.map((m) => (
              <MethodCard key={m.id} m={m} />
            ))}
          </div>

          <p className="px-1 text-sm text-ink/60">
            Estimates use whole days before today and leave out bill payments,
            which are already set aside. They are guides, not promises. A big
            purchase or an unusual week will change them.
          </p>
        </>
      )}
    </section>
  );
}
__W6A_END__

mkdir -p "src/features/settings"
cat > "src/features/settings/SettingsPage.tsx" <<'__W6A_END__'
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
__W6A_END__

mkdir -p "tests/unit"
cat > "tests/unit/forecastMethods.test.ts" <<'__W6A_END__'
import { describe, expect, it } from 'vitest'
import { calculateSnapshot } from '../../src/engine/calculateSnapshot'
import { calculateForecast } from '../../src/engine/forecasting'
import {
  dailySpendingSeries,
  linearTrend,
  projectForecasts,
  rollingAverage,
  weightedMovingAverage,
} from '../../src/engine/forecastMethods'
import type { Transaction } from '../../src/types'
import { addDays } from '../../src/utils/dates'
import { makeState, NOW, tx, TODAY } from './helpers'

const spend = (amount: number, daysAgo: number, over: Partial<Transaction> = {}) =>
  tx({ type: 'expense', amount, date: addDays(TODAY, -daysAgo), ...over })

function setup(transactions: Transaction[]) {
  const state = makeState({ transactions })
  const snapshot = calculateSnapshot(state, TODAY, NOW)
  return { state, snapshot, set: projectForecasts(transactions, snapshot, TODAY) }
}
const method = (set: ReturnType<typeof projectForecasts>, id: string) => set.methods.find((m) => m.id === id)!

describe('dailySpendingSeries', () => {
  it('runs oldest to newest, fills quiet days with 0, and leaves today out', () => {
    const series = dailySpendingSeries(
      [spend(500, 3), spend(200, 1), spend(999, 0), spend(777, 4)],
      TODAY,
      3,
    )
    expect(series).toEqual([500, 0, 200]) // 3, 2 and 1 days ago; today and 4 days ago excluded
  })

  it('adds up several purchases in a day, ignores bill payments and nets refunds', () => {
    const series = dailySpendingSeries(
      [
        spend(300, 1),
        spend(200, 1),
        spend(50_000, 1, { commitmentId: 'cm-1' }),
        tx({ type: 'refund', amount: 100, date: addDays(TODAY, -2) }),
        spend(400, 2),
      ],
      TODAY,
      2,
    )
    expect(series).toEqual([300, 500])
  })
})

describe('rollingAverage', () => {
  it("matches the roadmap's example: RM260 over 7 days is RM37.14 a day, RM557.10 over 15 days", () => {
    const week = [2_000, 3_500, 4_000, 2_500, 6_000, 3_000, 5_000]
    expect(rollingAverage(week)).toBe(3_714)
    expect(rollingAverage(week) * 15).toBe(55_710)
  })
  it('is 0 for no data and rounds down to whole sen', () => {
    expect(rollingAverage([])).toBe(0)
    expect(rollingAverage([1, 2])).toBe(1)
  })
})

describe('weightedMovingAverage', () => {
  it('gives the newest day the most weight', () => {
    // (1000x1 + 2000x2 + 3000x3) / (1+2+3) = 14,000 / 6 = 2,333.3
    expect(weightedMovingAverage([1_000, 2_000, 3_000])).toBe(2_333)
    expect(weightedMovingAverage([3_000, 2_000, 1_000])).toBe(1_666) // 10,000 / 6
  })
  it('equals the plain average when every day is the same', () => {
    expect(weightedMovingAverage([700, 700, 700, 700])).toBe(700)
  })
  it('is 0 for no data', () => {
    expect(weightedMovingAverage([])).toBe(0)
  })
})

describe('linearTrend', () => {
  it('finds an exact line', () => {
    const line = linearTrend([1_000, 1_500, 2_000, 2_500, 3_000, 3_500, 4_000])!
    expect(line.slope).toBeCloseTo(500)
    expect(line.intercept).toBeCloseTo(1_000)
  })
  it('has no slope for flat data, and nothing to fit below 2 points', () => {
    expect(linearTrend([900, 900, 900, 900])!.slope).toBeCloseTo(0)
    expect(linearTrend([900])).toBeNull()
    expect(linearTrend([])).toBeNull()
  })
})

describe('projectForecasts', () => {
  it('has nothing to say without history, including a first transaction made today', () => {
    expect(setup([]).set.methods).toEqual([])
    expect(setup([spend(5_000, 0)]).set.methods).toEqual([])
  })

  it('uses only the short methods with under a week of history', () => {
    const { set } = setup([spend(1_000, 3), spend(2_000, 2), spend(3_000, 1)])
    expect(set.methods.map((m) => m.id)).toEqual(['rolling', 'weighted'])
    expect(set.trend).toBeNull()
    expect(method(set, 'rolling').dailyEstimate).toBe(2_000) // averaged over 3 days, not padded to 7
  })

  it('adds the trend from 7 days of history, not 6', () => {
    const days = (n: number) => Array.from({ length: n }, (_, i) => spend(1_000, i + 1))
    expect(setup(days(6)).set.methods.map((m) => m.id)).toEqual(['rolling', 'weighted'])
    expect(setup(days(7)).set.methods.map((m) => m.id)).toEqual(['rolling', 'weighted', 'trend'])
  })

  describe('a week of steadily rising spending (RM10, 15, 20 ... 40)', () => {
    // 20 days remain and RM2,325 is available (RM2,500 less the RM175 already spent).
    const rising = Array.from({ length: 7 }, (_, i) => spend(1_000 + 500 * i, 7 - i))
    const { set } = setup(rising)

    it('projects with the plain average of RM25 a day', () => {
      const m = method(set, 'rolling')
      expect(m.dailyEstimate).toBe(2_500)
      expect(m.projectedRemainingSpend).toBe(50_000) // 2,500 x 20 days
      expect(m.projectedEndAvailable).toBe(182_500) // 232,500 - 50,000
      expect(m.onTrack).toBe(true)
      expect(m.runsOutOn).toBeNull()
    })

    it('projects higher with the weighted average, because recent days were higher', () => {
      // (1000 + 3000 + 6000 + 10000 + 15000 + 21000 + 28000) / 28 = 3,000
      const m = method(set, 'weighted')
      expect(m.dailyEstimate).toBe(3_000)
      expect(m.projectedRemainingSpend).toBe(60_000)
      expect(m.projectedEndAvailable).toBe(172_500)
    })

    it('projects highest with the trend, which keeps climbing RM5 a day', () => {
      // Today is expected at 1,000 + 500 x 7 = 4,500 and each day adds 500:
      // 20 days of 4,500 + 500k for k = 0 to 19 is 90,000 + 500 x 190 = 185,000.
      const m = method(set, 'trend')
      expect(m.dailyEstimate).toBe(4_500)
      expect(m.projectedRemainingSpend).toBe(185_000)
      expect(m.projectedEndAvailable).toBe(47_500)
      expect(set.trend).toBe('rising')
      expect(set.trendPerWeek).toBe(3_500)
    })
  })

  it('says when the money runs out, on the first day the total passes what is available', () => {
    const rising = Array.from({ length: 7 }, (_, i) => spend(1_000 + 500 * i, 7 - i))
    const state = makeState({ transactions: rising })
    const snapshot = { ...calculateSnapshot(state, TODAY, NOW), availableBalance: 20_000 }
    const set = projectForecasts(rising, snapshot, TODAY)
    // Trend: 4,500 + 5,000 + 5,500 = 15,000 after 3 days, and 6,000 more makes 21,000 on day 4 (k = 3).
    expect(method(set, 'trend').runsOutOn).toBe(addDays(TODAY, 3))
    // Rolling: 2,500 a day reaches exactly 20,000 after 8 days, so it only passes it on the 9th (k = 8).
    expect(method(set, 'rolling').runsOutOn).toBe(addDays(TODAY, 8))
    expect(method(set, 'rolling').onTrack).toBe(false)
  })

  it('never predicts negative spending when the trend is falling', () => {
    const falling = [3_000, 2_500, 2_000, 1_500, 1_000, 500].map((amount, i) => spend(amount, 7 - i)) // yesterday 0
    const { set } = setup(falling)
    const m = method(set, 'trend')
    expect(set.trend).toBe('falling')
    expect(m.dailyEstimate).toBe(0) // the line has dropped below zero by today
    expect(m.projectedRemainingSpend).toBe(0)
  })

  it('calls a flat week steady', () => {
    const flat = Array.from({ length: 7 }, (_, i) => spend(2_000, i + 1))
    const { set } = setup(flat)
    expect(set.trend).toBe('steady')
    expect(set.trendPerWeek).toBe(0)
  })

  it('only counts what is left of today against a typical day', () => {
    const flat = Array.from({ length: 7 }, (_, i) => spend(2_500, i + 1))
    const { snapshot, set } = setup([...flat, spend(1_000, 0)])
    expect(snapshot.spentToday).toBe(1_000)
    // Today has RM15 still to come, then 19 more days at RM25.
    expect(method(set, 'rolling').projectedRemainingSpend).toBe(1_500 + 19 * 2_500)
    // Spending more than a typical day already leaves nothing more expected today.
    const over = setup([...flat, spend(9_000, 0)])
    expect(method(over.set, 'rolling').projectedRemainingSpend).toBe(19 * 2_500)
  })

  it('agrees with the forecast already on the dashboard, to the sen', () => {
    const amounts = [1_200, 800, 3_000, 0, 2_500, 4_100, 900, 1_750, 2_200]
    const history = amounts.map((a, i) => spend(a, 9 - i)).filter((t) => t.amount > 0)
    const { state, snapshot, set } = setup([...history, spend(3_000, 0)])
    const existing = calculateForecast(state.transactions, snapshot, TODAY)
    const rolling = method(set, 'rolling')
    expect(rolling.dailyEstimate).toBe(existing.avgDaily7)
    expect(rolling.projectedRemainingSpend).toBe(existing.projectedRemainingSpend)
    expect(rolling.projectedEndAvailable).toBe(existing.projectedEndAvailable)
    expect(rolling.onTrack).toBe(existing.onTrack)
  })

  it('handles the last day of the cycle', () => {
    const flat = Array.from({ length: 7 }, (_, i) => spend(2_000, i + 1))
    const state = makeState({ transactions: flat, payCycle: { id: 'c1', startDate: '2026-12-10', endDate: TODAY, income: 0 } })
    const snapshot = calculateSnapshot(state, TODAY, NOW)
    expect(snapshot.remainingDays).toBe(1)
    expect(method(projectForecasts(flat, snapshot, TODAY), 'rolling').projectedRemainingSpend).toBe(2_000)
  })
})
__W6A_END__

mkdir -p docs
cat >> docs/financial-rules.md <<'__W6A_END__'

## Forecasting methods

- Three estimates of your typical day, each projected over the days left in the cycle. They show a range, not one answer.
- Rolling average: the plain average of up to the last 7 full days. It matches the "End of cycle" figure that was already on Home.
- Weighted average: the same window, but newer days count more (the newest day has the most weight).
- Linear trend: a straight line through up to the last 14 days, extended forward. It needs at least 7 days of history, and spending never goes below zero.
- History is the number of days between your first transaction and today. With none, no forecast is shown.
- Today is left out of the history. For today itself, only what is still to come counts: a typical day minus what you have already spent, never below zero.
- Bill payments are left out of daily spending because upcoming bills are already set aside. Refunds are netted off.
- Each estimate says whether you end the cycle with money left, and the first day your available money would run out.
- The trend note says rising or falling when the weekly change is at least 25% of the average day; otherwise it says steady.
__W6A_END__
echo "appended forecast rules to docs/financial-rules.md"