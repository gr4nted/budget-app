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

const sen = z.number().int()
const positiveSen = sen.positive()
const nonEmpty = z.string().min(1)
const isoTimestamp = z.iso.datetime()

function isRealDate(value: string): boolean {
  const [y, m, d] = value.split('-').map(Number)
  const date = new Date(Date.UTC(y, m - 1, d))
  return date.getUTCFullYear() === y && date.getUTCMonth() === m - 1 && date.getUTCDate() === d
}

const localDate = z
  .string()
  .regex(/^\d{4}-\d{2}-\d{2}$/, 'Expected YYYY-MM-DD')
  .refine(isRealDate, 'Not a real calendar date')

export const userProfileSchema: z.ZodType<UserProfile> = z.object({
  currency: z.literal('MYR'),
  timezone: nonEmpty,
  name: nonEmpty.optional(),
})

export const accountSchema: z.ZodType<Account> = z.object({
  id: nonEmpty,
  name: nonEmpty,
  openingBalance: sen,
  createdAt: isoTimestamp,
})

export const transactionSchema: z.ZodType<Transaction> = z
  .object({
    id: nonEmpty,
    accountId: nonEmpty,
    amount: positiveSen,
    type: z.enum(['income', 'expense', 'refund']),
    category: nonEmpty,
    description: z.string(),
    date: localDate,
    createdAt: isoTimestamp,
    commitmentId: nonEmpty.optional(),
  })
  .refine((t) => t.commitmentId === undefined || t.type === 'expense', {
    message: 'Only an expense can pay a commitment',
    path: ['commitmentId'],
  })

export const commitmentSchema: z.ZodType<Commitment> = z.object({
  id: nonEmpty,
  name: nonEmpty,
  amount: positiveSen,
  dueDate: localDate,
  category: nonEmpty,
  status: z.enum(['upcoming', 'paid', 'skipped']),
  recurringId: nonEmpty.optional(),
})

export const recurringCommitmentSchema: z.ZodType<RecurringCommitment> = z.object({
  id: nonEmpty,
  name: nonEmpty,
  amount: positiveSen,
  category: nonEmpty,
  frequency: z.enum(['weekly', 'fortnightly', 'monthly', 'yearly']),
  startDate: localDate,
  active: z.boolean(),
  createdAt: isoTimestamp,
})

export const budgetSchema: z.ZodType<Budget> = z.object({
  id: nonEmpty,
  category: nonEmpty,
  limit: positiveSen,
  payCycleId: nonEmpty,
})

export const payCycleSchema: z.ZodType<PayCycle> = z
  .object({
    id: nonEmpty,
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
    id: nonEmpty,
    itemName: nonEmpty,
    amount: positiveSen,
    createdAt: isoTimestamp,
    expiresAt: isoTimestamp,
    status: z.enum(['holding', 'purchased', 'skipped', 'skipped_to_goal']),
    goalId: nonEmpty.optional(),
    category: nonEmpty.optional(),
  })
  .refine((h) => Date.parse(h.expiresAt) > Date.parse(h.createdAt), {
    message: 'A hold must expire after it is created',
    path: ['expiresAt'],
  })

export const savingsGoalSchema: z.ZodType<SavingsGoal> = z.object({
  id: nonEmpty,
  name: nonEmpty,
  targetAmount: positiveSen,
  targetDate: localDate.optional(),
  createdAt: isoTimestamp,
})

export const contributionSchema: z.ZodType<SavingsContribution> = z.object({
  id: nonEmpty,
  goalId: nonEmpty,
  amount: sen.refine((n) => n !== 0, 'Amount cannot be zero'),
  date: localDate,
  createdAt: isoTimestamp,
})

export const settingSchema = z.object({
  key: nonEmpty,
  value: z.unknown(),
})

/** The backup file. `version` lets a future release recognise and migrate old backups. */
export const backupSchema = z.object({
  app: z.literal('budget-app'),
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

export type BackupFile = z.infer<typeof backupSchema>
