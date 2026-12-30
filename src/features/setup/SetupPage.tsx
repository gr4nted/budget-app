import { useState, type FormEvent } from 'react'
import { useAuthStore } from '../../cloud/authStore'
import { ErrorNote, Field, inputClass } from '../../components/shared/ui'
import { CloudCard } from '../settings/CloudCard'
import { getRepository } from '../../repositories/RepositoryFactory'
import { useBudgetStore } from '../../stores/useBudgetStore'
import { describeBackupError, readBackupFile } from '../../utils/backupFile'
import { addDays } from '../../utils/dates'
import { errorMessage } from '../../utils/errors'
import { parseRinggitToSen } from '../../utils/money'

/** Shown once, before any data exists. */
export default function SetupPage() {
  const todayLocal = useBudgetStore((s) => s.todayLocal)
  const completeSetup = useBudgetStore((s) => s.completeSetup)
  const load = useBudgetStore((s) => s.load)

  const [name, setName] = useState('')
  const [balance, setBalance] = useState('')
  const [startDate, setStartDate] = useState(todayLocal)
  const [endDate, setEndDate] = useState(addDays(todayLocal, 29))
  const [error, setError] = useState<string | null>(null)
  const [saving, setSaving] = useState(false)
  const [restoreError, setRestoreError] = useState<string | null>(null)
  const cloudConfigured = useAuthStore((s) => s.configured)

  /** For when browser data was cleared: bring everything back from a backup file. */
  async function restore(file: File) {
    setRestoreError(null)
    try {
      await getRepository().importBackup(await readBackupFile(file))
      await load()
    } catch (e) {
      setRestoreError(describeBackupError(e))
    }
  }

  async function submit(event: FormEvent) {
    event.preventDefault()
    const openingBalance = parseRinggitToSen(balance)
    if (openingBalance === null) {
      setError('Enter the money you have right now, for example 850.50')
      return
    }
    setSaving(true)
    setError(null)
    try {
      await completeSetup({ name: name.trim() || undefined, openingBalance, startDate, endDate })
    } catch (e) {
      setError(errorMessage(e))
      setSaving(false)
    }
  }

  return (
    <div className="mx-auto max-w-md space-y-8 px-6 py-10">
      <form onSubmit={submit} className="space-y-5">
        <div className="space-y-2">
          <h1 className="text-3xl font-bold">Welcome to Pocket</h1>
          <p className="text-ink/60">
            Let's set up your budget. Two minutes, and you will see how much you can spend today.
          </p>
        </div>

        <Field label="Your name (optional)">
          <input className={inputClass} value={name} onChange={(e) => setName(e.target.value)} />
        </Field>

        <Field label="Money in your account right now" hint="In ringgit, for example 850.50">
          <input
            className={inputClass}
            inputMode="decimal"
            placeholder="0.00"
            value={balance}
            onChange={(e) => setBalance(e.target.value)}
          />
        </Field>

        <div className="grid grid-cols-2 gap-3">
          <Field label="Cycle starts">
            <input
              type="date"
              className={inputClass}
              value={startDate}
              onChange={(e) => setStartDate(e.target.value)}
            />
          </Field>
          <Field label="Cycle ends">
            <input
              type="date"
              className={inputClass}
              value={endDate}
              onChange={(e) => setEndDate(e.target.value)}
            />
          </Field>
        </div>
        <p className="text-sm text-ink/60">
          The cycle ends the day before you expect your next allowance or pay. That last day counts.
        </p>

        <ErrorNote message={error} />

        <button
          type="submit"
          disabled={saving}
          className="w-full rounded-full bg-lime py-4 text-base font-bold disabled:opacity-60"
        >
          {saving ? 'Saving...' : 'Start budgeting'}
        </button>
      </form>

      <section className="space-y-3 border-t border-ink/10 pt-6">
      <h2 className="font-bold">Already have a Pocket backup?</h2>
      <p className="text-sm text-ink/60">
        If your browser data was cleared, restore everything from a backup file instead of starting again.
      </p>
      <label className="inline-block cursor-pointer rounded-full border border-ink/20 bg-white px-5 py-3 font-medium">
        Restore from backup
        <input
          type="file"
          accept="application/json,.json"
          className="hidden"
          onChange={(e) => {
            const file = e.target.files?.[0]
            if (file) void restore(file)
            e.target.value = ''
          }}
        />
      </label>
      <ErrorNote message={restoreError} />
      </section>

      {cloudConfigured && (
        <section className="space-y-3 border-t border-ink/10 pt-6">
          <h2 className="font-bold">Use Pocket on another device?</h2>
          <p className="text-sm text-ink/60">
            Sign in to the account you use on your other device and your budget downloads here.
          </p>
          <CloudCard />
        </section>
      )}
    </div>
  )
}
