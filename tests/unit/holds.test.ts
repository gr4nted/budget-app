import { describe, expect, it } from 'vitest'
import { amountNotSpent, hoursLeft, splitHolds } from '../../src/engine/holds'
import { buildHold, describeGuardrailReason, HOLD_DURATION_MS } from '../../src/engine/impulseGuardrail'
import { goalImpactOfSaving } from '../../src/engine/savings'
import type { SavingsContribution, SavingsGoal } from '../../src/types'
import { hold, NOW, TODAY } from './helpers'

// NOW is 04:00 UTC on 21 Dec. `hold()` defaults to created 02:00 and expiring 02:00 the next day.
describe('splitHolds', () => {
  it('separates active, ready to decide and resolved', () => {
    const active = hold({ amount: 100 })
    const ready = hold({ amount: 200, createdAt: '2026-12-19T02:00:00.000Z', expiresAt: '2026-12-20T02:00:00.000Z' })
    const bought = hold({ amount: 300, status: 'purchased' })
    const result = splitHolds([bought, ready, active], NOW)
    expect(result.active).toEqual([active])
    expect(result.ready).toEqual([ready])
    expect(result.resolved).toEqual([bought])
  })

  it('treats the exact expiry moment as expired', () => {
    const h = hold({ amount: 100, expiresAt: NOW })
    expect(splitHolds([h], NOW).ready).toEqual([h])
  })

  it('orders active holds by soonest expiry and resolved ones newest first', () => {
    const later = hold({ amount: 1, expiresAt: '2026-12-22T09:00:00.000Z' })
    const sooner = hold({ amount: 2, expiresAt: '2026-12-21T09:00:00.000Z' })
    expect(splitHolds([later, sooner], NOW).active).toEqual([sooner, later])
    const old = hold({ amount: 1, status: 'skipped', createdAt: '2026-12-01T00:00:00.000Z' })
    const recent = hold({ amount: 2, status: 'skipped', createdAt: '2026-12-10T00:00:00.000Z' })
    expect(splitHolds([old, recent], NOW).resolved).toEqual([recent, old])
  })
})

describe('hoursLeft', () => {
  it('rounds up and never shows less than one hour while active', () => {
    expect(hoursLeft(hold({ amount: 1, expiresAt: '2026-12-21T09:30:00.000Z' }), NOW)).toBe(6) // 5.5 hours
    expect(hoursLeft(hold({ amount: 1, expiresAt: '2026-12-21T04:05:00.000Z' }), NOW)).toBe(1)
  })
})

describe('amountNotSpent', () => {
  it('counts skipped items and money moved to goals, not purchases or open holds', () => {
    expect(
      amountNotSpent([
        hold({ amount: 1_000, status: 'skipped' }),
        hold({ amount: 2_000, status: 'skipped_to_goal' }),
        hold({ amount: 4_000, status: 'purchased' }),
        hold({ amount: 8_000, status: 'holding' }),
      ]),
    ).toBe(3_000)
  })
})

describe('buildHold', () => {
  it('expires exactly 24 hours later and starts as holding', () => {
    const h = buildHold({ id: 'h1', itemName: 'Headphones', amount: 25_000, category: 'Shopping', nowIso: NOW })
    expect(Date.parse(h.expiresAt) - Date.parse(h.createdAt)).toBe(HOLD_DURATION_MS)
    expect(h).toMatchObject({ status: 'holding', category: 'Shopping', amount: 25_000 })
  })
  it('rejects an amount that is not positive whole sen', () => {
    expect(() => buildHold({ id: 'h', itemName: 'x', amount: 0, category: 'Shopping', nowIso: NOW })).toThrow()
    expect(() => buildHold({ id: 'h', itemName: 'x', amount: 1.5, category: 'Shopping', nowIso: NOW })).toThrow()
  })
})

describe('describeGuardrailReason', () => {
  it('uses the configured limits in the wording', () => {
    expect(describeGuardrailReason('exceeds_percent_of_available')).toContain('30%')
    expect(describeGuardrailReason('exceeds_daily_allowance_multiple')).toContain('2 days')
    expect(describeGuardrailReason('exceeds_percent_of_available', { maxPercentOfAvailable: 10, maxAllowanceMultiple: 5 })).toContain('10%')
  })
})

describe('goalImpactOfSaving', () => {
  const goal: SavingsGoal = { id: 'g1', name: 'Laptop', targetAmount: 100_000, createdAt: NOW }
  const past: SavingsContribution = { id: 'c1', goalId: 'g1', amount: 10_000, date: '2026-12-11', createdAt: NOW }

  it('shows the percentage before and after, without saving anything', () => {
    const impact = goalImpactOfSaving(goal, [past], 20_000, TODAY)
    expect(impact.before.percent).toBe(10)
    expect(impact.after.percent).toBe(30)
    expect(impact.after.saved).toBe(30_000)
  })

  it('works out how many days sooner the goal finishes', () => {
    // History runs 11 to 21 Dec inclusive: 11 days, RM100 saved, so RM900 left takes
    // ceil(90,000 * 11 / 10,000) = 99 days. After adding RM200 it is RM300 over 11 days,
    // and RM700 left takes ceil(70,000 * 11 / 30,000) = 26 days.
    const impact = goalImpactOfSaving(goal, [past], 20_000, TODAY)
    expect(impact.daysSooner).toBe(99 - 26)
  })

  it('has no days figure when there is no pace to compare yet', () => {
    expect(goalImpactOfSaving(goal, [], 20_000, TODAY).daysSooner).toBeNull()
  })

  it('handles an amount that completes the goal', () => {
    const impact = goalImpactOfSaving(goal, [past], 90_000, TODAY)
    expect(impact.after).toMatchObject({ completed: true, percent: 100 })
    expect(impact.daysSooner).toBeNull()
  })
})
