import { useMemo } from 'react'
import { Link } from 'react-router'
import { CategoryIcon } from '../../components/shared/CategoryIcon'
import { Card, ProgressBar, SectionTitle } from '../../components/shared/ui'
import { spendingByCategory } from '../../engine/categoryBreakdown'
import { useBudgetStore } from '../../stores/useBudgetStore'
import { useUiStore } from '../../stores/uiStore'
import { formatShortDate } from '../../utils/dates'
import { formatMYR } from '../../utils/money'
import { filterTransactions, EMPTY_FILTERS } from '../../utils/transactionFilters'
import { TransactionRow } from '../transactions/TransactionRow'

export default function DashboardPage() {
    const snapshot = useBudgetStore((s) => s.snapshot)
    const forecast = useBudgetStore((s) => s.forecast)
    const state = useBudgetStore((s) => s.state)
    const todayLocal = useBudgetStore((s) => s.todayLocal)
    const nowIso = useBudgetStore((s) => s.nowIso)
    const openEdit = useUiStore((s) => s.openEdit)

    const transactions = state?.transactions
    const cycle = state?.payCycle

    const categories = useMemo(
        () => (transactions && cycle ? spendingByCategory(transactions, cycle, todayLocal) : []),
        [transactions, cycle, todayLocal],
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

    return (
        <div className="space-y-6">
            {cycleEnded && (
                <p className="rounded-2xl bg-lime px-4 py-3 text-sm font-medium">
                    Your pay cycle ended on {formatShortDate(cycle.endDate)}. Pay-cycle management arrives
                    in Week 6.
                </p>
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
                        after {formatMYR(snapshot.reservedAmount + snapshot.heldAmount)} set aside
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
                        {categories.map((c) => (
                            <div key={c.category} className="flex items-center gap-3">
                                <CategoryIcon category={c.category} />
                                <div className="min-w-0 flex-1 space-y-1.5">
                                    <div className="flex justify-between">
                                        <span className="font-medium">{c.category}</span>
                                        <span className="font-bold">{formatMYR(c.total)}</span>
                                    </div>
                                    <ProgressBar value={(c.total * 100) / categoryTotal} tone="mantis" />
                                </div>
                            </div>
                        ))}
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