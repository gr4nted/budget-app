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

/**
 * Version 4 adds cloud sync bookkeeping. These tables describe the other tables and are never
 * part of a backup. `dirty` is 1 or 0 (not true/false) because IndexedDB cannot index booleans.
 */
export const STORES_V4 = {
  syncMeta: 'key, dirty',
  syncState: 'key',
}

/** What the sync engine remembers about one record: the state it last saw, and who edited it last. */
export interface SyncMetaRow {
  /** `${kind}/${id}` */
  key: string
  kind: string
  id: string
  /** Fingerprint of the record as last seen. A different fingerprint means it was edited here. */
  hash: string
  /** When it was last edited, on whichever device did that. The newest edit wins a conflict. */
  updatedAt: string
  deviceId: string
  /** The record was deleted. Kept so the deletion can reach the other devices. */
  deleted: boolean
  /** 1 when this device has a change the cloud has not seen yet. */
  dirty: 0 | 1
}

/** Small facts about sync itself: `device` (this device's id) and `main` (who is connected, and how far we have read). */
export interface SyncStateRow {
  key: string
  deviceId?: string
  userId?: string
  cursor?: number
}
