import 'fake-indexeddb/auto'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { BudgetDatabase } from '../../src/database/db'
import { LocalBudgetRepository } from '../../src/repositories/LocalBudgetRepository'
import { ZodError } from 'zod'
import { commitment, hold, makeState, NOW, tx, TODAY } from '../unit/helpers'

let counter = 0
const opened: BudgetDatabase[] = []

function freshDb(name = `budget-test-${++counter}`) {
    const db = new BudgetDatabase(name)
    opened.push(db)
    return { db, name, repo: new LocalBudgetRepository(db) }
}

afterEach(async () => {
    for (const db of opened.splice(0)) await db.delete()
})

/** Writes a complete engine state into a repository. */
async function seed(repo: LocalBudgetRepository, state = makeState()) {
    for (const a of state.accounts) await repo.saveAccount(a)
    for (const t of state.transactions) await repo.saveTransaction(t)
    for (const c of state.commitments) await repo.saveCommitment(c)
    for (const h of state.wishlistHolds) await repo.saveWishlistHold(h)
    await repo.savePayCycle(state.payCycle)
}

describe('transaction CRUD', () => {
    it('creates, reads, updates and deletes', async () => {
        const { repo } = freshDb()
        const t = tx({ type: 'expense', amount: 1_000, date: TODAY, description: 'Lunch' })

        await repo.saveTransaction(t)
        expect(await repo.getTransactions()).toEqual([t])

        await repo.saveTransaction({ ...t, amount: 1_200, description: 'Lunch + drink' })
        const [updated] = await repo.getTransactions()
        expect(updated.amount).toBe(1_200)
        expect(await repo.getTransactions()).toHaveLength(1) // same id: updated, not duplicated

        await repo.deleteTransaction(t.id)
        expect(await repo.getTransactions()).toEqual([])
    })

    it('returns transactions oldest first and filters by date and category', async () => {
        const { repo } = freshDb()
        await repo.saveTransaction(tx({ type: 'expense', amount: 100, date: '2026-12-20', category: 'Food' }))
        await repo.saveTransaction(tx({ type: 'expense', amount: 200, date: '2026-12-18', category: 'Transport' }))
        await repo.saveTransaction(tx({ type: 'expense', amount: 300, date: '2026-12-19', category: 'Food' }))

        expect((await repo.getTransactions()).map((t) => t.date)).toEqual([
            '2026-12-18',
            '2026-12-19',
            '2026-12-20',
        ])
        expect(await repo.getTransactions({ category: 'Food' })).toHaveLength(2)
        expect(await repo.getTransactions({ from: '2026-12-19' })).toHaveLength(2)
        expect(await repo.getTransactions({ from: '2026-12-19', to: '2026-12-19' })).toHaveLength(1)
    })

    it('rejects invalid data and writes nothing', async () => {
        const { repo } = freshDb()
        const bad = tx({ type: 'expense', amount: 12.5, date: TODAY })
        await expect(repo.saveTransaction(bad)).rejects.toBeInstanceOf(ZodError)
        expect(await repo.getTransactions()).toEqual([])
    })
})

describe('persistence', () => {
    it('keeps data after the database is closed and reopened (a page refresh)', async () => {
        const first = freshDb()
        await seed(first.repo, makeState({ transactions: [tx({ type: 'expense', amount: 2_500, date: TODAY })] }))
        first.db.close()

        const reopened = freshDb(first.name)
        expect(await reopened.repo.getTransactions()).toHaveLength(1)
        expect(await reopened.repo.getAccounts()).toHaveLength(1)
        expect(await reopened.repo.getPayCycle(TODAY)).toBeDefined()
    })
})

describe('getPayCycle', () => {
    const cycle = (id: string, startDate: string, endDate: string) => ({ id, startDate, endDate, income: 0 })

    it('returns the cycle that contains today', async () => {
        const { repo } = freshDb()
        await repo.savePayCycle(cycle('old', '2026-11-01', '2026-11-30'))
        await repo.savePayCycle(cycle('now', '2026-12-10', '2027-01-09'))
        expect((await repo.getPayCycle(TODAY))?.id).toBe('now')
    })

    it('falls back to the most recent started cycle when none contains today', async () => {
        const { repo } = freshDb()
        await repo.savePayCycle(cycle('a', '2026-10-01', '2026-10-31'))
        await repo.savePayCycle(cycle('b', '2026-11-01', '2026-11-30'))
        expect((await repo.getPayCycle(TODAY))?.id).toBe('b')
    })

    it('returns undefined when no cycle has started', async () => {
        const { repo } = freshDb()
        expect(await repo.getPayCycle(TODAY)).toBeUndefined()
        await repo.savePayCycle(cycle('future', '2027-02-01', '2027-02-28'))
        expect(await repo.getPayCycle(TODAY)).toBeUndefined()
    })
})

describe('loadState', () => {
    it('is null until a pay cycle exists', async () => {
        const { repo } = freshDb()
        await repo.saveAccount(makeState().accounts[0])
        expect(await repo.loadState(TODAY)).toBeNull()
    })

    it('returns everything the engine needs', async () => {
        const { repo } = freshDb()
        const state = makeState({
            transactions: [tx({ type: 'expense', amount: 500, date: TODAY })],
            commitments: [commitment({ amount: 50_000 })],
            wishlistHolds: [hold({ amount: 3_000 })],
        })
        await seed(repo, state)
        expect(await repo.loadState(TODAY)).toEqual(state)
    })
})

describe('profile', () => {
    it('saves and reads the profile', async () => {
        const { repo } = freshDb()
        expect(await repo.getProfile()).toBeUndefined()
        await repo.saveProfile({ currency: 'MYR', timezone: 'Asia/Kuala_Lumpur' })
        expect(await repo.getProfile()).toEqual({ currency: 'MYR', timezone: 'Asia/Kuala_Lumpur' })
    })
})

describe('payCommitment', () => {
    it('records the payment and marks the commitment paid together', async () => {
        const { repo } = freshDb()
        await seed(repo, makeState({ commitments: [commitment({ id: 'rent', amount: 50_000 })] }))

        await repo.payCommitment('rent', tx({ type: 'expense', amount: 50_000, date: TODAY, category: 'Bills' }))

        const [paid] = await repo.getCommitments()
        expect(paid.status).toBe('paid')
        const [payment] = await repo.getTransactions()
        expect(payment.commitmentId).toBe('rent')
    })

    it('undoes the payment if the second write fails (all or nothing)', async () => {
        const { db, repo } = freshDb()
        await seed(repo, makeState({ commitments: [commitment({ id: 'rent', amount: 50_000 })] }))
        vi.spyOn(db.commitments, 'put').mockRejectedValueOnce(new Error('disk full'))

        await expect(
            repo.payCommitment('rent', tx({ type: 'expense', amount: 50_000, date: TODAY })),
        ).rejects.toThrow()

        expect(await repo.getTransactions()).toEqual([]) // the payment was rolled back
        expect((await repo.getCommitments())[0].status).toBe('upcoming')
    })

    it('refuses a commitment that is missing or already paid', async () => {
        const { repo } = freshDb()
        await seed(repo, makeState({ commitments: [commitment({ id: 'rent', amount: 50_000, status: 'paid' })] }))
        const payment = tx({ type: 'expense', amount: 50_000, date: TODAY })

        await expect(repo.payCommitment('rent', payment)).rejects.toThrow('already paid')
        await expect(repo.payCommitment('nope', payment)).rejects.toThrow('not found')
        expect(await repo.getTransactions()).toEqual([])
    })
})

describe('backup', () => {
    it('round-trips: export, wipe, import', async () => {
        const source = freshDb()
        const state = makeState({
            transactions: [tx({ type: 'expense', amount: 700, date: TODAY })],
            commitments: [commitment({ amount: 50_000 })],
            wishlistHolds: [hold({ amount: 3_000 })],
        })
        await seed(source.repo, state)
        await source.repo.saveProfile({ currency: 'MYR', timezone: 'Asia/Kuala_Lumpur' })

        const backup = await source.repo.exportBackup(NOW)
        const asText = JSON.stringify(backup) // what a downloaded .json file would contain

        const target = freshDb()
        await target.repo.importBackup(JSON.parse(asText))

        expect(await target.repo.loadState(TODAY)).toEqual(state)
        expect(await target.repo.getProfile()).toBeDefined()
        expect(backup.exportedAt).toBe(NOW)
    })

    it('replaces existing data on import', async () => {
        const { repo } = freshDb()
        const source = freshDb()
        await seed(source.repo)
        const backup = await source.repo.exportBackup(NOW)

        await repo.saveTransaction(tx({ type: 'expense', amount: 999, date: TODAY }))
        await repo.importBackup(backup)
        expect(await repo.getTransactions()).toEqual([])
    })

    it('refuses a corrupt file and leaves existing data untouched', async () => {
        const { repo } = freshDb()
        await seed(repo, makeState({ transactions: [tx({ type: 'expense', amount: 700, date: TODAY })] }))
        const backup = await repo.exportBackup(NOW)
        backup.data.transactions[0] = { ...backup.data.transactions[0], amount: -5 }

        await expect(repo.importBackup(backup)).rejects.toBeInstanceOf(ZodError)
        await expect(repo.importBackup({ hello: 'world' })).rejects.toBeInstanceOf(ZodError)
        expect(await repo.getTransactions()).toHaveLength(1)
    })
})