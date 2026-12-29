import { describe, it, expect } from 'vitest'
import { calculateBudgetProgress, summariseBudgets } from '../../src/engine/budgets'
import type { Budget } from '../../src/types'
import { makeState, tx, TODAY } from './helpers'

const cycle = makeState().payCycle // id 'c1', 10 Dec to 9 Jan
const budget = (category: string, limit: number, payCycleId = 'c1'): Budget => ({
  id: `b-${category}`,
  category,
  limit,
  payCycleId,
})

describe('calculateBudgetProgress', () => {
  it('reports spent, remaining and percent used', () => {
    const [food] = calculateBudgetProgress(
      [budget('Food', 60_000)],
      [tx({ type: 'expense', amount: 48_000, date: '2026-12-15', category: 'Food' })],
      cycle,
      TODAY,
    )
    expect(food).toMatchObject({ spent: 48_000, remaining: 12_000, percentUsed: 80, status: 'warning' })
  })

  it('is ok below 80%, warning from 80% to exactly 100%, and over beyond the limit', () => {
    const run = (spent: number) =>
      calculateBudgetProgress(
        [budget('Food', 10_000)],
        [tx({ type: 'expense', amount: spent, date: '2026-12-15', category: 'Food' })],
        cycle,
        TODAY,
      )[0]
    expect(run(7_900).status).toBe('ok')
    expect(run(8_000).status).toBe('warning')
    expect(run(10_000).status).toBe('warning') // used up, but not over
    expect(run(10_001).status).toBe('over')
    expect(run(15_000)).toMatchObject({ percentUsed: 150, remaining: -5_000 })
  })

  it('treats a category with no spending as 0% used', () => {
    const [p] = calculateBudgetProgress([budget('Food', 10_000)], [], cycle, TODAY)
    expect(p).toMatchObject({ spent: 0, percentUsed: 0, status: 'ok' })
  })

  it('nets refunds off spending', () => {
    const [p] = calculateBudgetProgress(
      [budget('Shopping', 20_000)],
      [
        tx({ type: 'expense', amount: 15_000, date: '2026-12-15', category: 'Shopping' }),
        tx({ type: 'refund', amount: 5_000, date: '2026-12-16', category: 'Shopping' }),
      ],
      cycle,
      TODAY,
    )
    expect(p.spent).toBe(10_000)
  })

  it('only counts spending inside the cycle', () => {
    const [p] = calculateBudgetProgress(
      [budget('Food', 10_000)],
      [
        tx({ type: 'expense', amount: 9_000, date: '2026-12-01', category: 'Food' }), // earlier cycle
        tx({ type: 'expense', amount: 1_000, date: '2026-12-20', category: 'Food' }),
      ],
      cycle,
      TODAY,
    )
    expect(p.spent).toBe(1_000)
  })

  it('ignores budgets that belong to a different cycle', () => {
    const result = calculateBudgetProgress(
      [budget('Food', 10_000), budget('Bills', 5_000, 'older-cycle')],
      [],
      cycle,
      TODAY,
    )
    expect(result.map((p) => p.budget.category)).toEqual(['Food'])
  })

  it('lists the most used budget first, ties A to Z', () => {
    const result = calculateBudgetProgress(
      [budget('Transport', 10_000), budget('Food', 10_000), budget('Bills', 10_000)],
      [
        tx({ type: 'expense', amount: 9_000, date: '2026-12-15', category: 'Transport' }),
        tx({ type: 'expense', amount: 2_000, date: '2026-12-15', category: 'Food' }),
        tx({ type: 'expense', amount: 2_000, date: '2026-12-15', category: 'Bills' }),
      ],
      cycle,
      TODAY,
    )
    expect(result.map((p) => p.budget.category)).toEqual(['Transport', 'Bills', 'Food'])
  })
})

describe('summariseBudgets', () => {
  it('totals the limits and spending, and counts budgets that are over', () => {
    const progress = calculateBudgetProgress(
      [budget('Food', 10_000), budget('Bills', 10_000)],
      [
        tx({ type: 'expense', amount: 12_000, date: '2026-12-15', category: 'Food' }),
        tx({ type: 'expense', amount: 3_000, date: '2026-12-15', category: 'Bills' }),
      ],
      cycle,
      TODAY,
    )
    expect(summariseBudgets(progress)).toEqual({
      totalLimit: 20_000,
      totalSpent: 15_000,
      percentUsed: 75,
      overCount: 1,
    })
  })

  it('handles no budgets', () => {
    expect(summariseBudgets([])).toEqual({ totalLimit: 0, totalSpent: 0, percentUsed: 0, overCount: 0 })
  })
})
