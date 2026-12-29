import { describe, expect, it } from 'vitest'
import { checkTransaction, FAR_DAYS, findDuplicate, type Candidate } from '../../src/engine/transactionChecks'
import { addDays, formatShortDate } from '../../src/utils/dates'
import { makeState, tx, TODAY } from './helpers'

const cycle = makeState().payCycle // 10 Dec 2026 to 9 Jan 2027
const lunch = tx({ type: 'expense', amount: 1_250, category: 'Food', description: 'Lunch', date: TODAY })
const candidate = (over: Partial<Candidate> = {}): Candidate => ({
  id: 'new',
  type: 'expense',
  amount: 1_250,
  category: 'Food',
  date: TODAY,
  description: 'Lunch',
  ...over,
})
const kinds = (c: Candidate, existing = [lunch], previousDate?: string) =>
  checkTransaction(existing, c, TODAY, cycle, previousDate).map((x) => x.kind)

describe('findDuplicate', () => {
  it('finds the same type, amount, category, day and description', () => {
    expect(findDuplicate([lunch], candidate())).toBe(lunch)
  })
  it('ignores letter case and spaces around the description', () => {
    expect(findDuplicate([lunch], candidate({ description: '  LUNCH ' }))).toBe(lunch)
  })
  it('treats two empty descriptions as the same', () => {
    const bare = tx({ type: 'expense', amount: 500, description: '', date: TODAY })
    expect(findDuplicate([bare], candidate({ amount: 500, description: '' }))).toBe(bare)
  })
  it('is not fooled by any single difference', () => {
    for (const over of [{ amount: 1_251 }, { type: 'refund' as const }, { category: 'Transport' }, { date: addDays(TODAY, -1) }, { description: 'Dinner' }]) {
      expect(findDuplicate([lunch], candidate(over))).toBeNull()
    }
  })
  it('ignores the record being edited, and bill payments', () => {
    expect(findDuplicate([lunch], candidate({ id: lunch.id }))).toBeNull()
    const payment = tx({ type: 'expense', amount: 1_250, category: 'Food', description: 'Lunch', date: TODAY, commitmentId: 'cm1' })
    expect(findDuplicate([payment], candidate())).toBeNull()
  })
})

describe('checkTransaction', () => {
  it('says what the duplicate is', () => {
    const [check] = checkTransaction([lunch], candidate(), TODAY, cycle)
    expect(check.kind).toBe('duplicate')
    expect(check.message).toBe(`You already have the same expense of RM12.50 in Food on ${formatShortDate(TODAY)}. Is this a duplicate?`)
  })

  it('has nothing to say about an ordinary entry', () => {
    expect(kinds(candidate({ description: 'Dinner' }))).toEqual([])
    expect(kinds(candidate({ date: addDays(TODAY, 10), description: 'Dinner' }))).toEqual([]) // soon, the form already notes it
  })

  it('flags a date more than a year ahead, but not exactly a year', () => {
    expect(kinds(candidate({ date: addDays(TODAY, FAR_DAYS + 1) }), [])).toEqual(['far-future'])
    expect(kinds(candidate({ date: addDays(TODAY, FAR_DAYS) }), [])).toEqual([])
  })

  it('flags a date more than a year ago, and calls an older-than-cycle date what it is', () => {
    expect(kinds(candidate({ date: addDays(TODAY, -(FAR_DAYS + 1)) }), [])).toEqual(['long-ago'])
    expect(kinds(candidate({ date: addDays(TODAY, -FAR_DAYS) }), [])).toEqual(['before-cycle']) // old, but not a likely typo
  })

  it('flags a date before this pay cycle, from the day before it began', () => {
    expect(kinds(candidate({ date: '2026-12-09' }), [])).toEqual(['before-cycle'])
    expect(kinds(candidate({ date: '2026-12-10' }), [])).toEqual([]) // the first day of the cycle
    const [check] = checkTransaction([], candidate({ date: '2026-12-09' }), TODAY, cycle)
    expect(check.message).toContain('still changes your balance')
  })

  it('does not nag about the date when editing something else on an old record', () => {
    const old = candidate({ date: '2026-11-01', description: 'Old' })
    expect(kinds(old, [], '2026-11-01')).toEqual([]) // date unchanged
    expect(kinds(old, [], '2026-12-15')).toEqual(['before-cycle']) // date moved
  })

  it('can raise a duplicate and a date problem together', () => {
    const old = tx({ type: 'expense', amount: 1_250, category: 'Food', description: 'Lunch', date: '2026-11-01' })
    expect(kinds(candidate({ date: '2026-11-01' }), [old])).toEqual(['duplicate', 'before-cycle'])
  })
})
