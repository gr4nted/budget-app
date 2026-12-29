import { describe, it, expect } from 'vitest'
import { calculateSnapshot } from '../../src/engine/calculateSnapshot'
import { calculateForecast } from '../../src/engine/forecasting'
import type { Transaction } from '../../src/types'
import { commitment, makeState, NOW, tx, TODAY } from './helpers'

// The roadmap's week: RM20, 35, 40, 25, 60, 30, 50 from Mon 14 Dec to Sun 20 Dec.
const week = (): Transaction[] =>
    [2_000, 3_500, 4_000, 2_500, 6_000, 3_000, 5_000].map((amount, i) =>
        tx({ type: 'expense', amount, date: `2026-12-${14 + i}` }),
    )

const stateWith = (transactions: Transaction[], opening = 300_000) =>
    makeState({
        accounts: [{ ...makeState().accounts[0], openingBalance: opening }],
        transactions,
        payCycle: { id: 'c1', startDate: '2026-12-10', endDate: '2027-01-04', income: 0 }, // 15 days left
    })

const run = (state: ReturnType<typeof stateWith>) => {
    const snapshot = calculateSnapshot(state, TODAY, NOW)
    return { snapshot, forecast: calculateForecast(state.transactions, snapshot, TODAY) }
}

describe('calculateForecast', () => {
    it('matches the roadmap example (RM37.14 a day, RM557.10 projected)', () => {
        const { snapshot, forecast } = run(stateWith(week()))
        expect(snapshot.remainingDays).toBe(15)
        expect(forecast.avgDaily7).toBe(3_714)
        expect(forecast.projectedRemainingSpend).toBe(55_710)
        expect(forecast.projectedEndAvailable).toBe(snapshot.availableBalance - 55_710)
        expect(forecast.onTrack).toBe(true)
    })

    it('splits weekday and weekend averages', () => {
        const { forecast } = run(stateWith(week()))
        expect(forecast.weekdayAvg).toBe(3_600) // Mon to Fri
        expect(forecast.weekendAvg).toBe(4_000) // Sat and Sun
    })

    it('flags a cycle that is heading for a shortfall', () => {
        const { forecast } = run(stateWith(week(), 60_000))
        expect(forecast.onTrack).toBe(false)
        expect(forecast.projectedEndAvailable).toBeLessThan(0)
    })

    it('only projects the unspent part of today', () => {
        const spent = [...week(), tx({ type: 'expense', amount: 1_000, date: TODAY })]
        const { forecast } = run(stateWith(spent))
        expect(forecast.projectedRemainingSpend).toBe(3_714 - 1_000 + 3_714 * 14)
    })

    it('averages over the history available instead of padding with zeros', () => {
        const { forecast } = run(stateWith([tx({ type: 'expense', amount: 3_000, date: '2026-12-18' })]))
        expect(forecast.avgDaily7).toBe(1_000) // 3 days of history: 12-18, 12-19, 12-20
    })

    it('returns zeros when there is no history', () => {
        const { snapshot, forecast } = run(stateWith([]))
        expect(forecast.avgDaily7).toBe(0)
        expect(forecast.avgDaily14).toBe(0)
        expect(forecast.projectedRemainingSpend).toBe(0)
        expect(forecast.projectedEndAvailable).toBe(snapshot.availableBalance)
    })

    it('ignores commitment payments and nets off refunds', () => {
        const noisy = [
            ...week(),
            tx({ type: 'expense', amount: 90_000, date: '2026-12-15', commitmentId: 'rent' }),
            tx({ type: 'refund', amount: 1_000, date: '2026-12-16' }),
        ]
        const { forecast } = run(stateWith(noisy))
        expect(forecast.avgDaily7).toBe(Math.floor(25_000 / 7))
    })

    it('does not reserve anything extra for paid commitments', () => {
        const state = stateWith(week())
        state.commitments = [commitment({ amount: 10_000, status: 'paid' })]
        const { snapshot } = run(state)
        expect(snapshot.reservedAmount).toBe(0)
    })
})