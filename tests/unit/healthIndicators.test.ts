import { describe, expect, it } from 'vitest'
import { calculateSnapshot } from '../../src/engine/calculateSnapshot'
import {
  attentionCount,
  budgetAdherence,
  commitmentCoverage,
  healthIndicators,
  projectedCashPosition,
  savingsProgress,
  spendingConsistency,
  type HealthInput,
} from '../../src/engine/healthIndicators'
import type { Budget, BudgetState, SavingsContribution, SavingsGoal } from '../../src/types'
import { addDays, formatShortDate } from '../../src/utils/dates'
import { commitment, hold, makeState, NOW, tx, TODAY } from './helpers'

// makeState: RM2,500 opening balance, cycle c1 from 2026-12-10 to 2027-01-09. TODAY is 2026-12-21.
const spend = (amount: number, date: string, over = {}) => tx({ type: 'expense', amount, date, ...over })
const ago = (n: number) => addDays(TODAY, -n)

function input(
  overrides: Partial<BudgetState> = {},
  extra: { budgets?: Budget[]; goals?: SavingsGoal[] } = {},
): HealthInput {
  const state = makeState(overrides)
  return { state, snapshot: calculateSnapshot(state, TODAY, NOW), budgets: extra.budgets ?? [], goals: extra.goals ?? [], todayLocal: TODAY }
}

describe('spendingConsistency', () => {
  it('needs a week of history', () => {
    const none = spendingConsistency(input())
    expect(none.status).toBe('unknown')
    expect(none.headline).toBe('Not enough history yet')
    const six = Array.from({ length: 6 }, (_, i) => spend(1_000, ago(i + 1)))
    expect(spendingConsistency(input({ transactions: six })).status).toBe('unknown')
  })

  it('calls an even week steady, ignoring bill payments', () => {
    const week = Array.from({ length: 7 }, (_, i) => spend(1_000, ago(i + 1)))
    const bill = spend(50_000, ago(3), { commitmentId: 'cm-1' })
    const r = spendingConsistency(input({ transactions: [...week, bill] }))
    expect(r.status).toBe('good')
    expect(r.headline).toBe('Steady')
    expect(r.detail).toContain('RM10.00 average over the last 7 days')
  })

  it('calls one huge day among quiet ones uneven', () => {
    // Mean 1,000, spread sqrt(6,000,000) = 2,449, well over the mean. The income only sets the first day.
    const txs = [tx({ type: 'income', amount: 1_000, date: ago(7) }), spend(7_000, ago(1))]
    const r = spendingConsistency(input({ transactions: txs }))
    expect(r.status).toBe('watch')
    expect(r.headline).toBe('Uneven')
    expect(r.detail).toContain('Your biggest day was RM70.00, 100% of the last 7 days of spending.')
  })

  it('looks at no more than the last 14 days', () => {
    const recent = Array.from({ length: 14 }, (_, i) => spend(1_400, ago(i + 1)))
    const old = spend(99_999, ago(20)) // before the window
    const r = spendingConsistency(input({ transactions: [...recent, old] }))
    expect(r.status).toBe('good')
    expect(r.detail).toContain('RM14.00 average over the last 14 days')
  })

  it('has nothing to measure when no money was spent', () => {
    const r = spendingConsistency(input({ transactions: [tx({ type: 'income', amount: 5_000, date: ago(8) })] }))
    expect(r.status).toBe('unknown')
    expect(r.headline).toBe('No spending to measure')
    expect(r.detail).toContain('last 8 days')
  })
})

describe('budgetAdherence', () => {
  const budget = (category: string, limit: number): Budget => ({ id: `b-${category}`, category, limit, payCycleId: 'c1' })
  const run = (budgets: Budget[], txs = [] as ReturnType<typeof spend>[]) =>
    budgetAdherence(input({ transactions: txs }, { budgets }))

  it('has nothing to judge without budgets for this cycle', () => {
    expect(run([]).status).toBe('unknown')
    const old: Budget = { ...budget('Food', 10_000), payCycleId: 'earlier' }
    expect(run([old]).headline).toBe('No budgets set')
  })

  it('is good when nothing is close to a limit', () => {
    const one = run([budget('Food', 10_000)], [spend(2_000, ago(1))])
    expect(one.status).toBe('good')
    expect(one.headline).toBe('Within budget')
    const two = run([budget('Food', 10_000), budget('Transport', 5_000)], [spend(1_000, ago(1)), spend(500, ago(1), { category: 'Transport' })])
    expect(two.headline).toBe('All 2 budgets on track')
    expect(two.detail).toBe('None has reached 80% of its limit.')
  })

  it('asks you to watch a budget at 85%', () => {
    const r = run([budget('Food', 10_000)], [spend(8_500, ago(1))])
    expect(r.status).toBe('watch')
    expect(r.headline).toBe('1 close to the limit')
    expect(r.detail).toBe('Food is at 80% or more of its limit.')
  })

  it('watches when a minority of budgets are over, and is concerned at half or more', () => {
    const three = [budget('Food', 10_000), budget('Transport', 10_000), budget('Shopping', 10_000)]
    const one = run(three, [spend(12_000, ago(1))])
    expect(one.status).toBe('watch')
    expect(one.headline).toBe('1 of 3 over budget')
    expect(one.detail).toBe('Food is over its limit.')

    const two = run(three, [spend(12_000, ago(1)), spend(15_000, ago(1), { category: 'Shopping' })])
    expect(two.status).toBe('concern')
    expect(two.headline).toBe('2 of 3 over budget')
    expect(two.detail).toBe('Shopping and Food are over their limit.') // most used first

    const half = run([budget('Food', 10_000), budget('Transport', 10_000)], [spend(12_000, ago(1))])
    expect(half.status).toBe('concern') // 1 of 2
  })
})

describe('savingsProgress', () => {
  const goal = (over: Partial<SavingsGoal> = {}): SavingsGoal => ({
    id: 'g1',
    name: 'Laptop',
    targetAmount: 100_000,
    createdAt: '2026-12-01T00:00:00.000Z',
    ...over,
  })
  let n = 0
  const put = (amount: number, date: string, goalId = 'g1'): SavingsContribution => ({
    id: `sc${++n}`,
    goalId,
    amount,
    date,
    createdAt: '2026-12-01T00:00:00.000Z',
  })
  const run = (goals: SavingsGoal[], contributions: SavingsContribution[]) => savingsProgress(input({ contributions }, { goals }))

  it('has nothing to judge without goals', () => {
    expect(run([], []).status).toBe('unknown')
  })

  it('shows progress but cannot judge pace without a target date', () => {
    const r = run([goal()], [put(25_000, ago(1))])
    expect(r.headline).toBe('25% saved so far')
    expect(r.status).toBe('unknown')
  })

  it('is good when the pace reaches the target date', () => {
    // 7,000 saved over 7 days: 93,000 left at 1,000 a day is 93 days. The target date is in 100.
    const r = run([goal({ targetDate: addDays(TODAY, 100) })], [put(7_000, ago(6))])
    expect(r.status).toBe('good')
    expect(r.headline).toBe('7% saved so far')
  })

  it('is a concern when the only goal is behind', () => {
    const r = run([goal({ targetDate: addDays(TODAY, 30) })], [put(7_000, ago(6))]) // needs 93 days, has 30
    expect(r.status).toBe('concern')
    expect(r.detail).toBe('Laptop is behind pace for its target date.')
  })

  it('is a watch when one goal is behind and another is fine', () => {
    const goals = [goal({ targetDate: addDays(TODAY, 30) }), goal({ id: 'g2', name: 'Trip', targetDate: addDays(TODAY, 100) })]
    const r = run(goals, [put(7_000, ago(6)), put(7_000, ago(6), 'g2')])
    expect(r.status).toBe('watch')
    expect(r.headline).toBe('7% saved so far') // 14,000 of 200,000
    expect(r.detail).toBe('Laptop is behind pace for its target date.')
  })

  it('counts a finished goal as fine', () => {
    const r = run([goal()], [put(100_000, ago(1))])
    expect(r.status).toBe('good')
    expect(r.headline).toBe('100% saved so far')
  })
})

describe('commitmentCoverage', () => {
  const run = (overrides: Partial<BudgetState>) => commitmentCoverage(input(overrides))
  const due = formatShortDate('2027-01-09')
  const save = (amount: number): SavingsContribution => ({ id: 'sc', goalId: 'g1', amount, date: ago(1), createdAt: '2026-12-01T00:00:00.000Z' })

  it('is fine with no bills left to pay, including paid, skipped and later ones', () => {
    expect(run({}).headline).toBe('No bills due this cycle')
    const out = [commitment({ amount: 100_000, status: 'paid' }), commitment({ amount: 100_000, dueDate: '2027-02-01' })]
    expect(run({ commitments: out }).status).toBe('good')
  })

  it('is good when you have at least one and a half times what the bills need', () => {
    const r = run({ commitments: [commitment({ amount: 100_000 })] }) // RM2,500 against RM1,000
    expect(r.status).toBe('good')
    expect(r.headline).toBe('Bills covered')
    expect(r.detail).toBe(`You have RM2,500.00 for RM1,000.00 of bills due by ${due}.`)
  })

  it('treats exactly 1.5 times as good and a sen below as little to spare', () => {
    const bills = [commitment({ amount: 100_000 })]
    expect(run({ commitments: bills, contributions: [save(100_000)] }).status).toBe('good') // 150,000 funds
    expect(run({ commitments: bills, contributions: [save(100_001)] }).status).toBe('watch') // 149,999
  })

  it('watches when covered with little to spare', () => {
    const r = run({ commitments: [commitment({ amount: 200_000 })] }) // 250,000 against 200,000
    expect(r.status).toBe('watch')
    expect(r.headline).toBe('Covered, with little to spare')
  })

  it('is a concern when the bills are more than you have', () => {
    const r = run({ commitments: [commitment({ amount: 300_000 })] })
    expect(r.status).toBe('concern')
    expect(r.headline).toBe('Short by RM500.00')
    expect(r.detail).toBe(`Bills due by ${due} come to RM3,000.00, and you have RM2,500.00 available for them after goals and holds.`)
  })

  it('does not count money held for a wishlist item as available for bills', () => {
    const r = run({ commitments: [commitment({ amount: 100_000 })], wishlistHolds: [hold({ amount: 200_000 })] })
    expect(r.status).toBe('concern') // 50,000 left against 100,000 of bills
    expect(r.headline).toBe('Short by RM500.00')
  })

  it('mentions an overdue bill, and flags it even when covered', () => {
    const r = run({ commitments: [commitment({ amount: 100_000, dueDate: '2026-12-20' })] })
    expect(r.status).toBe('watch')
    expect(r.headline).toBe('Covered, but a bill is overdue')
    expect(r.detail).toContain('1 bill is overdue.')
  })
})

describe('projectedCashPosition', () => {
  // A rising week (RM10, 15 ... 40). With RM2,325 available the three estimates end at
  // RM1,825.00 (rolling), RM1,725.00 (weighted) and RM475.00 (trend).
  const rising = Array.from({ length: 7 }, (_, i) => spend(1_000 + 500 * i, ago(7 - i)))
  const run = (overrides: Partial<BudgetState>) => projectedCashPosition(input({ transactions: rising, ...overrides }))

  it('has no forecast without history', () => {
    const r = projectedCashPosition(input())
    expect(r.status).toBe('unknown')
    expect(r.headline).toBe('No forecast yet')
  })

  it('is good when every estimate leaves money', () => {
    const r = run({})
    expect(r.status).toBe('good')
    expect(r.headline).toBe('About RM475.00 to RM1,825.00 left')
    expect(r.detail).toBe('Every estimate ends the cycle with money to spare.')
  })

  it('gives one figure when the estimates agree', () => {
    const flat = Array.from({ length: 3 }, (_, i) => spend(1_000, ago(i + 1)))
    const r = projectedCashPosition(input({ transactions: flat })) // 247,000 less 20 days of 1,000
    expect(r.headline).toBe('About RM2,270.00 left')
  })

  it('watches when only some estimates run out', () => {
    // A RM1,000 hold leaves RM1,325 available: rolling ends RM825 up, weighted RM725 up, trend RM525 short.
    const r = run({ wishlistHolds: [hold({ amount: 100_000 })] })
    expect(r.status).toBe('watch')
    expect(r.headline).toBe('Between RM525.00 short and RM825.00 left')
    // The trend's running total first passes 132,500 on its 17th day.
    expect(r.detail).toBe(`Some estimates run out of money before the cycle ends. Money runs out around ${formatShortDate(addDays(TODAY, 16))} at the earliest.`)
  })

  it('is a concern when every estimate runs out', () => {
    // A RM2,000 hold leaves RM325: the trend passes it on its 6th day, before the other two.
    const r = run({ wishlistHolds: [hold({ amount: 200_000 })] })
    expect(r.status).toBe('concern')
    expect(r.headline).toBe('About RM175.00 to RM1,525.00 short')
    expect(r.detail).toBe(`Every estimate runs out of money before the cycle ends. Money runs out around ${formatShortDate(addDays(TODAY, 5))} at the earliest.`)
  })
})

describe('healthIndicators', () => {
  it('returns the five measures in a fixed order, with no combined score', () => {
    const result = healthIndicators(input())
    expect(result.map((i) => i.id)).toEqual(['consistency', 'budgets', 'savings', 'coverage', 'projection'])
    expect(result.map((i) => i.status)).toEqual(['unknown', 'unknown', 'unknown', 'good', 'unknown'])
    expect(Object.keys(result[0]).sort()).toEqual(['detail', 'headline', 'id', 'link', 'status', 'title'])
  })

  it('counts only watch and concern as needing attention', () => {
    const make = (status: 'good' | 'watch' | 'concern' | 'unknown') => ({ ...healthIndicators(input())[0], status })
    expect(attentionCount([make('good'), make('unknown')])).toBe(0)
    expect(attentionCount([make('watch'), make('concern'), make('good'), make('unknown')])).toBe(2)
  })
})
