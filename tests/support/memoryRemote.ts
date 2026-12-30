import { compareEdits } from '../../src/sync/engine'
import type { PushRow, RemoteRow, RemoteStore } from '../../src/sync/remote'

/**
 * A stand-in cloud that follows the same rules as supabase/migrations/0001_pocket_sync.sql
 * (which is tested separately in real Postgres): a record is kept only if it is newer than the
 * stored copy, every accepted change gets a higher `seq`, and deletions stay as tombstones.
 */
export class MemoryRemote implements RemoteStore {
  rows = new Map<string, RemoteRow>()
  private seq = 0
  /** Set to make the next calls throw, like a lost connection. */
  offline = false
  /** Runs just before an upload is accepted, to simulate something changing meanwhile. */
  beforePush: (() => Promise<void>) | null = null
  pushes = 0
  pulls = 0

  private guard() {
    if (this.offline) throw new TypeError('Failed to fetch')
  }

  async countLive() {
    this.guard()
    return [...this.rows.values()].filter((r) => !r.deleted).length
  }

  async pull(afterSeq: number, limit: number) {
    this.guard()
    this.pulls++
    return [...this.rows.values()]
      .filter((r) => r.seq > afterSeq)
      .sort((a, b) => a.seq - b.seq)
      .slice(0, limit)
      .map((r) => ({ ...r }))
  }

  async push(rows: PushRow[]) {
    this.guard()
    if (this.beforePush) {
      const hook = this.beforePush
      this.beforePush = null
      await hook()
    }
    if (rows.length > 500) throw new Error('Send at most 500 records')
    this.pushes++
    for (const row of rows) {
      const key = `${row.kind}/${row.id}`
      const existing = this.rows.get(key)
      if (existing && compareEdits(row.updatedAt, row.deviceId, existing.updatedAt, existing.deviceId) <= 0) continue
      this.rows.set(key, { ...row, data: structuredClone(row.data), seq: ++this.seq })
    }
  }

  /** Put a row in directly, as if another device or a tampered client had. */
  inject(row: Omit<RemoteRow, 'seq'>) {
    this.rows.set(`${row.kind}/${row.id}`, { ...row, seq: ++this.seq })
  }
}
