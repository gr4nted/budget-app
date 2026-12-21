import { describe, it, expect } from 'vitest'
import {
    EMPTY_FILTERS,
    filterTransactions,
    hasActiveFilters,
} from '../../src/utils/transactionFilters'
import { tx } from './helpers'

const list = () => [
    tx({ type: 'expense', amount: 1_500, date: '2026-12-18', category: 'Food', description: 'Nasi lemak' }),
    tx({ type: 'expense', amount: 2_200, date: '2026-12-20', category: 'Transport', description: 'Grab to campus' }),
    tx({ type: 'income', amount: 50_000, date: '2026-12-19', category: 'Allowance', description: 'Monthly allowance' }),
    tx({ type: 'expense', amount: 900, date: '2026-12-20', category: 'Food', description: 'Teh tarik' }),
]

describe('filterTransactions', () => {
    it('returns everything, newest first, when no filter is set', () => {
        const dates = filterTransactions(list(), EMPTY_FILTERS).map((t) => t.date)
        expect(dates).toEqual(['2026-12-20', '2026-12-20', '2026-12-19', '2026-12-18'])
    })

    it('filters by category', () => {
        const result = filterTransactions(list(), { ...EMPTY_FILTERS, category: 'Food' })
        expect(result).toHaveLength(2)
    })

    it('filters by an inclusive date range', () => {
        const result = filterTransactions(list(), { ...EMPTY_FILTERS, from: '2026-12-19', to: '2026-12-19' })
        expect(result.map((t) => t.category)).toEqual(['Allowance'])
    })

    it('searches description and category, ignoring case and spaces around it', () => {
        expect(filterTransactions(list(), { ...EMPTY_FILTERS, search: '  GRAB ' })).toHaveLength(1)
        expect(filterTransactions(list(), { ...EMPTY_FILTERS, search: 'transport' })).toHaveLength(1)
        expect(filterTransactions(list(), { ...EMPTY_FILTERS, search: 'zzz' })).toEqual([])
    })

    it('combines filters', () => {
        const result = filterTransactions(list(), { ...EMPTY_FILTERS, category: 'Food', from: '2026-12-20' })
        expect(result.map((t) => t.description)).toEqual(['Teh tarik'])
    })

    it('does not change the original list order', () => {
        const original = list()
        const copy = [...original]
        filterTransactions(original, EMPTY_FILTERS)
        expect(original).toEqual(copy)
    })
})

describe('hasActiveFilters', () => {
    it('is false for the empty filter and true once anything is set', () => {
        expect(hasActiveFilters(EMPTY_FILTERS)).toBe(false)
        expect(hasActiveFilters({ ...EMPTY_FILTERS, search: '   ' })).toBe(false)
        expect(hasActiveFilters({ ...EMPTY_FILTERS, search: 'x' })).toBe(true)
        expect(hasActiveFilters({ ...EMPTY_FILTERS, category: 'Food' })).toBe(true)
        expect(hasActiveFilters({ ...EMPTY_FILTERS, to: '2026-12-31' })).toBe(true)
    })
})