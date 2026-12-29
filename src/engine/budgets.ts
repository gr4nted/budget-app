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
