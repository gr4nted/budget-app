import { useCallback, useEffect, useState } from 'react'
import { getRepository } from './repositories/RepositoryFactory'
import { addTransaction, getSnapshot } from './services/budgetService'
import type { BudgetSnapshot } from './types'
import { downloadBackup, readBackupFile } from './utils/backupFile'
import { addDays, getTodayLocal } from './utils/dates'
import { formatMYR } from './utils/money'

// TEMPORARY Week 3 check screen. Week 4 replaces it with the real dashboard.

const repo = getRepository()

/** First run only: one account with RM1,000 and a 30-day pay cycle starting today. */
async function ensureSetup(todayLocal: string) {
  if ((await repo.getPayCycle(todayLocal)) !== undefined) return
  await repo.saveAccount({
    id: 'account-main',
    name: 'Main',
    openingBalance: 100_000,
    createdAt: new Date().toISOString(),
  })
  await repo.savePayCycle({
    id: 'cycle-1',
    startDate: todayLocal,
    endDate: addDays(todayLocal, 29),
    income: 0,
  })
}

export default function App() {
  const [snapshot, setSnapshot] = useState<BudgetSnapshot | null>(null)
  const [error, setError] = useState<string | null>(null)

  const refresh = useCallback(async () => {
    const todayLocal = getTodayLocal()
    await ensureSetup(todayLocal)
    setSnapshot(await getSnapshot(repo, todayLocal, new Date().toISOString()))
  }, [])

  // Wraps every action so a failure shows on screen instead of vanishing into the console.
  const run = useCallback(async (action: () => Promise<void>) => {
    try {
      setError(null)
      await action()
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e))
    }
  }, [])

  useEffect(() => {
    void run(refresh)
  }, [run, refresh])

  const spend = (amount: number) =>
    run(async () => {
      const todayLocal = getTodayLocal()
      const nowIso = new Date().toISOString()
      setSnapshot(
        await addTransaction(
          repo,
          {
            id: crypto.randomUUID(),
            accountId: 'account-main',
            amount,
            type: 'expense',
            category: 'Food',
            description: 'Week 3 test',
            date: todayLocal,
            createdAt: nowIso,
          },
          todayLocal,
          nowIso,
        ),
      )
    })

  const exportData = () =>
    run(async () => downloadBackup(await repo.exportBackup(new Date().toISOString())))

  const importData = (file: File) =>
    run(async () => {
      await repo.importBackup(await readBackupFile(file))
      await refresh()
    })

  return (
    <main className="mx-auto max-w-md space-y-4 p-6">
      <h1 className="text-2xl font-bold">Week 3 storage check</h1>

      {error && <p className="rounded bg-red-100 p-3 text-red-800">{error}</p>}

      {snapshot ? (
        <dl className="grid grid-cols-2 gap-2">
          <dt>Balance</dt>
          <dd>{formatMYR(snapshot.currentBalance)}</dd>
          <dt>Available</dt>
          <dd>{formatMYR(snapshot.availableBalance)}</dd>
          <dt>Days left</dt>
          <dd>{snapshot.remainingDays}</dd>
          <dt>Daily allowance</dt>
          <dd>{formatMYR(snapshot.dailyAllowance)}</dd>
          <dt>Spent today</dt>
          <dd>{formatMYR(snapshot.spentToday)}</dd>
          <dt>Remaining today</dt>
          <dd>{formatMYR(snapshot.remainingToday)}</dd>
        </dl>
      ) : (
        <p>Loading...</p>
      )}

      <div className="flex flex-wrap gap-2">
        <button className="rounded bg-blue-600 px-3 py-2 text-white" onClick={() => void spend(1_000)}>
          Spend RM10
        </button>
        <button className="rounded bg-gray-700 px-3 py-2 text-white" onClick={() => void exportData()}>
          Export backup
        </button>
        <label className="cursor-pointer rounded bg-gray-700 px-3 py-2 text-white">
          Import backup
          <input
            type="file"
            accept="application/json"
            className="hidden"
            onChange={(e) => {
              const file = e.target.files?.[0]
              if (file) void importData(file)
              e.target.value = ''
            }}
          />
        </label>
      </div>
    </main>
  )
}