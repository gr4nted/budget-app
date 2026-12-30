/** One record as the cloud holds it. */
export interface RemoteRow {
  kind: string
  id: string
  data: unknown
  /** When it was last edited, on the device that edited it (ISO, UTC). */
  updatedAt: string
  deviceId: string
  deleted: boolean
  /** The cloud's own counter. Only used to ask "what is new since #N". */
  seq: number
}

export type PushRow = Omit<RemoteRow, 'seq'>

/** Everything the sync engine needs from the cloud. The engine does not know it is Supabase. */
export interface RemoteStore {
  /** How many live (not deleted) records the cloud has for this person. */
  countLive(): Promise<number>
  /** Records changed after `afterSeq`, oldest change first. */
  pull(afterSeq: number, limit: number): Promise<RemoteRow[]>
  /** Sends records. The cloud keeps each one only if it is newer than what it already has. */
  push(rows: PushRow[]): Promise<void>
}
