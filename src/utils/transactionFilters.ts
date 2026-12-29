import type { LocalDate, Transaction } from '../types'

export interface TransactionFilters {
    search: string
    category: string // 'all' or a category name
    from: LocalDate | '' // '' means no limit
    to: LocalDate | ''
}

export const EMPTY_FILTERS: TransactionFilters = { search: '', category: 'all', from: '', to: '' }

export function hasActiveFilters(f: TransactionFilters): boolean {
    return f.search.trim() !== '' || f.category !== 'all' || f.from !== '' || f.to !== ''
}

/** Returns the matching transactions, newest first. */
export function filterTransactions(list: Transaction[], f: TransactionFilters): Transaction[] {
    const query = f.search.trim().toLowerCase()
    return list
        .filter((t) => f.category === 'all' || t.category === f.category)
        .filter((t) => f.from === '' || t.date >= f.from)
        .filter((t) => f.to === '' || t.date <= f.to)
        .filter(
            (t) =>
                query === '' ||
                t.description.toLowerCase().includes(query) ||
                t.category.toLowerCase().includes(query),
        )
        .sort((a, b) => b.date.localeCompare(a.date) || b.createdAt.localeCompare(a.createdAt))
}