import { useState, type FormEvent } from 'react'
import { ErrorNote, Field, inputClass } from '../../components/shared/ui'
import { useBudgetStore } from '../../stores/useBudgetStore'
import { addDays } from '../../utils/dates'
import { errorMessage } from '../../utils/errors'
import { parseRinggitToSen } from '../../utils/money'

/** Shown once, before any data exists. */
export default function SetupPage() {
    const todayLocal = useBudgetStore((s) => s.todayLocal)
    const completeSetup = useBudgetStore((s) => s.completeSetup)

    const [name, setName] = useState('')
    const [balance, setBalance] = useState('')
    const [startDate, setStartDate] = useState(todayLocal)
    const [endDate, setEndDate] = useState(addDays(todayLocal, 29))
    const [error, setError] = useState<string | null>(null)
    const [saving, setSaving] = useState(false)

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
        <form onSubmit={submit} className="mx-auto max-w-md space-y-5 px-6 py-10">
            <div className="space-y-2">
                <h1 className="text-3xl font-bold">Let's set up your budget</h1>
                <p className="text-ink/60">Two minutes, and you will see how much you can spend today.</p>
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
    )
}