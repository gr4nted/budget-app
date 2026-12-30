import 'fake-indexeddb/auto'
import Dexie from 'dexie'
import { afterEach, expect, it } from 'vitest'
import { BudgetDatabase } from '../../src/database/db'
import { STORES_V1, STORES_V2, STORES_V3 } from '../../src/database/schema'
import { NOW } from '../unit/helpers'

const name = 'migration-v4-test'
afterEach(async () => { await Dexie.delete(name) })

it('a browser that already has version 3 upgrades to version 4 and keeps every record', async () => {
  const old = new Dexie(name)
  old.version(1).stores(STORES_V1)
  old.version(2).stores(STORES_V2)
  old.version(3).stores(STORES_V3)
  await old.open()
  await old.table('accounts').put({ id: 'a1', name: 'Main', openingBalance: 12_300, createdAt: NOW })
  await old.table('transactions').put({ id: 't1', accountId: 'a1', type: 'expense', amount: 500, category: 'Food', description: 'Lunch', date: '2026-12-21', createdAt: NOW })
  old.close()

  const db = new BudgetDatabase(name)
  await db.open()
  expect(await db.accounts.get('a1')).toMatchObject({ openingBalance: 12_300 })
  expect(await db.transactions.get('t1')).toMatchObject({ amount: 500 })
  expect(await db.syncMeta.count()).toBe(0)
  expect(await db.syncState.count()).toBe(0)
  db.close()
})
