import 'fake-indexeddb/auto'
import { afterEach, describe, expect, it } from 'vitest'
import { BudgetDatabase } from '../../src/database/db'
import { LocalBudgetRepository } from '../../src/repositories/LocalBudgetRepository'
import { addTransaction, getSnapshot } from '../../src/services/budgetService'
import { commitment, makeState, NOW, tx, TODAY } from '../unit/helpers'

let counter = 0
const opened: BudgetDatabase[] = []

function freshRepo() {
    const db = new BudgetDatabase(`service-test-${++counter}`)
    opened.push(db)
    return new LocalBudgetRepository(db)
}

afterEach(async () => {
    for (const db of opened.splice(0)) await db.delete()
})

describe('engine reading from the repository', () => {
    it('has no snapshot before a pay cycle is set up', async () => {
        expect(await getSnapshot(freshRepo(), TODAY, NOW)).toBeNull()
    })

    it('reproduces the roadmap example from stored data', async () => {
        const repo = freshRepo()
        const state = makeState({ commitments: [commitment({ amount: 50_000 })] })
        await repo.saveAccount(state.accounts[0])
        await repo.saveCommitment(state.commitments[0])
        await repo.savePayCycle(state.payCycle)

        const before = await getSnapshot(repo, TODAY, NOW)
        expect(before?.availableBalance).toBe(200_000)
        expect(before?.dailyAllowance).toBe(10_000)

        const after = await addTransaction(
            repo,
            tx({ type: 'expense', amount: 2_500, date: TODAY }),
            TODAY,
            NOW,
        )
        expect(after?.spentToday).toBe(2_500)
        expect(after?.dailyAllowance).toBe(10_000) // unchanged during the day
        expect(after?.remainingToday).toBe(7_500)
    })

    it('does not change the snapshot when the transaction is invalid', async () => {
        const repo = freshRepo()
        const state = makeState()
        await repo.saveAccount(state.accounts[0])
        await repo.savePayCycle(state.payCycle)

        await expect(
            addTransaction(repo, tx({ type: 'expense', amount: -1, date: TODAY }), TODAY, NOW),
        ).rejects.toThrow()
        expect((await getSnapshot(repo, TODAY, NOW))?.currentBalance).toBe(250_000)
    })
})