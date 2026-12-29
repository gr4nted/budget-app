import { describe, expect, it } from 'vitest'
import {
  categoryTotals,
  compareCycles,
  dailyPoints,
  monthlyBuckets,
  previousCycle,
  summariseRange,
  weeklyBuckets,
} from '../../src/engine/analytics'
import type { PayCycle } from '../../src/types'
import { formatMonthShort, formatMonthYear, startOfMonth, startOfWeek } from '../../src/utils/dates'
import { tx, TODAY } from './helpers'

// TODAY is Monday 2026-12-21.
const spend = (amount: number, date: string, over = {}) => tx({ type: 'expense', amount, date, ...over })
const bill = (amount: number, date: string) => spend(amount, date, { commitmentId: 'cm-1', category: 'Bills' })

describe('week and month helpers', () => {
  it('finds the Monday of a week, with Sunday belonging to the week before', () => {
    expect(startOfWeek('2026-12-21')).toBe('2026-12-21') // Monday
    expect(startOfWeek('2026-12-22')).toBe('2026-12-21') // Tuesday
    expect(startOfWeek('2026-12-27')).toBe('2026-12-21') // Sunday
    expect(startOfWeek('2026-12-28')).toBe('2026-12-28') // next Monday
    expect(startOfWeek('2027-01-01')).toBe('2026-12-28') // across the year end
  })
  it('finds the start of a month and names months', () => {
    expect(startOfMonth('2026-12-21')).toBe('2026-12-01')
    expect(formatMonthShort('2026-02-01')).toBe('Feb')
    expect(formatMonthYear('2026-12-01')).toBe('Dec 2026')
  })
})

describe('dailyPoints', () => {
  const txs = [
    spend(500, '2026-12-19'),
    spend(300, '2026-12-19'),
    spend(200, '2026-12-21'),
    tx({ type: 'refund', amount: 50, date: '2026-12-21' }),
    bill(5_000, '2026-12-20'),
    tx({ type: 'income', amount: 10_000, date: '2026-12-18' }),
    spend(999, '2026-12-22'), // after the range
  ]

  it('gives one point per day, quiet days as 0, bills left out, refunds netted', () => {
    expect(dailyPoints(txs, '2026-12-18', TODAY, false)).toEqual([
      { date: '2026-12-18', spent: 0, income: 10_000 },
      { date: '2026-12-19', spent: 800, income: 0 },
      { date: '2026-12-20', spent: 0, income: 0 },
      { date: '2026-12-21', spent: 150, income: 0 },
    ])
  })
  it('counts bill payments when asked', () => {
    expect(dailyPoints(txs, '2026-12-20', '2026-12-20', true)[0].spent).toBe(5_000)
  })
  it('is empty when the range is backwards', () => {
    expect(dailyPoints(txs, TODAY, '2026-12-18', false)).toEqual([])
  })
})

describe('summariseRange', () => {
  const txs = [spend(500, '2026-12-19'), spend(300, '2026-12-19'), spend(200, '2026-12-21'), bill(5_000, '2026-12-20')]
  it('totals, averages over every day in the range and finds the biggest day', () => {
    const s = summariseRange(dailyPoints(txs, '2026-12-18', TODAY, false))
    expect(s.totalSpent).toBe(1_000)
    expect(s.days).toBe(4)
    expect(s.averagePerDay).toBe(250)
    expect(s.biggestDay).toEqual({ date: '2026-12-19', amount: 800 })
  })
  it('lets a bill be the biggest day once bills are included', () => {
    const s = summariseRange(dailyPoints(txs, '2026-12-18', TODAY, true))
    expect(s.totalSpent).toBe(6_000)
    expect(s.averagePerDay).toBe(1_500)
    expect(s.biggestDay).toEqual({ date: '2026-12-20', amount: 5_000 })
  })
  it('has no biggest day when nothing was spent', () => {
    expect(summariseRange(dailyPoints([], '2026-12-18', TODAY, false)).biggestDay).toBeNull()
    expect(summariseRange([]).averagePerDay).toBe(0)
  })
})

describe('weeklyBuckets', () => {
  const txs = [
    spend(1_000, '2026-12-08'), // Tue, week of 7 Dec
    spend(400, '2026-12-13'), // Sun, still the week of 7 Dec
    spend(700, '2026-12-15'), // week of 14 Dec
    spend(250, '2026-12-21'), // today, week of 21 Dec
    spend(999, '2026-12-22'), // future
  ]
  const weeks = weeklyBuckets(txs, TODAY, 3, false)

  it('runs Monday to Sunday, oldest first, ending with this week', () => {
    expect(weeks.map((w) => w.start)).toEqual(['2026-12-07', '2026-12-14', '2026-12-21'])
    expect(weeks.map((w) => w.end)).toEqual(['2026-12-13', '2026-12-20', '2026-12-27'])
  })
  it('totals each week and ignores anything after today', () => {
    expect(weeks.map((w) => w.spent)).toEqual([1_400, 700, 250])
  })
  it('marks only the running week as partial', () => {
    expect(weeks.map((w) => w.partial)).toEqual([false, false, true])
  })
})

describe('monthlyBuckets', () => {
  const txs = [
    spend(100, '2026-10-31'),
    tx({ type: 'income', amount: 5_000, date: '2026-10-31' }),
    spend(200, '2026-11-01'),
    spend(300, '2026-11-30'),
    spend(400, '2026-12-05'),
    spend(9_999, '2026-12-30'), // future
  ]
  const months = monthlyBuckets(txs, TODAY, 3, false)

  it('covers whole calendar months, including their first and last days', () => {
    expect(months.map((m) => m.start)).toEqual(['2026-10-01', '2026-11-01', '2026-12-01'])
    expect(months.map((m) => m.end)).toEqual(['2026-10-31', '2026-11-30', '2026-12-31'])
    expect(months.map((m) => m.spent)).toEqual([100, 500, 400])
    expect(months.map((m) => m.income)).toEqual([5_000, 0, 0])
  })
  it('marks this month as partial', () => {
    expect(months.map((m) => m.partial)).toEqual([false, false, true])
  })
  it('crosses a year boundary', () => {
    const jan = monthlyBuckets([], '2027-01-10', 3, false)
    expect(jan.map((m) => m.start)).toEqual(['2026-11-01', '2026-12-01', '2027-01-01'])
  })
})

describe('categoryTotals', () => {
  const txs = [
    spend(500, '2026-12-19', { category: 'Food' }),
    spend(300, '2026-12-20', { category: 'Food' }),
    tx({ type: 'refund', amount: 100, category: 'Food', date: '2026-12-20' }),
    spend(800, '2026-12-20', { category: 'Transport' }),
    spend(200, '2026-12-20', { category: 'Shopping' }),
    tx({ type: 'refund', amount: 200, category: 'Shopping', date: '2026-12-21' }),
    bill(3_000, '2026-12-20'),
    spend(777, '2026-12-01', { category: 'Food' }), // before the range
  ]
  it('ranks by total, nets refunds, drops categories that net to nothing and leaves bills out', () => {
    expect(categoryTotals(txs, '2026-12-18', TODAY, false)).toEqual([
      { category: 'Transport', total: 800 },
      { category: 'Food', total: 700 },
    ])
  })
  it('puts bills in their own category when included', () => {
    expect(categoryTotals(txs, '2026-12-18', TODAY, true)[0]).toEqual({ category: 'Bills', total: 3_000 })
  })
})

describe('cycles', () => {
  const cycle = (id: string, startDate: string, endDate: string): PayCycle => ({ id, startDate, endDate, income: 0 })
  const oct = cycle('oct', '2026-10-01', '2026-10-31')
  const prev = cycle('prev', '2026-12-01', '2026-12-09') // 9 days
  const current = cycle('c1', '2026-12-10', '2027-01-09') // 31 days

  it('finds the most recent cycle that ended before the current one', () => {
    expect(previousCycle([oct, prev, current], current)).toEqual(prev)
    expect(previousCycle([current, oct], current)).toEqual(oct)
    expect(previousCycle([current], current)).toBeNull()
  })

  describe('compareCycles', () => {
    const txs = [
      spend(100, '2026-12-01'),
      spend(200, '2026-12-03'),
      spend(50, '2026-12-09'),
      spend(500, '2026-12-10'),
      spend(250, '2026-12-12'),
      spend(100, '2026-12-21'), // today, day 12
      spend(999, '2026-12-25'), // future
    ]
    const c = compareCycles(txs, current, prev, TODAY, false)

    it('runs for as many days as the longer cycle', () => {
      expect(c.rows).toHaveLength(31)
      expect(c.dayOfCycle).toBe(12)
    })
    it('keeps a running total for each cycle by day of cycle', () => {
      expect(c.rows[0]).toEqual({ day: 1, current: 500, previous: 100 })
      expect(c.rows[2]).toEqual({ day: 3, current: 750, previous: 300 })
      expect(c.rows[8]).toEqual({ day: 9, current: 750, previous: 350 })
    })
    it('stops the earlier cycle when it ended and this cycle at today', () => {
      expect(c.rows[9]).toEqual({ day: 10, current: 750, previous: null })
      expect(c.rows[11]).toEqual({ day: 12, current: 850, previous: null })
      expect(c.rows[12]).toEqual({ day: 13, current: null, previous: null })
    })
    it('compares like with like, using the whole earlier cycle once this one is longer', () => {
      expect(c.currentToDate).toBe(850) // the future purchase is not counted
      expect(c.previousToDate).toBe(350)
      expect(c.previousTotal).toBe(350)
    })
    it('compares the same day of each cycle part-way through', () => {
      const day3 = compareCycles(txs, current, prev, '2026-12-12', false)
      expect(day3.dayOfCycle).toBe(3)
      expect(day3.currentToDate).toBe(750)
      expect(day3.previousToDate).toBe(300)
    })
    it('shows nothing for a cycle that has not started', () => {
      const before = compareCycles(txs, current, prev, '2026-12-05', false)
      expect(before.dayOfCycle).toBe(0)
      expect(before.currentToDate).toBe(0)
      expect(before.previousToDate).toBe(0)
      expect(before.rows.every((r) => r.current === null)).toBe(true)
    })
  })
})
