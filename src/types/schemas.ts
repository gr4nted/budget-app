import { z } from 'zod'
import type {
  Account,
  Budget,
  Commitment,
  RecurringCommitment,
  PayCycle,
  SavingsContribution,
  SavingsGoal,
  Transaction,
  UserProfile,
  WishlistHold,
} from './index'

/**
 * Runtime validation. TypeScript types vanish when the app runs, so anything that crosses a
 * boundary (a form, the database, an imported backup) is checked here first.
 */

/** RM10,000,000.00. Far beyond any personal budget, and well inside what a number can hold exactly. */
export const MAX_SEN = 1_000_000_000
export const MAX_NAME_LENGTH = 100
export const MAX_CATEGORY_LENGTH = 50
export const MAX_DESCRIPTION_LENGTH = 300
const MAX_ID_LENGTH = 100

const sen = z.number().int().min(-MAX_SEN, 'Amount is too large').max(MAX_SEN, 'Amount is too large')
const positiveSen = sen.positive()
const id = z.string().min(1).max(MAX_ID_LENGTH)
const nonEmpty = z.string().min(1)
/** Text a person types: surrounding spaces are dropped, blank is refused, and length is capped. */
const name = z.string().trim().min(1, 'Enter a name').max(MAX_NAME_LENGTH, 'That name is too long')
const category = z.string().trim().min(1, 'Choose a category').max(MAX_CATEGORY_LENGTH, 'That category name is too long')
const isoTimestamp = z.iso.datetime()

function isRealDate(value: string): boolean {
  const [y, m, d] = value.split('-').map(Number)
  const date = new Date(Date.UTC(y, m - 1, d))
  return date.getUTCFullYear() === y && date.getUTCMonth() === m - 1 && date.getUTCDate() === d
}

export const MIN_DATE = '2000-01-01'
export const MAX_DATE = '2100-12-31'

const localDate = z
  .string()
  .regex(/^\d{4}-\d{2}-\d{2}$/, 'Expected YYYY-MM-DD')
  .refine(isRealDate, 'Not a real calendar date')
  .refine((v) => v >= MIN_DATE && v <= MAX_DATE, 'Date must be between 2000 and 2100')

/** A bad time zone would crash every date calculation, so it is refused at the door. */
function isValidTimeZone(value: string): boolean {
  try {
    new Intl.DateTimeFormat('en-US', { timeZone: value })
    return true
  } catch {
    return false
  }
}

export const userProfileSchema: z.ZodType<UserProfile> = z.object({
  currency: z.literal('MYR'),
  timezone: nonEmpty.refine(isValidTimeZone, 'Not a valid time zone'),
  name: name.optional(),
})

export const accountSchema: z.ZodType<Account> = z.object({
  id,
  name,
  openingBalance: sen,
  createdAt: isoTimestamp,
})

export const transactionSchema: z.ZodType<Transaction> = z
  .object({
    id,
    accountId: id,
    amount: positiveSen,
    type: z.enum(['income', 'expense', 'refund']),
    category,
    description: z.string().max(MAX_DESCRIPTION_LENGTH, 'That description is too long'),
    date: localDate,
    createdAt: isoTimestamp,
    commitmentId: id.optional(),
  })
  .refine((t) => t.commitmentId === undefined || t.type === 'expense', {
    message: 'Only an expense can pay a commitment',
    path: ['commitmentId'],
  })

export const commitmentSchema: z.ZodType<Commitment> = z.object({
  id,
  name,
  amount: positiveSen,
  dueDate: localDate,
  category,
  status: z.enum(['upcoming', 'paid', 'skipped']),
  recurringId: id.optional(),
})

export const recurringCommitmentSchema: z.ZodType<RecurringCommitment> = z.object({
  id,
  name,
  amount: positiveSen,
  category,
  frequency: z.enum(['weekly', 'fortnightly', 'monthly', 'yearly']),
  startDate: localDate,
  active: z.boolean(),
  createdAt: isoTimestamp,
})

export const budgetSchema: z.ZodType<Budget> = z.object({
  id,
  category,
  limit: positiveSen,
  payCycleId: id,
})

export const payCycleSchema: z.ZodType<PayCycle> = z
  .object({
    id,
    startDate: localDate,
    endDate: localDate,
    income: sen.nonnegative(),
  })
  .refine((c) => c.endDate >= c.startDate, {
    message: 'End date cannot be before the start date',
    path: ['endDate'],
  })

export const wishlistHoldSchema: z.ZodType<WishlistHold> = z
  .object({
    id,
    itemName: name,
    amount: positiveSen,
    createdAt: isoTimestamp,
    expiresAt: isoTimestamp,
    status: z.enum(['holding', 'purchased', 'skipped', 'skipped_to_goal']),
    goalId: id.optional(),
    category: category.optional(),
  })
  .refine((h) => Date.parse(h.expiresAt) > Date.parse(h.createdAt), {
    message: 'A hold must expire after it is created',
    path: ['expiresAt'],
  })

export const savingsGoalSchema: z.ZodType<SavingsGoal> = z.object({
  id,
  name,
  targetAmount: positiveSen,
  targetDate: localDate.optional(),
  createdAt: isoTimestamp,
})

export const contributionSchema: z.ZodType<SavingsContribution> = z.object({
  id,
  goalId: id,
  amount: sen.refine((n) => n !== 0, 'Amount cannot be zero'),
  date: localDate,
  createdAt: isoTimestamp,
})

export const settingSchema = z.object({
  key: nonEmpty,
  value: z.unknown(),
})

export const PROFILE_SETTING_KEY = 'profile'

/** The first duplicate id in a list, if there is one. Importing would silently keep only one of them. */
function firstDuplicate(items: { id: string }[]): string | undefined {
  const seen = new Set<string>()
  for (const item of items) {
    if (seen.has(item.id)) return item.id
    seen.add(item.id)
  }
  return undefined
}

/** The backup file. `version` lets a future release recognise and migrate old backups. */
export const backupSchema = z
  .object({
    app: z.literal('budget-app'), // the file format's identifier. It stays the same whatever the app is called.
    version: z.literal(1),
    exportedAt: isoTimestamp,
    data: z.object({
      accounts: z.array(accountSchema),
      transactions: z.array(transactionSchema),
      commitments: z.array(commitmentSchema),
      wishlistHolds: z.array(wishlistHoldSchema),
      budgets: z.array(budgetSchema),
      payCycles: z.array(payCycleSchema),
      settings: z.array(settingSchema),
      // Added in Week 4 Part 2. Older backup files do not have them, so they default to empty.
      savingsGoals: z.array(savingsGoalSchema).default([]),
      savingsContributions: z.array(contributionSchema).default([]),
      // Added in Week 5. Older backup files do not have it.
      recurringCommitments: z.array(recurringCommitmentSchema).default([]),
    }),
  })
  .superRefine(({ data }, ctx) => {
    const problem = (message: string) => ctx.addIssue({ code: 'custom', message, path: ['data'] })

    const tables: [string, { id: string }[]][] = [
      ['accounts', data.accounts],
      ['transactions', data.transactions],
      ['commitments', data.commitments],
      ['holds', data.wishlistHolds],
      ['budgets', data.budgets],
      ['pay cycles', data.payCycles],
      ['savings goals', data.savingsGoals],
      ['savings contributions', data.savingsContributions],
      ['recurring bills', data.recurringCommitments],
    ]
    for (const [label, rows] of tables) {
      const dup = firstDuplicate(rows)
      if (dup !== undefined) problem(`Two ${label} share the id "${dup}"`)
    }

    // Records that point at something missing would quietly distort totals, so refuse them.
    const accounts = new Set(data.accounts.map((a) => a.id))
    const goals = new Set(data.savingsGoals.map((g) => g.id))
    const cycles = new Set(data.payCycles.map((c) => c.id))
    if (data.transactions.some((t) => !accounts.has(t.accountId))) problem('A transaction belongs to an account that is not in the file')
    if (data.savingsContributions.some((c) => !goals.has(c.goalId))) problem('Some savings belong to a goal that is not in the file')
    if (data.budgets.some((b) => !cycles.has(b.payCycleId))) problem('A budget belongs to a pay cycle that is not in the file')

    const profile = data.settings.find((row) => row.key === PROFILE_SETTING_KEY)
    if (profile && !userProfileSchema.safeParse(profile.value).success) problem('The saved profile is not valid')
    const dupKey = data.settings.map((r) => r.key).find((k, i, all) => all.indexOf(k) !== i)
    if (dupKey !== undefined) problem(`Two settings share the key "${dupKey}"`)
  })

export type BackupFile = z.infer<typeof backupSchema>
