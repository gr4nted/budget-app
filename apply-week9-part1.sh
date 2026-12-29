#!/bin/bash
# Week 9: Pocket rename, input limits, safer backups, duplicate checks, CSP, edge-case + regression tests.
# Run from the project root: bash apply-week9-part1.sh
# No new packages. It replaces vite.config.ts and index.html; your old copies are kept next to them
# as vite.config.ts.before-week9 and index.html.before-week9.
set -e
test -f package.json || { echo "Run this from the budget-app folder (no package.json here)."; exit 1; }
for f in vite.config.ts index.html; do
  if [ -f "$f" ] && [ ! -f "$f.before-week9" ]; then cp "$f" "$f.before-week9"; fi
done
mkdir -p docs
mkdir -p "docs"
cat > "docs/security-review.md" <<'__W9_END__'
# Pocket security review (Week 9)

Scope: everything in the app as of Week 9. There is no server and no account yet, so the review is mostly about the data on the device, the files the app reads, and the code the browser is allowed to run. Review again before adding Supabase (Weeks 11 to 12).

## What was checked

| Area | Finding | Result |
|---|---|---|
| Injected markup | No `dangerouslySetInnerHTML`, `innerHTML`, `eval`, `new Function` or `document.write` anywhere in `src`. React escapes everything it renders. | Clean |
| Secrets | No keys, tokens or passwords in the code, `index.html` or the service worker. | Clean |
| Network | The app makes no requests of its own. The only `fetch` is the service worker serving files from its own cache and origin. | Clean |
| Browser storage | Data lives in IndexedDB only. No `localStorage`. | Clean |
| Dependencies | `npm audit` should be run by you before each release (the sandbox cannot reach the audit service). | Do on your machine |

## Problems found and fixed

1. **No limits on what could be saved.** A pasted novel as a description, an amount of 10^15 sen, or the year 9999 would be stored and then break layouts or the arithmetic. Now: amounts up to RM10,000,000, names up to 100 characters, categories up to 50, descriptions up to 300, dates from 2000 to 2100, and text is trimmed. The limits are in `src/types/schemas.ts`, so every route into the database (forms, import, setup) shares them.
2. **A backup file was trusted too easily.** An edited or damaged backup could contain duplicate ids, transactions pointing at an account that does not exist, or a wrong time zone. Import now validates everything before it touches the database and refuses the whole file on the first problem, so a bad file can never leave a half-restored database.
3. **Restore and erase were one tap from losing everything.** Both now download a safety copy (`pocket-before-restore-DATE.json`, `pocket-before-erase-DATE.json`) before changing anything.
4. **Oversized or non-JSON files.** Import refuses files over 25 MB and explains when a file is not JSON or not a Pocket backup, naming the field that failed.
5. **No script restrictions.** The production build now carries a Content Security Policy: scripts, fonts, images, connections, workers and the manifest may only come from the app's own origin, and plugins (`object-src`) are off. An injected inline script is blocked (tested in a real browser). Inline styles stay allowed because Tailwind and Recharts set style attributes.
6. **Referrer leakage.** `no-referrer` is set so the page address is never sent anywhere.
7. **Old caches.** The service worker now deletes caches from the earlier app name, so a renamed release never serves stale files.

## Known limits (accepted for now)

- **IndexedDB is not encrypted.** Anyone who can use your unlocked browser profile can read the data. Pocket is a personal device app; if you share a computer, use a separate browser profile. Encrypting with a passphrase is possible later but means losing the data if the passphrase is lost.
- **Backups are plain JSON.** Keep them somewhere private.
- **The CSP is a meta tag.** Browsers apply it, but a meta tag cannot set `frame-ancestors`. When there is a server (or a host that lets you set headers), move the policy into a real `Content-Security-Policy` header and add `frame-ancestors 'none'`.
- **Clearing site data deletes everything.** That is how browsers work. Export a backup regularly; Settings shows the date of the last one.
- **A bill marked paid stays paid** if its payment transaction is later deleted. Not a security issue, but the balance and the bill list can then disagree.

## Data recovery

- Export from Settings creates `pocket-backup-DATE.json`.
- If the database is ever empty or damaged, the setup screen has "Restore from backup".
- Backups from the first release carry the id `budget-app` and still restore. That id is deliberately unchanged by the rename.

## Before adding Supabase

- Add the project URL to `connect-src` in the CSP (`vite.config.ts`) and nothing else.
- Use only the public anon key in the app, with row level security on every table. Never ship the service role key.
- Decide what happens when the cloud copy and the local copy disagree before writing sync code.
__W9_END__
mkdir -p "."
cat > "index.html" <<'__W9_END__'
<!doctype html>
<html lang="en">
  <head>
    <meta charset="UTF-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1.0, viewport-fit=cover" />
    <meta name="theme-color" content="#001F3F" />
    <meta name="color-scheme" content="light" />
    <meta name="description" content="A private budgeting app that works offline." />
    <meta name="mobile-web-app-capable" content="yes" />
    <meta name="apple-mobile-web-app-capable" content="yes" />
    <meta name="apple-mobile-web-app-title" content="Pocket" />
    <meta name="apple-mobile-web-app-status-bar-style" content="default" />
    <link rel="manifest" href="/manifest.webmanifest" />
    <link rel="icon" type="image/svg+xml" href="/icons/icon.svg" />
    <link rel="apple-touch-icon" href="/icons/apple-touch-icon.png" />
    <title>Pocket</title>
  </head>
  <body>
    <div id="root"></div>
    <script type="module" src="/src/main.tsx"></script>
  </body>
</html>
__W9_END__
mkdir -p "public"
cat > "public/manifest.webmanifest" <<'__W9_END__'
{
  "name": "Pocket",
  "short_name": "Pocket",
  "description": "A private budgeting app that works offline. Your records stay on your device.",
  "id": "./",
  "start_url": "./",
  "scope": "./",
  "display": "standalone",
  "orientation": "portrait",
  "background_color": "#f6f7ed",
  "theme_color": "#001f3f",
  "lang": "en",
  "categories": ["finance"],
  "icons": [
    { "src": "icons/icon-192.png", "sizes": "192x192", "type": "image/png", "purpose": "any" },
    { "src": "icons/icon-512.png", "sizes": "512x512", "type": "image/png", "purpose": "any" },
    { "src": "icons/icon-maskable-512.png", "sizes": "512x512", "type": "image/png", "purpose": "maskable" }
  ]
}
__W9_END__
mkdir -p "public"
cat > "public/sw.js" <<'__W9_END__'
// Service worker for the Pocket app. It keeps the app itself available offline.
// It never touches financial data: that lives in IndexedDB, which works offline on its own.
//
// vite.config.ts fills in VERSION and PRECACHE when the app is built, so this file is only
// useful from a build. Every file in PRECACHE is stored when the worker installs, which means
// the whole app, including lazily loaded screens, works offline after the first visit.

const VERSION = '__VERSION__'
const PRECACHE = /*__PRECACHE__*/[]

const CACHE_PREFIX = 'pocket-shell-'
// Caches from before the app was renamed. They are deleted once, so they do not linger.
const LEGACY_PREFIXES = ['budget-shell-']
const CACHE = CACHE_PREFIX + VERSION

const inScope = (path) => new URL(path, self.registration.scope).href

self.addEventListener('install', (event) => {
  // If any file fails to download, the install fails and the previous version keeps running.
  // There is no skipWaiting() here: a new version waits until the person chooses to reload,
  // so a screen is never half old code and half new.
  event.waitUntil(caches.open(CACHE).then((cache) => cache.addAll(PRECACHE.map(inScope))))
})

self.addEventListener('message', (event) => {
  if (event.data && event.data.type === 'SKIP_WAITING') self.skipWaiting()
})

self.addEventListener('activate', (event) => {
  event.waitUntil(
    (async () => {
      for (const name of await caches.keys()) {
        const ours = name.startsWith(CACHE_PREFIX) || LEGACY_PREFIXES.some((p) => name.startsWith(p))
        if (ours && name !== CACHE) await caches.delete(name)
      }
      await self.clients.claim()
    })(),
  )
})

self.addEventListener('fetch', (event) => {
  const request = event.request
  if (request.method !== 'GET') return
  if (new URL(request.url).origin !== self.location.origin) return
  event.respondWith(answer(request))
})

async function answer(request) {
  const cache = await caches.open(CACHE)
  const hit = await cache.match(request, { ignoreSearch: true })
  if (hit) return hit
  // Opening the app from the home screen or a bookmark: always give the app shell.
  if (request.mode === 'navigate') {
    const shell = await cache.match(inScope('index.html'))
    if (shell) return shell
  }
  return fetch(request)
}
__W9_END__
mkdir -p "src/engine"
cat > "src/engine/transactionChecks.ts" <<'__W9_END__'
import type { LocalDate, PayCycle, Transaction } from '../types'
import { addDays, daysBetween, formatShortDate } from '../utils/dates'
import { formatMYR } from '../utils/money'

/**
 * Gentle checks before saving a transaction. They never block: real life has two identical coffees
 * and receipts entered late. They only ask the person to look once more.
 */

export type CheckKind = 'duplicate' | 'far-future' | 'long-ago' | 'before-cycle'

export interface TransactionCheck {
  kind: CheckKind
  message: string
}

/** A date more than this far from today is probably a typo in the year. */
export const FAR_DAYS = 366

export type Candidate = Pick<Transaction, 'id' | 'type' | 'amount' | 'category' | 'date' | 'description'>

const sameText = (a: string, b: string) => a.trim().toLowerCase() === b.trim().toLowerCase()

/** An existing record with the same type, amount, category, day and description. Edits ignore themselves. */
export function findDuplicate(existing: Transaction[], candidate: Candidate): Transaction | null {
  return (
    existing.find(
      (t) =>
        t.id !== candidate.id &&
        t.commitmentId === undefined && // a bill payment is made from the Bills screen, not typed in
        t.type === candidate.type &&
        t.amount === candidate.amount &&
        t.category === candidate.category &&
        t.date === candidate.date &&
        sameText(t.description, candidate.description),
    ) ?? null
  )
}

/**
 * What is worth a second look. Date checks only apply to a new record or when the date was changed
 * (`previousDate`), so editing the amount of an old record does not nag about its age.
 */
export function checkTransaction(
  existing: Transaction[],
  candidate: Candidate,
  todayLocal: LocalDate,
  cycle: PayCycle,
  previousDate?: LocalDate,
): TransactionCheck[] {
  const checks: TransactionCheck[] = []

  if (findDuplicate(existing, candidate)) {
    checks.push({
      kind: 'duplicate',
      message: `You already have the same ${candidate.type} of ${formatMYR(candidate.amount)} in ${candidate.category} on ${formatShortDate(candidate.date)}. Is this a duplicate?`,
    })
  }

  if (previousDate !== candidate.date) {
    if (candidate.date > addDays(todayLocal, FAR_DAYS)) {
      checks.push({ kind: 'far-future', message: 'That date is more than a year away. Check that the year is right.' })
    } else if (daysBetween(candidate.date, todayLocal) > FAR_DAYS) {
      checks.push({ kind: 'long-ago', message: 'That date is more than a year ago. Check that the year is right.' })
    } else if (candidate.date < cycle.startDate) {
      checks.push({
        kind: 'before-cycle',
        message: `This is dated before your current pay cycle began on ${formatShortDate(cycle.startDate)}. It still changes your balance, but it will not count toward this cycle's budgets or spending.`,
      })
    }
  }
  return checks
}
__W9_END__
mkdir -p "src/features/settings"
cat > "src/features/settings/SettingsPage.tsx" <<'__W9_END__'
import { useState } from 'react'
import { Link } from 'react-router'
import { DeviceCard } from './DeviceCard'
import { Card, ErrorNote } from '../../components/shared/ui'
import { getRepository } from '../../repositories/RepositoryFactory'
import { eraseAllData } from '../../services/budgetService'
import { useBudgetStore } from '../../stores/useBudgetStore'
import { backupSchema } from '../../types/schemas'
import { describeBackupError, downloadBackup, readBackupFile } from '../../utils/backupFile'
import { errorMessage } from '../../utils/errors'

const buttonClass = 'rounded-full bg-ink px-5 py-3 font-medium text-paper'

export default function SettingsPage() {
  const profile = useBudgetStore((s) => s.profile)
  const load = useBudgetStore((s) => s.load)
  const [error, setError] = useState<string | null>(null)
  const [notice, setNotice] = useState<string | null>(null)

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
        'Restoring replaces everything on this device with the contents of this file. A copy of your current data will download first. Continue?',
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
        'Erase ALL data on this device? A backup of your current data will download first, so you can restore it later. This cannot be undone.',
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
__W9_END__
mkdir -p "src/features/setup"
cat > "src/features/setup/SetupPage.tsx" <<'__W9_END__'
import { useState, type FormEvent } from 'react'
import { ErrorNote, Field, inputClass } from '../../components/shared/ui'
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
    </div>
  )
}
__W9_END__
mkdir -p "src/features/transactions"
cat > "src/features/transactions/TransactionForm.tsx" <<'__W9_END__'
import { useEffect, useState, type FormEvent } from 'react'
import { ErrorNote, Field, inputClass } from '../../components/shared/ui'
import { describeGuardrailReason, triggerImpulseGuardrail, type GuardrailReason } from '../../engine/impulseGuardrail'
import { useBudgetStore } from '../../stores/useBudgetStore'
import { useUiStore } from '../../stores/uiStore'
import type { Transaction } from '../../types'
import { transactionSchema } from '../../types/schemas'
import { checkTransaction, type TransactionCheck } from '../../engine/transactionChecks'
import { categoriesFor } from '../../utils/categories'
import { errorMessage } from '../../utils/errors'
import { parseRinggitToSen, senToInputValue } from '../../utils/money'

const TYPES = [
  { value: 'expense', label: 'Expense' },
  { value: 'income', label: 'Income' },
  { value: 'refund', label: 'Refund' },
] as const

/** Renders nothing until opened. The `key` makes React start with fresh fields each time. */
export function TransactionForm() {
  const open = useUiStore((s) => s.formOpen)
  const editingId = useUiStore((s) => s.editingId)
  if (!open) return null
  return <FormSheet key={editingId ?? 'new'} editingId={editingId} />
}

function FormSheet({ editingId }: { editingId: string | null }) {
  const closeForm = useUiStore((s) => s.closeForm)
  const state = useBudgetStore((s) => s.state)
  const todayLocal = useBudgetStore((s) => s.todayLocal)
  const nowIso = useBudgetStore((s) => s.nowIso)
  const saveTransaction = useBudgetStore((s) => s.saveTransaction)
  const deleteTransaction = useBudgetStore((s) => s.deleteTransaction)
  const snapshot = useBudgetStore((s) => s.snapshot)
  const createHold = useBudgetStore((s) => s.createHold)

  const editing = state?.transactions.find((t) => t.id === editingId)

  const [type, setType] = useState<Transaction['type']>(editing?.type ?? 'expense')
  const [amount, setAmount] = useState(editing ? senToInputValue(editing.amount) : '')
  const [category, setCategory] = useState(editing?.category ?? categoriesFor('expense')[0])
  const [date, setDate] = useState(editing?.date ?? todayLocal)
  const [description, setDescription] = useState(editing?.description ?? '')
  const [error, setError] = useState<string | null>(null)
  const [saving, setSaving] = useState(false)
  // Set when a new expense today looks like an impulse buy, until the person decides.
  const [warning, setWarning] = useState<GuardrailReason[] | null>(null)
  // Set when the entry looks like a duplicate or has an odd date, until the person decides.
  const [checks, setChecks] = useState<TransactionCheck[] | null>(null)
  const [checksAccepted, setChecksAccepted] = useState(false)

  // A payment that settles a commitment must stay an expense.
  const typeLocked = editing?.commitmentId !== undefined

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => e.key === 'Escape' && closeForm()
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [closeForm])

  function changeType(next: Transaction['type']) {
    setType(next)
    if (!categoriesFor(next).includes(category)) setCategory(categoriesFor(next)[0])
  }

  async function submit(event?: FormEvent, skipGuardrail = false, acceptChecks = checksAccepted) {
    event?.preventDefault()
    const sen = parseRinggitToSen(amount)
    if (sen === null || sen === 0) {
      setError('Enter an amount greater than zero, for example 12.50')
      return
    }
    const accountId = editing?.accountId ?? state?.accounts[0]?.id
    if (accountId === undefined) {
      setError('No account found. Finish the setup first.')
      return
    }

    const candidate: Transaction = {
      id: editing?.id ?? crypto.randomUUID(),
      accountId,
      amount: sen,
      type,
      category,
      description: description.trim(),
      date,
      createdAt: editing?.createdAt ?? nowIso,
      ...(editing?.commitmentId ? { commitmentId: editing.commitmentId } : {}),
    }
    const parsed = transactionSchema.safeParse(candidate)
    if (!parsed.success) {
      setError(parsed.error.issues[0].message)
      return
    }

    // A quick look for duplicates and odd dates. It asks once and never blocks.
    if (!acceptChecks && state) {
      const found = checkTransaction(state.transactions, parsed.data, todayLocal, state.payCycle, editing?.date)
      if (found.length > 0) {
        setChecks(found)
        return
      }
    }

    // Only a new purchase made today is worth pausing on. Logging something already bought
    // earlier, or editing a record, never nags.
    if (!skipGuardrail && !editing && snapshot && type === 'expense' && date === todayLocal) {
      const guard = triggerImpulseGuardrail(snapshot, description.trim() || category, sen, nowIso)
      if (guard.triggered) {
        setWarning(guard.reasons)
        return
      }
    }

    setSaving(true)
    setError(null)
    try {
      await saveTransaction(parsed.data)
      closeForm()
    } catch (e) {
      setError(errorMessage(e))
      setSaving(false)
    }
  }

  async function park() {
    const sen = parseRinggitToSen(amount)
    if (sen === null || sen === 0) return
    setError(null)
    try {
      await createHold({ itemName: description.trim() || category, amount: sen, category })
      closeForm()
    } catch (e) {
      setError(errorMessage(e))
    }
  }

  async function remove() {
    if (!editing || !window.confirm('Delete this transaction?')) return
    try {
      await deleteTransaction(editing.id)
      closeForm()
    } catch (e) {
      setError(errorMessage(e))
    }
  }

  return (
    <div
      className="fixed inset-0 z-50 flex items-end justify-center bg-ink/50"
      onClick={(e) => e.target === e.currentTarget && closeForm()}
    >
      <form
        onSubmit={submit}
        role="dialog"
        aria-modal="true"
        aria-label={editing ? 'Edit transaction' : 'Add transaction'}
        className="max-h-[92dvh] w-full max-w-md space-y-4 overflow-y-auto rounded-t-[2rem] bg-paper p-6"
      >
        <h2 className="text-xl font-bold">{editing ? 'Edit transaction' : 'Add transaction'}</h2>

        {!typeLocked && (
          <div className="grid grid-cols-3 gap-1 rounded-full bg-ink/8 p-1" role="group" aria-label="Type">
            {TYPES.map((t) => (
              <button
                key={t.value}
                type="button"
                aria-pressed={type === t.value}
                onClick={() => changeType(t.value)}
                className={`rounded-full py-2 text-sm font-medium ${
                  type === t.value ? 'bg-ink text-paper' : ''
                }`}
              >
                {t.label}
              </button>
            ))}
          </div>
        )}

        <Field label="Amount (RM)">
          <input
            className={inputClass}
            inputMode="decimal"
            placeholder="0.00"
            autoFocus
            value={amount}
            onChange={(e) => setAmount(e.target.value)}
          />
        </Field>

        <div className="grid grid-cols-2 gap-3">
          <Field label="Category">
            <select className={inputClass} value={category} onChange={(e) => setCategory(e.target.value)}>
              {categoriesFor(type).map((c) => (
                <option key={c}>{c}</option>
              ))}
            </select>
          </Field>
          <Field label="Date">
            <input type="date" className={inputClass} value={date} onChange={(e) => setDate(e.target.value)} />
          </Field>
        </div>
        {date > todayLocal && (
          <p className="text-sm text-ink/60">This date is in the future, so it counts from that day.</p>
        )}

        <Field label="Description (optional)">
          <input
            className={inputClass}
            value={description}
            onChange={(e) => setDescription(e.target.value)}
          />
        </Field>

        <ErrorNote message={error} />

        {checks !== null && warning === null && (
          <div role="alert" className="space-y-3 rounded-2xl bg-ink/5 p-4">
            <p className="font-bold">Double-check this</p>
            <ul className="list-disc space-y-1 pl-5 text-sm">
              {checks.map((c) => (
                <li key={c.kind}>{c.message}</li>
              ))}
            </ul>
            <div className="grid gap-2">
              <button
                type="button"
                onClick={() => {
                  setChecksAccepted(true)
                  setChecks(null)
                  void submit(undefined, false, true)
                }}
                className="rounded-full bg-lime py-3 font-bold"
              >
                Save anyway
              </button>
              <button type="button" onClick={() => setChecks(null)} className="py-2 font-medium text-ink/60">
                Go back and edit
              </button>
            </div>
          </div>
        )}

        {warning !== null && (
          <div className="space-y-3 rounded-2xl bg-lime/40 p-4">
            <p className="font-bold">Worth a pause before you spend this</p>
            <ul className="list-disc space-y-1 pl-5 text-sm">
              {warning.map((r) => (
                <li key={r}>{describeGuardrailReason(r)}</li>
              ))}
            </ul>
            <p className="text-sm text-ink/70">
              Park it for 24 hours and the money is set aside. Tomorrow you decide whether you still want it.
            </p>
            <div className="grid gap-2">
              <button type="button" onClick={() => void park()} className="rounded-full bg-lime py-3 font-bold">
                Park it for 24 hours
              </button>
              <button
                type="button"
                onClick={() => void submit(undefined, true)}
                className="rounded-full border border-ink/20 py-3 font-medium"
              >
                Save anyway
              </button>
              <button type="button" onClick={() => setWarning(null)} className="py-2 font-medium text-ink/60">
                Go back and edit
              </button>
            </div>
          </div>
        )}

        <div className={warning !== null || checks !== null ? 'hidden' : 'flex gap-3'}>
          {editing && (
            <button
              type="button"
              onClick={() => void remove()}
              className="rounded-full border border-alert px-5 py-3 font-medium text-alert"
            >
              Delete
            </button>
          )}
          <button
            type="button"
            onClick={closeForm}
            className="rounded-full border border-ink/20 px-5 py-3 font-medium"
          >
            Cancel
          </button>
          <button
            type="submit"
            disabled={saving}
            className="flex-1 rounded-full bg-lime py-3 font-bold disabled:opacity-60"
          >
            {saving ? 'Saving...' : 'Save'}
          </button>
        </div>
      </form>
    </div>
  )
}
__W9_END__
mkdir -p "src/repositories"
cat > "src/repositories/LocalBudgetRepository.ts" <<'__W9_END__'
import type { BudgetDatabase } from '../database/db'
import {
  accountSchema,
  backupSchema,
  budgetSchema,
  commitmentSchema,
  contributionSchema,
  payCycleSchema,
  PROFILE_SETTING_KEY,
  recurringCommitmentSchema,
  savingsGoalSchema,
  transactionSchema,
  userProfileSchema,
  wishlistHoldSchema,
  type BackupFile,
} from '../types/schemas'
import type {
  Account,
  Budget,
  BudgetState,
  Commitment,
  IsoTimestamp,
  LocalDate,
  PayCycle,
  RecurringCommitment,
  SavingsContribution,
  SavingsGoal,
  Transaction,
  UserProfile,
  WishlistHold,
} from '../types'
import type { BudgetRepository, ResolveHoldInput, StartCycleInput, TransactionFilter } from './BudgetRepository'

const PROFILE_KEY = PROFILE_SETTING_KEY

export class LocalBudgetRepository implements BudgetRepository {
  private readonly db: BudgetDatabase

  constructor(db: BudgetDatabase) {
    this.db = db
  }

  // Accounts

  getAccounts(): Promise<Account[]> {
    return this.db.accounts.toArray()
  }

  async saveAccount(account: Account): Promise<void> {
    await this.db.accounts.put(accountSchema.parse(account))
  }

  // Transactions

  async getTransactions(filter: TransactionFilter = {}): Promise<Transaction[]> {
    const rows = await this.db.transactions.orderBy('date').toArray()
    return rows
      .filter((t) => filter.from === undefined || t.date >= filter.from)
      .filter((t) => filter.to === undefined || t.date <= filter.to)
      .filter((t) => filter.category === undefined || t.category === filter.category)
  }

  async saveTransaction(transaction: Transaction): Promise<void> {
    await this.db.transactions.put(transactionSchema.parse(transaction))
  }

  async deleteTransaction(id: string): Promise<void> {
    await this.db.transactions.delete(id)
  }

  // Commitments

  getCommitments(): Promise<Commitment[]> {
    return this.db.commitments.toArray()
  }

  async saveCommitment(commitment: Commitment): Promise<void> {
    await this.db.commitments.put(commitmentSchema.parse(commitment))
  }

  async deleteCommitment(id: string): Promise<void> {
    await this.db.commitments.delete(id)
  }

  async applyCommitmentChanges(changes: { upsert: Commitment[]; remove: string[] }): Promise<void> {
    const upsert = changes.upsert.map((c) => commitmentSchema.parse(c)) // validate before writing
    await this.db.transaction('rw', this.db.commitments, async () => {
      await this.db.commitments.bulkDelete(changes.remove)
      await this.db.commitments.bulkPut(upsert)
    })
  }

  // Recurring commitments

  getRecurringCommitments(): Promise<RecurringCommitment[]> {
    return this.db.recurringCommitments.toArray()
  }

  async saveRecurringCommitment(recurring: RecurringCommitment): Promise<void> {
    await this.db.recurringCommitments.put(recurringCommitmentSchema.parse(recurring))
  }

  async deleteRecurringCommitment(id: string): Promise<void> {
    await this.db.transaction('rw', this.db.recurringCommitments, this.db.commitments, async () => {
      await this.db.commitments
        .filter((c) => c.recurringId === id && c.status === 'upcoming')
        .delete()
      await this.db.recurringCommitments.delete(id)
    })
  }

  async payCommitment(commitmentId: string, payment: Transaction): Promise<void> {
    const parsed = transactionSchema.parse({ ...payment, commitmentId })

    // One database transaction: if anything inside throws, every write inside is undone.
    await this.db.transaction('rw', this.db.commitments, this.db.transactions, async () => {
      const commitment = await this.db.commitments.get(commitmentId)
      if (!commitment) throw new Error(`Commitment ${commitmentId} not found`)
      if (commitment.status !== 'upcoming') {
        throw new Error(`Commitment ${commitmentId} is already ${commitment.status}`)
      }
      await this.db.transactions.put(parsed)
      await this.db.commitments.put({ ...commitment, status: 'paid' })
    })
  }

  // Wishlist holds

  getWishlistHolds(): Promise<WishlistHold[]> {
    return this.db.wishlistHolds.toArray()
  }

  async saveWishlistHold(hold: WishlistHold): Promise<void> {
    await this.db.wishlistHolds.put(wishlistHoldSchema.parse(hold))
  }

  async resolveHold(input: ResolveHoldInput): Promise<void> {
    const hold = wishlistHoldSchema.parse(input.hold)
    if (hold.status === 'holding') throw new Error('A resolved hold cannot still be holding')
    const transaction = input.transaction && transactionSchema.parse(input.transaction)
    const contribution = input.contribution && contributionSchema.parse(input.contribution)

    await this.db.transaction(
      'rw',
      this.db.wishlistHolds,
      this.db.transactions,
      this.db.savingsContributions,
      async () => {
        const existing = await this.db.wishlistHolds.get(hold.id)
        if (!existing) throw new Error(`Hold ${hold.id} not found`)
        if (existing.status !== 'holding') throw new Error(`Hold ${hold.id} is already ${existing.status}`)
        await this.db.wishlistHolds.put(hold)
        if (transaction) await this.db.transactions.put(transaction)
        if (contribution) await this.db.savingsContributions.put(contribution)
      },
    )
  }

  // Budgets

  getBudgets(): Promise<Budget[]> {
    return this.db.budgets.toArray()
  }

  async saveBudget(budget: Budget): Promise<void> {
    await this.db.budgets.put(budgetSchema.parse(budget))
  }

  async deleteBudget(id: string): Promise<void> {
    await this.db.budgets.delete(id)
  }

  // Savings goals

  getGoals(): Promise<SavingsGoal[]> {
    return this.db.savingsGoals.toArray()
  }

  async saveGoal(goal: SavingsGoal): Promise<void> {
    await this.db.savingsGoals.put(savingsGoalSchema.parse(goal))
  }

  async deleteGoal(id: string): Promise<void> {
    // Both deletes succeed together or neither happens, so money is never left allocated
    // to a goal that no longer exists.
    await this.db.transaction('rw', this.db.savingsGoals, this.db.savingsContributions, async () => {
      await this.db.savingsContributions.where('goalId').equals(id).delete()
      await this.db.savingsGoals.delete(id)
    })
  }

  getContributions(): Promise<SavingsContribution[]> {
    return this.db.savingsContributions.toArray()
  }

  async saveContribution(contribution: SavingsContribution): Promise<void> {
    await this.db.savingsContributions.put(contributionSchema.parse(contribution))
  }

  // Pay cycles

  async getPayCycle(todayLocal: LocalDate): Promise<PayCycle | undefined> {
    const cycles = await this.db.payCycles.orderBy('startDate').toArray()
    const current = cycles.find((c) => c.startDate <= todayLocal && todayLocal <= c.endDate)
    if (current) return current
    return cycles.filter((c) => c.startDate <= todayLocal).at(-1)
  }

  async savePayCycle(cycle: PayCycle): Promise<void> {
    await this.db.payCycles.put(payCycleSchema.parse(cycle))
  }

  getPayCycles(): Promise<PayCycle[]> {
    return this.db.payCycles.orderBy('startDate').toArray()
  }

  async startCycle(input: StartCycleInput): Promise<void> {
    // Validate everything first, then write it all in one step.
    const cycle = payCycleSchema.parse(input.cycle)
    const previous = input.previous && payCycleSchema.parse(input.previous)
    const income = input.income && transactionSchema.parse(input.income)
    const budgets = input.budgets.map((b) => budgetSchema.parse(b))

    await this.db.transaction('rw', this.db.payCycles, this.db.transactions, this.db.budgets, async () => {
      if (previous) await this.db.payCycles.put(previous)
      await this.db.payCycles.put(cycle)
      if (income) await this.db.transactions.put(income)
      await this.db.budgets.bulkPut(budgets)
    })
  }

  // Profile

  async getProfile(): Promise<UserProfile | undefined> {
    const row = await this.db.settings.get(PROFILE_KEY)
    return row === undefined ? undefined : userProfileSchema.parse(row.value)
  }

  async saveProfile(profile: UserProfile): Promise<void> {
    await this.db.settings.put({ key: PROFILE_KEY, value: userProfileSchema.parse(profile) })
  }

  // Engine input

  async loadState(todayLocal: LocalDate): Promise<BudgetState | null> {
    const [accounts, transactions, commitments, wishlistHolds, contributions, payCycle] =
      await Promise.all([
        this.getAccounts(),
        this.getTransactions(),
        this.getCommitments(),
        this.getWishlistHolds(),
        this.getContributions(),
        this.getPayCycle(todayLocal),
      ])
    if (payCycle === undefined) return null
    return { accounts, transactions, commitments, wishlistHolds, contributions, payCycle }
  }

  // Backup

  exportBackup(nowIso: IsoTimestamp): Promise<BackupFile> {
    // A read-only database transaction gives one consistent snapshot across all tables.
    return this.db.transaction('r', this.db.tables, async () => ({
      app: 'budget-app' as const,
      version: 1 as const,
      exportedAt: nowIso,
      data: {
        accounts: await this.db.accounts.toArray(),
        transactions: await this.db.transactions.toArray(),
        commitments: await this.db.commitments.toArray(),
        wishlistHolds: await this.db.wishlistHolds.toArray(),
        budgets: await this.db.budgets.toArray(),
        payCycles: await this.db.payCycles.toArray(),
        settings: await this.db.settings.toArray(),
        savingsGoals: await this.db.savingsGoals.toArray(),
        savingsContributions: await this.db.savingsContributions.toArray(),
        recurringCommitments: await this.db.recurringCommitments.toArray(),
      },
    }))
  }

  async importBackup(raw: unknown): Promise<void> {
    // Validate everything BEFORE deleting anything, so a bad file can never wipe good data.
    const { data } = backupSchema.parse(raw)

    await this.db.transaction('rw', this.db.tables, async () => {
      await Promise.all(this.db.tables.map((table) => table.clear()))
      await this.db.accounts.bulkPut(data.accounts)
      await this.db.transactions.bulkPut(data.transactions)
      await this.db.commitments.bulkPut(data.commitments)
      await this.db.wishlistHolds.bulkPut(data.wishlistHolds)
      await this.db.budgets.bulkPut(data.budgets)
      await this.db.payCycles.bulkPut(data.payCycles)
      await this.db.settings.bulkPut(data.settings)
      await this.db.savingsGoals.bulkPut(data.savingsGoals)
      await this.db.savingsContributions.bulkPut(data.savingsContributions)
      await this.db.recurringCommitments.bulkPut(data.recurringCommitments)
    })
  }
}
__W9_END__
mkdir -p "src/types"
cat > "src/types/schemas.ts" <<'__W9_END__'
import { z } from 'zod'
import type {
  Account,
  Budget,
  Commitment,
  RecurringCommitment,
  PayCycle,
  SavingsContribution,
  SavingsGoal,
  Transaction,
  UserProfile,
  WishlistHold,
} from './index'

/**
 * Runtime validation. TypeScript types vanish when the app runs, so anything that crosses a
 * boundary (a form, the database, an imported backup) is checked here first.
 */

/** RM10,000,000.00. Far beyond any personal budget, and well inside what a number can hold exactly. */
export const MAX_SEN = 1_000_000_000
export const MAX_NAME_LENGTH = 100
export const MAX_CATEGORY_LENGTH = 50
export const MAX_DESCRIPTION_LENGTH = 300
const MAX_ID_LENGTH = 100

const sen = z.number().int().min(-MAX_SEN, 'Amount is too large').max(MAX_SEN, 'Amount is too large')
const positiveSen = sen.positive()
const id = z.string().min(1).max(MAX_ID_LENGTH)
const nonEmpty = z.string().min(1)
/** Text a person types: surrounding spaces are dropped, blank is refused, and length is capped. */
const name = z.string().trim().min(1, 'Enter a name').max(MAX_NAME_LENGTH, 'That name is too long')
const category = z.string().trim().min(1, 'Choose a category').max(MAX_CATEGORY_LENGTH, 'That category name is too long')
const isoTimestamp = z.iso.datetime()

function isRealDate(value: string): boolean {
  const [y, m, d] = value.split('-').map(Number)
  const date = new Date(Date.UTC(y, m - 1, d))
  return date.getUTCFullYear() === y && date.getUTCMonth() === m - 1 && date.getUTCDate() === d
}

export const MIN_DATE = '2000-01-01'
export const MAX_DATE = '2100-12-31'

const localDate = z
  .string()
  .regex(/^\d{4}-\d{2}-\d{2}$/, 'Expected YYYY-MM-DD')
  .refine(isRealDate, 'Not a real calendar date')
  .refine((v) => v >= MIN_DATE && v <= MAX_DATE, 'Date must be between 2000 and 2100')

/** A bad time zone would crash every date calculation, so it is refused at the door. */
function isValidTimeZone(value: string): boolean {
  try {
    new Intl.DateTimeFormat('en-US', { timeZone: value })
    return true
  } catch {
    return false
  }
}

export const userProfileSchema: z.ZodType<UserProfile> = z.object({
  currency: z.literal('MYR'),
  timezone: nonEmpty.refine(isValidTimeZone, 'Not a valid time zone'),
  name: name.optional(),
})

export const accountSchema: z.ZodType<Account> = z.object({
  id,
  name,
  openingBalance: sen,
  createdAt: isoTimestamp,
})

export const transactionSchema: z.ZodType<Transaction> = z
  .object({
    id,
    accountId: id,
    amount: positiveSen,
    type: z.enum(['income', 'expense', 'refund']),
    category,
    description: z.string().max(MAX_DESCRIPTION_LENGTH, 'That description is too long'),
    date: localDate,
    createdAt: isoTimestamp,
    commitmentId: id.optional(),
  })
  .refine((t) => t.commitmentId === undefined || t.type === 'expense', {
    message: 'Only an expense can pay a commitment',
    path: ['commitmentId'],
  })

export const commitmentSchema: z.ZodType<Commitment> = z.object({
  id,
  name,
  amount: positiveSen,
  dueDate: localDate,
  category,
  status: z.enum(['upcoming', 'paid', 'skipped']),
  recurringId: id.optional(),
})

export const recurringCommitmentSchema: z.ZodType<RecurringCommitment> = z.object({
  id,
  name,
  amount: positiveSen,
  category,
  frequency: z.enum(['weekly', 'fortnightly', 'monthly', 'yearly']),
  startDate: localDate,
  active: z.boolean(),
  createdAt: isoTimestamp,
})

export const budgetSchema: z.ZodType<Budget> = z.object({
  id,
  category,
  limit: positiveSen,
  payCycleId: id,
})

export const payCycleSchema: z.ZodType<PayCycle> = z
  .object({
    id,
    startDate: localDate,
    endDate: localDate,
    income: sen.nonnegative(),
  })
  .refine((c) => c.endDate >= c.startDate, {
    message: 'End date cannot be before the start date',
    path: ['endDate'],
  })

export const wishlistHoldSchema: z.ZodType<WishlistHold> = z
  .object({
    id,
    itemName: name,
    amount: positiveSen,
    createdAt: isoTimestamp,
    expiresAt: isoTimestamp,
    status: z.enum(['holding', 'purchased', 'skipped', 'skipped_to_goal']),
    goalId: id.optional(),
    category: category.optional(),
  })
  .refine((h) => Date.parse(h.expiresAt) > Date.parse(h.createdAt), {
    message: 'A hold must expire after it is created',
    path: ['expiresAt'],
  })

export const savingsGoalSchema: z.ZodType<SavingsGoal> = z.object({
  id,
  name,
  targetAmount: positiveSen,
  targetDate: localDate.optional(),
  createdAt: isoTimestamp,
})

export const contributionSchema: z.ZodType<SavingsContribution> = z.object({
  id,
  goalId: id,
  amount: sen.refine((n) => n !== 0, 'Amount cannot be zero'),
  date: localDate,
  createdAt: isoTimestamp,
})

export const settingSchema = z.object({
  key: nonEmpty,
  value: z.unknown(),
})

export const PROFILE_SETTING_KEY = 'profile'

/** The first duplicate id in a list, if there is one. Importing would silently keep only one of them. */
function firstDuplicate(items: { id: string }[]): string | undefined {
  const seen = new Set<string>()
  for (const item of items) {
    if (seen.has(item.id)) return item.id
    seen.add(item.id)
  }
  return undefined
}

/** The backup file. `version` lets a future release recognise and migrate old backups. */
export const backupSchema = z
  .object({
    app: z.literal('budget-app'), // the file format's identifier. It stays the same whatever the app is called.
    version: z.literal(1),
    exportedAt: isoTimestamp,
    data: z.object({
      accounts: z.array(accountSchema),
      transactions: z.array(transactionSchema),
      commitments: z.array(commitmentSchema),
      wishlistHolds: z.array(wishlistHoldSchema),
      budgets: z.array(budgetSchema),
      payCycles: z.array(payCycleSchema),
      settings: z.array(settingSchema),
      // Added in Week 4 Part 2. Older backup files do not have them, so they default to empty.
      savingsGoals: z.array(savingsGoalSchema).default([]),
      savingsContributions: z.array(contributionSchema).default([]),
      // Added in Week 5. Older backup files do not have it.
      recurringCommitments: z.array(recurringCommitmentSchema).default([]),
    }),
  })
  .superRefine(({ data }, ctx) => {
    const problem = (message: string) => ctx.addIssue({ code: 'custom', message, path: ['data'] })

    const tables: [string, { id: string }[]][] = [
      ['accounts', data.accounts],
      ['transactions', data.transactions],
      ['commitments', data.commitments],
      ['holds', data.wishlistHolds],
      ['budgets', data.budgets],
      ['pay cycles', data.payCycles],
      ['savings goals', data.savingsGoals],
      ['savings contributions', data.savingsContributions],
      ['recurring bills', data.recurringCommitments],
    ]
    for (const [label, rows] of tables) {
      const dup = firstDuplicate(rows)
      if (dup !== undefined) problem(`Two ${label} share the id "${dup}"`)
    }

    // Records that point at something missing would quietly distort totals, so refuse them.
    const accounts = new Set(data.accounts.map((a) => a.id))
    const goals = new Set(data.savingsGoals.map((g) => g.id))
    const cycles = new Set(data.payCycles.map((c) => c.id))
    if (data.transactions.some((t) => !accounts.has(t.accountId))) problem('A transaction belongs to an account that is not in the file')
    if (data.savingsContributions.some((c) => !goals.has(c.goalId))) problem('Some savings belong to a goal that is not in the file')
    if (data.budgets.some((b) => !cycles.has(b.payCycleId))) problem('A budget belongs to a pay cycle that is not in the file')

    const profile = data.settings.find((row) => row.key === PROFILE_SETTING_KEY)
    if (profile && !userProfileSchema.safeParse(profile.value).success) problem('The saved profile is not valid')
    const dupKey = data.settings.map((r) => r.key).find((k, i, all) => all.indexOf(k) !== i)
    if (dupKey !== undefined) problem(`Two settings share the key "${dupKey}"`)
  })

export type BackupFile = z.infer<typeof backupSchema>
__W9_END__
mkdir -p "src/utils"
cat > "src/utils/backupFile.ts" <<'__W9_END__'
import { ZodError } from 'zod'
import type { BackupFile } from '../types/schemas'
import { errorMessage } from './errors'

/** A real backup is a few hundred KB. Anything this big is not one, and reading it could freeze the page. */
export const MAX_BACKUP_BYTES = 25 * 1024 * 1024

/** Browser only: saves the backup as a .json file in the user's downloads. */
export function downloadBackup(backup: BackupFile, prefix = 'pocket-backup'): void {
  const blob = new Blob([JSON.stringify(backup, null, 2)], { type: 'application/json' })
  const url = URL.createObjectURL(blob)
  const link = document.createElement('a')
  link.href = url
  link.download = `${prefix}-${backup.exportedAt.slice(0, 10)}.json`
  link.click()
  URL.revokeObjectURL(url)
}

/** Reads a chosen file as JSON. Validation happens in `repo.importBackup`. */
export async function readBackupFile(file: File): Promise<unknown> {
  if (file.size > MAX_BACKUP_BYTES) throw new Error('That file is far too large to be a Pocket backup.')
  try {
    return JSON.parse(await file.text())
  } catch {
    throw new Error('That is not a Pocket backup. The file could not be read.')
  }
}

/** 'data.transactions.3.amount' becomes 'transactions[3].amount'. */
function describePath(path: PropertyKey[]): string {
  return path
    .filter((part) => part !== 'data')
    .map((part, i) => (typeof part === 'number' ? `[${part}]` : i === 0 ? String(part) : `.${String(part)}`))
    .join('')
}

/** Explains a failed restore, and reassures that nothing was changed. */
export function describeBackupError(error: unknown): string {
  if (!(error instanceof ZodError)) return errorMessage(error)
  const issue = error.issues[0]
  if (issue?.path[0] === 'app' || issue?.path[0] === 'version') {
    return 'That is not a Pocket backup, or it is from a newer version of the app. Nothing on this device was changed.'
  }
  const where = issue && describePath(issue.path)
  return `This backup could not be restored, and nothing on this device was changed. ${where ? `Problem at ${where}: ` : ''}${issue?.message ?? 'invalid data'}.`
}
__W9_END__
mkdir -p "tests/integration"
cat > "tests/integration/budgetsAndGoals.test.ts" <<'__W9_END__'
import 'fake-indexeddb/auto'
import Dexie from 'dexie'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { ZodError } from 'zod'
import { BudgetDatabase } from '../../src/database/db'
import { STORES_V1 } from '../../src/database/schema'
import { LocalBudgetRepository } from '../../src/repositories/LocalBudgetRepository'
import { eraseAllData } from '../../src/services/budgetService'
import { createBudgetStore } from '../../src/stores/budgetStore'
import type { Budget, SavingsContribution, SavingsGoal } from '../../src/types'
import { makeState, NOW, tx, TODAY } from '../unit/helpers'

let counter = 0
const opened: BudgetDatabase[] = []
const names: string[] = []

function freshDb(name = `goals-test-${++counter}`) {
  const db = new BudgetDatabase(name)
  opened.push(db)
  names.push(name)
  return { db, name, repo: new LocalBudgetRepository(db) }
}

afterEach(async () => {
  vi.restoreAllMocks()
  for (const db of opened.splice(0)) await db.delete()
  for (const name of names.splice(0)) await Dexie.delete(name)
})

const goal = (over: Partial<SavingsGoal> = {}): SavingsGoal => ({
  id: 'g1',
  name: 'Laptop',
  targetAmount: 100_000,
  createdAt: NOW,
  ...over,
})
let n = 0
const contribution = (over: Partial<SavingsContribution> = {}): SavingsContribution => ({
  id: `c${++n}`,
  goalId: 'g1',
  amount: 5_000,
  date: TODAY,
  createdAt: NOW,
  ...over,
})
const budget = (over: Partial<Budget> = {}): Budget => ({
  id: 'budget-c1-Food',
  category: 'Food',
  limit: 30_000,
  payCycleId: 'c1',
  ...over,
})

describe('budgets in the repository', () => {
  it('saves, updates (same id) and deletes', async () => {
    const { repo } = freshDb()
    await repo.saveBudget(budget())
    await repo.saveBudget(budget({ limit: 40_000 }))
    expect(await repo.getBudgets()).toEqual([budget({ limit: 40_000 })])
    await repo.deleteBudget('budget-c1-Food')
    expect(await repo.getBudgets()).toEqual([])
  })

  it('rejects a zero limit', async () => {
    const { repo } = freshDb()
    await expect(repo.saveBudget(budget({ limit: 0 }))).rejects.toBeInstanceOf(ZodError)
  })
})

describe('goals in the repository', () => {
  it('saves, updates and lists goals and contributions', async () => {
    const { repo } = freshDb()
    await repo.saveGoal(goal())
    await repo.saveGoal(goal({ name: 'New laptop' }))
    await repo.saveContribution(contribution())
    expect((await repo.getGoals()).map((g) => g.name)).toEqual(['New laptop'])
    expect(await repo.getContributions()).toHaveLength(1)
  })

  it('rejects bad data', async () => {
    const { repo } = freshDb()
    await expect(repo.saveGoal(goal({ targetAmount: 0 }))).rejects.toBeInstanceOf(ZodError)
    await expect(repo.saveContribution(contribution({ amount: 0 }))).rejects.toBeInstanceOf(ZodError)
    await expect(repo.saveContribution(contribution({ amount: 10.5 }))).rejects.toBeInstanceOf(ZodError)
  })

  it('deleting a goal also deletes its contributions, and only its own', async () => {
    const { repo } = freshDb()
    await repo.saveGoal(goal())
    await repo.saveGoal(goal({ id: 'g2', name: 'Trip' }))
    await repo.saveContribution(contribution())
    await repo.saveContribution(contribution({ goalId: 'g2' }))
    await repo.deleteGoal('g1')
    expect((await repo.getGoals()).map((g) => g.id)).toEqual(['g2'])
    expect((await repo.getContributions()).map((c) => c.goalId)).toEqual(['g2'])
  })

  it('deleting a goal is all or nothing', async () => {
    const { repo, db } = freshDb()
    await repo.saveGoal(goal())
    await repo.saveContribution(contribution())
    // Make the second step fail, after the contributions were already deleted inside the transaction.
    vi.spyOn(db.savingsGoals, 'delete').mockRejectedValueOnce(new Error('disk full'))
    await expect(repo.deleteGoal('g1')).rejects.toThrow('disk full')
    expect(await repo.getGoals()).toHaveLength(1)
    expect(await repo.getContributions()).toHaveLength(1) // rolled back, not lost
  })

  it('includes contributions when loading the engine state', async () => {
    const { repo } = freshDb()
    const base = makeState()
    await repo.saveAccount(base.accounts[0])
    await repo.savePayCycle(base.payCycle)
    await repo.saveContribution(contribution({ amount: 7_000 }))
    const loaded = await repo.loadState(TODAY)
    expect(loaded?.contributions.map((c) => c.amount)).toEqual([7_000])
  })
})

describe('backup with goals', () => {
  it('round-trips budgets, goals and contributions', async () => {
    const source = freshDb()
    // A budget always belongs to a real cycle, and a backup that says otherwise is refused on import.
    await source.repo.savePayCycle({ id: 'c1', startDate: '2026-12-10', endDate: '2027-01-09', income: 0 })
    await source.repo.saveBudget(budget())
    await source.repo.saveGoal(goal())
    await source.repo.saveContribution(contribution())
    const backup = JSON.parse(JSON.stringify(await source.repo.exportBackup(NOW)))

    const target = freshDb()
    await target.repo.importBackup(backup)
    expect(await target.repo.getBudgets()).toHaveLength(1)
    expect(await target.repo.getGoals()).toEqual([goal()])
    expect(await target.repo.getContributions()).toHaveLength(1)
  })

  it('still imports a backup made before goals existed', async () => {
    const { repo } = freshDb()
    await repo.saveGoal(goal()) // should be replaced by the import
    await repo.importBackup({
      app: 'budget-app',
      version: 1,
      exportedAt: NOW,
      data: {
        accounts: [],
        transactions: [],
        commitments: [],
        wishlistHolds: [],
        budgets: [],
        payCycles: [],
        settings: [],
        // no savingsGoals or savingsContributions: this is the old format
      },
    })
    expect(await repo.getGoals()).toEqual([])
    expect(await repo.getContributions()).toEqual([])
  })
})

describe('database upgrade from version 1', () => {
  it('keeps existing data and adds the new tables', async () => {
    const name = `upgrade-${++counter}`
    names.push(name)

    // The database exactly as it was before Part 2.
    const old = new Dexie(name)
    old.version(1).stores(STORES_V1)
    await old.table('transactions').put(tx({ type: 'expense', amount: 1_234, date: TODAY }))
    old.close()

    const { repo } = freshDb(name)
    expect(await repo.getTransactions()).toHaveLength(1)
    await repo.saveGoal(goal())
    await repo.saveContribution(contribution())
    expect(await repo.getGoals()).toHaveLength(1)
    expect((await repo.getTransactions())[0].amount).toBe(1_234)
  })
})

describe('store: budgets and goals', () => {
  async function ready(balance = 100_000) {
    const { db, repo } = freshDb()
    const store = createBudgetStore(repo, () => new Date('2026-12-21T04:00:00.000Z'))
    await store.getState().load()
    await store.getState().completeSetup({
      name: 'Sam',
      openingBalance: balance,
      startDate: '2026-12-21',
      endDate: '2027-01-19',
    })
    return { db, repo, store }
  }

  it('saves and removes a budget, and loads it again', async () => {
    const { store, repo } = await ready()
    const cycleId = store.getState().state!.payCycle.id
    await store.getState().saveBudget(budget({ payCycleId: cycleId }))
    expect(store.getState().budgets).toHaveLength(1)

    const reloaded = createBudgetStore(repo, () => new Date('2026-12-21T04:00:00.000Z'))
    await reloaded.getState().load()
    expect(reloaded.getState().budgets).toHaveLength(1)

    await store.getState().deleteBudget('budget-c1-Food')
    expect(store.getState().budgets).toEqual([])
  })

  it('saving lowers what is available but not the balance', async () => {
    const { store } = await ready()
    await store.getState().saveGoal(goal())
    await store.getState().addContribution('g1', 30_000)
    const s = store.getState().snapshot!
    expect(s.currentBalance).toBe(100_000)
    expect(s.savedAmount).toBe(30_000)
    expect(s.availableBalance).toBe(70_000)
    expect(s.dailyAllowance).toBe(2_333) // RM700 / 30 days
  })

  it('cannot save more than is available', async () => {
    const { store } = await ready()
    await store.getState().saveGoal(goal())
    await expect(store.getState().addContribution('g1', 100_001)).rejects.toThrow(/available to save/)
    expect(store.getState().snapshot!.savedAmount).toBe(0)
    // Saving exactly everything that is available is allowed.
    await store.getState().addContribution('g1', 100_000)
    expect(store.getState().snapshot!.availableBalance).toBe(0)
  })

  it('cannot withdraw more than that goal holds, and a withdrawal gives the money back', async () => {
    const { store } = await ready()
    await store.getState().saveGoal(goal())
    await store.getState().saveGoal(goal({ id: 'g2', name: 'Trip' }))
    await store.getState().addContribution('g1', 10_000)
    await store.getState().addContribution('g2', 50_000)

    // g1 holds only RM100, even though RM500 sits in the other goal.
    await expect(store.getState().addContribution('g1', -20_000)).rejects.toThrow()
    await store.getState().addContribution('g1', -4_000)
    expect(store.getState().snapshot!.savedAmount).toBe(56_000)
    expect(store.getState().snapshot!.availableBalance).toBe(44_000)
  })

  it('refuses a contribution to a goal that does not exist', async () => {
    const { store } = await ready()
    await expect(store.getState().addContribution('nope', 1_000)).rejects.toThrow(/no longer exists/)
  })

  it('deleting a goal frees the money it held', async () => {
    const { store } = await ready()
    await store.getState().saveGoal(goal())
    await store.getState().addContribution('g1', 25_000)
    await store.getState().deleteGoal('g1')
    expect(store.getState().goals).toEqual([])
    expect(store.getState().snapshot!.availableBalance).toBe(100_000)
  })

  it('erasing all data clears budgets and goals too', async () => {
    const { store, repo } = await ready()
    await store.getState().saveGoal(goal())
    await store.getState().addContribution('g1', 1_000)
    await store.getState().saveBudget(budget())
    await eraseAllData(repo, NOW)
    expect(await repo.getGoals()).toEqual([])
    expect(await repo.getContributions()).toEqual([])
    expect(await repo.getBudgets()).toEqual([])
    await store.getState().load()
    expect(store.getState().status).toBe('needs-setup')
    expect(store.getState().goals).toEqual([])
    expect(store.getState().budgets).toEqual([])
  })
})
__W9_END__
mkdir -p "tests/integration"
cat > "tests/integration/edgeCases.test.ts" <<'__W9_END__'
import 'fake-indexeddb/auto'
import Dexie from 'dexie'
import { afterEach, describe, expect, it } from 'vitest'
import { BudgetDatabase } from '../../src/database/db'
import { calculateBudgetProgress } from '../../src/engine/budgets'
import { spendingByCategory } from '../../src/engine/categoryBreakdown'
import { attentionCount, commitmentCoverage, healthIndicators } from '../../src/engine/healthIndicators'
import { LocalBudgetRepository } from '../../src/repositories/LocalBudgetRepository'
import { createBudgetStore } from '../../src/stores/budgetStore'
import type { Commitment, Transaction } from '../../src/types'
import { NOW } from '../unit/helpers'

let counter = 0
const opened: BudgetDatabase[] = []
const names: string[] = []

afterEach(async () => {
  for (const db of opened.splice(0)) await db.delete()
  for (const name of names.splice(0)) await Dexie.delete(name)
})

function freshDb(name = `edge-test-${++counter}`) {
  const db = new BudgetDatabase(name)
  opened.push(db)
  names.push(name)
  return { db, name, repo: new LocalBudgetRepository(db) }
}

/** 21 Dec 2026 (MYT), RM1,000 opening balance, cycle 21 Dec to 19 Jan: 30 days, so RM33.33 a day. */
async function ready(balance = 100_000) {
  const { db, name, repo } = freshDb()
  const clock = { current: new Date('2026-12-21T04:00:00.000Z') }
  const store = createBudgetStore(repo, () => clock.current)
  await store.getState().load()
  await store.getState().completeSetup({ name: 'Sam', openingBalance: balance, startDate: '2026-12-21', endDate: '2027-01-19' })
  return { db, name, repo, store, clock }
}

let n = 0
const money = (type: Transaction['type'], amount: number, date: string, category = 'Food'): Transaction => ({
  id: `t${++n}`,
  accountId: 'main',
  type,
  amount,
  category,
  description: '',
  date,
  createdAt: NOW,
})

/** The setup creates the account; use its real id. */
async function withAccountId(store: Awaited<ReturnType<typeof ready>>['store'], t: Transaction) {
  return { ...t, accountId: store.getState().state!.accounts[0].id }
}

const bill = (id: string, amount: number, dueDate: string): Commitment => ({
  id, name: id, amount, dueDate, category: 'Bills', status: 'upcoming',
})

describe('refunds', () => {
  it('a refund bigger than the spending never makes a category or budget negative', async () => {
    const { store } = await ready()
    const s = store.getState()
    await s.saveTransaction(await withAccountId(store, money('expense', 5_000, '2026-12-21')))
    await s.saveTransaction(await withAccountId(store, money('refund', 8_000, '2026-12-21')))
    await s.saveBudget({ id: 'cycle-2026-12-21:Food', category: 'Food', limit: 10_000, payCycleId: 'cycle-2026-12-21' })

    const { state, snapshot, budgets, todayLocal } = store.getState()
    // The refund is money back, so the balance rises by the net RM30.
    expect(snapshot!.currentBalance).toBe(103_000)
    // Net spending in Food is -RM30. It is hidden rather than shown as a negative.
    expect(spendingByCategory(state!.transactions, state!.payCycle, todayLocal)).toEqual([])
    const [food] = calculateBudgetProgress(budgets, state!.transactions, state!.payCycle, todayLocal)
    expect(food.spent).toBe(0)
    expect(food.remaining).toBe(10_000)
    expect(food.status).toBe('ok')
    // Today's net spending is -RM30, so the day's allowance is unchanged and RM30 more is left today.
    expect(snapshot!.dailyAllowance).toBe(3_333)
    expect(snapshot!.remainingToday).toBe(6_333)
  })
})

describe('changing the pay cycle after spending', () => {
  it('keeps every transaction and only changes the days left', async () => {
    const { store } = await ready()
    const s = store.getState()
    await s.saveTransaction(await withAccountId(store, money('expense', 2_000, '2026-12-20'))) // before the cycle
    await s.saveTransaction(await withAccountId(store, money('expense', 3_000, '2026-12-21')))
    expect(store.getState().snapshot!.dailyAllowance).toBe(3_266) // 98,000 / 30 days, rounded down
    expect(store.getState().snapshot!.totalSpent).toBe(3_000) // the 20th is not in this cycle

    await store.getState().editCycle({ endDate: '2027-01-09', income: 0 }) // 20 days left
    const after = store.getState()
    expect(after.state!.transactions).toHaveLength(2)
    expect(after.snapshot!.currentBalance).toBe(95_000)
    expect(after.snapshot!.remainingDays).toBe(20)
    expect(after.snapshot!.dailyAllowance).toBe(4_900) // 98,000 / 20
    expect(after.snapshot!.totalSpent).toBe(3_000)
  })

  it('refuses an end date before the start', async () => {
    const { store } = await ready()
    await expect(store.getState().editCycle({ endDate: '2026-12-20', income: 0 })).rejects.toThrow()
  })
})

describe('deleting a transaction from an earlier cycle', () => {
  it('gives the money back to the balance, and so to the new cycle allowance', async () => {
    const { store, clock } = await ready()
    const old = await withAccountId(store, money('expense', 4_000, '2026-12-30'))
    await store.getState().saveTransaction(old)

    clock.current = new Date('2027-01-20T04:00:00.000Z') // the old cycle ended yesterday
    await store.getState().startCycle({ startDate: '2027-01-20', endDate: '2027-02-18', income: 0, copyBudgets: false })
    expect(store.getState().snapshot!.currentBalance).toBe(96_000)
    expect(store.getState().snapshot!.dailyAllowance).toBe(3_200) // 96,000 / 30 days

    await store.getState().deleteTransaction(old.id)
    expect(store.getState().snapshot!.currentBalance).toBe(100_000)
    expect(store.getState().snapshot!.dailyAllowance).toBe(3_333)
  })
})

describe('more bills than money', () => {
  it('shows an allowance of zero, a negative available balance and no broken numbers', async () => {
    const { store } = await ready()
    await store.getState().saveCommitment(bill('big', 150_000, '2026-12-25'))
    const { state, snapshot, forecast, budgets, goals, todayLocal } = store.getState()

    expect(snapshot!.availableBalance).toBe(-50_000)
    expect(snapshot!.dailyAllowance).toBe(0)
    expect(snapshot!.remainingToday).toBe(0)
    for (const value of [...Object.values(snapshot!), ...Object.values(forecast!)]) {
      if (typeof value === 'number') expect(Number.isFinite(value)).toBe(true)
    }
    expect(forecast!.projectedEndAvailable).toBeLessThan(0)
    expect(forecast!.onTrack).toBe(false)

    const indicators = healthIndicators({ state: state!, snapshot: snapshot!, budgets, goals, todayLocal })
    expect(indicators.find((i) => i.id === 'coverage')!.status).toBe('concern')
    expect(attentionCount(indicators)).toBeGreaterThanOrEqual(1)
    expect(commitmentCoverage({ state: state!, snapshot: snapshot!, budgets, goals, todayLocal }).status).toBe('concern')
  })
})

describe('several bills on the same day', () => {
  it('reserves them together and paying each one leaves the allowance alone', async () => {
    const { store } = await ready()
    await store.getState().saveCommitment(bill('rent', 30_000, '2026-12-25'))
    await store.getState().saveCommitment(bill('phone', 20_000, '2026-12-25'))
    expect(store.getState().snapshot!.reservedAmount).toBe(50_000)
    expect(store.getState().snapshot!.availableBalance).toBe(50_000)
    expect(store.getState().snapshot!.dailyAllowance).toBe(1_666) // 50,000 / 30

    await store.getState().payCommitment('rent')
    expect(store.getState().snapshot!.currentBalance).toBe(70_000)
    expect(store.getState().snapshot!.reservedAmount).toBe(20_000)
    expect(store.getState().snapshot!.dailyAllowance).toBe(1_666)

    await store.getState().payCommitment('phone')
    expect(store.getState().snapshot!.currentBalance).toBe(50_000)
    expect(store.getState().snapshot!.reservedAmount).toBe(0)
    expect(store.getState().snapshot!.dailyAllowance).toBe(1_666)
    expect(store.getState().snapshot!.remainingToday).toBe(1_666) // paying bills is not spending

    await expect(store.getState().payCommitment('rent')).rejects.toThrow(/already paid/)
  })
})

describe('browser storage cleared', () => {
  it('goes back to the setup screen instead of failing', async () => {
    const { db, name } = await ready()
    await db.delete() // what "Clear site data" does
    const reopened = new BudgetDatabase(name)
    opened.push(reopened)
    const repo = new LocalBudgetRepository(reopened)
    const store = createBudgetStore(repo, () => new Date('2026-12-21T04:00:00.000Z'))
    await store.getState().load()
    expect(store.getState().status).toBe('needs-setup')
    expect(store.getState().error).toBeNull()
  })
})
__W9_END__
mkdir -p "tests/regression"
cat > "tests/regression/golden.test.ts" <<'__W9_END__'
import { describe, expect, it } from 'vitest'
import { calculateBudgetProgress } from '../../src/engine/budgets'
import { calculateSnapshot } from '../../src/engine/calculateSnapshot'
import { calculateForecast } from '../../src/engine/forecasting'
import { healthIndicators } from '../../src/engine/healthIndicators'
import { generateInsights } from '../../src/engine/insights'
import type { Budget, SavingsGoal } from '../../src/types'
import { commitment, hold, makeState, NOW, tx, TODAY } from '../unit/helpers'
import { addDays } from '../../src/utils/dates'

/**
 * One fixed month, worked out by hand. If a refactor changes any of these numbers, either the
 * refactor broke the rules in docs/financial-rules.md or the rules changed on purpose and this
 * file should be updated in the same commit, with the reason.
 *
 * Opening balance RM2,500. Cycle 10 Dec to 9 Jan. Today is Monday 21 Dec 2026.
 *   Food RM20 a day for 11 days (10 to 20 Dec) = RM220, a Food refund of RM15, RM25 Food today
 *   Transport RM50, internet bill paid RM80 (a bill payment)
 *   Rent RM400 still due on 25 Dec, headphones on hold RM50, RM100 saved for a goal
 */
function scenario() {
  const food = Array.from({ length: 11 }, (_, i) => tx({ type: 'expense', amount: 2_000, date: addDays('2026-12-10', i) }))
  const state = makeState({
    transactions: [
      ...food,
      tx({ type: 'expense', amount: 5_000, date: '2026-12-15', category: 'Transport' }),
      tx({ type: 'refund', amount: 1_500, date: '2026-12-18' }),
      tx({ type: 'expense', amount: 2_500, date: TODAY }),
      tx({ type: 'expense', amount: 8_000, date: '2026-12-12', category: 'Bills', commitmentId: 'internet' }),
    ],
    commitments: [
      commitment({ id: 'internet', name: 'Internet', amount: 8_000, dueDate: '2026-12-12', status: 'paid' }),
      commitment({ id: 'rent', name: 'Rent', amount: 40_000, dueDate: '2026-12-25' }),
    ],
    wishlistHolds: [hold({ amount: 5_000 })],
    contributions: [{ id: 'c-1', goalId: 'g1', amount: 10_000, date: '2026-12-15', createdAt: NOW }],
  })
  const budgets: Budget[] = [{ id: 'c1:Food', category: 'Food', limit: 30_000, payCycleId: 'c1' }]
  const goals: SavingsGoal[] = [{ id: 'g1', name: 'Laptop', targetAmount: 100_000, createdAt: NOW }]
  const snapshot = calculateSnapshot(state, TODAY, NOW)
  const forecast = calculateForecast(state.transactions, snapshot, TODAY)
  return { state, budgets, goals, snapshot, forecast }
}

describe('golden month', () => {
  it('headline numbers match the hand calculation', () => {
    const { snapshot } = scenario()
    // 250,000 - (22,000 + 5,000 + 2,500 + 8,000) + 1,500
    expect(snapshot.currentBalance).toBe(214_000)
    expect(snapshot.reservedAmount).toBe(40_000)
    expect(snapshot.heldAmount).toBe(5_000)
    expect(snapshot.savedAmount).toBe(10_000)
    expect(snapshot.availableBalance).toBe(159_000)
    expect(snapshot.remainingDays).toBe(20)
    // (159,000 + 2,500 spent today) / 20 days, rounded down
    expect(snapshot.dailyAllowance).toBe(8_075)
    expect(snapshot.remainingToday).toBe(5_575)
    // 22,000 + 5,000 - 1,500 + 2,500 + 8,000: bill payments count as spending in the totals
    expect(snapshot.totalSpent).toBe(36_000)
  })

  it('the Food budget counts spending net of the refund', () => {
    const { state, budgets } = scenario()
    const [food] = calculateBudgetProgress(budgets, state.transactions, state.payCycle, TODAY)
    expect(food.spent).toBe(23_000) // 22,000 - 1,500 + 2,500
    expect(food.percentUsed).toBe(76)
    expect(food.status).toBe('ok')
  })

  it('forecast stays the same', () => {
    expect(scenario().forecast).toMatchInlineSnapshot(`
      {
        "avgDaily14": 2318,
        "avgDaily7": 2500,
        "onTrack": true,
        "projectedEndAvailable": 111500,
        "projectedRemainingSpend": 47500,
        "weekdayAvg": 2500,
        "weekendAvg": 2000,
      }
    `)
  })

  it('health indicators stay the same', () => {
    const { state, snapshot, budgets, goals } = scenario()
    const result = healthIndicators({ state, snapshot, budgets, goals, todayLocal: TODAY })
    expect(result.map((i) => [i.id, i.status, i.headline])).toMatchInlineSnapshot(`
      [
        [
          "consistency",
          "good",
          "Steady",
        ],
        [
          "budgets",
          "good",
          "Within budget",
        ],
        [
          "savings",
          "unknown",
          "10% saved so far",
        ],
        [
          "coverage",
          "good",
          "Bills covered",
        ],
        [
          "projection",
          "good",
          "About RM1,115.00 to RM1,273.92 left",
        ],
      ]
    `)
  })

  it('insights stay the same', () => {
    const { state, snapshot, forecast, budgets, goals } = scenario()
    const result = generateInsights({ state, snapshot, forecast, budgets, goals, todayLocal: TODAY })
    expect(result.map((i) => [i.id, i.severity, i.title])).toMatchInlineSnapshot(`
      [
        [
          "forecast-under",
          "good",
          "You are spending less than your allowance",
        ],
      ]
    `)
  })
})
__W9_END__
mkdir -p "tests/unit"
cat > "tests/unit/dateBoundaries.test.ts" <<'__W9_END__'
import { describe, expect, it } from 'vitest'
import { addDays, addMonths, daysBetween, getTodayLocal } from '../../src/utils/dates'

describe('which day it is in Malaysia', () => {
  it('rolls over at midnight Kuala Lumpur, which is 16:00 UTC', () => {
    expect(getTodayLocal('Asia/Kuala_Lumpur', new Date('2026-12-21T15:59:59.000Z'))).toBe('2026-12-21')
    expect(getTodayLocal('Asia/Kuala_Lumpur', new Date('2026-12-21T16:00:00.000Z'))).toBe('2026-12-22')
  })

  it('rolls over the year and the leap day', () => {
    expect(getTodayLocal('Asia/Kuala_Lumpur', new Date('2026-12-31T16:00:00.000Z'))).toBe('2027-01-01')
    expect(getTodayLocal('Asia/Kuala_Lumpur', new Date('2028-02-28T16:00:00.000Z'))).toBe('2028-02-29')
    expect(getTodayLocal('Asia/Kuala_Lumpur', new Date('2028-02-29T16:00:00.000Z'))).toBe('2028-03-01')
  })

  it('follows another timezone when the profile says so', () => {
    // 2026-12-21 20:00 UTC is already the 22nd in Kuala Lumpur but still the 21st in London.
    const instant = new Date('2026-12-21T20:00:00.000Z')
    expect(getTodayLocal('Asia/Kuala_Lumpur', instant)).toBe('2026-12-22')
    expect(getTodayLocal('Europe/London', instant)).toBe('2026-12-21')
  })
})

describe('calendar maths', () => {
  it('counts across a leap year', () => {
    expect(addDays('2028-02-28', 1)).toBe('2028-02-29')
    expect(addDays('2028-02-29', 1)).toBe('2028-03-01')
    expect(daysBetween('2028-02-29', '2029-02-28')).toBe(365)
    expect(daysBetween('2027-12-31', '2028-12-31')).toBe(366)
  })

  it('clamps month ends and does not drift', () => {
    expect(addMonths('2026-01-31', 1)).toBe('2026-02-28')
    expect(addMonths('2026-01-31', 2)).toBe('2026-03-31')
    expect(addMonths('2028-02-29', 12)).toBe('2029-02-28')
    expect(addMonths('2026-12-15', 1)).toBe('2027-01-15')
    expect(addMonths('2026-01-15', -1)).toBe('2025-12-15')
  })

  it('is not thrown off by daylight saving, which Malaysia does not have but other profiles might', () => {
    // US clocks go forward on 2026-03-08 and back on 2026-11-01: those days are 23 and 25 hours long.
    expect(daysBetween('2026-03-07', '2026-03-09')).toBe(2)
    expect(daysBetween('2026-10-31', '2026-11-02')).toBe(2)
    expect(addDays('2026-03-07', 1)).toBe('2026-03-08')
    expect(addDays('2026-03-08', 1)).toBe('2026-03-09')
    expect(addDays('2026-11-01', 1)).toBe('2026-11-02')
    expect(getTodayLocal('America/New_York', new Date('2026-03-08T04:59:00.000Z'))).toBe('2026-03-07')
    expect(getTodayLocal('America/New_York', new Date('2026-03-08T06:59:00.000Z'))).toBe('2026-03-08')
  })
})
__W9_END__
mkdir -p "tests/unit"
cat > "tests/unit/transactionChecks.test.ts" <<'__W9_END__'
import { describe, expect, it } from 'vitest'
import { checkTransaction, FAR_DAYS, findDuplicate, type Candidate } from '../../src/engine/transactionChecks'
import { addDays, formatShortDate } from '../../src/utils/dates'
import { makeState, tx, TODAY } from './helpers'

const cycle = makeState().payCycle // 10 Dec 2026 to 9 Jan 2027
const lunch = tx({ type: 'expense', amount: 1_250, category: 'Food', description: 'Lunch', date: TODAY })
const candidate = (over: Partial<Candidate> = {}): Candidate => ({
  id: 'new',
  type: 'expense',
  amount: 1_250,
  category: 'Food',
  date: TODAY,
  description: 'Lunch',
  ...over,
})
const kinds = (c: Candidate, existing = [lunch], previousDate?: string) =>
  checkTransaction(existing, c, TODAY, cycle, previousDate).map((x) => x.kind)

describe('findDuplicate', () => {
  it('finds the same type, amount, category, day and description', () => {
    expect(findDuplicate([lunch], candidate())).toBe(lunch)
  })
  it('ignores letter case and spaces around the description', () => {
    expect(findDuplicate([lunch], candidate({ description: '  LUNCH ' }))).toBe(lunch)
  })
  it('treats two empty descriptions as the same', () => {
    const bare = tx({ type: 'expense', amount: 500, description: '', date: TODAY })
    expect(findDuplicate([bare], candidate({ amount: 500, description: '' }))).toBe(bare)
  })
  it('is not fooled by any single difference', () => {
    for (const over of [{ amount: 1_251 }, { type: 'refund' as const }, { category: 'Transport' }, { date: addDays(TODAY, -1) }, { description: 'Dinner' }]) {
      expect(findDuplicate([lunch], candidate(over))).toBeNull()
    }
  })
  it('ignores the record being edited, and bill payments', () => {
    expect(findDuplicate([lunch], candidate({ id: lunch.id }))).toBeNull()
    const payment = tx({ type: 'expense', amount: 1_250, category: 'Food', description: 'Lunch', date: TODAY, commitmentId: 'cm1' })
    expect(findDuplicate([payment], candidate())).toBeNull()
  })
})

describe('checkTransaction', () => {
  it('says what the duplicate is', () => {
    const [check] = checkTransaction([lunch], candidate(), TODAY, cycle)
    expect(check.kind).toBe('duplicate')
    expect(check.message).toBe(`You already have the same expense of RM12.50 in Food on ${formatShortDate(TODAY)}. Is this a duplicate?`)
  })

  it('has nothing to say about an ordinary entry', () => {
    expect(kinds(candidate({ description: 'Dinner' }))).toEqual([])
    expect(kinds(candidate({ date: addDays(TODAY, 10), description: 'Dinner' }))).toEqual([]) // soon, the form already notes it
  })

  it('flags a date more than a year ahead, but not exactly a year', () => {
    expect(kinds(candidate({ date: addDays(TODAY, FAR_DAYS + 1) }), [])).toEqual(['far-future'])
    expect(kinds(candidate({ date: addDays(TODAY, FAR_DAYS) }), [])).toEqual([])
  })

  it('flags a date more than a year ago, and calls an older-than-cycle date what it is', () => {
    expect(kinds(candidate({ date: addDays(TODAY, -(FAR_DAYS + 1)) }), [])).toEqual(['long-ago'])
    expect(kinds(candidate({ date: addDays(TODAY, -FAR_DAYS) }), [])).toEqual(['before-cycle']) // old, but not a likely typo
  })

  it('flags a date before this pay cycle, from the day before it began', () => {
    expect(kinds(candidate({ date: '2026-12-09' }), [])).toEqual(['before-cycle'])
    expect(kinds(candidate({ date: '2026-12-10' }), [])).toEqual([]) // the first day of the cycle
    const [check] = checkTransaction([], candidate({ date: '2026-12-09' }), TODAY, cycle)
    expect(check.message).toContain('still changes your balance')
  })

  it('does not nag about the date when editing something else on an old record', () => {
    const old = candidate({ date: '2026-11-01', description: 'Old' })
    expect(kinds(old, [], '2026-11-01')).toEqual([]) // date unchanged
    expect(kinds(old, [], '2026-12-15')).toEqual(['before-cycle']) // date moved
  })

  it('can raise a duplicate and a date problem together', () => {
    const old = tx({ type: 'expense', amount: 1_250, category: 'Food', description: 'Lunch', date: '2026-11-01' })
    expect(kinds(candidate({ date: '2026-11-01' }), [old])).toEqual(['duplicate', 'before-cycle'])
  })
})
__W9_END__
mkdir -p "tests/unit"
cat > "tests/unit/validation.test.ts" <<'__W9_END__'
import { describe, expect, it } from 'vitest'
import {
  accountSchema,
  backupSchema,
  MAX_DESCRIPTION_LENGTH,
  MAX_SEN,
  transactionSchema,
  userProfileSchema,
} from '../../src/types/schemas'
import { describeBackupError, MAX_BACKUP_BYTES, readBackupFile } from '../../src/utils/backupFile'

const STAMP = '2026-12-21T04:00:00.000Z'
const validTx = {
  id: 't1',
  accountId: 'a1',
  amount: 1_250,
  type: 'expense',
  category: 'Food',
  description: 'Lunch',
  date: '2026-12-21',
  createdAt: STAMP,
}
const withTx = (over: Record<string, unknown>) => transactionSchema.safeParse({ ...validTx, ...over })
const ok = (over: Record<string, unknown>) => expect(withTx(over).success).toBe(true)
const bad = (over: Record<string, unknown>) => expect(withTx(over).success).toBe(false)

describe('malformed transactions are refused', () => {
  it('accepts a normal one', () => ok({}))

  it('refuses amounts that are not whole, positive and sensible', () => {
    for (const amount of [Number.NaN, Infinity, -Infinity, 1.5, 0.1 + 0.2, 0, -1, MAX_SEN + 1, 2 ** 53, '1250', null, undefined]) {
      bad({ amount })
    }
    ok({ amount: 1 })
    ok({ amount: MAX_SEN })
  })

  it('refuses unknown types and a bill link on anything but an expense', () => {
    bad({ type: 'transfer' })
    bad({ type: 'EXPENSE' })
    bad({ type: 'income', commitmentId: 'cm1' })
    ok({ commitmentId: 'cm1' })
  })

  it('refuses impossible, badly formed and out-of-range dates', () => {
    for (const date of ['2026-02-30', '2026-13-01', '2026-00-10', '2027-02-29', '2026-1-1', '21/12/2026', '2026-12-21T00:00', '', '1999-12-31', '2101-01-01', '0001-01-01', '9999-12-31']) {
      bad({ date })
    }
    ok({ date: '2028-02-29' }) // a real leap day
    ok({ date: '2000-01-01' })
    ok({ date: '2100-12-31' })
  })

  it('refuses blank or oversized text, and keeps text that merely looks like code as plain text', () => {
    bad({ category: '' })
    bad({ category: '   ' })
    bad({ category: 'x'.repeat(51) })
    bad({ description: 'x'.repeat(MAX_DESCRIPTION_LENGTH + 1) })
    ok({ description: 'x'.repeat(MAX_DESCRIPTION_LENGTH) })
    ok({ description: '' })
    bad({ id: '' })
    bad({ id: 'x'.repeat(101) })
    const markup = '<img src=x onerror=alert(1)> \'; DROP TABLE transactions; --'
    const parsed = withTx({ description: markup })
    expect(parsed.success && parsed.data.description).toBe(markup) // stored as text, and React shows it as text
  })

  it('trims names and categories', () => {
    const parsed = withTx({ category: '  Food  ' })
    expect(parsed.success && parsed.data.category).toBe('Food')
    const account = accountSchema.safeParse({ id: 'a1', name: '  Cash  ', openingBalance: 0, createdAt: STAMP })
    expect(account.success && account.data.name).toBe('Cash')
    expect(accountSchema.safeParse({ id: 'a1', name: '   ', openingBalance: 0, createdAt: STAMP }).success).toBe(false)
  })

  it('does not coerce, and ignores unknown or poisoned keys', () => {
    const poisoned = JSON.parse('{"__proto__": {"polluted": true}, "constructor": {"prototype": {"polluted": true}}, "extra": 1}')
    const parsed = transactionSchema.safeParse({ ...validTx, ...poisoned })
    expect(parsed.success).toBe(true)
    expect(({} as Record<string, unknown>).polluted).toBeUndefined()
    expect(parsed.success && 'extra' in parsed.data).toBe(false)
    expect(transactionSchema.safeParse({ ...validTx, amount: '12.50' }).success).toBe(false)
  })

  it('bounds an opening balance both ways', () => {
    const account = (openingBalance: number) => accountSchema.safeParse({ id: 'a1', name: 'Cash', openingBalance, createdAt: STAMP }).success
    expect(account(0)).toBe(true)
    expect(account(-50_000)).toBe(true) // overdrawn is allowed
    expect(account(MAX_SEN + 1)).toBe(false)
    expect(account(-MAX_SEN - 1)).toBe(false)
  })

  it('refuses a time zone that would break every date calculation', () => {
    expect(userProfileSchema.safeParse({ currency: 'MYR', timezone: 'Asia/Kuala_Lumpur' }).success).toBe(true)
    expect(userProfileSchema.safeParse({ currency: 'MYR', timezone: 'Mars/Phobos' }).success).toBe(false)
    expect(userProfileSchema.safeParse({ currency: 'MYR', timezone: '' }).success).toBe(false)
  })
})

describe('backup files', () => {
  const account = { id: 'a1', name: 'Cash', openingBalance: 100_000, createdAt: STAMP }
  const cycle = { id: 'c1', startDate: '2026-12-10', endDate: '2027-01-09', income: 0 }
  const goal = { id: 'g1', name: 'Laptop', targetAmount: 100_000, createdAt: STAMP }
  const backup = (data: Record<string, unknown> = {}, top: Record<string, unknown> = {}) => ({
    app: 'budget-app',
    version: 1,
    exportedAt: STAMP,
    data: {
      accounts: [account],
      transactions: [],
      commitments: [],
      wishlistHolds: [],
      budgets: [],
      payCycles: [cycle],
      settings: [],
      ...data,
    },
    ...top,
  })
  const parse = (raw: unknown) => backupSchema.safeParse(raw)
  const message = (raw: unknown) => {
    const r = parse(raw)
    return r.success ? null : r.error.issues[0].message
  }

  it('accepts a valid backup, an empty one, and one from before goals existed', () => {
    expect(parse(backup()).success).toBe(true)
    expect(parse(backup({ accounts: [], payCycles: [] })).success).toBe(true)
    expect(parse(backup({ transactions: [validTx] })).success).toBe(true)
  })

  it('refuses a file that is not this app, or from a newer format', () => {
    expect(parse(backup({}, { app: 'something-else' })).success).toBe(false)
    expect(parse(backup({}, { version: 2 })).success).toBe(false)
    expect(parse({}).success).toBe(false)
    expect(parse(null).success).toBe(false)
    expect(parse([]).success).toBe(false)
    expect(parse('{"app":"budget-app"}').success).toBe(false)
  })

  it('refuses two records with the same id, which an import would silently merge', () => {
    expect(message(backup({ transactions: [validTx, { ...validTx, amount: 5 }] }))).toBe('Two transactions share the id "t1"')
    expect(message(backup({ accounts: [account, account] }))).toBe('Two accounts share the id "a1"')
    expect(message(backup({ settings: [{ key: 'x', value: 1 }, { key: 'x', value: 2 }] }))).toBe('Two settings share the key "x"')
  })

  it('refuses records that point at something that is not in the file', () => {
    expect(message(backup({ transactions: [{ ...validTx, accountId: 'ghost' }] }))).toContain('account that is not in the file')
    const saved = { id: 's1', goalId: 'ghost', amount: 500, date: '2026-12-21', createdAt: STAMP }
    expect(message(backup({ savingsGoals: [goal], savingsContributions: [saved] }))).toContain('goal that is not in the file')
    expect(parse(backup({ savingsGoals: [goal], savingsContributions: [{ ...saved, goalId: 'g1' }] })).success).toBe(true)
    const budget = { id: 'b1', category: 'Food', limit: 5_000, payCycleId: 'ghost' }
    expect(message(backup({ budgets: [budget] }))).toContain('pay cycle that is not in the file')
  })

  it('refuses a saved profile that would crash the app on load', () => {
    expect(message(backup({ settings: [{ key: 'profile', value: { currency: 'MYR', timezone: 'Nowhere/Land' } }] }))).toBe('The saved profile is not valid')
    expect(parse(backup({ settings: [{ key: 'profile', value: { currency: 'MYR', timezone: 'Asia/Kuala_Lumpur', name: 'Sam' } }] })).success).toBe(true)
  })

  it('refuses any bad record inside, such as an impossible date', () => {
    expect(parse(backup({ transactions: [{ ...validTx, date: '2026-02-30' }] })).success).toBe(false)
  })

  describe('describeBackupError', () => {
    const explain = (raw: unknown) => {
      const r = parse(raw)
      if (r.success) throw new Error('expected a failure')
      return describeBackupError(r.error)
    }
    it('says it is not a Pocket backup for the wrong file', () => {
      expect(explain({ app: 'other', version: 1 })).toContain('not a Pocket backup')
      expect(explain(backup({}, { version: 2 }))).toContain('newer version')
    })
    it('points at the bad record and says nothing was changed', () => {
      const text = explain(backup({ transactions: [validTx, { ...validTx, id: 't2', amount: -5 }] }))
      expect(text).toContain('nothing on this device was changed')
      expect(text).toContain('transactions[1].amount')
    })
    it('passes other errors through', () => {
      expect(describeBackupError(new Error('boom'))).toBe('boom')
    })
  })

  describe('readBackupFile', () => {
    it('reads JSON', async () => {
      expect(await readBackupFile(new File(['{"a":1}'], 'x.json'))).toEqual({ a: 1 })
    })
    it('says so plainly when the file is not JSON', async () => {
      await expect(readBackupFile(new File(['not json {'], 'x.json'))).rejects.toThrow('not a Pocket backup')
    })
    it('refuses a huge file without reading it', async () => {
      const huge = new File(['x'], 'huge.json')
      Object.defineProperty(huge, 'size', { value: MAX_BACKUP_BYTES + 1 })
      await expect(readBackupFile(huge)).rejects.toThrow('far too large')
    })
  })
})
__W9_END__
mkdir -p "."
cat > "vite.config.ts" <<'__W9_END__'
import { createHash } from 'node:crypto'
import { readdirSync, readFileSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import react from '@vitejs/plugin-react'
import tailwindcss from '@tailwindcss/vite'
import type { Plugin } from 'vite'
import { defineConfig } from 'vitest/config'
import { isPrecacheable, renderServiceWorker, SW_FILE } from './src/pwa/swBuild.js'

/** Every file under a folder, as paths relative to it with forward slashes. */
function listFiles(root: string, folder = ''): string[] {
  return readdirSync(join(root, folder), { withFileTypes: true }).flatMap((entry) => {
    const path = folder === '' ? entry.name : `${folder}/${entry.name}`
    return entry.isDirectory() ? listFiles(root, path) : [path]
  })
}

/**
 * After a build, lists every output file inside public/sw.js so the whole app is cached for
 * offline use. The version is a hash of the contents, so any change makes browsers install the
 * new worker and clear the old cache.
 */
function offlineServiceWorker(): Plugin {
  let outDir = ''
  return {
    name: 'budget-offline-service-worker',
    apply: 'build',
    configResolved(config) {
      outDir = join(config.root, config.build.outDir)
    },
    closeBundle() {
      const files = listFiles(outDir).filter(isPrecacheable)
      if (!files.includes('index.html')) throw new Error('Offline cache: index.html is missing from the build.')
      const hash = createHash('sha256')
      for (const file of [...files].sort()) {
        hash.update(file)
        hash.update(readFileSync(join(outDir, file)))
      }
      const swPath = join(outDir, SW_FILE)
      writeFileSync(swPath, renderServiceWorker(readFileSync(swPath, 'utf8'), files, hash.digest('hex').slice(0, 12)))
    },
  }
}

/**
 * Tells the browser what the app may load and connect to. The app only ever needs its own files,
 * so anything else, such as an injected script, is refused. Added to the built page only: the dev
 * server needs inline scripts. When cloud sync arrives, its address is added to `connect-src`.
 */
const CONTENT_SECURITY_POLICY = [
  "default-src 'self'",
  "script-src 'self'",
  "style-src 'self' 'unsafe-inline'", // charts and React set inline style attributes
  "img-src 'self' data:",
  "font-src 'self'",
  "connect-src 'self'",
  "manifest-src 'self'",
  "worker-src 'self'",
  "object-src 'none'",
  "base-uri 'self'",
  "form-action 'self'",
].join('; ')

function contentSecurityPolicy(): Plugin {
  return {
    name: 'budget-content-security-policy',
    apply: 'build',
    transformIndexHtml() {
      return [
        { tag: 'meta', attrs: { 'http-equiv': 'Content-Security-Policy', content: CONTENT_SECURITY_POLICY }, injectTo: 'head-prepend' },
        { tag: 'meta', attrs: { name: 'referrer', content: 'no-referrer' }, injectTo: 'head-prepend' },
      ]
    },
  }
}

export default defineConfig({
  // Relative paths, so the built app works from any folder or address.
  base: './',
  plugins: [react(), tailwindcss(), contentSecurityPolicy(), offlineServiceWorker()],
  test: {
    environment: 'node', // the engine is plain TypeScript, so no browser is needed
    include: ['tests/**/*.test.ts'],
  },
})
__W9_END__
touch docs/financial-rules.md
cat >> docs/financial-rules.md <<'__W9R_END__'

## Input checks and limits

- Every route into the database (forms, setup, import) uses the same limits: amounts above zero and up to RM10,000,000; names up to 100 characters, categories 50, descriptions 300; dates between 2000-01-01 and 2100-12-31. Text is trimmed.
- Saving a transaction never silently fails the user's intent: the form warns about a likely duplicate (same type, amount, category, date and description), a date more than a year ahead or behind, or a date before this cycle starts. These are warnings with "Save anyway", never blocks. Date warnings only apply to new transactions or a changed date, so editing the note on an old one stays quiet.
- A refund larger than the spending in its category leaves that category at zero (never negative) and still raises the balance.
- A bill payment is not discretionary spending: it uses money that was already reserved, so paying a bill never changes the daily allowance.
- Deleting an old transaction changes the balance, so it changes the allowance of the current cycle.

## Backups

- A backup is accepted only if the whole file is valid: no duplicate ids, every transaction points to an existing account, every contribution to an existing goal, every budget to an existing cycle, and any saved profile is valid. A bad file changes nothing.
- Restoring or erasing first downloads a safety copy of the current data.
- The backup id stays `budget-app`, version 1, so older backups keep working.
__W9R_END__

echo
echo "Done. Now run:  npm run test:run  &&  npx tsc -b  &&  npm run build"