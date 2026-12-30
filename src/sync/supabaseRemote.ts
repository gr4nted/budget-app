import type { SupabaseClient } from '@supabase/supabase-js'
import type { PushRow, RemoteRow, RemoteStore } from './remote'

interface DbRow {
  kind: string
  id: string
  data: unknown
  updated_at: string
  device_id: string
  deleted: boolean
  seq: number | string
}

const fail = (what: string, error: { message: string }): never => {
  throw new Error(`${what}: ${error.message}`)
}

export class SupabaseRemote implements RemoteStore {
  private readonly client: SupabaseClient

  constructor(client: SupabaseClient) {
    this.client = client
  }

  async countLive() {
    const { count, error } = await this.client
      .from('records')
      .select('id', { count: 'exact', head: true })
      .eq('deleted', false)
    if (error) fail('Could not check the cloud copy', error)
    return count ?? 0
  }

  async pull(afterSeq: number, limit: number): Promise<RemoteRow[]> {
    const { data, error } = await this.client
      .from('records')
      .select('kind, id, data, updated_at, device_id, deleted, seq')
      .gt('seq', afterSeq)
      .order('seq', { ascending: true })
      .limit(limit)
    if (error) fail('Could not download changes', error)
    return ((data ?? []) as DbRow[]).map((r) => ({
      kind: r.kind,
      id: r.id,
      data: r.data,
      updatedAt: new Date(r.updated_at).toISOString(),
      deviceId: r.device_id,
      deleted: r.deleted,
      seq: Number(r.seq),
    }))
  }

  async push(rows: PushRow[]) {
    if (rows.length === 0) return
    const payload = rows.map((r) => ({
      kind: r.kind,
      id: r.id,
      data: r.data,
      updated_at: r.updatedAt,
      device_id: r.deviceId,
      deleted: r.deleted,
    }))
    const { error } = await this.client.rpc('push_records', { rows: payload })
    if (error) fail('Could not upload changes', error)
  }
}
