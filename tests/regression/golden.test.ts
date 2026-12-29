import { describe, expect, it } from 'vitest'
import { calculateBudgetProgress } from '../../src/engine/budgets'
import { calculateSnapshot } from '../../src/engine/calculateSnapshot'
import { calculateForecast } from '../../src/engine/forecasting'
import { healthIndicators } from '../../src/engine/healthIndicators'
import { generateInsights } from '../../src/engine/insights'
import type { Budget, SavingsGoal } from '../../src/types'
import { commitment, hold, makeState, NOW, tx, TODAY } from '../unit/helpers'
import { addDays } from '../../src/utils/dates'

/**
 * One fixed month, worked out by hand. If a refactor changes any of these numbers, either the
 * refactor broke the rules in docs/financial-rules.md or the rules changed on purpose and this
 * file should be updated in the same commit, with the reason.
 *
 * Opening balance RM2,500. Cycle 10 Dec to 9 Jan. Today is Monday 21 Dec 2026.
 *   Food RM20 a day for 11 days (10 to 20 Dec) = RM220, a Food refund of RM15, RM25 Food today
 *   Transport RM50, internet bill paid RM80 (a bill payment)
 *   Rent RM400 still due on 25 Dec, headphones on hold RM50, RM100 saved for a goal
 */
function scenario() {
  const food = Array.from({ length: 11 }, (_, i) => tx({ type: 'expense', amount: 2_000, date: addDays('2026-12-10', i) }))
  const state = makeState({
    transactions: [
      ...food,
      tx({ type: 'expense', amount: 5_000, date: '2026-12-15', category: 'Transport' }),
      tx({ type: 'refund', amount: 1_500, date: '2026-12-18' }),
      tx({ type: 'expense', amount: 2_500, date: TODAY }),
      tx({ type: 'expense', amount: 8_000, date: '2026-12-12', category: 'Bills', commitmentId: 'internet' }),
    ],
    commitments: [
      commitment({ id: 'internet', name: 'Internet', amount: 8_000, dueDate: '2026-12-12', status: 'paid' }),
      commitment({ id: 'rent', name: 'Rent', amount: 40_000, dueDate: '2026-12-25' }),
    ],
    wishlistHolds: [hold({ amount: 5_000 })],
    contributions: [{ id: 'c-1', goalId: 'g1', amount: 10_000, date: '2026-12-15', createdAt: NOW }],
  })
  const budgets: Budget[] = [{ id: 'c1:Food', category: 'Food', limit: 30_000, payCycleId: 'c1' }]
  const goals: SavingsGoal[] = [{ id: 'g1', name: 'Laptop', targetAmount: 100_000, createdAt: NOW }]
  const snapshot = calculateSnapshot(state, TODAY, NOW)
  const forecast = calculateForecast(state.transactions, snapshot, TODAY)
  return { state, budgets, goals, snapshot, forecast }
}

describe('golden month', () => {
  it('headline numbers match the hand calculation', () => {
    const { snapshot } = scenario()
    // 250,000 - (22,000 + 5,000 + 2,500 + 8,000) + 1,500
    expect(snapshot.currentBalance).toBe(214_000)
    expect(snapshot.reservedAmount).toBe(40_000)
    expect(snapshot.heldAmount).toBe(5_000)
    expect(snapshot.savedAmount).toBe(10_000)
    expect(snapshot.availableBalance).toBe(159_000)
    expect(snapshot.remainingDays).toBe(20)
    // (159,000 + 2,500 spent today) / 20 days, rounded down
    expect(snapshot.dailyAllowance).toBe(8_075)
    expect(snapshot.remainingToday).toBe(5_575)
    // 22,000 + 5,000 - 1,500 + 2,500 + 8,000: bill payments count as spending in the totals
    expect(snapshot.totalSpent).toBe(36_000)
  })

  it('the Food budget counts spending net of the refund', () => {
    const { state, budgets } = scenario()
    const [food] = calculateBudgetProgress(budgets, state.transactions, state.payCycle, TODAY)
    expect(food.spent).toBe(23_000) // 22,000 - 1,500 + 2,500
    expect(food.percentUsed).toBe(76)
    expect(food.status).toBe('ok')
  })

  it('forecast stays the same', () => {
    expect(scenario().forecast).toMatchInlineSnapshot(`
      {
        "avgDaily14": 2318,
        "avgDaily7": 2500,
        "onTrack": true,
        "projectedEndAvailable": 111500,
        "projectedRemainingSpend": 47500,
        "weekdayAvg": 2500,
        "weekendAvg": 2000,
      }
    `)
  })

  it('health indicators stay the same', () => {
    const { state, snapshot, budgets, goals } = scenario()
    const result = healthIndicators({ state, snapshot, budgets, goals, todayLocal: TODAY })
    expect(result.map((i) => [i.id, i.status, i.headline])).toMatchInlineSnapshot(`
      [
        [
          "consistency",
          "good",
          "Steady",
        ],
        [
          "budgets",
          "good",
          "Within budget",
        ],
        [
          "savings",
          "unknown",
          "10% saved so far",
        ],
        [
          "coverage",
          "good",
          "Bills covered",
        ],
        [
          "projection",
          "good",
          "About RM1,115.00 to RM1,273.92 left",
        ],
      ]
    `)
  })

  it('insights stay the same', () => {
    const { state, snapshot, forecast, budgets, goals } = scenario()
    const result = generateInsights({ state, snapshot, forecast, budgets, goals, todayLocal: TODAY })
    expect(result.map((i) => [i.id, i.severity, i.title])).toMatchInlineSnapshot(`
      [
        [
          "forecast-under",
          "good",
          "You are spending less than your allowance",
        ],
      ]
    `)
  })
})
