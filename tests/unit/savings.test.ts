import { describe, it, expect } from 'vitest'
import { calculateGoalProgress, MIN_DAYS_FOR_PACE } from '../../src/engine/savings'
import { calculateSnapshot } from '../../src/engine/calculateSnapshot'
import type { SavingsContribution, SavingsGoal } from '../../src/types'
import { makeState, NOW, TODAY } from './helpers'

const goal = (over: Partial<SavingsGoal> = {}): SavingsGoal => ({
  id: 'g1',
  name: 'Laptop',
  targetAmount: 100_000,
  createdAt: '2026-12-01T00:00:00.000Z',
  ...over,
})
let n = 0
const put = (amount: number, date: string, goalId = 'g1'): SavingsContribution => ({
  id: `c${++n}`,
  goalId,
  amount,
  date,
  createdAt: '2026-12-01T00:00:00.000Z',
})

describe('calculateGoalProgress', () => {
  it('starts at zero with nothing to estimate', () => {
    expect(calculateGoalProgress(goal(), [], TODAY)).toEqual({
      saved: 0,
      remaining: 100_000,
      percent: 0,
      completed: false,
      estimatedCompletion: null,
      requiredPerDay: null,
      daysLeftToTarget: null,
      onTrack: null,
    })
  })

  it('adds contributions, floors the percent and ignores other goals', () => {
    const p = calculateGoalProgress(
      goal(),
      [put(30_000, TODAY), put(12_345, TODAY), put(99_999, TODAY, 'someone-else')],
      TODAY,
    )
    expect(p).toMatchObject({ saved: 42_345, remaining: 57_655, percent: 42, completed: false })
  })

  it('nets withdrawals off and never goes below zero', () => {
    expect(calculateGoalProgress(goal(), [put(10_000, TODAY), put(-4_000, TODAY)], TODAY).saved).toBe(6_000)
    expect(calculateGoalProgress(goal(), [put(1_000, TODAY), put(-5_000, TODAY)], TODAY).saved).toBe(0)
  })

  it('completes at the target and stays at 100% when over-saved', () => {
    const p = calculateGoalProgress(goal(), [put(100_000, TODAY)], TODAY)
    expect(p).toMatchObject({ completed: true, percent: 100, remaining: 0, estimatedCompletion: null })
    expect(calculateGoalProgress(goal(), [put(120_000, TODAY)], TODAY).percent).toBe(100)
  })

  it('estimates completion from the pace so far', () => {
    // RM250 saved over 10 days (12 to 21 Dec inclusive) is RM25 a day; RM750 left is 30 more days.
    const p = calculateGoalProgress(goal(), [put(25_000, '2026-12-12')], TODAY)
    expect(p.estimatedCompletion).toBe('2027-01-20')
  })

  it('rounds the estimate up, so it never promises too early', () => {
    // RM100 over 10 days (RM10 a day). RM900 left is exactly 90 days; RM900.01 left needs a 91st.
    const week = [put(10_000, '2026-12-12')]
    expect(calculateGoalProgress(goal(), week, TODAY).estimatedCompletion).toBe('2027-03-21')
    const slightly = calculateGoalProgress(goal({ targetAmount: 100_001 }), week, TODAY)
    expect(slightly.estimatedCompletion).toBe('2027-03-22')
  })

  it('does not estimate from less than a week of saving', () => {
    const justStarted = [put(50_000, TODAY)]
    expect(calculateGoalProgress(goal(), justStarted, TODAY).estimatedCompletion).toBeNull()
    // The week boundary: day 6 is too early, day 7 is the first estimate.
    expect(calculateGoalProgress(goal(), [put(10_000, '2026-12-16')], TODAY).estimatedCompletion).toBeNull()
    expect(calculateGoalProgress(goal(), [put(10_000, '2026-12-15')], TODAY).estimatedCompletion).not.toBeNull()
    expect(MIN_DAYS_FOR_PACE).toBe(7)
  })

  it('gives no estimate when the pace is too slow to mean anything', () => {
    expect(calculateGoalProgress(goal({ targetAmount: 100_000_000 }), [put(1, '2026-12-01')], TODAY).estimatedCompletion).toBeNull()
  })

  describe('with a target date', () => {
    it('works out the daily amount needed, rounded up', () => {
      const p = calculateGoalProgress(goal({ targetDate: '2027-01-20' }), [put(20_000, TODAY)], TODAY)
      expect(p.daysLeftToTarget).toBe(30)
      expect(p.requiredPerDay).toBe(Math.ceil(80_000 / 30))
    })

    it('is on track when the pace reaches the date, and off track when it does not', () => {
      const fast = calculateGoalProgress(goal({ targetDate: '2027-03-01' }), [put(50_000, '2026-12-12')], TODAY)
      expect(fast.onTrack).toBe(true)
      const slow = calculateGoalProgress(goal({ targetDate: '2026-12-31' }), [put(1_000, '2026-12-12')], TODAY)
      expect(slow.onTrack).toBe(false)
    })

    it('has no verdict before anything is saved, or before a week of pace exists', () => {
      expect(calculateGoalProgress(goal({ targetDate: '2027-03-01' }), [], TODAY).onTrack).toBeNull()
      expect(calculateGoalProgress(goal({ targetDate: '2027-03-01' }), [put(1_000, TODAY)], TODAY).onTrack).toBeNull()
    })

    it('treats a past date as needing the whole remainder today', () => {
      const p = calculateGoalProgress(goal({ targetDate: '2026-12-01' }), [put(20_000, TODAY)], TODAY)
      expect(p.requiredPerDay).toBe(80_000)
    })

    it('is on track once complete', () => {
      const p = calculateGoalProgress(goal({ targetDate: '2027-03-01' }), [put(100_000, TODAY)], TODAY)
      expect(p).toMatchObject({ onTrack: true, requiredPerDay: null })
    })
  })
})

describe('savings and the snapshot', () => {
  it('takes saved money out of what is available, without touching the balance', () => {
    const state = makeState({ contributions: [put(30_000, TODAY)] })
    const s = calculateSnapshot(state, TODAY, NOW)
    expect(s.currentBalance).toBe(250_000)
    expect(s.savedAmount).toBe(30_000)
    expect(s.availableBalance).toBe(220_000)
    expect(s.dailyAllowance).toBe(11_000) // RM2,200 over 20 days
  })

  it('gives the money back when it is withdrawn', () => {
    const state = makeState({ contributions: [put(30_000, TODAY), put(-30_000, TODAY)] })
    const s = calculateSnapshot(state, TODAY, NOW)
    expect(s.savedAmount).toBe(0)
    expect(s.availableBalance).toBe(250_000)
  })
})
