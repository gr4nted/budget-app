import { describe, it, expect } from 'vitest'
import { calculateSnapshot } from '../../src/engine/calculateSnapshot'
import { simulatePurchase } from '../../src/engine/simulatePurchase'
import { commitment, makeState, NOW, TODAY } from './helpers'

const base = () =>
    calculateSnapshot(
        makeState({ accounts: [{ ...makeState().accounts[0], openingBalance: 200_000 }] }),
        TODAY,
        NOW,
    )

describe('simulatePurchase', () => {
    it('matches the roadmap example (RM2,000 available, RM350 purchase)', () => {
        const r = simulatePurchase(base(), 35_000)
        expect(r.availableAfter).toBe(165_000)
        expect(r.revisedDailyAllowance).toBe(8_250) // RM82.50 a day for 20 days
        expect(r.allowanceReduction).toBe(1_750)
        expect(r.exceedsRemainingToday).toBe(true)
        expect(r.consumesReservedFunds).toBe(false)
        expect(r.overdrawsBalance).toBe(false)
    })

    it('flags a purchase that eats into reserved money without overdrawing', () => {
        const snapshot = calculateSnapshot(
            makeState({
                accounts: [{ ...makeState().accounts[0], openingBalance: 200_000 }],
                commitments: [commitment({ amount: 50_000 })],
            }),
            TODAY,
            NOW,
        )
        const r = simulatePurchase(snapshot, 160_000) // available is 150,000
        expect(r.consumesReservedFunds).toBe(true)
        expect(r.overdrawsBalance).toBe(false)
        expect(r.revisedDailyAllowance).toBe(0)
    })

    it('flags a purchase bigger than the whole balance', () => {
        const r = simulatePurchase(base(), 250_000)
        expect(r.consumesReservedFunds).toBe(true)
        expect(r.overdrawsBalance).toBe(true)
    })

    it("does not flag a purchase that fits in today's remaining allowance", () => {
        const r = simulatePurchase(base(), 5_000)
        expect(r.exceedsRemainingToday).toBe(false)
        expect(r.remainingTodayAfter).toBe(5_000)
    })

    it.each([0, -500, 12.5, NaN])('rejects invalid amount %s', (bad) => {
        expect(() => simulatePurchase(base(), bad)).toThrow(RangeError)
    })
})