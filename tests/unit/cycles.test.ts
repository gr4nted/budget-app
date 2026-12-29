import { describe, expect, it } from 'vitest'
import { copyBudgets, planCycleEdit, planNewCycle, presetEndDate, suggestNextCycle } from '../../src/engine/cycles'
import type { Budget, PayCycle } from '../../src/types'

const cycle = (start: string, end: string): PayCycle => ({ id: `cycle-${start}`, startDate: start, endDate: end, income: 0 })

describe('presetEndDate', () => {
  it('weekly and fortnightly include the start day', () => {
    expect(presetEndDate('2026-12-22', 'weekly')).toBe('2026-12-28')
    expect(presetEndDate('2026-12-22', 'fortnightly')).toBe('2027-01-04')
  })
  it('monthly ends the day before the same date next month', () => {
    expect(presetEndDate('2026-12-25', 'monthly')).toBe('2027-01-24')
    expect(presetEndDate('2026-12-01', 'monthly')).toBe('2026-12-31')
    expect(presetEndDate('2027-01-31', 'monthly')).toBe('2027-02-27')
  })
  it('custom has no rule', () => {
    expect(presetEndDate('2026-12-22', 'custom')).toBeNull()
  })
})

describe('suggestNextCycle', () => {
  it('follows on from a monthly cycle with another month', () => {
    expect(suggestNextCycle(cycle('2026-12-25', '2027-01-24'))).toEqual({ startDate: '2027-01-25', endDate: '2027-02-24' })
  })
  it('repeats the length of any other cycle', () => {
    expect(suggestNextCycle(cycle('2026-12-22', '2026-12-28'))).toEqual({ startDate: '2026-12-29', endDate: '2027-01-04' })
    expect(suggestNextCycle(cycle('2026-12-21', '2027-01-19'))).toEqual({ startDate: '2027-01-20', endDate: '2027-02-18' })
  })
})

describe('planNewCycle', () => {
  const input = { startDate: '2027-01-20', endDate: '2027-02-18', income: 50_000 }

  it('adds a cycle after the last one, leaving it alone when it has already ended', () => {
    const plan = planNewCycle([cycle('2026-12-21', '2027-01-19')], input)
    expect(plan).toEqual({ ok: true, cycle: { id: 'cycle-2027-01-20', startDate: '2027-01-20', endDate: '2027-02-18', income: 50_000 } })
  })

  it('shortens the running cycle to end the day before, so cycles never overlap', () => {
    const plan = planNewCycle([cycle('2026-12-21', '2027-01-19')], { ...input, startDate: '2027-01-10', endDate: '2027-02-09' })
    expect(plan.ok && plan.previous).toEqual({ ...cycle('2026-12-21', '2027-01-09') })
  })

  it('works for the very first cycle', () => {
    expect(planNewCycle([], input).ok).toBe(true)
  })

  it('rejects an end before the start', () => {
    expect(planNewCycle([], { ...input, endDate: '2027-01-01' })).toMatchObject({ ok: false })
  })

  it('rejects a start on or before the latest cycle starts', () => {
    const existing = [cycle('2026-12-21', '2027-01-19')]
    expect(planNewCycle(existing, { ...input, startDate: '2026-12-21' })).toMatchObject({ ok: false })
    expect(planNewCycle(existing, { ...input, startDate: '2026-12-01' })).toMatchObject({ ok: false })
  })

  it('allows a one-day cycle', () => {
    expect(planNewCycle([], { ...input, endDate: input.startDate }).ok).toBe(true)
  })
})

describe('planCycleEdit', () => {
  const a = cycle('2026-12-01', '2026-12-31')
  const b = cycle('2027-01-01', '2027-01-31')

  it('changes the end date and income', () => {
    expect(planCycleEdit([a, b], b, { endDate: '2027-02-10', income: 9_000 })).toEqual({ ok: true, cycle: { ...b, endDate: '2027-02-10', income: 9_000 } })
  })
  it('rejects an end before the start', () => {
    expect(planCycleEdit([a, b], b, { endDate: '2026-12-31', income: 0 })).toMatchObject({ ok: false })
  })
  it('rejects overlapping the next cycle, and allows ending the day before it', () => {
    expect(planCycleEdit([a, b], a, { endDate: '2027-01-01', income: 0 })).toMatchObject({ ok: false })
    expect(planCycleEdit([a, b], a, { endDate: '2026-12-31', income: 0 }).ok).toBe(true)
  })
})

describe('copyBudgets', () => {
  const budgets: Budget[] = [
    { id: 'budget-old-Food', category: 'Food', limit: 30_000, payCycleId: 'old' },
    { id: 'budget-other-Bills', category: 'Bills', limit: 5_000, payCycleId: 'other' },
  ]
  it('copies only the given cycle, with new ids', () => {
    expect(copyBudgets(budgets, 'old', 'new')).toEqual([{ id: 'budget-new-Food', category: 'Food', limit: 30_000, payCycleId: 'new' }])
  })
})
