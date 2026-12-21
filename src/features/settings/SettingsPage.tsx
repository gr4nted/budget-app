import { useState } from 'react'
import { Card, ErrorNote } from '../../components/shared/ui'
import { getRepository } from '../../repositories/RepositoryFactory'
import { eraseAllData } from '../../services/budgetService'
import { useBudgetStore } from '../../stores/useBudgetStore'
import { downloadBackup, readBackupFile } from '../../utils/backupFile'
import { errorMessage } from '../../utils/errors'

const buttonClass = 'rounded-full bg-ink px-5 py-3 font-medium text-paper'

export default function SettingsPage() {
    const profile = useBudgetStore((s) => s.profile)
    const load = useBudgetStore((s) => s.load)
    const [error, setError] = useState<string | null>(null)
    const [notice, setNotice] = useState<string | null>(null)

    async function run(action: () => Promise<void>) {
        setError(null)
        setNotice(null)
        try {
            await action()
        } catch (e) {
            setError(errorMessage(e))
        }
    }

    const exportData = () =>
        run(async () => {
            downloadBackup(await getRepository().exportBackup(new Date().toISOString()))
            setNotice('Backup downloaded. Keep it somewhere safe, not just on this device.')
        })

    const importData = (file: File) =>
        run(async () => {
            if (!window.confirm('Importing replaces ALL data on this device. Continue?')) return
            await getRepository().importBackup(await readBackupFile(file))
            await load()
            setNotice('Backup restored.')
        })

    const eraseData = () =>
        run(async () => {
            const sure = window.confirm('Erase ALL data on this device? Export a backup first. This cannot be undone.')
            if (!sure) return
            await eraseAllData(getRepository(), new Date().toISOString())
            await load() // with no data left, the app returns to the setup screen
        })

    return (
        <section className="space-y-5">
            <h1 className="text-3xl font-bold">Settings</h1>

            <Card>
                <h2 className="font-bold">Profile</h2>
                <p className="mt-1 text-ink/60">
                    {profile?.name ?? 'No name set'} · {profile?.currency ?? 'MYR'} · {profile?.timezone}
                </p>
            </Card>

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