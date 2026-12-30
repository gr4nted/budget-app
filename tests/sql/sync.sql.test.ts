import { PGlite } from '@electric-sql/pglite'
import migration from '../../supabase/migrations/0001_pocket_sync.sql?raw'
import { afterAll, beforeAll, describe, expect, it } from 'vitest'

/**
 * Runs the real migration in a real Postgres (PGlite) with a stand-in for Supabase's `auth`
 * schema, then checks the rules that matter: people only see their own rows, nobody writes
 * directly, and the newest edit wins.
 */
const ALICE = '11111111-1111-1111-1111-111111111111'
const BOB = '22222222-2222-2222-2222-222222222222'

let db: PGlite

async function as(user: string | null, sql: string, params: unknown[] = []) {
  await db.exec(`set role ${user === null ? 'anon' : 'authenticated'}`)
  await db.exec(`select set_config('request.jwt.claim.sub', '${user ?? ''}', false)`)
  try {
    return await db.query(sql, params)
  } finally {
    await db.exec('reset role')
  }
}

const row = (over: Record<string, unknown> = {}) => ({
  kind: 'transactions', id: 't1', data: { amount: 100 }, updated_at: '2026-12-21T04:00:00Z', device_id: 'phone', deleted: false, ...over,
})
const push = (user: string | null, rows: unknown[]) => as(user, 'select public.push_records($1::jsonb) as n', [JSON.stringify(rows)])
const mine = (user: string) => as(user, 'select kind, id, data, updated_at, device_id, deleted, seq from public.records order by seq')

beforeAll(async () => {
  db = new PGlite()
  await db.exec(`
    create role anon nologin; create role authenticated nologin;
    create schema auth;
    create table auth.users (id uuid primary key);
    create function auth.uid() returns uuid language sql stable as
      $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
    grant usage on schema auth to anon, authenticated;
    grant execute on function auth.uid() to anon, authenticated;
    grant usage on schema public to anon, authenticated;
    insert into auth.users values ('${ALICE}'), ('${BOB}');
  `)
  await db.exec(migration)
})
afterAll(async () => { await db.close() })

describe('push_records', () => {
  it('stores a record and returns how many were accepted', async () => {
    const r = await push(ALICE, [row(), row({ id: 't2' })])
    expect(r.rows[0]).toEqual({ n: 2 })
    expect((await mine(ALICE)).rows).toHaveLength(2)
  })

  it('the newest edit wins, whatever order they arrive in', async () => {
    await push(ALICE, [row({ id: 'c1', data: { v: 'new' }, updated_at: '2026-12-22T00:00:00Z' })])
    const late = await push(ALICE, [row({ id: 'c1', data: { v: 'old' }, updated_at: '2026-12-21T00:00:00Z', device_id: 'laptop' })])
    expect(late.rows[0]).toEqual({ n: 0 }) // an older edit arriving late is refused
    const rows = (await mine(ALICE)).rows as { id: string; data: { v: string } }[]
    expect(rows.find((r) => r.id === 'c1')!.data.v).toBe('new')
  })

  it('an exact tie goes to the higher device id, the same on every device', async () => {
    await push(ALICE, [row({ id: 'tie', data: { v: 'a' }, device_id: 'aaa' })])
    const second = await push(ALICE, [row({ id: 'tie', data: { v: 'z' }, device_id: 'zzz' })])
    expect(second.rows[0]).toEqual({ n: 1 })
    const third = await push(ALICE, [row({ id: 'tie', data: { v: 'a-again' }, device_id: 'aaa' })])
    expect(third.rows[0]).toEqual({ n: 0 })
  })

  it('keeps deletions as tombstones that can be undone by a newer edit', async () => {
    await push(ALICE, [row({ id: 'd1' })])
    await push(ALICE, [row({ id: 'd1', data: {}, deleted: true, updated_at: '2026-12-22T01:00:00Z' })])
    let d1 = ((await mine(ALICE)).rows as { id: string; deleted: boolean }[]).find((r) => r.id === 'd1')!
    expect(d1.deleted).toBe(true)
    await push(ALICE, [row({ id: 'd1', updated_at: '2026-12-23T01:00:00Z' })])
    d1 = ((await mine(ALICE)).rows as { id: string; deleted: boolean }[]).find((r) => r.id === 'd1')!
    expect(d1.deleted).toBe(false)
  })

  it('gives every accepted change a higher seq, so devices can ask what is new', async () => {
    await push(ALICE, [row({ id: 's1' })])
    const first = ((await mine(ALICE)).rows as { id: string; seq: number }[]).find((r) => r.id === 's1')!.seq
    await push(ALICE, [row({ id: 's1', updated_at: '2026-12-30T00:00:00Z' })])
    const second = ((await mine(ALICE)).rows as { id: string; seq: number }[]).find((r) => r.id === 's1')!.seq
    expect(Number(second)).toBeGreaterThan(Number(first))
  })

  it('cannot date an edit in the future to win every later conflict', async () => {
    await push(ALICE, [row({ id: 'future', updated_at: '2999-01-01T00:00:00Z' })])
    const stored = ((await mine(ALICE)).rows as { id: string; updated_at: string }[]).find((r) => r.id === 'future')!
    expect(new Date(stored.updated_at).getTime()).toBeLessThan(Date.now() + 60_000)
  })
})

describe('who can see and do what', () => {
  it('a person sees only their own records', async () => {
    await push(BOB, [row({ id: 'bob-only' })])
    expect(((await mine(BOB)).rows as { id: string }[]).map((r) => r.id)).toEqual(['bob-only'])
    expect(((await mine(ALICE)).rows as { id: string }[]).some((r) => r.id === 'bob-only')).toBe(false)
  })

  it('a person cannot write the table directly, or change someone else\'s rows', async () => {
    await expect(as(ALICE, `insert into public.records (user_id, kind, id, updated_at, device_id) values ('${ALICE}', 'budgets', 'x', now(), 'd')`)).rejects.toThrow()
    await expect(as(ALICE, `update public.records set data = '{"hacked":true}'`)).rejects.toThrow()
    await expect(as(ALICE, 'delete from public.records')).rejects.toThrow()
  })

  it('signed-out visitors can neither read nor push', async () => {
    await expect(as(null, 'select * from public.records')).rejects.toThrow()
    await expect(push(null, [row()])).rejects.toThrow()
  })

  it('refuses unknown kinds, giant records and huge batches', async () => {
    await expect(push(ALICE, [row({ kind: 'passwords' })])).rejects.toThrow()
    await expect(push(ALICE, [row({ id: 'big', data: { text: 'x'.repeat(25_000) } })])).rejects.toThrow()
    await expect(push(ALICE, Array.from({ length: 501 }, (_, i) => row({ id: `b${i}` })))).rejects.toThrow(/at most 500/)
  })
})
