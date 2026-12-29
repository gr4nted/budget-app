#!/bin/bash
# Week 6 Part 2: analytics charts (daily, category, weekly, monthly, cycle comparison, savings).
# Run from the budget-app project root: bash apply-week6-part2.sh
# This needs one new package, so run this first:   npm install recharts
set -e
test -f package.json || { echo "Run this from the budget-app folder (no package.json here)."; exit 1; }

mkdir -p "src/app"
cat > "src/app/router.tsx" <<'__W6B_END__'
import { lazy, Suspense } from 'react'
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
        <Route path="forecast" element={<ForecastPage />} />
        <Route path="insights" element={<InsightsPage />} />
        <Route path="think" element={<SimulatorPage />} />
        <Route path="settings" element={<SettingsPage />} />
        <Route path="*" element={<Navigate to="/" replace />} />
      </Route>
    </Routes>
  )
}
__W6B_END__

mkdir -p "src/engine"
cat > "src/engine/analytics.ts" <<'__W6B_END__'
import type { LocalDate, PayCycle, Sen, Transaction } from '../types'
import { addDays, addMonths, daysBetween, startOfMonth, startOfWeek } from '../utils/dates'
import type { CategorySpend } from './categoryBreakdown'
import { isDiscretionary, spendEffect } from './transactionMath'

/**
 * Everything on the analytics screen comes from here. Spending is net of refunds. Bill payments
 * are left out unless the caller asks for them, which matches the forecast and the insights.
 * Transactions dated after `todayLocal` are never counted.
 */

function countsAsSpending(tx: Transaction, includeBills: boolean): boolean {
  return includeBills || isDiscretionary(tx)
}

export interface DayPoint {
  date: LocalDate
  spent: Sen
  income: Sen
}

/** One point per day from `from` to `to` inclusive, quiet days filled with 0. */
export function dailyPoints(
  transactions: Transaction[],
  from: LocalDate,
  to: LocalDate,
  includeBills: boolean,
): DayPoint[] {
  if (to < from) return []
  const spent = new Map<LocalDate, Sen>()
  const income = new Map<LocalDate, Sen>()
  for (const t of transactions) {
    if (t.date < from || t.date > to) continue
    if (t.type === 'income') income.set(t.date, (income.get(t.date) ?? 0) + t.amount)
    else if (countsAsSpending(t, includeBills)) spent.set(t.date, (spent.get(t.date) ?? 0) + spendEffect(t))
  }
  const days = daysBetween(from, to) + 1
  return Array.from({ length: days }, (_, i) => {
    const date = addDays(from, i)
    return { date, spent: spent.get(date) ?? 0, income: income.get(date) ?? 0 }
  })
}

export interface RangeSummary {
  totalSpent: Sen
  totalIncome: Sen
  days: number
  averagePerDay: Sen
  biggestDay: { date: LocalDate; amount: Sen } | null
}

export function summariseRange(points: DayPoint[]): RangeSummary {
  const totalSpent = points.reduce((n, p) => n + p.spent, 0)
  const totalIncome = points.reduce((n, p) => n + p.income, 0)
  let biggest: DayPoint | null = null
  for (const p of points) if (p.spent > 0 && (biggest === null || p.spent > biggest.spent)) biggest = p
  return {
    totalSpent,
    totalIncome,
    days: points.length,
    averagePerDay: points.length === 0 ? 0 : Math.floor(totalSpent / points.length),
    biggestDay: biggest ? { date: biggest.date, amount: biggest.spent } : null,
  }
}

export interface Bucket {
  start: LocalDate
  end: LocalDate
  spent: Sen
  income: Sen
  /** The bucket runs past today, so its total is still growing. */
  partial: boolean
}

function bucketFor(
  transactions: Transaction[],
  start: LocalDate,
  end: LocalDate,
  todayLocal: LocalDate,
  includeBills: boolean,
): Bucket {
  const points = dailyPoints(transactions, start, end < todayLocal ? end : todayLocal, includeBills)
  const s = summariseRange(points)
  return { start, end, spent: s.totalSpent, income: s.totalIncome, partial: end > todayLocal }
}

/** The last `weeks` Monday-to-Sunday weeks, oldest first. The last one is this week so far. */
export function weeklyBuckets(
  transactions: Transaction[],
  todayLocal: LocalDate,
  weeks: number,
  includeBills: boolean,
): Bucket[] {
  const thisMonday = startOfWeek(todayLocal)
  return Array.from({ length: weeks }, (_, i) => {
    const start = addDays(thisMonday, -7 * (weeks - 1 - i))
    return bucketFor(transactions, start, addDays(start, 6), todayLocal, includeBills)
  })
}

/** The last `months` calendar months, oldest first. The last one is this month so far. */
export function monthlyBuckets(
  transactions: Transaction[],
  todayLocal: LocalDate,
  months: number,
  includeBills: boolean,
): Bucket[] {
  const thisMonth = startOfMonth(todayLocal)
  return Array.from({ length: months }, (_, i) => {
    const start = addMonths(thisMonth, -(months - 1 - i))
    return bucketFor(transactions, start, addDays(addMonths(start, 1), -1), todayLocal, includeBills)
  })
}

/** Spending per category between two dates inclusive, biggest first (ties A to Z). */
export function categoryTotals(
  transactions: Transaction[],
  from: LocalDate,
  to: LocalDate,
  includeBills: boolean,
): CategorySpend[] {
  const totals = new Map<string, Sen>()
  for (const t of transactions) {
    if (t.date < from || t.date > to || t.type === 'income' || !countsAsSpending(t, includeBills)) continue
    totals.set(t.category, (totals.get(t.category) ?? 0) + spendEffect(t))
  }
  return [...totals]
    .map(([category, total]) => ({ category, total }))
    .filter((c) => c.total > 0)
    .sort((a, b) => b.total - a.total || a.category.localeCompare(b.category))
}

/** The most recent cycle that ended before the current one began. */
export function previousCycle(cycles: PayCycle[], current: PayCycle): PayCycle | null {
  const earlier = cycles.filter((c) => c.endDate < current.startDate)
  if (earlier.length === 0) return null
  return earlier.reduce((best, c) => (c.endDate > best.endDate ? c : best))
}

function cumulative(points: DayPoint[]): Sen[] {
  let running = 0
  return points.map((p) => (running += p.spent))
}

export interface CycleDayRow {
  day: number // 1 is the first day of the cycle
  current: Sen | null // null after today
  previous: Sen | null // null after the earlier cycle ended
}

export interface CycleComparison {
  rows: CycleDayRow[]
  dayOfCycle: number
  currentToDate: Sen
  previousToDate: Sen
  previousTotal: Sen
}

/** Running total of spending by day of cycle, this cycle against an earlier one. */
export function compareCycles(
  transactions: Transaction[],
  current: PayCycle,
  previous: PayCycle,
  todayLocal: LocalDate,
  includeBills: boolean,
): CycleComparison {
  const currentLength = daysBetween(current.startDate, current.endDate) + 1
  const previousLength = daysBetween(previous.startDate, previous.endDate) + 1
  const dayOfCycle = Math.min(currentLength, Math.max(0, daysBetween(current.startDate, todayLocal) + 1))

  const cur = cumulative(
    dailyPoints(transactions, current.startDate, addDays(current.startDate, Math.max(0, dayOfCycle - 1)), includeBills),
  ).slice(0, dayOfCycle)
  const prev = cumulative(dailyPoints(transactions, previous.startDate, previous.endDate, includeBills))

  const rows: CycleDayRow[] = Array.from({ length: Math.max(currentLength, previousLength) }, (_, i) => ({
    day: i + 1,
    current: i < cur.length ? cur[i] : null,
    previous: i < prev.length ? prev[i] : null,
  }))
  const previousTotal = prev[prev.length - 1] ?? 0
  return {
    rows,
    dayOfCycle,
    currentToDate: cur[cur.length - 1] ?? 0,
    previousToDate: dayOfCycle === 0 ? 0 : (prev[Math.min(dayOfCycle, prev.length) - 1] ?? 0),
    previousTotal,
  }
}
__W6B_END__

mkdir -p "src/features/analytics"
cat > "src/features/analytics/AnalyticsPage.tsx" <<'__W6B_END__'
import { useMemo, useState } from 'react'
import { Link } from 'react-router'
import {
  Area,
  AreaChart,
  Bar,
  BarChart,
  CartesianGrid,
  Cell,
  LabelList,
  Line,
  LineChart,
  ResponsiveContainer,
  Tooltip,
  XAxis,
  YAxis,
} from 'recharts'
import { Card, ProgressBar } from '../../components/shared/ui'
import {
  categoryTotals,
  compareCycles,
  dailyPoints,
  monthlyBuckets,
  previousCycle,
  summariseRange,
  weeklyBuckets,
} from '../../engine/analytics'
import { calculateGoalProgress } from '../../engine/savings'
import { useBudgetStore } from '../../stores/useBudgetStore'
import { addDays, daysBetween, formatMonthShort, formatMonthYear, formatShortDate } from '../../utils/dates'
import { formatMYR } from '../../utils/money'
import {
  AXIS_TICK,
  ChartCard,
  ChartTooltipBox,
  CONTEXT_COLOR,
  GRID_COLOR,
  INCOME_COLOR,
  Legend,
  SPEND_COLOR,
  axisMYR,
} from './chartParts'

const RANGES = [
  { id: 'cycle', label: 'This cycle' },
  { id: '7', label: '7 days' },
  { id: '30', label: '30 days' },
  { id: '90', label: '90 days' },
] as const
type RangeId = (typeof RANGES)[number]['id']

const MIN_CYCLE_DAYS = 7
const WEEKS = 8
const MONTHS = 6
const CHART_HEIGHT = 200
const MARGIN = { top: 8, right: 8, bottom: 0, left: 0 }

export default function AnalyticsPage() {
  const state = useBudgetStore((s) => s.state)
  const cycles = useBudgetStore((s) => s.cycles)
  const goals = useBudgetStore((s) => s.goals)
  const todayLocal = useBudgetStore((s) => s.todayLocal)
  // A cycle with under a week behind it makes for empty charts, so start on 30 days until it has more.
  const [range, setRange] = useState<RangeId>(() =>
    state && daysBetween(state.payCycle.startDate, todayLocal) + 1 < MIN_CYCLE_DAYS ? '30' : 'cycle',
  )
  const [includeBills, setIncludeBills] = useState(false)

  const transactions = state?.transactions
  const payCycle = state?.payCycle

  const data = useMemo(() => {
    if (!transactions || !payCycle) return null
    const earliest = transactions.reduce<string | null>((min, t) => (min === null || t.date < min ? t.date : min), null)
    const asked = range === 'cycle' ? payCycle.startDate : addDays(todayLocal, -(Number(range) - 1))
    const from = earliest && earliest > asked ? earliest : asked
    const daily = dailyPoints(transactions, from, todayLocal, includeBills)
    const prev = previousCycle(cycles, payCycle)
    return {
      from,
      hasHistory: earliest !== null,
      daily,
      summary: summariseRange(daily),
      categories: categoryTotals(transactions, from, todayLocal, includeBills),
      weeks: weeklyBuckets(transactions, todayLocal, WEEKS, includeBills),
      months: monthlyBuckets(transactions, todayLocal, MONTHS, includeBills),
      comparison: prev ? compareCycles(transactions, payCycle, prev, todayLocal, includeBills) : null,
    }
  }, [transactions, payCycle, cycles, range, includeBills, todayLocal])

  if (!state || !data) return null
  const { summary, categories, comparison } = data
  const billsNote = includeBills ? 'Bill payments included.' : 'Bill payments left out.'
  const rangeLabel = `${formatShortDate(data.from)} to ${formatShortDate(todayLocal)}`

  return (
    <section className="space-y-5">
      <div>
        <h1 className="text-3xl font-bold">Analytics</h1>
        <p className="text-ink/60">Where your money goes over time</p>
      </div>

      <div className="space-y-3">
        <div className="flex flex-wrap gap-2" role="group" aria-label="Date range">
          {RANGES.map((r) => (
            <button
              key={r.id}
              type="button"
              aria-pressed={range === r.id}
              onClick={() => setRange(r.id)}
              className={`rounded-full px-4 py-2 text-sm font-medium ${
                range === r.id ? 'bg-ink text-paper' : 'border border-ink/15 bg-white'
              }`}
            >
              {r.label}
            </button>
          ))}
        </div>
        <label className="flex items-center gap-2 text-sm">
          <input
            type="checkbox"
            checked={includeBills}
            onChange={(e) => setIncludeBills(e.target.checked)}
            className="size-4 accent-forest"
          />
          Include bill payments
        </label>
      </div>

      {!data.hasHistory ? (
        <Card>
          <p className="font-medium">Nothing to chart yet.</p>
          <p className="mt-1 text-ink/60">Charts appear as you log transactions.</p>
        </Card>
      ) : (
        <>
          <div className="grid grid-cols-2 gap-3">
            <Card>
              <p className="text-sm text-ink/60">Spent</p>
              <p className="mt-1 text-xl font-bold">{formatMYR(summary.totalSpent)}</p>
              <p className="mt-1 text-xs text-ink/60">{rangeLabel}</p>
            </Card>
            <Card>
              <p className="text-sm text-ink/60">Per day</p>
              <p className="mt-1 text-xl font-bold">{formatMYR(summary.averagePerDay)}</p>
              <p className="mt-1 text-xs text-ink/60">
                over {summary.days} day{summary.days === 1 ? '' : 's'}
              </p>
            </Card>
          </div>
          {summary.biggestDay && (
            <p className="px-1 text-sm text-ink/70">
              Biggest day: {formatShortDate(summary.biggestDay.date)}, {formatMYR(summary.biggestDay.amount)}
            </p>
          )}

          <ChartCard
            title="Daily spending"
            subtitle={`${rangeLabel}. ${billsNote}`}
            table={{
              columns: ['Day', 'Spent'],
              rows: data.daily.map((p) => [formatShortDate(p.date), formatMYR(p.spent)]),
            }}
          >
            <ResponsiveContainer width="100%" height={CHART_HEIGHT}>
              <AreaChart data={data.daily} margin={MARGIN}>
                <CartesianGrid vertical={false} stroke={GRID_COLOR} />
                <XAxis
                  dataKey="date"
                  tickFormatter={formatShortDate}
                  tick={AXIS_TICK}
                  tickLine={false}
                  axisLine={false}
                  interval="preserveStartEnd"
                  minTickGap={40}
                />
                <YAxis tickFormatter={axisMYR} tick={AXIS_TICK} tickLine={false} axisLine={false} width={52} />
                <Tooltip
                  content={({ active, payload }) =>
                    active && payload?.length ? (
                      <ChartTooltipBox
                        title={formatShortDate(payload[0].payload.date)}
                        rows={[{ name: 'Spent', value: formatMYR(payload[0].payload.spent), color: SPEND_COLOR }]}
                      />
                    ) : null
                  }
                />
                <Area
                  dataKey="spent"
                  type="linear"
                  stroke={SPEND_COLOR}
                  strokeWidth={2}
                  fill={SPEND_COLOR}
                  fillOpacity={0.12}
                  dot={false}
                  activeDot={{ r: 4, stroke: '#fff', strokeWidth: 2 }}
                  isAnimationActive={false}
                />
              </AreaChart>
            </ResponsiveContainer>
          </ChartCard>

          <ChartCard
            title="By category"
            subtitle={`${rangeLabel}. ${billsNote}`}
            table={{
              columns: ['Category', 'Spent', 'Share'],
              rows: categories.map((c) => [
                c.category,
                formatMYR(c.total),
                `${Math.round((c.total * 100) / summary.totalSpent)}%`,
              ]),
            }}
          >
            {categories.length === 0 ? (
              <p className="text-ink/60">No spending in this range.</p>
            ) : (
              <ResponsiveContainer width="100%" height={categories.length * 38 + 8}>
                <BarChart data={categories} layout="vertical" margin={{ top: 0, right: 72, bottom: 0, left: 0 }} barCategoryGap={8}>
                  <XAxis type="number" hide />
                  <YAxis
                    type="category"
                    dataKey="category"
                    width={88}
                    tick={{ ...AXIS_TICK, fill: '#001f3f' }}
                    tickLine={false}
                    axisLine={false}
                  />
                  <Tooltip
                    cursor={{ fill: 'rgba(0, 31, 63, 0.05)' }}
                    content={({ active, payload }) =>
                      active && payload?.length ? (
                        <ChartTooltipBox
                          title={payload[0].payload.category}
                          rows={[{ name: 'Spent', value: formatMYR(payload[0].payload.total), color: SPEND_COLOR }]}
                          note={`${Math.round((payload[0].payload.total * 100) / summary.totalSpent)}% of spending`}
                        />
                      ) : null
                    }
                  />
                  <Bar dataKey="total" fill={SPEND_COLOR} radius={[0, 4, 4, 0]} isAnimationActive={false}>
                    <LabelList
                      dataKey="total"
                      position="right"
                      formatter={(v: unknown) => formatMYR(Number(v))}
                      style={{ fill: '#001f3f', fontSize: 12, fontWeight: 600 }}
                    />
                  </Bar>
                </BarChart>
              </ResponsiveContainer>
            )}
          </ChartCard>

          <ChartCard
            title="Weekly spending"
            subtitle={`The last ${WEEKS} weeks, Monday to Sunday. ${billsNote} The lighter bar is this week so far.`}
            table={{
              columns: ['Week of', 'Spent'],
              rows: data.weeks.map((w) => [formatShortDate(w.start) + (w.partial ? ' (so far)' : ''), formatMYR(w.spent)]),
            }}
          >
            <ResponsiveContainer width="100%" height={CHART_HEIGHT}>
              <BarChart data={data.weeks} margin={MARGIN}>
                <CartesianGrid vertical={false} stroke={GRID_COLOR} />
                <XAxis dataKey="start" tickFormatter={formatShortDate} tick={AXIS_TICK} tickLine={false} axisLine={false} interval="preserveStartEnd" minTickGap={24} />
                <YAxis tickFormatter={axisMYR} tick={AXIS_TICK} tickLine={false} axisLine={false} width={52} />
                <Tooltip
                  cursor={{ fill: 'rgba(0, 31, 63, 0.05)' }}
                  content={({ active, payload }) =>
                    active && payload?.length ? (
                      <ChartTooltipBox
                        title={`Week of ${formatShortDate(payload[0].payload.start)}`}
                        rows={[{ name: 'Spent', value: formatMYR(payload[0].payload.spent), color: SPEND_COLOR }]}
                        note={payload[0].payload.partial ? 'This week so far' : undefined}
                      />
                    ) : null
                  }
                />
                <Bar dataKey="spent" radius={[4, 4, 0, 0]} isAnimationActive={false}>
                  {data.weeks.map((w) => (
                    <Cell key={w.start} fill={SPEND_COLOR} fillOpacity={w.partial ? 0.5 : 1} />
                  ))}
                </Bar>
              </BarChart>
            </ResponsiveContainer>
          </ChartCard>

          <ChartCard
            title="Income and spending"
            subtitle={`The last ${MONTHS} months. ${billsNote}`}
            table={{
              columns: ['Month', 'Income', 'Spent'],
              rows: data.months.map((m) => [formatMonthYear(m.start) + (m.partial ? ' (so far)' : ''), formatMYR(m.income), formatMYR(m.spent)]),
            }}
          >
            <Legend
              items={[
                { name: 'Income', color: INCOME_COLOR },
                { name: 'Spending', color: SPEND_COLOR },
              ]}
            />
            <ResponsiveContainer width="100%" height={CHART_HEIGHT}>
              <BarChart data={data.months} margin={MARGIN} barGap={2}>
                <CartesianGrid vertical={false} stroke={GRID_COLOR} />
                <XAxis dataKey="start" tickFormatter={formatMonthShort} tick={AXIS_TICK} tickLine={false} axisLine={false} />
                <YAxis tickFormatter={axisMYR} tick={AXIS_TICK} tickLine={false} axisLine={false} width={52} />
                <Tooltip
                  cursor={{ fill: 'rgba(0, 31, 63, 0.05)' }}
                  content={({ active, payload }) =>
                    active && payload?.length ? (
                      <ChartTooltipBox
                        title={formatMonthYear(payload[0].payload.start)}
                        rows={[
                          { name: 'Income', value: formatMYR(payload[0].payload.income), color: INCOME_COLOR },
                          { name: 'Spending', value: formatMYR(payload[0].payload.spent), color: SPEND_COLOR },
                        ]}
                        note={payload[0].payload.partial ? 'This month so far' : undefined}
                      />
                    ) : null
                  }
                />
                <Bar dataKey="income" fill={INCOME_COLOR} radius={[4, 4, 0, 0]} isAnimationActive={false} />
                <Bar dataKey="spent" fill={SPEND_COLOR} radius={[4, 4, 0, 0]} isAnimationActive={false} />
              </BarChart>
            </ResponsiveContainer>
          </ChartCard>

          <ChartCard
            title="This cycle and last"
            subtitle="Running total of spending, by day of the cycle."
            table={
              comparison
                ? {
                    columns: ['Day', 'This cycle', 'Last cycle'],
                    rows: comparison.rows.map((r) => [
                      String(r.day),
                      r.current === null ? '' : formatMYR(r.current),
                      r.previous === null ? '' : formatMYR(r.previous),
                    ]),
                  }
                : undefined
            }
          >
            {!comparison ? (
              <p className="text-ink/60">Available once you have finished a pay cycle and started another.</p>
            ) : (
              <>
                <p className="mb-3">
                  <span className="font-bold">{formatMYR(comparison.currentToDate)}</span> by day {comparison.dayOfCycle}, against{' '}
                  <span className="font-bold">{formatMYR(comparison.previousToDate)}</span> at the same point last cycle
                  {comparison.previousToDate > 0 && comparison.currentToDate !== comparison.previousToDate && (
                    <>
                      {' '}
                      ({Math.abs(Math.round(((comparison.currentToDate - comparison.previousToDate) * 100) / comparison.previousToDate))}%{' '}
                      {comparison.currentToDate > comparison.previousToDate ? 'more' : 'less'})
                    </>
                  )}
                  .
                </p>
                <Legend
                  items={[
                    { name: 'This cycle', color: SPEND_COLOR },
                    { name: 'Last cycle', color: CONTEXT_COLOR },
                  ]}
                />
                <ResponsiveContainer width="100%" height={CHART_HEIGHT}>
                  <LineChart data={comparison.rows} margin={MARGIN}>
                    <CartesianGrid vertical={false} stroke={GRID_COLOR} />
                    <XAxis dataKey="day" tick={AXIS_TICK} tickLine={false} axisLine={false} interval="preserveStartEnd" minTickGap={24} />
                    <YAxis tickFormatter={axisMYR} tick={AXIS_TICK} tickLine={false} axisLine={false} width={52} />
                    <Tooltip
                      content={({ active, payload }) => {
                        if (!active || !payload?.length) return null
                        const row = payload[0].payload
                        const rows = []
                        if (row.current !== null) rows.push({ name: 'This cycle', value: formatMYR(row.current), color: SPEND_COLOR })
                        if (row.previous !== null) rows.push({ name: 'Last cycle', value: formatMYR(row.previous), color: CONTEXT_COLOR })
                        return <ChartTooltipBox title={`Day ${row.day}`} rows={rows} />
                      }}
                    />
                    <Line dataKey="previous" stroke={CONTEXT_COLOR} strokeWidth={2} dot={false} activeDot={{ r: 4, stroke: '#fff', strokeWidth: 2 }} isAnimationActive={false} />
                    <Line dataKey="current" stroke={SPEND_COLOR} strokeWidth={2} dot={false} activeDot={{ r: 4, stroke: '#fff', strokeWidth: 2 }} isAnimationActive={false} />
                  </LineChart>
                </ResponsiveContainer>
              </>
            )}
          </ChartCard>

          <section className="rounded-3xl border border-ink/10 bg-white p-5">
            <div className="flex items-baseline justify-between">
              <h2 className="text-lg font-bold">Savings goals</h2>
              <Link to="/goals" className="text-sm font-medium text-forest">
                Manage
              </Link>
            </div>
            {goals.length === 0 ? (
              <p className="mt-2 text-ink/60">No goals yet. Create one to track your progress here.</p>
            ) : (
              <ul className="mt-3 space-y-4">
                {goals.map((g) => {
                  const p = calculateGoalProgress(g, state.contributions, todayLocal)
                  return (
                    <li key={g.id}>
                      <div className="flex justify-between gap-3">
                        <span className="font-medium">{g.name}</span>
                        <span className="text-ink/70">
                          {formatMYR(p.saved)} of {formatMYR(g.targetAmount)}
                        </span>
                      </div>
                      <div className="mt-2 flex items-center gap-3">
                        <div className="flex-1">
                          <ProgressBar value={p.percent} tone="forest" />
                        </div>
                        <span className="w-10 text-right text-sm font-bold">{p.percent}%</span>
                      </div>
                    </li>
                  )
                })}
              </ul>
            )}
          </section>
        </>
      )}
    </section>
  )
}
__W6B_END__

mkdir -p "src/features/analytics"
cat > "src/features/analytics/chartParts.tsx" <<'__W6B_END__'
import type { ReactNode } from 'react'
import type { Sen } from '../../types'

/**
 * Chart colours. Spending and income pass the palette validator together (lightness band, colour-blind
 * separation and 3:1 contrast on white). The grey is the quiet "for comparison" series.
 */
export const SPEND_COLOR = '#2a59a8'
export const INCOME_COLOR = '#00804c'
export const CONTEXT_COLOR = '#7c8896'
export const GRID_COLOR = 'rgba(0, 31, 63, 0.08)'
export const AXIS_TICK = { fill: 'rgba(0, 31, 63, 0.6)', fontSize: 12 }

/** 'RM50', 'RM1.2k'. Short enough for a narrow axis. */
export function axisMYR(sen: Sen): string {
  const rm = sen / 100
  if (Math.abs(rm) >= 1000) {
    const k = rm / 1000
    return `RM${Number.isInteger(k) ? k : k.toFixed(1)}k`
  }
  return `RM${Math.round(rm)}`
}

export interface TooltipRow {
  name: string
  value: string
  color: string
}

/** The box that follows the pointer. The value leads and the name is secondary. */
export function ChartTooltipBox({ title, rows, note }: { title: string; rows: TooltipRow[]; note?: string }) {
  return (
    <div className="rounded-2xl border border-ink/10 bg-white px-3 py-2 text-sm shadow-lg">
      <p className="mb-1 text-ink/60">{title}</p>
      {rows.map((r) => (
        <p key={r.name} className="flex items-center gap-2">
          <span aria-hidden className="inline-block h-0.5 w-3 rounded" style={{ background: r.color }} />
          <span className="font-bold">{r.value}</span>
          <span className="text-ink/60">{r.name}</span>
        </p>
      ))}
      {note && <p className="mt-1 text-xs text-ink/60">{note}</p>}
    </div>
  )
}

export function Legend({ items }: { items: { name: string; color: string }[] }) {
  return (
    <ul className="mb-2 flex flex-wrap gap-x-4 gap-y-1 text-sm text-ink/80">
      {items.map((i) => (
        <li key={i.name} className="flex items-center gap-2">
          <span aria-hidden className="inline-block size-3 rounded-sm" style={{ background: i.color }} />
          {i.name}
        </li>
      ))}
    </ul>
  )
}

export interface TableData {
  columns: string[]
  rows: string[][]
}

/** Every number a chart shows is also here, so nothing depends on hovering or on colour. */
export function ChartTable({ data }: { data: TableData }) {
  return (
    <details className="mt-3 text-sm">
      <summary className="cursor-pointer font-medium text-forest">View as table</summary>
      <div className="mt-2 max-h-64 overflow-auto">
        <table className="w-full text-left">
          <thead className="sticky top-0 bg-white text-ink/60">
            <tr>
              {data.columns.map((c, i) => (
                <th key={c} className={`py-1 font-medium ${i > 0 ? 'text-right' : ''}`}>
                  {c}
                </th>
              ))}
            </tr>
          </thead>
          <tbody className="divide-y divide-ink/10">
            {data.rows.map((row, r) => (
              <tr key={r}>
                {row.map((cell, i) => (
                  <td key={i} className={`py-1 ${i > 0 ? 'text-right' : ''}`}>
                    {cell}
                  </td>
                ))}
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </details>
  )
}

export function ChartCard({
  title,
  subtitle,
  children,
  table,
}: {
  title: string
  subtitle?: string
  children: ReactNode
  table?: TableData
}) {
  return (
    <section className="rounded-3xl border border-ink/10 bg-white p-5">
      <h2 className="text-lg font-bold">{title}</h2>
      {subtitle && <p className="mb-3 text-sm text-ink/60">{subtitle}</p>}
      {children}
      {table && <ChartTable data={table} />}
    </section>
  )
}
__W6B_END__

mkdir -p "src/features/dashboard"
cat > "src/features/dashboard/DashboardPage.tsx" <<'__W6B_END__'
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
__W6B_END__

mkdir -p "src/features/settings"
cat > "src/features/settings/SettingsPage.tsx" <<'__W6B_END__'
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
__W6B_END__

mkdir -p "src/utils"
cat > "src/utils/dates.ts" <<'__W6B_END__'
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

/** The Monday on or before the date. Weeks run Monday to Sunday. */
export function startOfWeek(date: LocalDate): LocalDate {
  const day = new Date(toUtcMs(date)).getUTCDay() // 0 = Sunday
  return addDays(date, -((day + 6) % 7))
}

/** '2026-12-21' becomes '2026-12-01'. */
export function startOfMonth(date: LocalDate): LocalDate {
  return `${date.slice(0, 7)}-01`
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

/** '2026-12-01' becomes 'Dec 2026'. */
export function formatMonthYear(date: LocalDate): string {
  const [y, m] = date.split('-').map(Number)
  return `${MONTHS[m - 1]} ${y}`
}

/** '2026-12-01' becomes 'Dec'. */
export function formatMonthShort(date: LocalDate): string {
  return MONTHS[Number(date.slice(5, 7)) - 1]
}
__W6B_END__

mkdir -p "tests/unit"
cat > "tests/unit/analytics.test.ts" <<'__W6B_END__'
import { describe, expect, it } from 'vitest'
import {
  categoryTotals,
  compareCycles,
  dailyPoints,
  monthlyBuckets,
  previousCycle,
  summariseRange,
  weeklyBuckets,
} from '../../src/engine/analytics'
import type { PayCycle } from '../../src/types'
import { formatMonthShort, formatMonthYear, startOfMonth, startOfWeek } from '../../src/utils/dates'
import { tx, TODAY } from './helpers'

// TODAY is Monday 2026-12-21.
const spend = (amount: number, date: string, over = {}) => tx({ type: 'expense', amount, date, ...over })
const bill = (amount: number, date: string) => spend(amount, date, { commitmentId: 'cm-1', category: 'Bills' })

describe('week and month helpers', () => {
  it('finds the Monday of a week, with Sunday belonging to the week before', () => {
    expect(startOfWeek('2026-12-21')).toBe('2026-12-21') // Monday
    expect(startOfWeek('2026-12-22')).toBe('2026-12-21') // Tuesday
    expect(startOfWeek('2026-12-27')).toBe('2026-12-21') // Sunday
    expect(startOfWeek('2026-12-28')).toBe('2026-12-28') // next Monday
    expect(startOfWeek('2027-01-01')).toBe('2026-12-28') // across the year end
  })
  it('finds the start of a month and names months', () => {
    expect(startOfMonth('2026-12-21')).toBe('2026-12-01')
    expect(formatMonthShort('2026-02-01')).toBe('Feb')
    expect(formatMonthYear('2026-12-01')).toBe('Dec 2026')
  })
})

describe('dailyPoints', () => {
  const txs = [
    spend(500, '2026-12-19'),
    spend(300, '2026-12-19'),
    spend(200, '2026-12-21'),
    tx({ type: 'refund', amount: 50, date: '2026-12-21' }),
    bill(5_000, '2026-12-20'),
    tx({ type: 'income', amount: 10_000, date: '2026-12-18' }),
    spend(999, '2026-12-22'), // after the range
  ]

  it('gives one point per day, quiet days as 0, bills left out, refunds netted', () => {
    expect(dailyPoints(txs, '2026-12-18', TODAY, false)).toEqual([
      { date: '2026-12-18', spent: 0, income: 10_000 },
      { date: '2026-12-19', spent: 800, income: 0 },
      { date: '2026-12-20', spent: 0, income: 0 },
      { date: '2026-12-21', spent: 150, income: 0 },
    ])
  })
  it('counts bill payments when asked', () => {
    expect(dailyPoints(txs, '2026-12-20', '2026-12-20', true)[0].spent).toBe(5_000)
  })
  it('is empty when the range is backwards', () => {
    expect(dailyPoints(txs, TODAY, '2026-12-18', false)).toEqual([])
  })
})

describe('summariseRange', () => {
  const txs = [spend(500, '2026-12-19'), spend(300, '2026-12-19'), spend(200, '2026-12-21'), bill(5_000, '2026-12-20')]
  it('totals, averages over every day in the range and finds the biggest day', () => {
    const s = summariseRange(dailyPoints(txs, '2026-12-18', TODAY, false))
    expect(s.totalSpent).toBe(1_000)
    expect(s.days).toBe(4)
    expect(s.averagePerDay).toBe(250)
    expect(s.biggestDay).toEqual({ date: '2026-12-19', amount: 800 })
  })
  it('lets a bill be the biggest day once bills are included', () => {
    const s = summariseRange(dailyPoints(txs, '2026-12-18', TODAY, true))
    expect(s.totalSpent).toBe(6_000)
    expect(s.averagePerDay).toBe(1_500)
    expect(s.biggestDay).toEqual({ date: '2026-12-20', amount: 5_000 })
  })
  it('has no biggest day when nothing was spent', () => {
    expect(summariseRange(dailyPoints([], '2026-12-18', TODAY, false)).biggestDay).toBeNull()
    expect(summariseRange([]).averagePerDay).toBe(0)
  })
})

describe('weeklyBuckets', () => {
  const txs = [
    spend(1_000, '2026-12-08'), // Tue, week of 7 Dec
    spend(400, '2026-12-13'), // Sun, still the week of 7 Dec
    spend(700, '2026-12-15'), // week of 14 Dec
    spend(250, '2026-12-21'), // today, week of 21 Dec
    spend(999, '2026-12-22'), // future
  ]
  const weeks = weeklyBuckets(txs, TODAY, 3, false)

  it('runs Monday to Sunday, oldest first, ending with this week', () => {
    expect(weeks.map((w) => w.start)).toEqual(['2026-12-07', '2026-12-14', '2026-12-21'])
    expect(weeks.map((w) => w.end)).toEqual(['2026-12-13', '2026-12-20', '2026-12-27'])
  })
  it('totals each week and ignores anything after today', () => {
    expect(weeks.map((w) => w.spent)).toEqual([1_400, 700, 250])
  })
  it('marks only the running week as partial', () => {
    expect(weeks.map((w) => w.partial)).toEqual([false, false, true])
  })
})

describe('monthlyBuckets', () => {
  const txs = [
    spend(100, '2026-10-31'),
    tx({ type: 'income', amount: 5_000, date: '2026-10-31' }),
    spend(200, '2026-11-01'),
    spend(300, '2026-11-30'),
    spend(400, '2026-12-05'),
    spend(9_999, '2026-12-30'), // future
  ]
  const months = monthlyBuckets(txs, TODAY, 3, false)

  it('covers whole calendar months, including their first and last days', () => {
    expect(months.map((m) => m.start)).toEqual(['2026-10-01', '2026-11-01', '2026-12-01'])
    expect(months.map((m) => m.end)).toEqual(['2026-10-31', '2026-11-30', '2026-12-31'])
    expect(months.map((m) => m.spent)).toEqual([100, 500, 400])
    expect(months.map((m) => m.income)).toEqual([5_000, 0, 0])
  })
  it('marks this month as partial', () => {
    expect(months.map((m) => m.partial)).toEqual([false, false, true])
  })
  it('crosses a year boundary', () => {
    const jan = monthlyBuckets([], '2027-01-10', 3, false)
    expect(jan.map((m) => m.start)).toEqual(['2026-11-01', '2026-12-01', '2027-01-01'])
  })
})

describe('categoryTotals', () => {
  const txs = [
    spend(500, '2026-12-19', { category: 'Food' }),
    spend(300, '2026-12-20', { category: 'Food' }),
    tx({ type: 'refund', amount: 100, category: 'Food', date: '2026-12-20' }),
    spend(800, '2026-12-20', { category: 'Transport' }),
    spend(200, '2026-12-20', { category: 'Shopping' }),
    tx({ type: 'refund', amount: 200, category: 'Shopping', date: '2026-12-21' }),
    bill(3_000, '2026-12-20'),
    spend(777, '2026-12-01', { category: 'Food' }), // before the range
  ]
  it('ranks by total, nets refunds, drops categories that net to nothing and leaves bills out', () => {
    expect(categoryTotals(txs, '2026-12-18', TODAY, false)).toEqual([
      { category: 'Transport', total: 800 },
      { category: 'Food', total: 700 },
    ])
  })
  it('puts bills in their own category when included', () => {
    expect(categoryTotals(txs, '2026-12-18', TODAY, true)[0]).toEqual({ category: 'Bills', total: 3_000 })
  })
})

describe('cycles', () => {
  const cycle = (id: string, startDate: string, endDate: string): PayCycle => ({ id, startDate, endDate, income: 0 })
  const oct = cycle('oct', '2026-10-01', '2026-10-31')
  const prev = cycle('prev', '2026-12-01', '2026-12-09') // 9 days
  const current = cycle('c1', '2026-12-10', '2027-01-09') // 31 days

  it('finds the most recent cycle that ended before the current one', () => {
    expect(previousCycle([oct, prev, current], current)).toEqual(prev)
    expect(previousCycle([current, oct], current)).toEqual(oct)
    expect(previousCycle([current], current)).toBeNull()
  })

  describe('compareCycles', () => {
    const txs = [
      spend(100, '2026-12-01'),
      spend(200, '2026-12-03'),
      spend(50, '2026-12-09'),
      spend(500, '2026-12-10'),
      spend(250, '2026-12-12'),
      spend(100, '2026-12-21'), // today, day 12
      spend(999, '2026-12-25'), // future
    ]
    const c = compareCycles(txs, current, prev, TODAY, false)

    it('runs for as many days as the longer cycle', () => {
      expect(c.rows).toHaveLength(31)
      expect(c.dayOfCycle).toBe(12)
    })
    it('keeps a running total for each cycle by day of cycle', () => {
      expect(c.rows[0]).toEqual({ day: 1, current: 500, previous: 100 })
      expect(c.rows[2]).toEqual({ day: 3, current: 750, previous: 300 })
      expect(c.rows[8]).toEqual({ day: 9, current: 750, previous: 350 })
    })
    it('stops the earlier cycle when it ended and this cycle at today', () => {
      expect(c.rows[9]).toEqual({ day: 10, current: 750, previous: null })
      expect(c.rows[11]).toEqual({ day: 12, current: 850, previous: null })
      expect(c.rows[12]).toEqual({ day: 13, current: null, previous: null })
    })
    it('compares like with like, using the whole earlier cycle once this one is longer', () => {
      expect(c.currentToDate).toBe(850) // the future purchase is not counted
      expect(c.previousToDate).toBe(350)
      expect(c.previousTotal).toBe(350)
    })
    it('compares the same day of each cycle part-way through', () => {
      const day3 = compareCycles(txs, current, prev, '2026-12-12', false)
      expect(day3.dayOfCycle).toBe(3)
      expect(day3.currentToDate).toBe(750)
      expect(day3.previousToDate).toBe(300)
    })
    it('shows nothing for a cycle that has not started', () => {
      const before = compareCycles(txs, current, prev, '2026-12-05', false)
      expect(before.dayOfCycle).toBe(0)
      expect(before.currentToDate).toBe(0)
      expect(before.previousToDate).toBe(0)
      expect(before.rows.every((r) => r.current === null)).toBe(true)
    })
  })
})
__W6B_END__

mkdir -p docs
cat >> docs/financial-rules.md <<'__W6B_END__'

## Analytics

- Spending is net of refunds. Bill payments are left out by default, to match the forecast and insights, and a checkbox on the Analytics screen includes them.
- Income is shown separately and is never subtracted from spending.
- Transactions dated after today are never charted.
- The date range (this cycle, 7, 30 or 90 days) scopes the totals, the daily chart and the category chart. It starts at your first transaction, so a short history is not padded with empty days. A cycle under a week old opens on 30 days.
- Weekly spending covers the last 8 Monday-to-Sunday weeks and monthly income and spending the last 6 calendar months. The current week and month are marked as still running.
- "Per day" divides spending by every day in the range, quiet days included.
- This cycle against last cycle compares running totals by day of the cycle. The earlier cycle is the most recent one that ended before this one began, and the comparison stops at today's day of the cycle.
- Every chart has a "View as table" so each number can be read without hovering.
__W6B_END__
echo "appended analytics rules to docs/financial-rules.md"