import { describe, expect, it } from 'vitest'
import { calculateSnapshot } from '../../src/engine/calculateSnapshot'
import { calculateForecast } from '../../src/engine/forecasting'
import { generateInsights, weeklyComparison, type Insight } from '../../src/engine/insights'
import type { Budget, BudgetState, Commitment, SavingsGoal, Transaction } from '../../src/types'
import { addDays } from '../../src/utils/dates'
import { commitment, makeState, NOW, tx, TODAY } from './helpers'

function run(
  over: Partial<BudgetState> = {},
  extra: { budgets?: Budget[]; goals?: SavingsGoal[] } = {},
): Insight[] {
  const state = makeState(over)
  const snapshot = calculateSnapshot(state, TODAY, NOW)
  const forecast = calculateForecast(state.transactions, snapshot, TODAY)
  return generateInsights({ state, snapshot, forecast, budgets: extra.budgets ?? [], goals: extra.goals ?? [], todayLocal: TODAY })
}
const ids = (list: Insight[]) => list.map((i) => i.id)
const byPrefix = (list: Insight[], prefix: string) => list.find((i) => i.id.startsWith(prefix))
/** Just the week-on-week insights. */
const trends = (list: Insight[]) => ids(list).filter((id) => id.startsWith('week') || id.startsWith('category'))

const expense = (amount: number, date: string, category = 'Food', over: Partial<Transaction> = {}) =>
  tx({ type: 'expense', amount, date, category, ...over })
/** An income entry that is never counted as spending, but marks how far back history goes. */
const history = (date: string) => tx({ type: 'income', amount: 1, date, category: 'Allowance' })

describe('weeklyComparison', () => {
  it('uses the 7 full days before today, and the 7 before that', () => {
    const week = weeklyComparison(
      [
        expense(1, addDays(TODAY, 0)), // today: left out
        expense(10, addDays(TODAY, -1)), // this week, newest day
        expense(100, addDays(TODAY, -7)), // this week, oldest day
        expense(1_000, addDays(TODAY, -8)), // last week, newest day
        expense(10_000, addDays(TODAY, -14)), // last week, oldest day
        expense(100_000, addDays(TODAY, -15)), // too old
      ],
      TODAY,
    )
    expect(week.thisWeek).toBe(110)
    expect(week.lastWeek).toBe(11_000)
  })

  it('needs history reaching back 14 days before it claims two weeks', () => {
    expect(weeklyComparison([history(addDays(TODAY, -14))], TODAY).hasTwoWeeks).toBe(true)
    expect(weeklyComparison([history(addDays(TODAY, -13))], TODAY).hasTwoWeeks).toBe(false)
    expect(weeklyComparison([], TODAY).hasTwoWeeks).toBe(false)
  })

  it('ignores bill payments and nets refunds', () => {
    const week = weeklyComparison(
      [
        expense(50_000, '2026-12-18', 'Bills', { commitmentId: 'cm-1' }),
        expense(16_000, '2026-12-18'),
        tx({ type: 'refund', amount: 6_000, date: '2026-12-19', category: 'Food' }),
      ],
      TODAY,
    )
    expect(week.thisWeek).toBe(10_000)
    expect(week.categories).toEqual([{ category: 'Food', thisWeek: 10_000, lastWeek: 0 }])
  })

  it('lists categories biggest this week first, ties A to Z', () => {
    const week = weeklyComparison(
      [expense(5, '2026-12-18', 'Transport'), expense(5, '2026-12-18', 'Food'), expense(9, '2026-12-18', 'Shopping')],
      TODAY,
    )
    expect(week.categories.map((c) => c.category)).toEqual(['Shopping', 'Food', 'Transport'])
  })
})

describe('quiet by default', () => {
  it('says nothing for a brand new budget', () => {
    expect(run()).toEqual([])
  })
})

describe('bills', () => {
  const bill = (over: Partial<Commitment>) => commitment({ amount: 50_000, ...over })

  it('flags an overdue bill as an alert', () => {
    const [i] = run({ commitments: [bill({ dueDate: '2026-12-18' })] })
    expect(i).toMatchObject({ severity: 'alert', title: 'Rent is overdue', to: '/bills' })
    expect(i.detail).toBe('RM500.00 was due on 18 Dec.')
  })

  it('warns when a bill is due today, tomorrow or within 3 days, not later', () => {
    const title = (days: number) =>
      byPrefix(run({ commitments: [bill({ dueDate: addDays(TODAY, days) })] }), 'bill-soon')?.title
    expect(title(0)).toBe('Rent is due today')
    expect(title(1)).toBe('Rent is due in 1 day')
    expect(title(3)).toBe('Rent is due in 3 days')
    expect(title(4)).toBeUndefined()
  })

  it('ignores bills that are paid or skipped', () => {
    for (const status of ['paid', 'skipped'] as const) {
      expect(run({ commitments: [bill({ dueDate: '2026-12-18', status })] })).toEqual([])
    }
  })
})

describe('budgets', () => {
  const food = (limit: number): Budget => ({ id: 'b1', category: 'Food', limit, payCycleId: 'c1' })
  const spendFood = (amount: number) => ({ transactions: [expense(amount, '2026-12-15')] })

  it('alerts when over budget, with the overspend', () => {
    const i = byPrefix(run(spendFood(12_000), { budgets: [food(10_000)] }), 'budget-over')
    expect(i).toMatchObject({ severity: 'alert', title: 'Food is over budget', to: '/budgets' })
    expect(i!.detail).toBe('RM120.00 spent of RM100.00, over by RM20.00.')
  })

  it('warns from 80% up to the limit', () => {
    const i = byPrefix(run(spendFood(8_500), { budgets: [food(10_000)] }), 'budget-near')
    expect(i).toMatchObject({ severity: 'warning', title: 'Food is at 85% of its budget' })
    expect(i!.detail).toBe('RM15.00 left for the next 20 days.')
    expect(byPrefix(run(spendFood(10_000), { budgets: [food(10_000)] }), 'budget-near')).toBeDefined() // used up, not over
  })

  it('says nothing below 80%, or for a budget from another cycle', () => {
    expect(byPrefix(run(spendFood(7_900), { budgets: [food(10_000)] }), 'budget-')).toBeUndefined()
    expect(byPrefix(run(spendFood(20_000), { budgets: [{ ...food(10_000), payCycleId: 'old' }] }), 'budget-')).toBeUndefined()
  })
})

describe('the cycle forecast', () => {
  const dailySpend = (amount: number) =>
    Array.from({ length: 7 }, (_, i) => expense(amount, addDays(TODAY, -(i + 1))))

  it('alerts when the recent pace will run out of money, and says when', () => {
    // RM1,000 left after a week of RM100 a day. At that pace it lasts 3 more days, but 20 remain.
    const i = byPrefix(run({ transactions: dailySpend(10_000), accounts: [{ id: 'a1', name: 'Main', openingBalance: 100_000, createdAt: NOW }] }), 'forecast-short')
    expect(i).toMatchObject({ severity: 'alert', title: 'At this pace you will run short' })
    // Spent 700, so RM300 is left: 3 days at RM100, so it runs out on 24 Dec.
    expect(i!.detail).toContain('around 24 Dec 2026')
    // Projected: 100 left today + 19 days x 100 = 2,000 needed against 300 available: RM1,700 short.
    expect(i!.detail).toContain('RM1,700.00 shortfall')
    expect(i!.detail).toContain('RM15.00 a day') // 300 / 20 days
  })

  it('says so plainly when the money is already gone', () => {
    const i = byPrefix(run({ transactions: dailySpend(10_000), accounts: [{ id: 'a1', name: 'Main', openingBalance: 70_000, createdAt: NOW }] }), 'forecast-short')
    expect(i!.detail).toContain('already used all your available money')
  })

  it('praises spending well under the allowance, but not when merely on track', () => {
    expect(ids(run({ transactions: dailySpend(1_000) }))).toContain('forecast-under')
    expect(ids(run({ transactions: dailySpend(10_000) }))).not.toContain('forecast-under')
  })

  it('says nothing about the forecast with no spending history', () => {
    expect(run()).toEqual([])
  })
})

describe('savings goals', () => {
  const goal = (over: Partial<SavingsGoal> = {}): SavingsGoal => ({
    id: 'g1', name: 'Laptop', targetAmount: 100_000, targetDate: '2026-12-31', createdAt: NOW, ...over,
  })
  const saved = (amount: number) => ({ contributions: [{ id: 'c1', goalId: 'g1', amount, date: '2026-12-11', createdAt: NOW }] })

  it('warns when the pace misses the target date, with the daily amount needed', () => {
    const i = byPrefix(run(saved(1_000), { goals: [goal()] }), 'goal-behind')
    expect(i).toMatchObject({ severity: 'warning', title: 'Laptop is behind pace', to: '/goals' })
    expect(i!.detail).toBe('Saving RM99.00 a day would reach it by 31 Dec 2026.') // RM990 over 10 days
  })

  it('says nothing when on track, without a date, or without a pace yet', () => {
    expect(byPrefix(run(saved(50_000), { goals: [goal({ targetDate: '2027-01-31' })] }), 'goal-')).toBeUndefined()
    expect(byPrefix(run(saved(1_000), { goals: [goal({ targetDate: undefined })] }), 'goal-')).toBeUndefined()
    expect(byPrefix(run({}, { goals: [goal()] }), 'goal-')).toBeUndefined()
  })
})

describe('week on week', () => {
  // `history` makes sure two full weeks are covered. Last week is 7 to 13 Dec, this week 14 to 20 Dec.
  const weeks = (lastWeek: Transaction[], thisWeek: Transaction[]) => ({
    transactions: [history('2026-12-07'), ...lastWeek, ...thisWeek],
  })

  it('flags a big rise overall and in the category', () => {
    const list = run(weeks([expense(10_000, '2026-12-10')], [expense(16_000, '2026-12-18')]))
    const up = list.find((i) => i.id === 'week-up')!
    expect(up).toMatchObject({ severity: 'warning', title: 'Your daily spending is up 60% on last week' })
    expect(up.detail).toBe('About RM22.85 a day, against RM14.28.') // floor(16,000 / 7) and floor(10,000 / 7)
    const cat = list.find((i) => i.id === 'category-up-Food')!
    expect(cat).toMatchObject({ severity: 'info', title: 'Food is up 60% on last week' })
    expect(cat.detail).toBe('RM160.00 over the last 7 days, against RM100.00 the week before.')
  })

  it('flags a big fall as good news', () => {
    const list = run(weeks([expense(20_000, '2026-12-10')], [expense(10_000, '2026-12-18')]))
    expect(list.find((i) => i.id === 'week-down')).toMatchObject({ severity: 'good', title: 'Your daily spending is down 50% on last week' })
    expect(ids(list)).toContain('category-down-Food')
  })

  it('ignores small changes: under 25%, or under RM20', () => {
    expect(trends(run(weeks([expense(10_000, '2026-12-10')], [expense(11_000, '2026-12-18')])))).toEqual([])
    // +200% but only RM10 more
    expect(trends(run(weeks([expense(500, '2026-12-10')], [expense(1_500, '2026-12-18')])))).toEqual([])
    // RM100 more but only +10%
    expect(trends(run(weeks([expense(100_000, '2026-12-10')], [expense(110_000, '2026-12-18')])))).toEqual([])
  })

  it('needs two weeks of history', () => {
    const list = run({ transactions: [expense(10_000, '2026-12-10'), expense(30_000, '2026-12-18')] })
    expect(trends(list)).toEqual([])
  })

  it('ignores bill payments, so rent does not look like a spending spike', () => {
    const list = run(weeks([expense(10_000, '2026-12-10')], [expense(10_000, '2026-12-18'), expense(80_000, '2026-12-19', 'Bills', { commitmentId: 'cm-1' })]))
    expect(trends(list)).toEqual([])
  })

  it('nets refunds against spending', () => {
    const refund = tx({ type: 'refund', amount: 6_000, date: '2026-12-19', category: 'Food' })
    const list = run(weeks([expense(10_000, '2026-12-10')], [expense(16_000, '2026-12-18'), refund]))
    expect(ids(list)).not.toContain('week-up')
  })

  it('does not compare a category that had no spending last week', () => {
    const list = run(weeks([expense(10_000, '2026-12-10')], [expense(10_000, '2026-12-18'), expense(50_000, '2026-12-18', 'Shopping')]))
    expect(ids(list)).not.toContain('category-up-Shopping')
  })

  it('names at most the two biggest rises', () => {
    const last = ['Food', 'Shopping', 'Transport'].map((c) => expense(10_000, '2026-12-10', c))
    const now = [expense(15_000, '2026-12-18', 'Food'), expense(30_000, '2026-12-18', 'Shopping'), expense(20_000, '2026-12-18', 'Transport')]
    const list = run(weeks(last, now))
    expect(ids(list).filter((i) => i.startsWith('category-up'))).toEqual(['category-up-Shopping', 'category-up-Transport'])
  })
})

describe('ordering', () => {
  it('puts alerts first, then warnings, info and good news', () => {
    const state = {
      commitments: [commitment({ amount: 50_000, dueDate: '2026-12-18' }), commitment({ amount: 20_000, dueDate: '2026-12-22' })],
      transactions: [history('2026-12-07'), expense(10_000, '2026-12-10'), expense(16_000, '2026-12-18'), expense(30_000, '2026-12-10', 'Shopping'), expense(10_000, '2026-12-18', 'Shopping')],
    }
    const severities = run(state).map((i) => i.severity)
    const rank = { alert: 0, warning: 1, info: 2, good: 3 }
    expect(severities.length).toBeGreaterThan(3)
    expect(severities).toEqual([...severities].sort((a, b) => rank[a] - rank[b]))
    expect(severities[0]).toBe('alert')
  })
})
