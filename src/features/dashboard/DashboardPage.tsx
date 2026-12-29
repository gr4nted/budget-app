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
