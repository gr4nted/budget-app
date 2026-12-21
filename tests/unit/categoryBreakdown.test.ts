import { describe, it, expect } from 'vitest'
import { spendingByCategory } from '../../src/engine/categoryBreakdown'
import { makeState, tx, TODAY } from './helpers'

const cycle = makeState().payCycle // 10 Dec to 9 Jan

describe('spendingByCategory', () => {
    it('totals each category, biggest first', () => {
        const result = spendingByCategory(
            [
                tx({ type: 'expense', amount: 1_000, date: '2026-12-12', category: 'Food' }),
                tx({ type: 'expense', amount: 3_500, date: '2026-12-13', category: 'Transport' }),
                tx({ type: 'expense', amount: 2_000, date: '2026-12-14', category: 'Food' }),
            ],
            cycle,
            TODAY,
        )
        expect(result).toEqual([
            { category: 'Transport', total: 3_500 },
            { category: 'Food', total: 3_000 },
        ])
    })

    it('orders ties alphabetically so the list never jumps around', () => {
        const result = spendingByCategory(
            [
                tx({ type: 'expense', amount: 3_000, date: '2026-12-12', category: 'Transport' }),
                tx({ type: 'expense', amount: 3_000, date: '2026-12-13', category: 'Food' }),
            ],
            cycle,
            TODAY,
        )
        expect(result.map((c) => c.category)).toEqual(['Food', 'Transport'])
    })

    it('nets refunds off their category and drops categories that end at zero', () => {
        const result = spendingByCategory(
            [
                tx({ type: 'expense', amount: 5_000, date: '2026-12-12', category: 'Shopping' }),
                tx({ type: 'refund', amount: 5_000, date: '2026-12-13', category: 'Shopping' }),
                tx({ type: 'expense', amount: 800, date: '2026-12-14', category: 'Food' }),
                tx({ type: 'refund', amount: 200, date: '2026-12-15', category: 'Food' }),
            ],
            cycle,
            TODAY,
        )
        expect(result).toEqual([{ category: 'Food', total: 600 }])
    })

    it('ignores income, other cycles and future dates', () => {
        const result = spendingByCategory(
            [
                tx({ type: 'income', amount: 9_000, date: '2026-12-12', category: 'Allowance' }),
                tx({ type: 'expense', amount: 700, date: '2026-12-01', category: 'Food' }), // before the cycle
                tx({ type: 'expense', amount: 700, date: '2026-12-22', category: 'Food' }), // tomorrow
                tx({ type: 'expense', amount: 400, date: TODAY, category: 'Food' }),
            ],
            cycle,
            TODAY,
        )
        expect(result).toEqual([{ category: 'Food', total: 400 }])
    })

    it('returns an empty list when nothing was spent', () => {
        expect(spendingByCategory([], cycle, TODAY)).toEqual([])
    })
})