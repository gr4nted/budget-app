import { describe, it, expect } from 'vitest'
import { calculateSnapshot } from '../../src/engine/calculateSnapshot'
import { commitment, hold, makeState, NOW, tx, TODAY } from './helpers'

const snap = (state = makeState(), today = TODAY, now = NOW) =>
    calculateSnapshot(state, today, now)

describe('calculateSnapshot', () => {
    it('matches the roadmap example (RM100 allowance, RM25 spent, RM75 left)', () => {
        const s = snap(
            makeState({
                transactions: [tx({ type: 'expense', amount: 2_500, date: TODAY })],
                commitments: [commitment({ amount: 50_000 })],
            }),
        )
        expect(s.currentBalance).toBe(247_500)
        expect(s.reservedAmount).toBe(50_000)
        expect(s.heldAmount).toBe(0)
        expect(s.availableBalance).toBe(197_500)
        expect(s.remainingDays).toBe(20)
        expect(s.dailyAllowance).toBe(10_000)
        expect(s.spentToday).toBe(2_500)
        expect(s.remainingToday).toBe(7_500)
    })

    it('handles a zero balance', () => {
        const s = snap(makeState({ accounts: [{ ...makeState().accounts[0], openingBalance: 0 }] }))
        expect(s.availableBalance).toBe(0)
        expect(s.dailyAllowance).toBe(0)
        expect(s.remainingToday).toBe(0)
    })

    it('handles a negative balance without a negative allowance', () => {
        const s = snap(
            makeState({
                accounts: [{ ...makeState().accounts[0], openingBalance: 0 }],
                transactions: [tx({ type: 'expense', amount: 5_000, date: '2026-12-15' })],
            }),
        )
        expect(s.currentBalance).toBe(-5_000)
        expect(s.dailyAllowance).toBe(0)
    })

    it('never lets remaining days drop below 1', () => {
        const lastDay = snap(makeState(), '2027-01-09')
        const afterEnd = snap(makeState(), '2027-01-15')
        expect(lastDay.remainingDays).toBe(1)
        expect(afterEnd.remainingDays).toBe(1)
        expect(lastDay.dailyAllowance).toBe(250_000)
    })

    it('reserves large commitments, even beyond the balance', () => {
        const s = snap(makeState({ commitments: [commitment({ amount: 300_000 })] }))
        expect(s.availableBalance).toBe(-50_000)
        expect(s.dailyAllowance).toBe(0)
    })

    it('only reserves upcoming commitments due within the cycle', () => {
        const s = snap(
            makeState({
                commitments: [
                    commitment({ amount: 10_000 }),
                    commitment({ amount: 20_000, status: 'paid' }),
                    commitment({ amount: 30_000, status: 'skipped' }),
                    commitment({ amount: 40_000, dueDate: '2027-01-10' }), // next cycle
                ],
            }),
        )
        expect(s.reservedAmount).toBe(10_000)
    })

    it('keeps the allowance fixed while spending during the day', () => {
        const before = snap()
        const after = snap(
            makeState({ transactions: [tx({ type: 'expense', amount: 1_000, date: TODAY })] }),
        )
        expect(after.dailyAllowance).toBe(before.dailyAllowance)
        expect(after.remainingToday).toBe(before.remainingToday - 1_000)
    })

    it('lets remainingToday go negative when overspent', () => {
        const s = snap(
            makeState({ transactions: [tx({ type: 'expense', amount: 20_000, date: TODAY })] }),
        )
        expect(s.remainingToday).toBeLessThan(0)
    })

    it('does not count commitment payments as discretionary spending', () => {
        const before = snap(makeState({ commitments: [commitment({ id: 'rent', amount: 50_000 })] }))
        const after = snap(
            makeState({
                commitments: [commitment({ id: 'rent', amount: 50_000, status: 'paid' })],
                transactions: [
                    tx({ type: 'expense', amount: 50_000, date: TODAY, commitmentId: 'rent' }),
                ],
            }),
        )
        expect(after.spentToday).toBe(0)
        expect(after.availableBalance).toBe(before.availableBalance)
        expect(after.dailyAllowance).toBe(before.dailyAllowance)
        expect(after.totalSpent).toBe(50_000) // still counted as cycle spending
    })

    describe('wishlist holds', () => {
        it('reserves an active hold', () => {
            const s = snap(makeState({ wishlistHolds: [hold({ amount: 30_000 })] }))
            expect(s.heldAmount).toBe(30_000)
            expect(s.availableBalance).toBe(220_000)
        })

        it('releases a hold once it has expired', () => {
            const s = snap(
                makeState({ wishlistHolds: [hold({ amount: 30_000, expiresAt: '2026-12-21T03:59:59.000Z' })] }),
            )
            expect(s.heldAmount).toBe(0)
        })

        it('ignores purchased and skipped holds', () => {
            const s = snap(
                makeState({
                    wishlistHolds: [
                        hold({ amount: 30_000, status: 'purchased' }),
                        hold({ amount: 40_000, status: 'skipped_to_goal' }),
                    ],
                }),
            )
            expect(s.heldAmount).toBe(0)
        })
    })

    it('adds up multiple transactions and counts income mid-cycle', () => {
        const s = snap(
            makeState({
                transactions: [
                    tx({ type: 'expense', amount: 1_000, date: '2026-12-12' }),
                    tx({ type: 'expense', amount: 2_000, date: '2026-12-18' }),
                    tx({ type: 'income', amount: 100_000, date: '2026-12-19' }),
                ],
            }),
        )
        expect(s.currentBalance).toBe(250_000 - 3_000 + 100_000)
        expect(s.totalSpent).toBe(3_000) // income is not spending
    })

    it('treats refunds as negative spending, not income', () => {
        const s = snap(
            makeState({
                transactions: [
                    tx({ type: 'expense', amount: 5_000, date: '2026-12-15' }),
                    tx({ type: 'refund', amount: 2_000, date: '2026-12-16' }),
                ],
            }),
        )
        expect(s.currentBalance).toBe(247_000)
        expect(s.totalSpent).toBe(3_000)
    })

    it('ignores transactions dated in the future', () => {
        const s = snap(
            makeState({ transactions: [tx({ type: 'expense', amount: 9_999, date: '2026-12-22' })] }),
        )
        expect(s.currentBalance).toBe(250_000)
    })

    it('only counts spending inside the cycle in totalSpent, but all of it in the balance', () => {
        const s = snap(
            makeState({ transactions: [tx({ type: 'expense', amount: 4_000, date: '2026-12-01' })] }),
        )
        expect(s.totalSpent).toBe(0)
        expect(s.currentBalance).toBe(246_000)
    })

    it('depends on todayLocal, not on the UTC clock, at the midnight boundary', () => {
        // 17:30 UTC on 20 Dec is 01:30 on 21 Dec in Malaysia. The caller passes the local date.
        const lateNight = '2026-12-20T17:30:00.000Z'
        const state = makeState({
            transactions: [tx({ type: 'expense', amount: 1_000, date: '2026-12-21' })],
        })
        expect(calculateSnapshot(state, '2026-12-21', lateNight).spentToday).toBe(1_000)
        expect(calculateSnapshot(state, '2026-12-20', lateNight).spentToday).toBe(0)
    })

    it('rounds the allowance down so it never over-promises', () => {
        const s = snap(
            makeState({
                accounts: [{ ...makeState().accounts[0], openingBalance: 10_000 }],
                payCycle: { id: 'c1', startDate: '2026-12-10', endDate: '2026-12-23', income: 0 },
            }),
        )
        expect(s.remainingDays).toBe(3)
        expect(s.dailyAllowance).toBe(3_333)
        expect(s.dailyAllowance * s.remainingDays).toBeLessThanOrEqual(10_000)
    })
})