import { describe, expect, it } from 'vitest'
import { calculateSnapshot } from '../../src/engine/calculateSnapshot'
import { calculateForecast } from '../../src/engine/forecasting'
import {
  dailySpendingSeries,
  linearTrend,
  projectForecasts,
  rollingAverage,
  weightedMovingAverage,
} from '../../src/engine/forecastMethods'
import type { Transaction } from '../../src/types'
import { addDays } from '../../src/utils/dates'
import { makeState, NOW, tx, TODAY } from './helpers'

const spend = (amount: number, daysAgo: number, over: Partial<Transaction> = {}) =>
  tx({ type: 'expense', amount, date: addDays(TODAY, -daysAgo), ...over })

function setup(transactions: Transaction[]) {
  const state = makeState({ transactions })
  const snapshot = calculateSnapshot(state, TODAY, NOW)
  return { state, snapshot, set: projectForecasts(transactions, snapshot, TODAY) }
}
const method = (set: ReturnType<typeof projectForecasts>, id: string) => set.methods.find((m) => m.id === id)!

describe('dailySpendingSeries', () => {
  it('runs oldest to newest, fills quiet days with 0, and leaves today out', () => {
    const series = dailySpendingSeries(
      [spend(500, 3), spend(200, 1), spend(999, 0), spend(777, 4)],
      TODAY,
      3,
    )
    expect(series).toEqual([500, 0, 200]) // 3, 2 and 1 days ago; today and 4 days ago excluded
  })

  it('adds up several purchases in a day, ignores bill payments and nets refunds', () => {
    const series = dailySpendingSeries(
      [
        spend(300, 1),
        spend(200, 1),
        spend(50_000, 1, { commitmentId: 'cm-1' }),
        tx({ type: 'refund', amount: 100, date: addDays(TODAY, -2) }),
        spend(400, 2),
      ],
      TODAY,
      2,
    )
    expect(series).toEqual([300, 500])
  })
})

describe('rollingAverage', () => {
  it("matches the roadmap's example: RM260 over 7 days is RM37.14 a day, RM557.10 over 15 days", () => {
    const week = [2_000, 3_500, 4_000, 2_500, 6_000, 3_000, 5_000]
    expect(rollingAverage(week)).toBe(3_714)
    expect(rollingAverage(week) * 15).toBe(55_710)
  })
  it('is 0 for no data and rounds down to whole sen', () => {
    expect(rollingAverage([])).toBe(0)
    expect(rollingAverage([1, 2])).toBe(1)
  })
})

describe('weightedMovingAverage', () => {
  it('gives the newest day the most weight', () => {
    // (1000x1 + 2000x2 + 3000x3) / (1+2+3) = 14,000 / 6 = 2,333.3
    expect(weightedMovingAverage([1_000, 2_000, 3_000])).toBe(2_333)
    expect(weightedMovingAverage([3_000, 2_000, 1_000])).toBe(1_666) // 10,000 / 6
  })
  it('equals the plain average when every day is the same', () => {
    expect(weightedMovingAverage([700, 700, 700, 700])).toBe(700)
  })
  it('is 0 for no data', () => {
    expect(weightedMovingAverage([])).toBe(0)
  })
})

describe('linearTrend', () => {
  it('finds an exact line', () => {
    const line = linearTrend([1_000, 1_500, 2_000, 2_500, 3_000, 3_500, 4_000])!
    expect(line.slope).toBeCloseTo(500)
    expect(line.intercept).toBeCloseTo(1_000)
  })
  it('has no slope for flat data, and nothing to fit below 2 points', () => {
    expect(linearTrend([900, 900, 900, 900])!.slope).toBeCloseTo(0)
    expect(linearTrend([900])).toBeNull()
    expect(linearTrend([])).toBeNull()
  })
})

describe('projectForecasts', () => {
  it('has nothing to say without history, including a first transaction made today', () => {
    expect(setup([]).set.methods).toEqual([])
    expect(setup([spend(5_000, 0)]).set.methods).toEqual([])
  })

  it('uses only the short methods with under a week of history', () => {
    const { set } = setup([spend(1_000, 3), spend(2_000, 2), spend(3_000, 1)])
    expect(set.methods.map((m) => m.id)).toEqual(['rolling', 'weighted'])
    expect(set.trend).toBeNull()
    expect(method(set, 'rolling').dailyEstimate).toBe(2_000) // averaged over 3 days, not padded to 7
  })

  it('adds the trend from 7 days of history, not 6', () => {
    const days = (n: number) => Array.from({ length: n }, (_, i) => spend(1_000, i + 1))
    expect(setup(days(6)).set.methods.map((m) => m.id)).toEqual(['rolling', 'weighted'])
    expect(setup(days(7)).set.methods.map((m) => m.id)).toEqual(['rolling', 'weighted', 'trend'])
  })

  describe('a week of steadily rising spending (RM10, 15, 20 ... 40)', () => {
    // 20 days remain and RM2,325 is available (RM2,500 less the RM175 already spent).
    const rising = Array.from({ length: 7 }, (_, i) => spend(1_000 + 500 * i, 7 - i))
    const { set } = setup(rising)

    it('projects with the plain average of RM25 a day', () => {
      const m = method(set, 'rolling')
      expect(m.dailyEstimate).toBe(2_500)
      expect(m.projectedRemainingSpend).toBe(50_000) // 2,500 x 20 days
      expect(m.projectedEndAvailable).toBe(182_500) // 232,500 - 50,000
      expect(m.onTrack).toBe(true)
      expect(m.runsOutOn).toBeNull()
    })

    it('projects higher with the weighted average, because recent days were higher', () => {
      // (1000 + 3000 + 6000 + 10000 + 15000 + 21000 + 28000) / 28 = 3,000
      const m = method(set, 'weighted')
      expect(m.dailyEstimate).toBe(3_000)
      expect(m.projectedRemainingSpend).toBe(60_000)
      expect(m.projectedEndAvailable).toBe(172_500)
    })

    it('projects highest with the trend, which keeps climbing RM5 a day', () => {
      // Today is expected at 1,000 + 500 x 7 = 4,500 and each day adds 500:
      // 20 days of 4,500 + 500k for k = 0 to 19 is 90,000 + 500 x 190 = 185,000.
      const m = method(set, 'trend')
      expect(m.dailyEstimate).toBe(4_500)
      expect(m.projectedRemainingSpend).toBe(185_000)
      expect(m.projectedEndAvailable).toBe(47_500)
      expect(set.trend).toBe('rising')
      expect(set.trendPerWeek).toBe(3_500)
    })
  })

  it('says when the money runs out, on the first day the total passes what is available', () => {
    const rising = Array.from({ length: 7 }, (_, i) => spend(1_000 + 500 * i, 7 - i))
    const state = makeState({ transactions: rising })
    const snapshot = { ...calculateSnapshot(state, TODAY, NOW), availableBalance: 20_000 }
    const set = projectForecasts(rising, snapshot, TODAY)
    // Trend: 4,500 + 5,000 + 5,500 = 15,000 after 3 days, and 6,000 more makes 21,000 on day 4 (k = 3).
    expect(method(set, 'trend').runsOutOn).toBe(addDays(TODAY, 3))
    // Rolling: 2,500 a day reaches exactly 20,000 after 8 days, so it only passes it on the 9th (k = 8).
    expect(method(set, 'rolling').runsOutOn).toBe(addDays(TODAY, 8))
    expect(method(set, 'rolling').onTrack).toBe(false)
  })

  it('never predicts negative spending when the trend is falling', () => {
    const falling = [3_000, 2_500, 2_000, 1_500, 1_000, 500].map((amount, i) => spend(amount, 7 - i)) // yesterday 0
    const { set } = setup(falling)
    const m = method(set, 'trend')
    expect(set.trend).toBe('falling')
    expect(m.dailyEstimate).toBe(0) // the line has dropped below zero by today
    expect(m.projectedRemainingSpend).toBe(0)
  })

  it('calls a flat week steady', () => {
    const flat = Array.from({ length: 7 }, (_, i) => spend(2_000, i + 1))
    const { set } = setup(flat)
    expect(set.trend).toBe('steady')
    expect(set.trendPerWeek).toBe(0)
  })

  it('only counts what is left of today against a typical day', () => {
    const flat = Array.from({ length: 7 }, (_, i) => spend(2_500, i + 1))
    const { snapshot, set } = setup([...flat, spend(1_000, 0)])
    expect(snapshot.spentToday).toBe(1_000)
    // Today has RM15 still to come, then 19 more days at RM25.
    expect(method(set, 'rolling').projectedRemainingSpend).toBe(1_500 + 19 * 2_500)
    // Spending more than a typical day already leaves nothing more expected today.
    const over = setup([...flat, spend(9_000, 0)])
    expect(method(over.set, 'rolling').projectedRemainingSpend).toBe(19 * 2_500)
  })

  it('agrees with the forecast already on the dashboard, to the sen', () => {
    const amounts = [1_200, 800, 3_000, 0, 2_500, 4_100, 900, 1_750, 2_200]
    const history = amounts.map((a, i) => spend(a, 9 - i)).filter((t) => t.amount > 0)
    const { state, snapshot, set } = setup([...history, spend(3_000, 0)])
    const existing = calculateForecast(state.transactions, snapshot, TODAY)
    const rolling = method(set, 'rolling')
    expect(rolling.dailyEstimate).toBe(existing.avgDaily7)
    expect(rolling.projectedRemainingSpend).toBe(existing.projectedRemainingSpend)
    expect(rolling.projectedEndAvailable).toBe(existing.projectedEndAvailable)
    expect(rolling.onTrack).toBe(existing.onTrack)
  })

  it('handles the last day of the cycle', () => {
    const flat = Array.from({ length: 7 }, (_, i) => spend(2_000, i + 1))
    const state = makeState({ transactions: flat, payCycle: { id: 'c1', startDate: '2026-12-10', endDate: TODAY, income: 0 } })
    const snapshot = calculateSnapshot(state, TODAY, NOW)
    expect(snapshot.remainingDays).toBe(1)
    expect(method(projectForecasts(flat, snapshot, TODAY), 'rolling').projectedRemainingSpend).toBe(2_000)
  })
})
