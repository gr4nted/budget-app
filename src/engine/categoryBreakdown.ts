import type { LocalDate, PayCycle, Sen, Transaction } from '../types'
import { spendEffect } from './transactionMath'

export interface CategorySpend {
    category: string
    total: Sen
}

/** Spending per category inside the current cycle, net of refunds, biggest first (ties A to Z). */
export function spendingByCategory(
    transactions: Transaction[],
    cycle: PayCycle,
    todayLocal: LocalDate,
): CategorySpend[] {
    const totals = new Map<string, Sen>()
    for (const t of transactions) {
        if (t.date < cycle.startDate || t.date > cycle.endDate || t.date > todayLocal) continue
        const effect = spendEffect(t)
        if (effect === 0) continue
        totals.set(t.category, (totals.get(t.category) ?? 0) + effect)
    }
    return [...totals]
        .map(([category, total]) => ({ category, total }))
        .filter((c) => c.total > 0)
        .sort((a, b) => b.total - a.total || a.category.localeCompare(b.category))
}