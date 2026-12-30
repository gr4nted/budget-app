import { useState } from 'react'
import { Link } from 'react-router'
import { CloudCard } from './CloudCard'
import { DeviceCard } from './DeviceCard'
import { Card, ErrorNote } from '../../components/shared/ui'
import { getRepository } from '../../repositories/RepositoryFactory'
import { eraseAllData } from '../../services/budgetService'
import { useBudgetStore } from '../../stores/useBudgetStore'
import { useAuthStore } from '../../cloud/authStore'
import { backupSchema } from '../../types/schemas'
import { describeBackupError, downloadBackup, readBackupFile } from '../../utils/backupFile'
import { errorMessage } from '../../utils/errors'

const buttonClass = 'rounded-full bg-ink px-5 py-3 font-medium text-paper'

export default function SettingsPage() {
  const profile = useBudgetStore((s) => s.profile)
  const load = useBudgetStore((s) => s.load)
  const [error, setError] = useState<string | null>(null)
  const [notice, setNotice] = useState<string | null>(null)

  const signedIn = () => useAuthStore.getState().status === 'signed-in'

  async function run(action: () => Promise<void>, describe: (e: unknown) => string = errorMessage) {
    setError(null)
    setNotice(null)
    try {
      await action()
    } catch (e) {
      setError(describe(e))
    }
  }

  /** Before anything is replaced or erased, keep a copy of what is there now. */
  async function saveSafetyCopy(prefix: string) {
    downloadBackup(await getRepository().exportBackup(new Date().toISOString()), prefix)
  }

  const exportData = () =>
    run(async () => {
      downloadBackup(await getRepository().exportBackup(new Date().toISOString()))
      setNotice('Backup downloaded. Keep it somewhere safe, not just on this device.')
    })

  const importData = (file: File) =>
    run(async () => {
      // Check the file first, so a bad one never triggers a download or a prompt.
      const raw = await readBackupFile(file)
      backupSchema.parse(raw)
      const sure = window.confirm(
        `Restoring replaces everything on this device with the contents of this file. A copy of your current data will download first.${signedIn() ? ' You are signed in, so your cloud copy and your other devices will be updated to match.' : ''} Continue?`,
      )
      if (!sure) return
      await saveSafetyCopy('pocket-before-restore')
      await getRepository().importBackup(raw)
      await load()
      setNotice('Backup restored. A copy of what was here before was downloaded.')
    }, describeBackupError)

  const eraseData = () =>
    run(async () => {
      const sure = window.confirm(
        `Erase ALL data on this device? A backup of your current data will download first, so you can restore it later. This cannot be undone.${signedIn() ? ' You are signed in, so this ALSO erases your cloud copy and your budget on your other devices.' : ''}`,
      )
      if (!sure) return
      await saveSafetyCopy('pocket-before-erase')
      await eraseAllData(getRepository(), new Date().toISOString())
      await load() // with no data left, the app returns to the setup screen
    })

  return (
    <section className="space-y-5">
      <h1 className="text-3xl font-bold">Settings</h1>

      <Card className="divide-y divide-ink/10 !py-2">
        <Link to="/cycle" className="flex items-center justify-between py-3 font-medium">
          Pay cycle <span className="text-forest">Manage</span>
        </Link>
        <Link to="/health" className="flex items-center justify-between py-3 font-medium">
          Financial health <span className="text-forest">Open</span>
        </Link>
        <Link to="/analytics" className="flex items-center justify-between py-3 font-medium">
          Analytics <span className="text-forest">Open</span>
        </Link>
        <Link to="/forecast" className="flex items-center justify-between py-3 font-medium">
          Forecast <span className="text-forest">Open</span>
        </Link>
        <Link to="/insights" className="flex items-center justify-between py-3 font-medium">
          Insights <span className="text-forest">Open</span>
        </Link>
        <Link to="/think" className="flex items-center justify-between py-3 font-medium">
          Purchase check and Cool-Off Vault <span className="text-forest">Open</span>
        </Link>
        <Link to="/bills" className="flex items-center justify-between py-3 font-medium">
          Bills and subscriptions <span className="text-forest">Manage</span>
        </Link>
      </Card>

      <Card>
        <h2 className="font-bold">Profile</h2>
        <p className="mt-1 text-ink/60">
          {profile?.name ?? 'No name set'} · {profile?.currency ?? 'MYR'} · {profile?.timezone}
        </p>
      </Card>

      <CloudCard />

      <DeviceCard />

      <Card className="space-y-3">
        <h2 className="font-bold">Backup</h2>
        <p className="text-sm text-ink/60">
          Your data lives only in this browser. Export a backup regularly, because clearing site data
          deletes everything.
        </p>
        <div className="flex flex-wrap gap-2">
          <button type="button" className={buttonClass} onClick={() => void exportData()}>
            Export backup
          </button>
          <label className={`${buttonClass} cursor-pointer`}>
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
      </Card>

      <Card className="space-y-3">
        <h2 className="font-bold text-alert">Danger zone</h2>
        <button
          type="button"
          onClick={() => void eraseData()}
          className="rounded-full border border-alert px-5 py-3 font-medium text-alert"
        >
          Erase all data
        </button>
      </Card>

      <ErrorNote message={error} />
      {notice && <p className="rounded-2xl bg-forest/10 px-4 py-3 text-sm text-forest">{notice}</p>}
    </section>
  )
}
