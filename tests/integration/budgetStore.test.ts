import 'fake-indexeddb/auto'
import { afterEach, describe, expect, it } from 'vitest'
import { BudgetDatabase } from '../../src/database/db'
import { LocalBudgetRepository } from '../../src/repositories/LocalBudgetRepository'
import { eraseAllData } from '../../src/services/budgetService'
import { createBudgetStore, MAIN_ACCOUNT_ID } from '../../src/stores/budgetStore'
import { tx } from '../unit/helpers'

let counter = 0
const opened: BudgetDatabase[] = []

/** A store on a fresh database, with a clock the test controls. */
function setup(start = '2026-12-21T04:00:00.000Z') {
    const db = new BudgetDatabase(`store-test-${++counter}`)
    opened.push(db)
    const repo = new LocalBudgetRepository(db)
    const clock = { current: new Date(start) }
    const store = createBudgetStore(repo, () => clock.current)
    return { db, repo, clock, store }
}

afterEach(async () => {
    for (const db of opened.splice(0)) await db.delete()
})

const SETUP = {
    name: 'Sam',
    openingBalance: 100_000,
    startDate: '2026-12-21',
    endDate: '2027-01-19',
}

describe('budget store', () => {
    it('asks for setup when the database is empty', async () => {
        const { store } = setup()
        expect(store.getState().status).toBe('loading')
        await store.getState().load()
        expect(store.getState().status).toBe('needs-setup')
        expect(store.getState().todayLocal).toBe('2026-12-21')
    })

    it('becomes ready after setup, with the right numbers', async () => {
        const { store } = setup()
        await store.getState().load()
        await store.getState().completeSetup(SETUP)

        const s = store.getState()
        expect(s.status).toBe('ready')
        expect(s.profile?.name).toBe('Sam')
        expect(s.snapshot?.currentBalance).toBe(100_000)
        expect(s.snapshot?.remainingDays).toBe(30)
        expect(s.snapshot?.dailyAllowance).toBe(3_333) // RM1,000 / 30 days, rounded down
        expect(s.state?.accounts[0].id).toBe(MAIN_ACCOUNT_ID)
    })

    it('writes nothing when setup is invalid', async () => {
        const { store, repo } = setup()
        await store.getState().load()
        await expect(
            store.getState().completeSetup({ ...SETUP, endDate: '2026-12-01' }), // ends before it starts
        ).rejects.toThrow()
        expect(await repo.getAccounts()).toEqual([])
        expect(await repo.getProfile()).toBeUndefined()
        expect(store.getState().status).toBe('needs-setup')
    })

    it('recalculates after saving, editing and deleting a transaction', async () => {
        const { store } = setup()
        await store.getState().load()
        await store.getState().completeSetup(SETUP)

        const lunch = tx({ type: 'expense', amount: 1_500, date: '2026-12-21', accountId: MAIN_ACCOUNT_ID })
        await store.getState().saveTransaction(lunch)
        expect(store.getState().snapshot?.spentToday).toBe(1_500)
        expect(store.getState().snapshot?.dailyAllowance).toBe(3_333) // fixed for the day
        expect(store.getState().snapshot?.remainingToday).toBe(1_833)

        await store.getState().saveTransaction({ ...lunch, amount: 2_000 })
        expect(store.getState().snapshot?.spentToday).toBe(2_000)
        expect(store.getState().state?.transactions).toHaveLength(1)

        await store.getState().deleteTransaction(lunch.id)
        expect(store.getState().snapshot?.spentToday).toBe(0)
        expect(store.getState().state?.transactions).toEqual([])
    })

    it('rejects an invalid transaction and leaves the numbers alone', async () => {
        const { store } = setup()
        await store.getState().load()
        await store.getState().completeSetup(SETUP)
        const before = store.getState().snapshot

        await expect(
            store.getState().saveTransaction(tx({ type: 'expense', amount: -5, date: '2026-12-21' })),
        ).rejects.toThrow()
        expect(store.getState().snapshot).toEqual(before)
    })

    it('moves to the next day when the clock passes Malaysian midnight', async () => {
        const { store, clock } = setup('2026-12-20T15:59:00.000Z') // 23:59 on 20 Dec in Malaysia
        await store.getState().load()
        await store.getState().completeSetup({ ...SETUP, startDate: '2026-12-20' })
        expect(store.getState().todayLocal).toBe('2026-12-20')
        const daysBefore = store.getState().snapshot?.remainingDays

        clock.current = new Date('2026-12-20T16:01:00.000Z') // 00:01 on 21 Dec
        await store.getState().load()
        expect(store.getState().todayLocal).toBe('2026-12-21')
        expect(store.getState().snapshot?.remainingDays).toBe((daysBefore ?? 0) - 1)
    })

    it('keeps filters in the store and clears them', async () => {
        const { store } = setup()
        store.getState().setFilters({ search: 'grab' })
        store.getState().setFilters({ category: 'Transport' })
        expect(store.getState().filters).toMatchObject({ search: 'grab', category: 'Transport' })
        store.getState().clearFilters()
        expect(store.getState().filters).toMatchObject({ search: '', category: 'all' })
    })

    it('returns to setup after all data is erased', async () => {
        const { store, repo } = setup()
        await store.getState().load()
        await store.getState().completeSetup(SETUP)
        await store.getState().saveTransaction(
            tx({ type: 'expense', amount: 500, date: '2026-12-21', accountId: MAIN_ACCOUNT_ID }),
        )

        await eraseAllData(repo, '2026-12-21T04:00:00.000Z')
        await store.getState().load()

        expect(store.getState().status).toBe('needs-setup')
        expect(await repo.getTransactions()).toEqual([])
        expect(await repo.getProfile()).toBeUndefined()
    })
})