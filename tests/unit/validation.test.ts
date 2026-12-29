import { describe, expect, it } from 'vitest'
import {
  accountSchema,
  backupSchema,
  MAX_DESCRIPTION_LENGTH,
  MAX_SEN,
  transactionSchema,
  userProfileSchema,
} from '../../src/types/schemas'
import { describeBackupError, MAX_BACKUP_BYTES, readBackupFile } from '../../src/utils/backupFile'

const STAMP = '2026-12-21T04:00:00.000Z'
const validTx = {
  id: 't1',
  accountId: 'a1',
  amount: 1_250,
  type: 'expense',
  category: 'Food',
  description: 'Lunch',
  date: '2026-12-21',
  createdAt: STAMP,
}
const withTx = (over: Record<string, unknown>) => transactionSchema.safeParse({ ...validTx, ...over })
const ok = (over: Record<string, unknown>) => expect(withTx(over).success).toBe(true)
const bad = (over: Record<string, unknown>) => expect(withTx(over).success).toBe(false)

describe('malformed transactions are refused', () => {
  it('accepts a normal one', () => ok({}))

  it('refuses amounts that are not whole, positive and sensible', () => {
    for (const amount of [Number.NaN, Infinity, -Infinity, 1.5, 0.1 + 0.2, 0, -1, MAX_SEN + 1, 2 ** 53, '1250', null, undefined]) {
      bad({ amount })
    }
    ok({ amount: 1 })
    ok({ amount: MAX_SEN })
  })

  it('refuses unknown types and a bill link on anything but an expense', () => {
    bad({ type: 'transfer' })
    bad({ type: 'EXPENSE' })
    bad({ type: 'income', commitmentId: 'cm1' })
    ok({ commitmentId: 'cm1' })
  })

  it('refuses impossible, badly formed and out-of-range dates', () => {
    for (const date of ['2026-02-30', '2026-13-01', '2026-00-10', '2027-02-29', '2026-1-1', '21/12/2026', '2026-12-21T00:00', '', '1999-12-31', '2101-01-01', '0001-01-01', '9999-12-31']) {
      bad({ date })
    }
    ok({ date: '2028-02-29' }) // a real leap day
    ok({ date: '2000-01-01' })
    ok({ date: '2100-12-31' })
  })

  it('refuses blank or oversized text, and keeps text that merely looks like code as plain text', () => {
    bad({ category: '' })
    bad({ category: '   ' })
    bad({ category: 'x'.repeat(51) })
    bad({ description: 'x'.repeat(MAX_DESCRIPTION_LENGTH + 1) })
    ok({ description: 'x'.repeat(MAX_DESCRIPTION_LENGTH) })
    ok({ description: '' })
    bad({ id: '' })
    bad({ id: 'x'.repeat(101) })
    const markup = '<img src=x onerror=alert(1)> \'; DROP TABLE transactions; --'
    const parsed = withTx({ description: markup })
    expect(parsed.success && parsed.data.description).toBe(markup) // stored as text, and React shows it as text
  })

  it('trims names and categories', () => {
    const parsed = withTx({ category: '  Food  ' })
    expect(parsed.success && parsed.data.category).toBe('Food')
    const account = accountSchema.safeParse({ id: 'a1', name: '  Cash  ', openingBalance: 0, createdAt: STAMP })
    expect(account.success && account.data.name).toBe('Cash')
    expect(accountSchema.safeParse({ id: 'a1', name: '   ', openingBalance: 0, createdAt: STAMP }).success).toBe(false)
  })

  it('does not coerce, and ignores unknown or poisoned keys', () => {
    const poisoned = JSON.parse('{"__proto__": {"polluted": true}, "constructor": {"prototype": {"polluted": true}}, "extra": 1}')
    const parsed = transactionSchema.safeParse({ ...validTx, ...poisoned })
    expect(parsed.success).toBe(true)
    expect(({} as Record<string, unknown>).polluted).toBeUndefined()
    expect(parsed.success && 'extra' in parsed.data).toBe(false)
    expect(transactionSchema.safeParse({ ...validTx, amount: '12.50' }).success).toBe(false)
  })

  it('bounds an opening balance both ways', () => {
    const account = (openingBalance: number) => accountSchema.safeParse({ id: 'a1', name: 'Cash', openingBalance, createdAt: STAMP }).success
    expect(account(0)).toBe(true)
    expect(account(-50_000)).toBe(true) // overdrawn is allowed
    expect(account(MAX_SEN + 1)).toBe(false)
    expect(account(-MAX_SEN - 1)).toBe(false)
  })

  it('refuses a time zone that would break every date calculation', () => {
    expect(userProfileSchema.safeParse({ currency: 'MYR', timezone: 'Asia/Kuala_Lumpur' }).success).toBe(true)
    expect(userProfileSchema.safeParse({ currency: 'MYR', timezone: 'Mars/Phobos' }).success).toBe(false)
    expect(userProfileSchema.safeParse({ currency: 'MYR', timezone: '' }).success).toBe(false)
  })
})

describe('backup files', () => {
  const account = { id: 'a1', name: 'Cash', openingBalance: 100_000, createdAt: STAMP }
  const cycle = { id: 'c1', startDate: '2026-12-10', endDate: '2027-01-09', income: 0 }
  const goal = { id: 'g1', name: 'Laptop', targetAmount: 100_000, createdAt: STAMP }
  const backup = (data: Record<string, unknown> = {}, top: Record<string, unknown> = {}) => ({
    app: 'budget-app',
    version: 1,
    exportedAt: STAMP,
    data: {
      accounts: [account],
      transactions: [],
      commitments: [],
      wishlistHolds: [],
      budgets: [],
      payCycles: [cycle],
      settings: [],
      ...data,
    },
    ...top,
  })
  const parse = (raw: unknown) => backupSchema.safeParse(raw)
  const message = (raw: unknown) => {
    const r = parse(raw)
    return r.success ? null : r.error.issues[0].message
  }

  it('accepts a valid backup, an empty one, and one from before goals existed', () => {
    expect(parse(backup()).success).toBe(true)
    expect(parse(backup({ accounts: [], payCycles: [] })).success).toBe(true)
    expect(parse(backup({ transactions: [validTx] })).success).toBe(true)
  })

  it('refuses a file that is not this app, or from a newer format', () => {
    expect(parse(backup({}, { app: 'something-else' })).success).toBe(false)
    expect(parse(backup({}, { version: 2 })).success).toBe(false)
    expect(parse({}).success).toBe(false)
    expect(parse(null).success).toBe(false)
    expect(parse([]).success).toBe(false)
    expect(parse('{"app":"budget-app"}').success).toBe(false)
  })

  it('refuses two records with the same id, which an import would silently merge', () => {
    expect(message(backup({ transactions: [validTx, { ...validTx, amount: 5 }] }))).toBe('Two transactions share the id "t1"')
    expect(message(backup({ accounts: [account, account] }))).toBe('Two accounts share the id "a1"')
    expect(message(backup({ settings: [{ key: 'x', value: 1 }, { key: 'x', value: 2 }] }))).toBe('Two settings share the key "x"')
  })

  it('refuses records that point at something that is not in the file', () => {
    expect(message(backup({ transactions: [{ ...validTx, accountId: 'ghost' }] }))).toContain('account that is not in the file')
    const saved = { id: 's1', goalId: 'ghost', amount: 500, date: '2026-12-21', createdAt: STAMP }
    expect(message(backup({ savingsGoals: [goal], savingsContributions: [saved] }))).toContain('goal that is not in the file')
    expect(parse(backup({ savingsGoals: [goal], savingsContributions: [{ ...saved, goalId: 'g1' }] })).success).toBe(true)
    const budget = { id: 'b1', category: 'Food', limit: 5_000, payCycleId: 'ghost' }
    expect(message(backup({ budgets: [budget] }))).toContain('pay cycle that is not in the file')
  })

  it('refuses a saved profile that would crash the app on load', () => {
    expect(message(backup({ settings: [{ key: 'profile', value: { currency: 'MYR', timezone: 'Nowhere/Land' } }] }))).toBe('The saved profile is not valid')
    expect(parse(backup({ settings: [{ key: 'profile', value: { currency: 'MYR', timezone: 'Asia/Kuala_Lumpur', name: 'Sam' } }] })).success).toBe(true)
  })

  it('refuses any bad record inside, such as an impossible date', () => {
    expect(parse(backup({ transactions: [{ ...validTx, date: '2026-02-30' }] })).success).toBe(false)
  })

  describe('describeBackupError', () => {
    const explain = (raw: unknown) => {
      const r = parse(raw)
      if (r.success) throw new Error('expected a failure')
      return describeBackupError(r.error)
    }
    it('says it is not a Pocket backup for the wrong file', () => {
      expect(explain({ app: 'other', version: 1 })).toContain('not a Pocket backup')
      expect(explain(backup({}, { version: 2 }))).toContain('newer version')
    })
    it('points at the bad record and says nothing was changed', () => {
      const text = explain(backup({ transactions: [validTx, { ...validTx, id: 't2', amount: -5 }] }))
      expect(text).toContain('nothing on this device was changed')
      expect(text).toContain('transactions[1].amount')
    })
    it('passes other errors through', () => {
      expect(describeBackupError(new Error('boom'))).toBe('boom')
    })
  })

  describe('readBackupFile', () => {
    it('reads JSON', async () => {
      expect(await readBackupFile(new File(['{"a":1}'], 'x.json'))).toEqual({ a: 1 })
    })
    it('says so plainly when the file is not JSON', async () => {
      await expect(readBackupFile(new File(['not json {'], 'x.json'))).rejects.toThrow('not a Pocket backup')
    })
    it('refuses a huge file without reading it', async () => {
      const huge = new File(['x'], 'huge.json')
      Object.defineProperty(huge, 'size', { value: MAX_BACKUP_BYTES + 1 })
      await expect(readBackupFile(huge)).rejects.toThrow('far too large')
    })
  })
})
