import { Search } from 'lucide-react'
import { useMemo } from 'react'
import { inputClass } from '../../components/shared/ui'
import { useBudgetStore } from '../../stores/useBudgetStore'
import { useUiStore } from '../../stores/uiStore'
import { EXPENSE_CATEGORIES, INCOME_CATEGORIES } from '../../utils/categories'
import { formatDayHeading } from '../../utils/dates'
import { filterTransactions, hasActiveFilters } from '../../utils/transactionFilters'
import { TransactionRow } from './TransactionRow'

const ALL_CATEGORIES = [...new Set([...EXPENSE_CATEGORIES, ...INCOME_CATEGORIES])]

export default function TransactionsPage() {
    const transactions = useBudgetStore((s) => s.state?.transactions)
    const todayLocal = useBudgetStore((s) => s.todayLocal)
    const filters = useBudgetStore((s) => s.filters)
    const setFilters = useBudgetStore((s) => s.setFilters)
    const clearFilters = useBudgetStore((s) => s.clearFilters)
    const openEdit = useUiStore((s) => s.openEdit)

    const visible = useMemo(
        () => filterTransactions(transactions ?? [], filters),
        [transactions, filters],
    )

    // Group the (already newest-first) list under one heading per day.
    const groups = useMemo(() => {
        const byDate = new Map<string, typeof visible>()
        for (const t of visible) byDate.set(t.date, [...(byDate.get(t.date) ?? []), t])
        return [...byDate]
    }, [visible])

    return (
        <section className="space-y-4">
            <h1 className="text-3xl font-bold">Activity</h1>

            <div className="relative">
                <Search className="absolute left-4 top-1/2 size-5 -translate-y-1/2 text-ink/40" aria-hidden />
                <input
                    className={`${inputClass} pl-11`}
                    type="search"
                    placeholder="Search description or category"
                    aria-label="Search transactions"
                    value={filters.search}
                    onChange={(e) => setFilters({ search: e.target.value })}
                />
            </div>

            <div className="grid grid-cols-2 gap-2">
                <select
                    className={`${inputClass} col-span-2`}
                    aria-label="Category"
                    value={filters.category}
                    onChange={(e) => setFilters({ category: e.target.value })}
                >
                    <option value="all">All</option>
                    {ALL_CATEGORIES.map((c) => (
                        <option key={c} value={c}>
                            {c}
                        </option>
                    ))}
                </select>
                <input
                    className={inputClass}
                    type="date"
                    aria-label="From date"
                    value={filters.from}
                    onChange={(e) => setFilters({ from: e.target.value })}
                />
                <input
                    className={inputClass}
                    type="date"
                    aria-label="To date"
                    value={filters.to}
                    onChange={(e) => setFilters({ to: e.target.value })}
                />
            </div>

            <div className="flex items-center justify-between text-sm text-ink/60">
                <span>
                    {visible.length} transaction{visible.length === 1 ? '' : 's'}
                </span>
                {hasActiveFilters(filters) && (
                    <button type="button" onClick={clearFilters} className="font-medium text-forest">
                        Clear filters
                    </button>
                )}
            </div>

            {groups.length === 0 ? (
                <p className="py-10 text-center text-ink/60">
                    {hasActiveFilters(filters)
                        ? 'Nothing matches these filters.'
                        : 'No transactions yet. Tap Add to record your first one.'}
                </p>
            ) : (
                groups.map(([date, rows]) => (
                    <div key={date}>
                        <h2 className="mb-1 text-sm font-medium text-ink/60">
                            {formatDayHeading(date, todayLocal)}
                        </h2>
                        <div className="divide-y divide-ink/10">
                            {rows.map((t) => (
                                <TransactionRow key={t.id} transaction={t} onClick={() => openEdit(t.id)} />
                            ))}
                        </div>
                    </div>
                ))
            )}
        </section>
    )
}