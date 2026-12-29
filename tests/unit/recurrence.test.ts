import { describe, expect, it } from 'vitest'
import {
  commitmentIdFor,
  nextDueDate,
  occurrenceDate,
  occurrencesBetween,
  planRecurringSync,
} from '../../src/engine/recurrence'
import type { Commitment, PayCycle, RecurringCommitment } from '../../src/types'
import { addMonths } from '../../src/utils/dates'

const template = (over: Partial<RecurringCommitment> = {}): RecurringCommitment => ({
  id: 'r1',
  name: 'Rent',
  amount: 80_000,
  category: 'Bills',
  frequency: 'monthly',
  startDate: '2026-10-25',
  active: true,
  createdAt: '2026-10-01T00:00:00.000Z',
  ...over,
})
const cycle: PayCycle = { id: 'c1', startDate: '2026-12-22', endDate: '2027-01-20', income: 0 }
const bill = (over: Partial<Commitment> = {}): Commitment => ({
  id: 'r1-2026-12-25',
  name: 'Rent',
  amount: 80_000,
  dueDate: '2026-12-25',
  category: 'Bills',
  status: 'upcoming',
  recurringId: 'r1',
  ...over,
})

describe('addMonths', () => {
  it('keeps the day, and uses the last day of a shorter month', () => {
    expect(addMonths('2026-01-15', 1)).toBe('2026-02-15')
    expect(addMonths('2026-01-31', 1)).toBe('2026-02-28')
    expect(addMonths('2028-01-31', 1)).toBe('2028-02-29') // leap year
    expect(addMonths('2026-01-31', 3)).toBe('2026-04-30')
  })
  it('counts from the original date, so the 31st comes back', () => {
    expect(addMonths('2026-01-31', 2)).toBe('2026-03-31')
  })
  it('crosses years in both directions', () => {
    expect(addMonths('2026-11-30', 3)).toBe('2027-02-28')
    expect(addMonths('2026-01-10', 12)).toBe('2027-01-10')
    expect(addMonths('2026-01-10', -1)).toBe('2025-12-10')
  })
})

describe('occurrenceDate', () => {
  it('steps by frequency', () => {
    expect(occurrenceDate('2026-12-01', 'weekly', 2)).toBe('2026-12-15')
    expect(occurrenceDate('2026-12-01', 'fortnightly', 2)).toBe('2026-12-29')
    expect(occurrenceDate('2026-12-01', 'monthly', 2)).toBe('2027-02-01')
    expect(occurrenceDate('2028-02-29', 'yearly', 1)).toBe('2029-02-28')
  })
})

describe('occurrencesBetween', () => {
  it('lists due dates inside the range, ends included', () => {
    expect(occurrencesBetween('2026-12-01', 'weekly', '2026-12-08', '2026-12-22')).toEqual([
      '2026-12-08',
      '2026-12-15',
      '2026-12-22',
    ])
  })
  it('starts at the start date, never before it', () => {
    expect(occurrencesBetween('2026-12-25', 'monthly', '2026-01-01', '2027-02-28')).toEqual([
      '2026-12-25',
      '2027-01-25',
      '2027-02-25',
    ])
  })
  it('is empty when nothing falls in the range', () => {
    expect(occurrencesBetween('2026-12-25', 'monthly', '2026-12-26', '2027-01-24')).toEqual([])
  })
})

describe('nextDueDate', () => {
  it('is today when due today, otherwise the next one after', () => {
    expect(nextDueDate(template(), '2026-12-25')).toBe('2026-12-25')
    expect(nextDueDate(template(), '2026-12-26')).toBe('2027-01-25')
  })
  it('is the start date for a bill that has not begun', () => {
    expect(nextDueDate(template({ startDate: '2027-03-01' }), '2026-12-22')).toBe('2027-03-01')
  })
})

describe('planRecurringSync', () => {
  it('creates a bill for each due date in the cycle, with predictable ids', () => {
    const { upsert, remove } = planRecurringSync([template()], [], cycle)
    expect(remove).toEqual([])
    // 25 Jan is after the cycle ends on 20 Jan, so only December's bill belongs to this cycle.
    expect(upsert.map((c) => [c.id, c.dueDate, c.status])).toEqual([
      [commitmentIdFor('r1', '2026-12-25'), '2026-12-25', 'upcoming'],
    ])
    expect(upsert[0].recurringId).toBe('r1')
  })

  it('creates several bills when a weekly bill repeats inside the cycle', () => {
    const { upsert } = planRecurringSync([template({ frequency: 'weekly', startDate: '2026-12-23' })], [], cycle)
    expect(upsert.map((c) => c.dueDate)).toEqual(['2026-12-23', '2026-12-30', '2027-01-06', '2027-01-13', '2027-01-20'])
  })

  it('does nothing when run again, so repeating it is safe', () => {
    const first = planRecurringSync([template()], [], cycle)
    expect(planRecurringSync([template()], first.upsert, cycle)).toEqual({ upsert: [], remove: [] })
  })

  it('never recreates a bill that was paid or skipped', () => {
    for (const status of ['paid', 'skipped'] as const) {
      expect(planRecurringSync([template()], [bill({ status })], cycle)).toEqual({ upsert: [], remove: [] })
    }
  })

  it('does not generate for a paused template, and removes its unpaid bills', () => {
    const paused = template({ active: false })
    expect(planRecurringSync([paused], [], cycle).upsert).toEqual([])
    expect(planRecurringSync([paused], [bill()], cycle).remove).toEqual([bill().id])
  })

  it('keeps paid history even when the template is paused', () => {
    expect(planRecurringSync([template({ active: false })], [bill({ status: 'paid' })], cycle).remove).toEqual([])
  })

  it('updates unpaid bills when the template changes, but not paid ones', () => {
    const edited = template({ name: 'Rent (new)', amount: 90_000 })
    const { upsert } = planRecurringSync([edited], [bill()], cycle)
    expect(upsert).toEqual([bill({ name: 'Rent (new)', amount: 90_000 })])
    expect(planRecurringSync([edited], [bill({ status: 'paid' })], cycle).upsert).toEqual([])
  })

  it('removes an unpaid bill that no longer matches a due date, then creates the right one', () => {
    const moved = template({ startDate: '2026-10-28' })
    const { upsert, remove } = planRecurringSync([moved], [bill()], cycle)
    expect(remove).toEqual([bill().id])
    expect(upsert.map((c) => c.dueDate)).toEqual(['2026-12-28'])
  })

  it('keeps an overdue unpaid bill from an earlier cycle', () => {
    const overdue = bill({ id: 'r1-2026-11-25', dueDate: '2026-11-25' })
    expect(planRecurringSync([template()], [overdue], cycle).remove).toEqual([])
  })

  it('removes unpaid bills whose template was deleted', () => {
    expect(planRecurringSync([], [bill()], cycle).remove).toEqual([bill().id])
  })

  it('leaves one-off bills alone', () => {
    const oneOff: Commitment = { id: 'x', name: 'Fine', amount: 1_000, dueDate: '2026-12-30', category: 'Others', status: 'upcoming' }
    expect(planRecurringSync([], [oneOff], cycle)).toEqual({ upsert: [], remove: [] })
  })
})
