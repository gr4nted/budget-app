import type { BudgetDatabase } from '../database/db'
import type { SyncMetaRow } from '../database/schema'
import { fingerprint } from './hash'
import { metaKey, SYNC_KINDS, specFor } from './kinds'
import type { PushRow, RemoteRow, RemoteStore } from './remote'

/**
 * Synchronisation, in one place. The rules (also in docs/financial-rules.md):
 *
 *  1. Edits are noticed by comparing each record's fingerprint with the one saved at the last sync.
 *     This runs after every change, so the recorded edit time is the time of the edit even when
 *     the device is offline for days, and no other code has to remember to log changes.
 *  2. A deleted record becomes a tombstone (kept, marked deleted) so the deletion reaches the others.
 *  3. When the same record was edited in two places, the newest edit wins. An exact tie goes to the
 *     higher device id, so every device reaches the same answer without talking to each other.
 *  4. Records from the cloud are checked like any other input. One that does not fit the rules is
 *     skipped and counted, never stored.
 */

export const BATCH = 500
const MAIN = 'main'
const DEVICE = 'device'

export interface SyncResult {
  /** Records from the cloud that replaced or removed something here. */
  applied: number
  /** Cloud records that did not pass the checks and were ignored. */
  skipped: number
  /** Records where this device's newer edit was kept over the cloud's. */
  keptLocal: number
  /** Changes sent to the cloud. */
  pushed: number
}

export const emptyResult = (): SyncResult => ({ applied: 0, skipped: 0, keptLocal: 0, pushed: 0 })

const ms = (iso: string) => Date.parse(iso)

/** Positive when (timeA, deviceA) is the newer edit. */
export function compareEdits(timeA: string, deviceA: string, timeB: string, deviceB: string): number {
  const byTime = ms(timeA) - ms(timeB)
  if (byTime !== 0) return byTime
  return deviceA < deviceB ? -1 : deviceA > deviceB ? 1 : 0
}

function syncTables(db: BudgetDatabase) {
  return [...SYNC_KINDS.map((s) => s.table(db)), db.syncMeta, db.syncState]
}

/** This device's permanent id, made the first time it is needed. */
export async function getDeviceId(db: BudgetDatabase): Promise<string> {
  const row = await db.syncState.get(DEVICE)
  if (row?.deviceId) return row.deviceId
  const deviceId = crypto.randomUUID()
  await db.syncState.put({ key: DEVICE, deviceId })
  return deviceId
}

export async function getConnection(db: BudgetDatabase): Promise<{ userId?: string; cursor: number }> {
  const row = await db.syncState.get(MAIN)
  return { userId: row?.userId, cursor: row?.cursor ?? 0 }
}

/** Forget everything sync knew (not the data itself) and start following `userId` from the beginning. */
export async function connectTo(db: BudgetDatabase, userId: string): Promise<void> {
  await db.transaction('rw', db.syncMeta, db.syncState, async () => {
    await db.syncMeta.clear()
    await db.syncState.put({ key: MAIN, userId, cursor: 0 })
  })
}

/** True when there is a budget on this device. */
export async function hasLocalData(db: BudgetDatabase): Promise<boolean> {
  return (await db.accounts.count()) > 0 || (await db.settings.get('profile')) !== undefined
}

/** Replaces this device's budget with whatever the cloud has. Used only when the person chooses it. */
export async function discardLocalData(db: BudgetDatabase): Promise<void> {
  await db.transaction('rw', syncTables(db), async () => {
    for (const spec of SYNC_KINDS) await spec.table(db).clear()
    await db.syncMeta.clear()
    const connection = await db.syncState.get(MAIN)
    if (connection) await db.syncState.put({ ...connection, cursor: 0 })
  })
}

/** Step 1 and 2: find out what was edited or deleted here since the last look. Returns how many. */
export async function detectLocalChanges(db: BudgetDatabase, deviceId: string, nowIso: string): Promise<number> {
  return db.transaction('rw', syncTables(db), async () => {
    const meta = new Map((await db.syncMeta.toArray()).map((m) => [m.key, m]))
    const changes: SyncMetaRow[] = []
    const seen = new Set<string>()

    for (const spec of SYNC_KINDS) {
      for (const record of await spec.table(db).toArray()) {
        if (spec.include && !spec.include(record)) continue
        const id = spec.idOf(record)
        const key = metaKey(spec.kind, id)
        seen.add(key)
        const hash = fingerprint(record)
        const known = meta.get(key)
        if (known === undefined || known.hash !== hash || known.deleted) {
          changes.push({ key, kind: spec.kind, id, hash, updatedAt: nowIso, deviceId, deleted: false, dirty: 1 })
        }
      }
    }
    for (const known of meta.values()) {
      if (!known.deleted && !seen.has(known.key)) {
        changes.push({ ...known, hash: '', updatedAt: nowIso, deviceId, deleted: true, dirty: 1 })
      }
    }
    if (changes.length > 0) await db.syncMeta.bulkPut(changes)
    return changes.length
  })
}

/** Step 3 and 4: bring cloud records in, one by one, following the rules. */
export async function applyRemoteRows(db: BudgetDatabase, rows: RemoteRow[]): Promise<SyncResult> {
  const result = emptyResult()
  await db.transaction('rw', syncTables(db), async () => {
    for (const row of rows) {
      const spec = specFor(row.kind)
      if (spec === undefined || !Number.isFinite(ms(row.updatedAt))) {
        result.skipped++
        continue
      }
      const key = metaKey(row.kind, row.id)
      const known = await db.syncMeta.get(key)

      if (known !== undefined) {
        const order = compareEdits(row.updatedAt, row.deviceId, known.updatedAt, known.deviceId)
        if (known.dirty === 1 && order <= 0) {
          result.keptLocal++ // this device's edit is newer, and will be sent next
          continue
        }
        if (known.dirty === 0 && order <= 0) continue // already have this version (often our own upload coming back)
      }

      const table = spec.table(db)
      if (row.deleted) {
        await table.delete(row.id)
        await db.syncMeta.put({
          key, kind: row.kind, id: row.id, hash: '', updatedAt: row.updatedAt, deviceId: row.deviceId, deleted: true, dirty: 0,
        })
        result.applied++
        continue
      }

      const record = spec.parse(row.data)
      if (record === null || spec.idOf(record) !== row.id) {
        result.skipped++
        continue
      }
      await table.put(record)
      await db.syncMeta.put({
        key, kind: row.kind, id: row.id, hash: fingerprint(record), updatedAt: row.updatedAt, deviceId: row.deviceId, deleted: false, dirty: 0,
      })
      result.applied++
    }
  })
  return result
}

async function pullAll(db: BudgetDatabase, remote: RemoteStore, result: SyncResult): Promise<void> {
  for (;;) {
    const { cursor } = await getConnection(db)
    const rows = await remote.pull(cursor, BATCH)
    if (rows.length === 0) return
    const applied = await applyRemoteRows(db, rows)
    result.applied += applied.applied
    result.skipped += applied.skipped
    result.keptLocal += applied.keptLocal
    const connection = await db.syncState.get(MAIN)
    await db.syncState.put({ ...connection, key: MAIN, cursor: Math.max(cursor, ...rows.map((r) => r.seq)) })
    if (rows.length < BATCH) return
  }
}

/** Sends every change the cloud has not seen. Returns how many were sent. */
async function pushDirty(db: BudgetDatabase, remote: RemoteStore): Promise<number> {
  const dirty = await db.syncMeta.where('dirty').equals(1).toArray()
  let sent = 0
  for (let i = 0; i < dirty.length; i += BATCH) {
    const batch: PushRow[] = []
    const sending: SyncMetaRow[] = []
    for (const meta of dirty.slice(i, i + BATCH)) {
      if (meta.deleted) {
        batch.push({ kind: meta.kind, id: meta.id, data: {}, updatedAt: meta.updatedAt, deviceId: meta.deviceId, deleted: true })
        sending.push(meta)
        continue
      }
      const spec = specFor(meta.kind)!
      const record = await spec.table(db).get(meta.id)
      // Edited again while syncing: leave it, the next run will see the new version.
      if (record === undefined || fingerprint(record) !== meta.hash) continue
      batch.push({ kind: meta.kind, id: meta.id, data: record, updatedAt: meta.updatedAt, deviceId: meta.deviceId, deleted: false })
      sending.push(meta)
    }
    if (batch.length === 0) continue
    await remote.push(batch)
    await db.transaction('rw', db.syncMeta, async () => {
      for (const sentMeta of sending) {
        const current = await db.syncMeta.get(sentMeta.key)
        if (current && current.hash === sentMeta.hash && current.updatedAt === sentMeta.updatedAt && current.deleted === sentMeta.deleted) {
          await db.syncMeta.put({ ...current, dirty: 0 })
        }
      }
    })
    sent += batch.length
  }
  return sent
}

/** How many local changes are waiting to be sent (after noticing any new edits). */
export async function countPending(db: BudgetDatabase): Promise<number> {
  return db.syncMeta.where('dirty').equals(1).count()
}

/**
 * One full round: notice local edits, download, upload, then download again so anything the cloud
 * refused (because someone else's edit was newer) is brought in. Safe to repeat at any time.
 */
export async function syncOnce(db: BudgetDatabase, remote: RemoteStore, nowIso: string): Promise<SyncResult> {
  const result = emptyResult()
  const deviceId = await getDeviceId(db)
  await detectLocalChanges(db, deviceId, nowIso)
  await pullAll(db, remote, result)
  result.pushed = await pushDirty(db, remote)
  if (result.pushed > 0) await pullAll(db, remote, result)
  return result
}

export type ConnectPlan = 'ready' | 'upload' | 'download' | 'choose'

/**
 * What to do the first time this device meets this account.
 *  - Already following this account: carry on.
 *  - Cloud empty: send what is here.
 *  - Nothing here: take what the cloud has.
 *  - Both have a budget: two separate budgets cannot be merged sensibly, so the person chooses.
 */
export async function planConnection(db: BudgetDatabase, remote: RemoteStore, userId: string): Promise<ConnectPlan> {
  const connection = await getConnection(db)
  if (connection.userId === userId) return 'ready'
  const [live, local] = await Promise.all([remote.countLive(), hasLocalData(db)])
  if (live === 0) {
    await connectTo(db, userId)
    return 'upload'
  }
  if (!local) {
    await connectTo(db, userId)
    return 'download'
  }
  return 'choose'
}
