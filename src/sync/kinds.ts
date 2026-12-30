import { z } from 'zod'
import type { BudgetDatabase } from '../database/db'
import {
  accountSchema,
  budgetSchema,
  commitmentSchema,
  contributionSchema,
  payCycleSchema,
  PROFILE_SETTING_KEY,
  recurringCommitmentSchema,
  savingsGoalSchema,
  transactionSchema,
  userProfileSchema,
  wishlistHoldSchema,
} from '../types/schemas'
import type { Table } from 'dexie'

export type SyncKind =
  | 'accounts'
  | 'transactions'
  | 'commitments'
  | 'wishlistHolds'
  | 'budgets'
  | 'payCycles'
  | 'savingsGoals'
  | 'savingsContributions'
  | 'recurringCommitments'
  | 'settings'

export interface KindSpec {
  kind: SyncKind
  /** The IndexedDB table, which is also the key of the record's id. */
  table: (db: BudgetDatabase) => Table<Record<string, unknown>, string>
  idOf: (record: Record<string, unknown>) => string
  /** Checks a record that came from the cloud. Anything that does not fit is refused, never stored. */
  parse: (data: unknown) => Record<string, unknown> | null
  /** Which local rows take part in sync. */
  include?: (record: Record<string, unknown>) => boolean
}

const byId = (record: Record<string, unknown>) => String(record.id)
const schemaParser = (schema: z.ZodType<unknown>) => (data: unknown) => {
  const result = schema.safeParse(data)
  return result.success ? (result.data as Record<string, unknown>) : null
}
const named = (name: keyof BudgetDatabase) => (db: BudgetDatabase) =>
  db[name] as unknown as Table<Record<string, unknown>, string>

const settingSchema = z.object({ key: z.literal(PROFILE_SETTING_KEY), value: userProfileSchema })

/**
 * Everything that syncs. Device-only facts never do. The `settings` table holds only the profile
 * today, and only that row is listed, so a future device-specific setting cannot leak by accident.
 */
export const SYNC_KINDS: KindSpec[] = [
  { kind: 'accounts', table: named('accounts'), idOf: byId, parse: schemaParser(accountSchema) },
  { kind: 'transactions', table: named('transactions'), idOf: byId, parse: schemaParser(transactionSchema) },
  { kind: 'commitments', table: named('commitments'), idOf: byId, parse: schemaParser(commitmentSchema) },
  { kind: 'wishlistHolds', table: named('wishlistHolds'), idOf: byId, parse: schemaParser(wishlistHoldSchema) },
  { kind: 'budgets', table: named('budgets'), idOf: byId, parse: schemaParser(budgetSchema) },
  { kind: 'payCycles', table: named('payCycles'), idOf: byId, parse: schemaParser(payCycleSchema) },
  { kind: 'savingsGoals', table: named('savingsGoals'), idOf: byId, parse: schemaParser(savingsGoalSchema) },
  { kind: 'savingsContributions', table: named('savingsContributions'), idOf: byId, parse: schemaParser(contributionSchema) },
  { kind: 'recurringCommitments', table: named('recurringCommitments'), idOf: byId, parse: schemaParser(recurringCommitmentSchema) },
  {
    kind: 'settings',
    table: named('settings'),
    idOf: (r) => String(r.key),
    parse: schemaParser(settingSchema),
    include: (r) => r.key === PROFILE_SETTING_KEY,
  },
]

export const specFor = (kind: string): KindSpec | undefined => SYNC_KINDS.find((s) => s.kind === kind)
export const metaKey = (kind: string, id: string) => `${kind}/${id}`
