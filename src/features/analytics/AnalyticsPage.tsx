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
