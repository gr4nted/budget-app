import type { Transaction } from '../types'

export const EXPENSE_CATEGORIES = [
    'Food',
    'Shopping',
    'Transport',
    'Education',
    'Entertainment',
    'Bills',
    'Others',
] as const

export const INCOME_CATEGORIES = ['Allowance', 'Salary', 'Others'] as const

/** Refunds use the expense categories, because they reduce spending in the original category. */
export function categoriesFor(type: Transaction['type']): readonly string[] {
    return type === 'income' ? INCOME_CATEGORIES : EXPENSE_CATEGORIES
}