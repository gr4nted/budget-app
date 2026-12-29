/** A row in the key/value `settings` table, e.g. { key: 'profile', value: {...} }. */
export interface Setting {
  key: string
  value: unknown
}

export const DEFAULT_DB_NAME = 'BudgetDatabase'

/**
 * Only the first field is the primary key. The others are indexes, which make lookups
 * by that field fast. Fields that are not listed are still stored; they just are not indexed.
 *
 * NEVER edit a released version. To change the shape, add the next version below it.
 */
export const STORES_V1 = {
  accounts: 'id',
  transactions: 'id, date, category, accountId',
  commitments: 'id, dueDate, status',
  wishlistHolds: 'id, status, expiresAt',
  budgets: 'id, payCycleId, category',
  payCycles: 'id, startDate',
  settings: 'key',
}

/** Version 2 only lists what it adds. Dexie carries the version 1 tables over unchanged. */
export const STORES_V2 = {
  savingsGoals: 'id',
  savingsContributions: 'id, goalId, date',
}

/** Version 3 adds recurring bills. Existing browsers upgrade automatically. */
export const STORES_V3 = {
  recurringCommitments: 'id, active',
}
