#!/bin/bash
# Week 12: cloud sync. Records are kept in step between devices, offline edits are sent later,
# the latest edit wins, deletions travel, and two separate budgets are never merged silently.
# Run from the project root: bash apply-week12.sh   (after apply-week11.sh)
# No new packages. playwright.config.ts is replaced; the old copy is kept as *.before-week12.
set -e
test -f package.json || { echo "Run this from the budget-app folder (no package.json here)."; exit 1; }
test -d src/cloud || { echo "Run apply-week11.sh first."; exit 1; }
if [ -f playwright.config.ts ] && [ ! -f playwright.config.ts.before-week12 ]; then cp playwright.config.ts playwright.config.ts.before-week12; fi

mkdir -p "docs"
cat > "docs/cloud-setup.md" <<'__W12_END__'
# Setting up cloud sync (Supabase)

Cloud sync is optional. Pocket works fully without it. Do this once if you want to use more than one device. The free plan is enough.

## 1. Create the project

1. Go to https://supabase.com, sign in, and choose **New project**.
2. Name it `pocket`. Pick a strong database password and save it in a password manager (Pocket never needs it).
3. Region: **Southeast Asia (Singapore)** is closest to Malaysia.
4. Wait a minute or two until the project is ready.

## 2. Create the table and the security rules

1. In the project, open **SQL Editor** and choose **New query**.
2. Open `supabase/migrations/0001_pocket_sync.sql` from this project, copy everything, paste it in, and press **Run**.
3. You should see "Success. No rows returned". Under **Table Editor** there is now a `records` table with a padlock (Row Level Security is on).

Run it only once. If you need to start over, drop the table first (`drop table public.records cascade;`) and run the file again.

## 3. Sign-in settings

Under **Authentication**:

- **Sign In / Providers > Email**: keep it on. Keep **Confirm email** on, so nobody can sign up with an address that is not theirs. Set the minimum password length to **8**.
- **URL Configuration**: set **Site URL** to the address where you will use Pocket (for testing: `http://localhost:4173`). Add every address you use under **Redirect URLs**, for example `http://localhost:4173/**`, `http://localhost:5173/**` and your real address once you host the app. Email links only work for addresses listed here.

Email links (confirm account, reset password) use a one-time code that is checked by the browser that asked for it. Open the link in the **same browser** you signed up or requested the reset in.

The built-in email sender is limited to a few emails an hour. That is plenty for personal use.

## 4. Give the app the two public values

In **Project Settings > API** copy:

- **Project URL**, like `https://abcdxyz.supabase.co`
- The **anon** key (newer dashboards call it the **publishable** key). This one is safe to put in the app because the Row Level Security rules protect the data.

Never put the **service_role** (secret) key in Pocket. It bypasses every rule.

Create a file called `.env.local` in the project root (see `.env.example`):

```
VITE_SUPABASE_URL=https://abcdxyz.supabase.co
VITE_SUPABASE_ANON_KEY=your-anon-key
```

The values are read when the app is built or when the dev server starts, so restart `npm run dev`, or run `npm run build` again. The build also adds the Supabase address (and nothing else) to the Content Security Policy.

## 5. Check it works

Open Pocket, go to **Settings > Cloud sync**, create an account, open the email link in the same browser, then sign in. Under **Authentication > Users** in Supabase you will see your account.

## What the cloud can and cannot see

- It stores your records (transactions, bills, budgets, goals) as JSON next to your account. It is encrypted on disk and in transit, but Supabase staff and anyone with your Supabase dashboard login could read it. Pocket does not end-to-end encrypt it.
- Sign-in tokens are kept in your browser's local storage by the Supabase library. The Content Security Policy blocks injected scripts, which is the main defence.

## Using sync

- **Turn it on:** sign in under Settings > Cloud sync. If the cloud is empty, this device's budget is uploaded. On a brand new device, sign in from the first screen and your budget downloads.
- **After that it is automatic.** A moment after each change, when you come back online, when you return to the tab, and every few minutes while it is open. **Sync now** does it immediately.
- **Offline is fine.** Changes are saved here and sent later. Each one keeps the time you made it, even if you sync days afterwards.
- **If two devices edit the same thing,** the later edit wins. A deletion is just an edit, so a newer edit can bring a deleted item back, and a newer deletion removes an older edit.
- **Two separate budgets are never merged.** If you sign in on a device that already has its own budget and your account has one too, you are asked first. Nothing is uploaded or changed until you choose. Choosing the cloud copy downloads a backup of this device first.
- **Erase and restore reach the cloud.** While signed in, "Erase all data" and "Import backup" change your cloud copy and your other devices too. The confirmation says so.
- **Sign out** keeps everything on this device and stops syncing.
__W12_END__
mkdir -p "docs"
cat > "docs/security-review.md" <<'__W12_END__'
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

## Week 11: cloud accounts (added)

- **Nobody writes to the table directly.** `records` has Row Level Security that lets a signed-in person read only their own rows, and all writes go through `push_records()`, which sets the owner from the sign-in itself, so an app bug or a tampered client cannot write into someone else's data. Both are covered by tests that run the real SQL in Postgres (`tests/sql`).
- **Limits on the server too.** Only the ten known kinds of record, ids up to 100 characters, records up to 20 KB, batches up to 500. A device clock set far in the future cannot win every conflict, because edit times are capped at the server's time.
- **Only the public key is in the app.** The anon key is designed to be public. The service_role key must never be added.
- **Sign-in tokens live in local storage.** That is how the Supabase library works in a browser, and it means a script injection would expose them. The Content Security Policy is the defence, and the Supabase address is the only extra place it allows connections to.
- **Account existence is not revealed.** Sign-in, sign-up and reset messages are worded so they do not say whether an email has an account.
- **The password is never stored by Pocket.** Supabase Auth handles hashing and email links.

## Week 12: sync (added)

- **The cloud is untrusted input.** Every record downloaded is validated with the same schemas as anything typed in, and its id must match its row. Records that fail are skipped and counted (tested with negative, huge, mis-labelled and non-object records).
- **No direct table writes.** Uploads go through `push_records()`, which refuses an older edit than the one stored, so a device that was offline cannot overwrite newer work.
- **Failure never loses local data.** Replacing this device's budget with the cloud copy first checks the cloud is reachable and downloads a backup; if the connection drops afterwards, the next round finishes the download.
- **Errors shown to people are generic.** Database messages are not put on screen.
- **Not encrypted end to end.** The cloud holds readable records (see docs/cloud-setup.md).
- **Tombstones are kept forever.** They are tiny. If the table ever grows large, old tombstones can be purged once every device has synced past them.
__W12_END__
mkdir -p "."
cat > "playwright.config.ts" <<'__W12_END__'
import { defineConfig, devices } from '@playwright/test'

/**
 * End-to-end tests drive the real production build in a real browser.
 *
 *   npm run e2e            run them headless
 *   npm run e2e:ui         pick and watch tests in Playwright's UI
 *
 * First time only:  npx playwright install chromium
 * To use an already installed Chrome instead:  PW_CHROME=/path/to/chrome npm run e2e
 */
const chrome = process.env.PW_CHROME

export default defineConfig({
  testDir: 'tests/e2e',
  testMatch: '**/*.spec.ts',
  fullyParallel: true,
  forbidOnly: !!process.env.CI,
  retries: process.env.CI ? 1 : 0,
  reporter: [['list']],
  use: {
    baseURL: 'http://localhost:4173',
    // Pocket's day boundaries are Malaysian, so the browser is too.
    timezoneId: 'Asia/Kuala_Lumpur',
    viewport: { width: 390, height: 844 },
    acceptDownloads: true,
    trace: 'retain-on-failure',
    launchOptions: chrome ? { executablePath: chrome, args: ['--no-sandbox'] } : {},
  },
  projects: [{ name: 'phone', use: { ...devices['Desktop Chrome'], viewport: { width: 390, height: 844 } } }],
  // The service worker only exists in a production build, so test that and not the dev server.
  webServer: {
    command: 'npx vite build && npx vite preview --port 4173 --strictPort',
    url: 'http://localhost:4173',
    reuseExistingServer: false,
    // The built app is told about a pretend cloud address; tests/e2e/mockSupabase.ts answers for it.
    env: { VITE_SUPABASE_URL: 'https://mock.supabase.co', VITE_SUPABASE_ANON_KEY: 'test-anon-key' },
    timeout: 120_000,
  },
})
__W12_END__
mkdir -p "src/database"
cat > "src/database/db.ts" <<'__W12_END__'
import Dexie, { type EntityTable } from 'dexie'
import type {
  Account,
  Budget,
  Commitment,
  PayCycle,
  RecurringCommitment,
  SavingsContribution,
  SavingsGoal,
  Transaction,
  WishlistHold,
} from '../types'
import {
  DEFAULT_DB_NAME,
  STORES_V1,
  STORES_V2,
  STORES_V3,
  STORES_V4,
  type Setting,
  type SyncMetaRow,
  type SyncStateRow,
} from './schema'

export class BudgetDatabase extends Dexie {
  accounts!: EntityTable<Account, 'id'>
  transactions!: EntityTable<Transaction, 'id'>
  commitments!: EntityTable<Commitment, 'id'>
  wishlistHolds!: EntityTable<WishlistHold, 'id'>
  budgets!: EntityTable<Budget, 'id'>
  payCycles!: EntityTable<PayCycle, 'id'>
  settings!: EntityTable<Setting, 'key'>
  savingsGoals!: EntityTable<SavingsGoal, 'id'>
  savingsContributions!: EntityTable<SavingsContribution, 'id'>
  recurringCommitments!: EntityTable<RecurringCommitment, 'id'>
  syncMeta!: EntityTable<SyncMetaRow, 'key'>
  syncState!: EntityTable<SyncStateRow, 'key'>

  constructor(name: string = DEFAULT_DB_NAME) {
    super(name)
    this.version(1).stores(STORES_V1)
    // Browsers that already have version 1 upgrade automatically and keep all their data.
    this.version(2).stores(STORES_V2)
    this.version(3).stores(STORES_V3)
    this.version(4).stores(STORES_V4)
  }
}
__W12_END__
mkdir -p "src/database"
cat > "src/database/schema.ts" <<'__W12_END__'
/** A row in the key/value `settings` table, e.g. { key: 'profile', value: {...} }. */
export interface Setting {
  key: string
  value: unknown
}

export const DEFAULT_DB_NAME = 'BudgetDatabase'

/**
 * Only the first field is the primary key. The others are indexes, which make lookups
 * by that field fast. Fields that are not listed are still stored; they just are not indexed.
 *
 * NEVER edit a released version. To change the shape, add the next version below it.
 */
export const STORES_V1 = {
  accounts: 'id',
  transactions: 'id, date, category, accountId',
  commitments: 'id, dueDate, status',
  wishlistHolds: 'id, status, expiresAt',
  budgets: 'id, payCycleId, category',
  payCycles: 'id, startDate',
  settings: 'key',
}

/** Version 2 only lists what it adds. Dexie carries the version 1 tables over unchanged. */
export const STORES_V2 = {
  savingsGoals: 'id',
  savingsContributions: 'id, goalId, date',
}

/** Version 3 adds recurring bills. Existing browsers upgrade automatically. */
export const STORES_V3 = {
  recurringCommitments: 'id, active',
}

/**
 * Version 4 adds cloud sync bookkeeping. These tables describe the other tables and are never
 * part of a backup. `dirty` is 1 or 0 (not true/false) because IndexedDB cannot index booleans.
 */
export const STORES_V4 = {
  syncMeta: 'key, dirty',
  syncState: 'key',
}

/** What the sync engine remembers about one record: the state it last saw, and who edited it last. */
export interface SyncMetaRow {
  /** `${kind}/${id}` */
  key: string
  kind: string
  id: string
  /** Fingerprint of the record as last seen. A different fingerprint means it was edited here. */
  hash: string
  /** When it was last edited, on whichever device did that. The newest edit wins a conflict. */
  updatedAt: string
  deviceId: string
  /** The record was deleted. Kept so the deletion can reach the other devices. */
  deleted: boolean
  /** 1 when this device has a change the cloud has not seen yet. */
  dirty: 0 | 1
}

/** Small facts about sync itself: `device` (this device's id) and `main` (who is connected, and how far we have read). */
export interface SyncStateRow {
  key: string
  deviceId?: string
  userId?: string
  cursor?: number
}
__W12_END__
mkdir -p "src/features/settings"
cat > "src/features/settings/CloudCard.tsx" <<'__W12_END__'
import { useState, type FormEvent } from 'react'
import { Card, ErrorNote, Field, inputClass } from '../../components/shared/ui'
import { MIN_PASSWORD_LENGTH } from '../../cloud/auth'
import { useAuthStore } from '../../cloud/authStore'
import { useSyncStore } from '../../sync/wire'

type Mode = 'sign-in' | 'sign-up' | 'forgot'

const primary = 'w-full rounded-full bg-lime py-3 font-bold disabled:opacity-60'
const link = 'font-medium text-forest underline underline-offset-4'

/** Account and cloud status. Pocket is complete without it: signing in is optional. */
export function CloudCard() {
  const configured = useAuthStore((s) => s.configured)
  const status = useAuthStore((s) => s.status)
  const user = useAuthStore((s) => s.user)
  const recovering = useAuthStore((s) => s.recovering)
  const busy = useAuthStore((s) => s.busy)
  const error = useAuthStore((s) => s.error)
  const notice = useAuthStore((s) => s.notice)
  const actions = useAuthStore.getState()

  const [mode, setMode] = useState<Mode>('sign-in')
  const [email, setEmail] = useState('')
  const [password, setPassword] = useState('')

  if (!configured) {
    return (
      <Card className="space-y-2">
        <h2 className="font-bold">Cloud sync</h2>
        <p className="text-sm text-ink/60">
          Not set up. Pocket works fully on this device without it. To use several devices, follow
          docs/cloud-setup.md.
        </p>
      </Card>
    )
  }

  if (status === 'loading') {
    return (
      <Card>
        <h2 className="font-bold">Cloud sync</h2>
        <p className="text-sm text-ink/60">Checking your sign-in...</p>
      </Card>
    )
  }

  function switchMode(next: Mode) {
    actions.dismissMessages()
    setMode(next)
  }

  async function submit(event: FormEvent) {
    event.preventDefault()
    if (recovering) {
      await actions.setNewPassword(password)
      setPassword('')
    } else if (mode === 'forgot') await actions.sendPasswordReset(email)
    else if (mode === 'sign-up') await actions.signUp(email, password)
    else await actions.signIn(email, password)
    if (useAuthStore.getState().status === 'signed-in') setPassword('')
  }

  const messages = (
    <>
      <ErrorNote message={error} />
      {notice && (
        <p role="status" className="rounded-2xl bg-forest/10 px-4 py-3 text-sm text-forest">
          {notice}
        </p>
      )}
    </>
  )

  if (recovering) {
    return (
      <Card className="space-y-3">
        <h2 className="font-bold">Choose a new password</h2>
        <form onSubmit={submit} className="space-y-3">
          <Field label="New password" hint={`At least ${MIN_PASSWORD_LENGTH} characters`}>
            <input
              type="password"
              autoComplete="new-password"
              className={inputClass}
              value={password}
              onChange={(e) => setPassword(e.target.value)}
            />
          </Field>
          {messages}
          <button type="submit" disabled={busy} className={primary}>
            {busy ? 'Saving...' : 'Save new password'}
          </button>
        </form>
      </Card>
    )
  }

  if (status === 'signed-in' && user !== null) {
    return (
      <Card className="space-y-3">
        <h2 className="font-bold">Cloud sync</h2>
        <p className="text-sm">
          Signed in as <span className="font-medium">{user.email}</span>
        </p>
        <SyncStatus />
        {messages}
        <button
          type="button"
          disabled={busy}
          onClick={() => void actions.signOut()}
          className="rounded-full border border-ink/20 px-5 py-3 font-medium disabled:opacity-60"
        >
          Sign out
        </button>
        <p className="text-sm text-ink/60">Signing out keeps everything on this device. It just stops syncing.</p>
      </Card>
    )
  }

  return (
    <Card className="space-y-3">
      <h2 className="font-bold">Cloud sync</h2>
      <p className="text-sm text-ink/60">
        Optional. Sign in to use Pocket on more than one device. Without an account, everything stays
        on this device.
      </p>
      <form onSubmit={submit} className="space-y-3" noValidate>
        <Field label="Email">
          <input
            type="email"
            autoComplete="email"
            inputMode="email"
            className={inputClass}
            value={email}
            onChange={(e) => setEmail(e.target.value)}
          />
        </Field>
        {mode !== 'forgot' && (
          <Field label="Password" hint={mode === 'sign-up' ? `At least ${MIN_PASSWORD_LENGTH} characters` : undefined}>
            <input
              type="password"
              autoComplete={mode === 'sign-up' ? 'new-password' : 'current-password'}
              className={inputClass}
              value={password}
              onChange={(e) => setPassword(e.target.value)}
            />
          </Field>
        )}
        {messages}
        <button type="submit" disabled={busy} className={primary}>
          {busy ? 'One moment...' : mode === 'sign-up' ? 'Create account' : mode === 'forgot' ? 'Send reset link' : 'Sign in'}
        </button>
      </form>
      <p className="flex flex-wrap gap-x-4 gap-y-1 text-sm">
        {mode !== 'sign-in' && (
          <button type="button" className={link} onClick={() => switchMode('sign-in')}>
            Sign in
          </button>
        )}
        {mode !== 'sign-up' && (
          <button type="button" className={link} onClick={() => switchMode('sign-up')}>
            Create an account
          </button>
        )}
        {mode !== 'forgot' && (
          <button type="button" className={link} onClick={() => switchMode('forgot')}>
            Forgot password?
          </button>
        )}
      </p>
    </Card>
  )
}

const clock = (iso: string) =>
  new Date(iso).toLocaleTimeString('en-MY', { hour: 'numeric', minute: '2-digit', timeZone: 'Asia/Kuala_Lumpur' })

/** What sync is doing, in plain words, with the one action that makes sense. */
export function SyncStatus() {
  const status = useSyncStore((s) => s.status)
  const pending = useSyncStore((s) => s.pending)
  const lastSyncedAt = useSyncStore((s) => s.lastSyncedAt)
  const skipped = useSyncStore((s) => s.skipped)
  const error = useSyncStore((s) => s.error)
  const syncNow = useSyncStore((s) => s.syncNow)
  const useCloudCopy = useSyncStore((s) => s.useCloudCopy)

  if (status === 'choose') {
    return (
      <div role="alert" className="space-y-3 rounded-2xl bg-lime/40 p-4">
        <p className="font-bold">This account already has a budget</p>
        <p className="text-sm">
          Both this device and your cloud account have their own budget, and two separate budgets cannot be
          merged. Nothing has been changed or uploaded. To continue, use the cloud copy here. A backup of
          what is on this device downloads first.
        </p>
        {error && <p className="text-sm text-alert">{error}</p>}
        <button type="button" onClick={() => void useCloudCopy()} className="w-full rounded-full bg-lime py-3 font-bold">
          Use the cloud copy on this device
        </button>
        <p className="text-sm text-ink/60">
          To keep this device's budget instead, sign out (below) and keep using it on its own.
        </p>
      </div>
    )
  }

  const line =
    status === 'syncing' || status === 'checking'
      ? 'Syncing...'
      : status === 'offline'
        ? 'Offline. Changes are saved here and will sync when you are back online.'
        : status === 'error'
          ? (error ?? 'Syncing stopped. Pocket will try again.')
          : status === 'idle'
            ? lastSyncedAt
              ? `Up to date. Last synced at ${clock(lastSyncedAt)}.`
              : 'Up to date.'
            : 'Waiting to start...'

  return (
    <div className="space-y-2">
      <p role="status" className={`text-sm ${status === 'error' ? 'text-alert' : 'text-ink/70'}`}>
        {line}
      </p>
      {pending > 0 && status !== 'syncing' && (
        <p className="text-sm text-ink/60">
          {pending} {pending === 1 ? 'change is' : 'changes are'} waiting to upload.
        </p>
      )}
      {skipped > 0 && (
        <p className="text-sm text-ink/60">
          {skipped} {skipped === 1 ? 'record' : 'records'} from the cloud did not look right and {skipped === 1 ? 'was' : 'were'} ignored.
        </p>
      )}
      <button
        type="button"
        disabled={status === 'syncing' || status === 'checking'}
        onClick={() => void syncNow()}
        className="rounded-full bg-ink px-5 py-2 text-sm font-medium text-paper disabled:opacity-60"
      >
        Sync now
      </button>
    </div>
  )
}
__W12_END__
mkdir -p "src/features/settings"
cat > "src/features/settings/SettingsPage.tsx" <<'__W12_END__'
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
__W12_END__
mkdir -p "src/features/setup"
cat > "src/features/setup/SetupPage.tsx" <<'__W12_END__'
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
__W12_END__
mkdir -p "src"
cat > "src/main.tsx" <<'__W12_END__'
import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import '@fontsource-variable/dm-sans'
import './index.css'
import App from './app/App'
import { useAuthStore } from './cloud/authStore'
import { initPwa } from './pwa/register'
import { wireCloudSync } from './sync/wire'

initPwa()
wireCloudSync()
void useAuthStore.getState().init()

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <App />
  </StrictMode>,
)
__W12_END__
mkdir -p "src/repositories"
cat > "src/repositories/LocalBudgetRepository.ts" <<'__W12_END__'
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

const SYNC_TABLES = new Set(['syncMeta', 'syncState'])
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
      // Sync bookkeeping is kept: a restore then counts as an edit of every record, and anything the
      // backup lacks counts as a deletion, so both reach the cloud and the other devices.
      await Promise.all(
        this.db.tables.filter((table) => !SYNC_TABLES.has(table.name)).map((table) => table.clear()),
      )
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
__W12_END__
mkdir -p "src/repositories"
cat > "src/repositories/RepositoryFactory.ts" <<'__W12_END__'
import { BudgetDatabase } from '../database/db'
import type { BudgetRepository } from './BudgetRepository'
import { LocalBudgetRepository } from './LocalBudgetRepository'

let database: BudgetDatabase | null = null
let instance: BudgetRepository | null = null

/** The one open database. Only storage code and the sync engine should need it. */
export function getDatabase(): BudgetDatabase {
  database ??= new BudgetDatabase()
  return database
}

/** The rest of the app calls this and never learns which implementation it received. */
export function getRepository(): BudgetRepository {
  instance ??= new LocalBudgetRepository(getDatabase())
  return instance
}
__W12_END__
mkdir -p "src/sync"
cat > "src/sync/engine.ts" <<'__W12_END__'
import type { BudgetDatabase } from '../database/db'
import type { SyncMetaRow } from '../database/schema'
import { fingerprint } from './hash'
import { metaKey, SYNC_KINDS, specFor } from './kinds'
import type { PushRow, RemoteRow, RemoteStore } from './remote'

/**
 * Synchronisation, in one place. The rules (also in docs/financial-rules.md):
 *
 *  1. Edits are noticed by comparing each record's fingerprint with the one saved at the last sync.
 *     This runs after every change, so the recorded edit time is the time of the edit even when
 *     the device is offline for days, and no other code has to remember to log changes.
 *  2. A deleted record becomes a tombstone (kept, marked deleted) so the deletion reaches the others.
 *  3. When the same record was edited in two places, the newest edit wins. An exact tie goes to the
 *     higher device id, so every device reaches the same answer without talking to each other.
 *  4. Records from the cloud are checked like any other input. One that does not fit the rules is
 *     skipped and counted, never stored.
 */

export const BATCH = 500
const MAIN = 'main'
const DEVICE = 'device'

export interface SyncResult {
  /** Records from the cloud that replaced or removed something here. */
  applied: number
  /** Cloud records that did not pass the checks and were ignored. */
  skipped: number
  /** Records where this device's newer edit was kept over the cloud's. */
  keptLocal: number
  /** Changes sent to the cloud. */
  pushed: number
}

export const emptyResult = (): SyncResult => ({ applied: 0, skipped: 0, keptLocal: 0, pushed: 0 })

const ms = (iso: string) => Date.parse(iso)

/** Positive when (timeA, deviceA) is the newer edit. */
export function compareEdits(timeA: string, deviceA: string, timeB: string, deviceB: string): number {
  const byTime = ms(timeA) - ms(timeB)
  if (byTime !== 0) return byTime
  return deviceA < deviceB ? -1 : deviceA > deviceB ? 1 : 0
}

function syncTables(db: BudgetDatabase) {
  return [...SYNC_KINDS.map((s) => s.table(db)), db.syncMeta, db.syncState]
}

/** This device's permanent id, made the first time it is needed. */
export async function getDeviceId(db: BudgetDatabase): Promise<string> {
  const row = await db.syncState.get(DEVICE)
  if (row?.deviceId) return row.deviceId
  const deviceId = crypto.randomUUID()
  await db.syncState.put({ key: DEVICE, deviceId })
  return deviceId
}

export async function getConnection(db: BudgetDatabase): Promise<{ userId?: string; cursor: number }> {
  const row = await db.syncState.get(MAIN)
  return { userId: row?.userId, cursor: row?.cursor ?? 0 }
}

/** Forget everything sync knew (not the data itself) and start following `userId` from the beginning. */
export async function connectTo(db: BudgetDatabase, userId: string): Promise<void> {
  await db.transaction('rw', db.syncMeta, db.syncState, async () => {
    await db.syncMeta.clear()
    await db.syncState.put({ key: MAIN, userId, cursor: 0 })
  })
}

/** True when there is a budget on this device. */
export async function hasLocalData(db: BudgetDatabase): Promise<boolean> {
  return (await db.accounts.count()) > 0 || (await db.settings.get('profile')) !== undefined
}

/** Replaces this device's budget with whatever the cloud has. Used only when the person chooses it. */
export async function discardLocalData(db: BudgetDatabase): Promise<void> {
  await db.transaction('rw', syncTables(db), async () => {
    for (const spec of SYNC_KINDS) await spec.table(db).clear()
    await db.syncMeta.clear()
    const connection = await db.syncState.get(MAIN)
    if (connection) await db.syncState.put({ ...connection, cursor: 0 })
  })
}

/** Step 1 and 2: find out what was edited or deleted here since the last look. Returns how many. */
export async function detectLocalChanges(db: BudgetDatabase, deviceId: string, nowIso: string): Promise<number> {
  return db.transaction('rw', syncTables(db), async () => {
    const meta = new Map((await db.syncMeta.toArray()).map((m) => [m.key, m]))
    const changes: SyncMetaRow[] = []
    const seen = new Set<string>()

    for (const spec of SYNC_KINDS) {
      for (const record of await spec.table(db).toArray()) {
        if (spec.include && !spec.include(record)) continue
        const id = spec.idOf(record)
        const key = metaKey(spec.kind, id)
        seen.add(key)
        const hash = fingerprint(record)
        const known = meta.get(key)
        if (known === undefined || known.hash !== hash || known.deleted) {
          changes.push({ key, kind: spec.kind, id, hash, updatedAt: nowIso, deviceId, deleted: false, dirty: 1 })
        }
      }
    }
    for (const known of meta.values()) {
      if (!known.deleted && !seen.has(known.key)) {
        changes.push({ ...known, hash: '', updatedAt: nowIso, deviceId, deleted: true, dirty: 1 })
      }
    }
    if (changes.length > 0) await db.syncMeta.bulkPut(changes)
    return changes.length
  })
}

/** Step 3 and 4: bring cloud records in, one by one, following the rules. */
export async function applyRemoteRows(db: BudgetDatabase, rows: RemoteRow[]): Promise<SyncResult> {
  const result = emptyResult()
  await db.transaction('rw', syncTables(db), async () => {
    for (const row of rows) {
      const spec = specFor(row.kind)
      if (spec === undefined || !Number.isFinite(ms(row.updatedAt))) {
        result.skipped++
        continue
      }
      const key = metaKey(row.kind, row.id)
      const known = await db.syncMeta.get(key)

      if (known !== undefined) {
        const order = compareEdits(row.updatedAt, row.deviceId, known.updatedAt, known.deviceId)
        if (known.dirty === 1 && order <= 0) {
          result.keptLocal++ // this device's edit is newer, and will be sent next
          continue
        }
        if (known.dirty === 0 && order <= 0) continue // already have this version (often our own upload coming back)
      }

      const table = spec.table(db)
      if (row.deleted) {
        await table.delete(row.id)
        await db.syncMeta.put({
          key, kind: row.kind, id: row.id, hash: '', updatedAt: row.updatedAt, deviceId: row.deviceId, deleted: true, dirty: 0,
        })
        result.applied++
        continue
      }

      const record = spec.parse(row.data)
      if (record === null || spec.idOf(record) !== row.id) {
        result.skipped++
        continue
      }
      await table.put(record)
      await db.syncMeta.put({
        key, kind: row.kind, id: row.id, hash: fingerprint(record), updatedAt: row.updatedAt, deviceId: row.deviceId, deleted: false, dirty: 0,
      })
      result.applied++
    }
  })
  return result
}

async function pullAll(db: BudgetDatabase, remote: RemoteStore, result: SyncResult): Promise<void> {
  for (;;) {
    const { cursor } = await getConnection(db)
    const rows = await remote.pull(cursor, BATCH)
    if (rows.length === 0) return
    const applied = await applyRemoteRows(db, rows)
    result.applied += applied.applied
    result.skipped += applied.skipped
    result.keptLocal += applied.keptLocal
    const connection = await db.syncState.get(MAIN)
    await db.syncState.put({ ...connection, key: MAIN, cursor: Math.max(cursor, ...rows.map((r) => r.seq)) })
    if (rows.length < BATCH) return
  }
}

/** Sends every change the cloud has not seen. Returns how many were sent. */
async function pushDirty(db: BudgetDatabase, remote: RemoteStore): Promise<number> {
  const dirty = await db.syncMeta.where('dirty').equals(1).toArray()
  let sent = 0
  for (let i = 0; i < dirty.length; i += BATCH) {
    const batch: PushRow[] = []
    const sending: SyncMetaRow[] = []
    for (const meta of dirty.slice(i, i + BATCH)) {
      if (meta.deleted) {
        batch.push({ kind: meta.kind, id: meta.id, data: {}, updatedAt: meta.updatedAt, deviceId: meta.deviceId, deleted: true })
        sending.push(meta)
        continue
      }
      const spec = specFor(meta.kind)!
      const record = await spec.table(db).get(meta.id)
      // Edited again while syncing: leave it, the next run will see the new version.
      if (record === undefined || fingerprint(record) !== meta.hash) continue
      batch.push({ kind: meta.kind, id: meta.id, data: record, updatedAt: meta.updatedAt, deviceId: meta.deviceId, deleted: false })
      sending.push(meta)
    }
    if (batch.length === 0) continue
    await remote.push(batch)
    await db.transaction('rw', db.syncMeta, async () => {
      for (const sentMeta of sending) {
        const current = await db.syncMeta.get(sentMeta.key)
        if (current && current.hash === sentMeta.hash && current.updatedAt === sentMeta.updatedAt && current.deleted === sentMeta.deleted) {
          await db.syncMeta.put({ ...current, dirty: 0 })
        }
      }
    })
    sent += batch.length
  }
  return sent
}

/** How many local changes are waiting to be sent (after noticing any new edits). */
export async function countPending(db: BudgetDatabase): Promise<number> {
  return db.syncMeta.where('dirty').equals(1).count()
}

/**
 * One full round: notice local edits, download, upload, then download again so anything the cloud
 * refused (because someone else's edit was newer) is brought in. Safe to repeat at any time.
 */
export async function syncOnce(db: BudgetDatabase, remote: RemoteStore, nowIso: string): Promise<SyncResult> {
  const result = emptyResult()
  const deviceId = await getDeviceId(db)
  await detectLocalChanges(db, deviceId, nowIso)
  await pullAll(db, remote, result)
  result.pushed = await pushDirty(db, remote)
  if (result.pushed > 0) await pullAll(db, remote, result)
  return result
}

export type ConnectPlan = 'ready' | 'upload' | 'download' | 'choose'

/**
 * What to do the first time this device meets this account.
 *  - Already following this account: carry on.
 *  - Cloud empty: send what is here.
 *  - Nothing here: take what the cloud has.
 *  - Both have a budget: two separate budgets cannot be merged sensibly, so the person chooses.
 */
export async function planConnection(db: BudgetDatabase, remote: RemoteStore, userId: string): Promise<ConnectPlan> {
  const connection = await getConnection(db)
  if (connection.userId === userId) return 'ready'
  const [live, local] = await Promise.all([remote.countLive(), hasLocalData(db)])
  if (live === 0) {
    await connectTo(db, userId)
    return 'upload'
  }
  if (!local) {
    await connectTo(db, userId)
    return 'download'
  }
  return 'choose'
}
__W12_END__
mkdir -p "src/sync"
cat > "src/sync/hash.ts" <<'__W12_END__'
/** JSON with sorted keys, so the same record always gives the same text. `undefined` is left out, as JSON does. */
export function stableStringify(value: unknown): string {
  if (value === null || typeof value !== 'object') return JSON.stringify(value) ?? 'null'
  if (Array.isArray(value)) return `[${value.map((v) => stableStringify(v === undefined ? null : v)).join(',')}]`
  const entries = Object.entries(value as Record<string, unknown>)
    .filter(([, v]) => v !== undefined)
    .sort(([a], [b]) => (a < b ? -1 : a > b ? 1 : 0))
  return `{${entries.map(([k, v]) => `${JSON.stringify(k)}:${stableStringify(v)}`).join(',')}}`
}

/** A short fingerprint (cyrb53). Not secret: it only has to notice that a record changed. */
export function fingerprint(value: unknown): string {
  const text = stableStringify(value)
  let h1 = 0xdeadbeef
  let h2 = 0x41c6ce57
  for (let i = 0; i < text.length; i++) {
    const ch = text.charCodeAt(i)
    h1 = Math.imul(h1 ^ ch, 2654435761)
    h2 = Math.imul(h2 ^ ch, 1597334677)
  }
  h1 = Math.imul(h1 ^ (h1 >>> 16), 2246822507) ^ Math.imul(h2 ^ (h2 >>> 13), 3266489909)
  h2 = Math.imul(h2 ^ (h2 >>> 16), 2246822507) ^ Math.imul(h1 ^ (h1 >>> 13), 3266489909)
  return (4294967296 * (2097151 & h2) + (h1 >>> 0)).toString(16).padStart(14, '0')
}
__W12_END__
mkdir -p "src/sync"
cat > "src/sync/kinds.ts" <<'__W12_END__'
import { z } from 'zod'
import type { BudgetDatabase } from '../database/db'
import {
  accountSchema,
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
} from '../types/schemas'
import type { Table } from 'dexie'

export type SyncKind =
  | 'accounts'
  | 'transactions'
  | 'commitments'
  | 'wishlistHolds'
  | 'budgets'
  | 'payCycles'
  | 'savingsGoals'
  | 'savingsContributions'
  | 'recurringCommitments'
  | 'settings'

export interface KindSpec {
  kind: SyncKind
  /** The IndexedDB table, which is also the key of the record's id. */
  table: (db: BudgetDatabase) => Table<Record<string, unknown>, string>
  idOf: (record: Record<string, unknown>) => string
  /** Checks a record that came from the cloud. Anything that does not fit is refused, never stored. */
  parse: (data: unknown) => Record<string, unknown> | null
  /** Which local rows take part in sync. */
  include?: (record: Record<string, unknown>) => boolean
}

const byId = (record: Record<string, unknown>) => String(record.id)
const schemaParser = (schema: z.ZodType<unknown>) => (data: unknown) => {
  const result = schema.safeParse(data)
  return result.success ? (result.data as Record<string, unknown>) : null
}
const named = (name: keyof BudgetDatabase) => (db: BudgetDatabase) =>
  db[name] as unknown as Table<Record<string, unknown>, string>

const settingSchema = z.object({ key: z.literal(PROFILE_SETTING_KEY), value: userProfileSchema })

/**
 * Everything that syncs. Device-only facts never do. The `settings` table holds only the profile
 * today, and only that row is listed, so a future device-specific setting cannot leak by accident.
 */
export const SYNC_KINDS: KindSpec[] = [
  { kind: 'accounts', table: named('accounts'), idOf: byId, parse: schemaParser(accountSchema) },
  { kind: 'transactions', table: named('transactions'), idOf: byId, parse: schemaParser(transactionSchema) },
  { kind: 'commitments', table: named('commitments'), idOf: byId, parse: schemaParser(commitmentSchema) },
  { kind: 'wishlistHolds', table: named('wishlistHolds'), idOf: byId, parse: schemaParser(wishlistHoldSchema) },
  { kind: 'budgets', table: named('budgets'), idOf: byId, parse: schemaParser(budgetSchema) },
  { kind: 'payCycles', table: named('payCycles'), idOf: byId, parse: schemaParser(payCycleSchema) },
  { kind: 'savingsGoals', table: named('savingsGoals'), idOf: byId, parse: schemaParser(savingsGoalSchema) },
  { kind: 'savingsContributions', table: named('savingsContributions'), idOf: byId, parse: schemaParser(contributionSchema) },
  { kind: 'recurringCommitments', table: named('recurringCommitments'), idOf: byId, parse: schemaParser(recurringCommitmentSchema) },
  {
    kind: 'settings',
    table: named('settings'),
    idOf: (r) => String(r.key),
    parse: schemaParser(settingSchema),
    include: (r) => r.key === PROFILE_SETTING_KEY,
  },
]

export const specFor = (kind: string): KindSpec | undefined => SYNC_KINDS.find((s) => s.kind === kind)
export const metaKey = (kind: string, id: string) => `${kind}/${id}`
__W12_END__
mkdir -p "src/sync"
cat > "src/sync/remote.ts" <<'__W12_END__'
/** One record as the cloud holds it. */
export interface RemoteRow {
  kind: string
  id: string
  data: unknown
  /** When it was last edited, on the device that edited it (ISO, UTC). */
  updatedAt: string
  deviceId: string
  deleted: boolean
  /** The cloud's own counter. Only used to ask "what is new since #N". */
  seq: number
}

export type PushRow = Omit<RemoteRow, 'seq'>

/** Everything the sync engine needs from the cloud. The engine does not know it is Supabase. */
export interface RemoteStore {
  /** How many live (not deleted) records the cloud has for this person. */
  countLive(): Promise<number>
  /** Records changed after `afterSeq`, oldest change first. */
  pull(afterSeq: number, limit: number): Promise<RemoteRow[]>
  /** Sends records. The cloud keeps each one only if it is newer than what it already has. */
  push(rows: PushRow[]): Promise<void>
}
__W12_END__
mkdir -p "src/sync"
cat > "src/sync/supabaseRemote.ts" <<'__W12_END__'
import type { SupabaseClient } from '@supabase/supabase-js'
import type { PushRow, RemoteRow, RemoteStore } from './remote'

interface DbRow {
  kind: string
  id: string
  data: unknown
  updated_at: string
  device_id: string
  deleted: boolean
  seq: number | string
}

const fail = (what: string, error: { message: string }): never => {
  throw new Error(`${what}: ${error.message}`)
}

export class SupabaseRemote implements RemoteStore {
  private readonly client: SupabaseClient

  constructor(client: SupabaseClient) {
    this.client = client
  }

  async countLive() {
    const { count, error } = await this.client
      .from('records')
      .select('id', { count: 'exact', head: true })
      .eq('deleted', false)
    if (error) fail('Could not check the cloud copy', error)
    return count ?? 0
  }

  async pull(afterSeq: number, limit: number): Promise<RemoteRow[]> {
    const { data, error } = await this.client
      .from('records')
      .select('kind, id, data, updated_at, device_id, deleted, seq')
      .gt('seq', afterSeq)
      .order('seq', { ascending: true })
      .limit(limit)
    if (error) fail('Could not download changes', error)
    return ((data ?? []) as DbRow[]).map((r) => ({
      kind: r.kind,
      id: r.id,
      data: r.data,
      updatedAt: new Date(r.updated_at).toISOString(),
      deviceId: r.device_id,
      deleted: r.deleted,
      seq: Number(r.seq),
    }))
  }

  async push(rows: PushRow[]) {
    if (rows.length === 0) return
    const payload = rows.map((r) => ({
      kind: r.kind,
      id: r.id,
      data: r.data,
      updated_at: r.updatedAt,
      device_id: r.deviceId,
      deleted: r.deleted,
    }))
    const { error } = await this.client.rpc('push_records', { rows: payload })
    if (error) fail('Could not upload changes', error)
  }
}
__W12_END__
mkdir -p "src/sync"
cat > "src/sync/syncStore.ts" <<'__W12_END__'
import { create } from 'zustand'
import type { BudgetDatabase } from '../database/db'
import {
  connectTo, countPending, detectLocalChanges, discardLocalData, getConnection, getDeviceId, planConnection, syncOnce,
  type SyncResult,
} from './engine'
import type { RemoteStore } from './remote'

export type SyncStatus =
  | 'off' // not signed in, or sync not started
  | 'checking' // looking at the cloud copy for the first time
  | 'choose' // this device and the cloud both have a budget: waiting for the person
  | 'idle'
  | 'syncing'
  | 'offline'
  | 'error'

export interface SyncState {
  status: SyncStatus
  userId: string | null
  lastSyncedAt: string | null
  /** Changes made here that the cloud has not received yet. */
  pending: number
  /** Cloud records ignored because they did not pass the checks, in the latest round. */
  skipped: number
  error: string | null
  start: (userId: string) => Promise<void>
  stop: () => void
  /** Call after any local change. Cheap: it only notes the edit, then syncs a moment later. */
  noteLocalChange: () => void
  /** Sync as soon as possible (button, coming back online, returning to the tab). */
  syncNow: () => Promise<void>
  /** The person chose to replace this device's budget with the cloud copy. */
  useCloudCopy: () => Promise<void>
}

export interface SyncDeps {
  getDb: () => BudgetDatabase
  makeRemote: () => Promise<RemoteStore>
  now?: () => Date
  online?: () => boolean
  /** Reload what is on screen after the cloud changed something here. */
  refresh: () => Promise<void>
  /** Download a backup of this device's data (before it is replaced). */
  saveSafetyCopy: () => Promise<void>
  debounceMs?: number
}

const looksOffline = (e: unknown) => /failed to fetch|network|load failed|offline|fetch/i.test(String((e as Error)?.message ?? e))

export function createSyncStore(deps: SyncDeps) {
  const now = deps.now ?? (() => new Date())
  const online = deps.online ?? (() => (typeof navigator === 'undefined' ? true : navigator.onLine))
  const debounceMs = deps.debounceMs ?? 1_500

  let remote: RemoteStore | null = null
  let connected = false // this device has been matched with the signed-in account
  let running = false
  let again = false
  let timer: ReturnType<typeof setTimeout> | null = null

  return create<SyncState>()((set, get) => {
    /** Record local edits with the time they happened. Runs whether or not we are online. */
    async function track() {
      const db = deps.getDb()
      if ((await getConnection(db)).userId === undefined) return // never connected: nothing to track yet
      await detectLocalChanges(db, await getDeviceId(db), now().toISOString())
      set({ pending: await countPending(db) })
    }

    async function cycle() {
      const { userId } = get()
      if (userId === null || get().status === 'choose') return
      if (!online()) {
        await track()
        set({ status: 'offline', error: null })
        return
      }
      const db = deps.getDb()
      set({ status: connected ? 'syncing' : 'checking', error: null })
      try {
        remote ??= await deps.makeRemote()
        if (!connected) {
          if ((await planConnection(db, remote, userId)) === 'choose') {
            set({ status: 'choose' })
            return
          }
          connected = true
        }
        const result: SyncResult = await syncOnce(db, remote, now().toISOString())
        if (result.applied > 0) await deps.refresh()
        set({ status: 'idle', lastSyncedAt: now().toISOString(), pending: await countPending(db), skipped: result.skipped })
      } catch (e) {
        await track().catch(() => undefined)
        set(
          looksOffline(e)
            ? { status: 'offline', error: null }
            : { status: 'error', error: 'Syncing stopped. Your data is safe on this device, and Pocket will try again.' },
        )
      }
    }

    async function run() {
      if (running) {
        again = true
        return
      }
      running = true
      try {
        do {
          again = false
          await cycle()
        } while (again)
      } finally {
        running = false
      }
    }

    return {
      status: 'off',
      userId: null,
      lastSyncedAt: null,
      pending: 0,
      skipped: 0,
      error: null,

      start: async (userId) => {
        if (get().userId === userId) return
        remote = null
        connected = false
        set({ userId, status: 'checking', error: null })
        await run()
      },

      stop: () => {
        if (timer) clearTimeout(timer)
        timer = null
        remote = null
        connected = false
        set({ userId: null, status: 'off', error: null, pending: 0 })
      },

      noteLocalChange: () => {
        if (timer) clearTimeout(timer)
        timer = setTimeout(() => {
          timer = null
          void track()
            .then(() => (get().userId !== null ? run() : undefined))
            .catch(() => undefined)
        }, debounceMs)
      },

      syncNow: async () => {
        if (timer) clearTimeout(timer)
        timer = null
        if (get().userId !== null) await run()
      },

      useCloudCopy: async () => {
        const { userId } = get()
        if (userId === null || get().status !== 'choose') return
        set({ status: 'syncing', error: null })
        const db = deps.getDb()
        try {
          remote ??= await deps.makeRemote()
          // Make sure the cloud can be reached BEFORE anything here is replaced.
          await remote.countLive()
          await deps.saveSafetyCopy()
        } catch (e) {
          set({
            status: 'choose',
            error: looksOffline(e) ? 'No connection. Try again when you are online.' : 'Could not reach the cloud copy. Nothing on this device was changed.',
          })
          return
        }
        await discardLocalData(db)
        await connectTo(db, userId)
        connected = true // from here the normal rounds finish the download, even after a dropped connection
        try {
          await syncOnce(db, remote, now().toISOString())
          set({ status: 'idle', lastSyncedAt: now().toISOString(), pending: await countPending(db), error: null })
        } catch {
          set({ status: 'offline', error: null })
        } finally {
          await deps.refresh()
        }
      },
    }
  })
}
__W12_END__
mkdir -p "src/sync"
cat > "src/sync/wire.ts" <<'__W12_END__'
import { useAuthStore } from '../cloud/authStore'
import { getDatabase, getRepository } from '../repositories/RepositoryFactory'
import { useBudgetStore } from '../stores/useBudgetStore'
import { downloadBackup } from '../utils/backupFile'
import { createSyncStore } from './syncStore'

/** The one sync controller the app uses. */
export const useSyncStore = createSyncStore({
  getDb: getDatabase,
  makeRemote: async () => {
    const [{ getSupabase }, { SupabaseRemote }] = await Promise.all([import('../cloud/client'), import('./supabaseRemote')])
    return new SupabaseRemote(await getSupabase())
  },
  refresh: () => useBudgetStore.getState().load(),
  saveSafetyCopy: async () => {
    downloadBackup(await getRepository().exportBackup(new Date().toISOString()), 'pocket-before-cloud-copy')
  },
})

/** Connects sign-in, local edits, the network and the screen to the sync controller. Call once. */
export function wireCloudSync(): void {
  const sync = () => useSyncStore.getState()

  const follow = (userId: string | undefined) => (userId ? void sync().start(userId) : sync().stop())
  useAuthStore.subscribe((s, prev) => {
    if (s.user?.id !== prev.user?.id) follow(s.user?.id)
  })
  follow(useAuthStore.getState().user?.id)

  // Every change on this device is noted, even while signed out or offline, with the time it happened.
  useBudgetStore.subscribe((s, prev) => {
    if (s.state !== prev.state) sync().noteLocalChange()
  })

  window.addEventListener('online', () => void sync().syncNow())
  document.addEventListener('visibilitychange', () => {
    if (document.visibilityState === 'visible') void sync().syncNow()
  })
  // A gentle check for changes made on other devices while this one stays open.
  setInterval(() => {
    if (document.visibilityState === 'visible') void sync().syncNow()
  }, 5 * 60_000)
}
__W12_END__
mkdir -p "tests/component"
cat > "tests/component/cloudCard.test.tsx" <<'__W12_END__'
// @vitest-environment jsdom
import { finishSetup, openApp, screen, useCleanApp } from './harness' // first: it installs the fake IndexedDB
import { waitFor } from '@testing-library/react'
import { beforeEach, describe, expect, it } from 'vitest'
import { useAuthStore } from '../../src/cloud/authStore'
import { useSyncStore } from '../../src/sync/wire'
import { FakeAuth } from '../support/fakeAuth'

useCleanApp()

let auth: FakeAuth
beforeEach(async () => {
  auth = new FakeAuth()
  useAuthStore.setState({ configured: true, status: 'loading', user: null, recovering: false, error: null, notice: null })
  await useAuthStore.getState().init(auth)
})

async function openSettings() {
  const user = await openApp()
  await finishSetup(user)
  await screen.findByText('You can still spend today')
  window.location.hash = '#/settings'
  await screen.findByRole('heading', { level: 1, name: 'Settings' })
  return user
}

describe('cloud card in Settings', () => {
  it('explains that signing in is optional', async () => {
    await openSettings()
    expect(await screen.findByText(/Optional\. Sign in to use Pocket on more than one device/)).toBeInTheDocument()
  })

  it('creates an account, shows who is signed in, and signs out', async () => {
    const user = await openSettings()
    await user.click(await screen.findByRole('button', { name: 'Create an account' }))
    await user.type(screen.getByLabelText('Email'), 'sam@example.com')
    await user.type(screen.getByLabelText(/^Password/), 'correct horse')
    await user.click(screen.getByRole('button', { name: 'Create account' }))
    expect(await screen.findByText('sam@example.com')).toBeInTheDocument()
    await user.click(screen.getByRole('button', { name: 'Sign out' }))
    expect(await screen.findByRole('button', { name: 'Sign in' })).toBeInTheDocument()
  })

  it('shows a plain message for a wrong password', async () => {
    auth.accounts.set('sam@example.com', 'right-password')
    const user = await openSettings()
    await user.type(await screen.findByLabelText('Email'), 'sam@example.com')
    await user.type(screen.getByLabelText(/^Password/), 'wrong-password')
    await user.click(screen.getByRole('button', { name: 'Sign in' }))
    expect(await screen.findByRole('alert')).toHaveTextContent(/do not match/)
  })

  it('asks for a new password after a reset link', async () => {
    auth.accounts.set('sam@example.com', 'old-password')
    const user = await openSettings()
    auth.openResetLink('sam@example.com')
    expect(await screen.findByText('You opened a password reset link.')).toBeInTheDocument()
    await user.type(await screen.findByLabelText(/^New password/), 'brand-new-password')
    await user.click(screen.getByRole('button', { name: 'Save new password' }))
    await waitFor(() => expect(auth.accounts.get('sam@example.com')).toBe('brand-new-password'))
    expect(await screen.findByText(/Signed in as/)).toBeInTheDocument()
  })

  it('says it is not set up when there is no cloud address', async () => {
    useAuthStore.setState({ configured: false })
    await openSettings()
    expect(await screen.findByText(/Not set up\. Pocket works fully on this device/)).toBeInTheDocument()
  })
})

describe('sync status in the cloud card', () => {
  async function signedInSettings() {
    auth.user = { id: 'u1', email: 'sam@example.com' }
    useAuthStore.setState({ user: auth.user, status: 'signed-in' })
    return openSettings()
  }

  it('says when everything is up to date and offers Sync now', async () => {
    useSyncStore.setState({ status: 'idle', pending: 0, lastSyncedAt: '2026-12-21T04:00:00.000Z', skipped: 0, error: null })
    await signedInSettings()
    expect(await screen.findByText(/Up to date\. Last synced at/)).toBeInTheDocument()
    expect(screen.getByRole('button', { name: 'Sync now' })).toBeEnabled()
  })

  it('says how many changes are waiting while offline', async () => {
    useSyncStore.setState({ status: 'offline', pending: 3, error: null })
    await signedInSettings()
    expect(await screen.findByText(/Offline\. Changes are saved here/)).toBeInTheDocument()
    expect(screen.getByText('3 changes are waiting to upload.')).toBeInTheDocument()
  })

  it('asks before replacing a budget, and explains nothing was changed', async () => {
    let chose = false
    useSyncStore.setState({ status: 'choose', error: null, useCloudCopy: async () => { chose = true } })
    const user = await signedInSettings()
    expect(await screen.findByText('This account already has a budget')).toBeInTheDocument()
    expect(screen.getByText(/Nothing has been changed or uploaded/)).toBeInTheDocument()
    await user.click(screen.getByRole('button', { name: 'Use the cloud copy on this device' }))
    expect(chose).toBe(true)
  })
})
__W12_END__
mkdir -p "tests/e2e"
cat > "tests/e2e/cloudSync.spec.ts" <<'__W12_END__'
import { expect, test, type Page } from '@playwright/test'
import { MockSupabase } from './mockSupabase'
import { addTransaction, setUp, watchForErrors } from './helpers'

/**
 * Two browsers (a phone and a laptop) share one pretend cloud. The real app, with the real
 * Supabase library, runs in both. Only Supabase's servers are replaced.
 */
async function signIn(page: Page, email: string, password: string, create = false) {
  await page.goto('/#/settings')
  if (create) await page.getByRole('button', { name: 'Create an account' }).click()
  await page.getByLabel('Email').fill(email)
  await page.getByLabel(/^Password/).fill(password)
  await page.getByRole('button', { name: create ? 'Create account' : 'Sign in' }).click()
  await expect(page.getByText(`Signed in as`)).toBeVisible()
}

test('a budget made on the phone shows up on the laptop, and edits travel both ways', async ({ browser }) => {
  const cloud = new MockSupabase()
  const phone = await browser.newContext()
  const laptop = await browser.newContext()
  await cloud.attach(phone)
  await cloud.attach(laptop)
  const p = await phone.newPage()
  const l = await laptop.newPage()
  const problems = [...watchForErrors(p), ...watchForErrors(l)]

  // Phone: set up, spend, then turn on sync.
  await setUp(p, { name: 'Sam' })
  await addTransaction(p, '12.50', 'Lunch')
  await expect(p.getByRole('dialog')).toHaveCount(0)
  await signIn(p, 'sam@example.com', 'correct horse', true)
  await expect(p.getByText(/Up to date/)).toBeVisible()

  // Laptop: a brand new device signs in from the setup screen and the budget arrives by itself.
  await l.goto('/')
  await expect(l.getByRole('heading', { name: 'Welcome to Pocket' })).toBeVisible()
  await l.getByLabel('Email').fill('sam@example.com')
  await l.getByLabel(/^Password/).fill('correct horse')
  await l.getByRole('button', { name: 'Sign in' }).click()
  await expect(l.getByText('You can still spend today')).toBeVisible({ timeout: 15_000 })
  await expect(l.getByText('RM12.50 spent')).toBeVisible()

  // Laptop edits; phone picks it up with "Sync now".
  await addTransaction(l, '8', 'Teh tarik')
  await expect(l.getByRole('dialog')).toHaveCount(0)
  await l.goto('/#/settings')
  await expect(l.getByText(/Up to date/)).toBeVisible({ timeout: 15_000 })
  await expect.poll(() => [...(cloud.rows.get('user-1')?.values() ?? [])].filter((r) => r.kind === 'transactions' && !r.deleted).length, { timeout: 15_000 }).toBe(2)
  await p.goto('/#/settings')
  await p.getByRole('button', { name: 'Sync now' }).click()
  await p.goto('/#/')
  await expect(p.getByText('RM20.50 spent')).toBeVisible({ timeout: 15_000 })

  // Delete on the phone, and it disappears from the laptop.
  await p.goto('/#/transactions')
  await p.getByText('Lunch', { exact: true }).click()
  p.once('dialog', (d) => void d.accept())
  await p.getByRole('button', { name: 'Delete' }).click()
  await p.goto('/#/settings')
  await expect(p.getByText(/Up to date/)).toBeVisible({ timeout: 15_000 })
  await expect.poll(() => [...(cloud.rows.get('user-1')?.values() ?? [])].some((r) => r.kind === 'transactions' && r.deleted), { timeout: 15_000 }).toBe(true)
  await l.goto('/#/settings')
  await l.getByRole('button', { name: 'Sync now' }).click()
  await l.goto('/#/transactions')
  await expect(l.getByText('Lunch', { exact: true })).toHaveCount(0, { timeout: 15_000 })
  await expect(l.getByText('Teh tarik')).toBeVisible()

  // Nothing but the cloud address was contacted, and the page raised no errors.
  expect(problems.filter((m) => !/Failed to load resource/.test(m))).toEqual([])
  await phone.close()
  await laptop.close()
})

test('a wrong password is explained in plain words', async ({ page, context }) => {
  const cloud = new MockSupabase()
  await cloud.attach(context)
  await setUp(page)
  await page.goto('/#/settings')
  await page.getByLabel('Email').fill('nobody@example.com')
  await page.getByLabel(/^Password/).fill('whatever123')
  await page.getByRole('button', { name: 'Sign in' }).click()
  await expect(page.getByRole('alert')).toContainText('do not match')
})

test('two separate budgets are not merged: the second device is asked first', async ({ browser }) => {
  const cloud = new MockSupabase()
  const a = await browser.newContext(); const b = await browser.newContext()
  await cloud.attach(a); await cloud.attach(b)
  const pa = await a.newPage(); const pb = await b.newPage()
  await setUp(pa, { balance: '1000' })
  await signIn(pa, 'sam@example.com', 'correct horse', true)
  await expect(pa.getByText(/Up to date/)).toBeVisible()

  await setUp(pb, { balance: '50' })
  await signIn(pb, 'sam@example.com', 'correct horse')
  await expect(pb.getByText('This account already has a budget')).toBeVisible({ timeout: 15_000 })
  await pb.goto('/#/')
  await expect(pb.getByText('/ RM1.66')).toBeVisible() // still its own RM50 budget over 30 days
  pb.on('dialog', (d) => void d.accept())
  await pb.goto('/#/settings')
  const [safety] = await Promise.all([pb.waitForEvent('download'), pb.getByRole('button', { name: 'Use the cloud copy on this device' }).click()])
  expect(safety.suggestedFilename()).toMatch(/^pocket-before-cloud-copy/)
  await pb.goto('/#/')
  await expect(pb.getByText('/ RM33.33')).toBeVisible({ timeout: 15_000 })
  await a.close(); await b.close()
})
__W12_END__
mkdir -p "tests/e2e"
cat > "tests/e2e/mockSupabase.ts" <<'__W12_END__'
import type { BrowserContext, Route } from '@playwright/test'

export const MOCK_URL = 'https://mock.supabase.co'

interface Row {
  kind: string; id: string; data: unknown; updated_at: string; device_id: string; deleted: boolean; seq: number
}

/**
 * A tiny pretend Supabase: sign-up, sign-in, sign-out, and the `records` table with the same rules
 * as the real SQL file. The real Supabase library in the real built app talks to it, so this
 * exercises everything except Supabase's servers themselves.
 */
export class MockSupabase {
  users = new Map<string, { id: string; password: string }>()
  rows = new Map<string, Map<string, Row>>() // user id -> "kind/id" -> row
  private seq = 0
  requestLog: string[] = []

  private base64url(value: unknown) {
    return Buffer.from(JSON.stringify(value)).toString('base64url')
  }
  private session(email: string) {
    const user = this.users.get(email)!
    const exp = Math.floor(Date.now() / 1000) + 3600
    const token = `${this.base64url({ alg: 'HS256', typ: 'JWT' })}.${this.base64url({ sub: user.id, email, role: 'authenticated', aud: 'authenticated', exp })}.sig`
    return {
      access_token: token, token_type: 'bearer', expires_in: 3600, expires_at: exp, refresh_token: `refresh-${user.id}`,
      user: { id: user.id, aud: 'authenticated', role: 'authenticated', email, app_metadata: {}, user_metadata: {}, created_at: new Date().toISOString() },
    }
  }
  private userFrom(route: Route): string | null {
    const header = route.request().headers()['authorization'] ?? ''
    const token = header.replace(/^Bearer /, '').split('.')[1]
    if (!token) return null
    try { return JSON.parse(Buffer.from(token, 'base64url').toString()).sub ?? null } catch { return null }
  }

  async attach(context: BrowserContext) {
    await context.route(`${MOCK_URL}/**`, (route) => this.handle(route))
  }

  private async handle(route: Route) {
    const request = route.request()
    const url = new URL(request.url())
    const cors = {
      'access-control-allow-origin': request.headers()['origin'] ?? '*',
      'access-control-allow-headers': '*',
      'access-control-allow-methods': 'GET,POST,PUT,PATCH,DELETE,OPTIONS',
      'access-control-expose-headers': 'content-range',
    }
    const json = (body: unknown, status = 200, extra: Record<string, string> = {}) =>
      route.fulfill({ status, contentType: 'application/json', headers: { ...cors, ...extra }, body: JSON.stringify(body) })
    this.requestLog.push(`${request.method()} ${url.pathname}`)

    if (request.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: cors })

    if (url.pathname === '/auth/v1/signup') {
      const { email, password } = request.postDataJSON()
      if (!this.users.has(email)) this.users.set(email, { id: `user-${this.users.size + 1}`, password })
      return json(this.session(email))
    }
    if (url.pathname === '/auth/v1/token') {
      const { email, password } = request.postDataJSON()
      if (this.users.get(email)?.password !== password) return json({ error: 'invalid_grant', error_description: 'Invalid login credentials' }, 400)
      return json(this.session(email))
    }
    if (url.pathname === '/auth/v1/logout') return route.fulfill({ status: 204, headers: cors })

    const user = this.userFrom(route)
    if (user === null) return json({ message: 'JWT missing' }, 401)
    const mine = this.rows.get(user) ?? new Map<string, Row>()
    this.rows.set(user, mine)

    if (url.pathname === '/rest/v1/records' && request.method() !== 'POST') {
      let rows = [...mine.values()]
      const after = url.searchParams.get('seq')
      if (after?.startsWith('gt.')) rows = rows.filter((r) => r.seq > Number(after.slice(3)))
      if (url.searchParams.get('deleted') === 'eq.false') rows = rows.filter((r) => !r.deleted)
      rows.sort((a, b) => a.seq - b.seq)
      const limit = Number(url.searchParams.get('limit') ?? rows.length)
      const page = rows.slice(0, limit)
      const head = request.method() === 'HEAD'
      return route.fulfill({
        status: 200, contentType: 'application/json',
        headers: { ...cors, 'content-range': `0-${Math.max(0, rows.length - 1)}/${rows.length}` },
        body: head ? '' : JSON.stringify(page),
      })
    }
    if (url.pathname === '/rest/v1/rpc/push_records') {
      const { rows } = request.postDataJSON() as { rows: Omit<Row, 'seq'>[] }
      let accepted = 0
      for (const r of rows) {
        const key = `${r.kind}/${r.id}`
        const old = mine.get(key)
        const isNewer = !old || Date.parse(r.updated_at) > Date.parse(old.updated_at) || (Date.parse(r.updated_at) === Date.parse(old.updated_at) && r.device_id > old.device_id)
        if (isNewer) { mine.set(key, { ...r, seq: ++this.seq }); accepted++ }
      }
      return json(accepted)
    }
    return json({ message: `Mock has no route for ${request.method()} ${url.pathname}` }, 404)
  }
}
__W12_END__
mkdir -p "tests/integration"
cat > "tests/integration/migrationV4.test.ts" <<'__W12_END__'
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
__W12_END__
mkdir -p "tests/integration"
cat > "tests/integration/sync.test.ts" <<'__W12_END__'
import 'fake-indexeddb/auto'
import Dexie from 'dexie'
import { afterEach, describe, expect, it } from 'vitest'
import { BudgetDatabase } from '../../src/database/db'
import { LocalBudgetRepository } from '../../src/repositories/LocalBudgetRepository'
import { eraseAllData } from '../../src/services/budgetService'
import {
  connectTo, countPending, detectLocalChanges, discardLocalData, getDeviceId, planConnection, syncOnce,
} from '../../src/sync/engine'
import type { Transaction } from '../../src/types'
import { MemoryRemote } from '../support/memoryRemote'
import { NOW, tx } from '../unit/helpers'

let counter = 0
const opened: BudgetDatabase[] = []
const names: string[] = []

afterEach(async () => {
  for (const db of opened.splice(0)) await db.delete()
  for (const name of names.splice(0)) await Dexie.delete(name)
})

/** One device: its own database, and its own clock. */
function device(label: string) {
  const name = `sync-${label}-${++counter}`
  const db = new BudgetDatabase(name)
  opened.push(db)
  names.push(name)
  const repo = new LocalBudgetRepository(db)
  const clock = { t: Date.parse('2026-12-21T04:00:00.000Z') }
  const at = (minutes: number) => new Date(Date.parse('2026-12-21T04:00:00.000Z') + minutes * 60_000).toISOString()
  return { label, db, repo, clock, at }
}
type Device = ReturnType<typeof device>

const USER = 'user-1'
const account = { id: 'a1', name: 'Main', openingBalance: 100_000, createdAt: NOW }
const spend = (id: string, amount: number, over: Partial<Transaction> = {}): Transaction =>
  tx({ id, type: 'expense', amount, date: '2026-12-21', ...over })

/** Connects (as the app would) and runs a round at the given time. */
async function sync(d: Device, remote: MemoryRemote, minutes: number) {
  const plan = await planConnection(d.db, remote, USER)
  expect(plan).not.toBe('choose')
  return syncOnce(d.db, remote, d.at(minutes))
}
const amounts = async (d: Device) => (await d.repo.getTransactions()).map((t) => `${t.id}:${t.amount}`).sort()

describe('first connection', () => {
  it('sends this device\'s budget to an empty cloud, and a fresh device downloads it', async () => {
    const cloud = new MemoryRemote()
    const phone = device('phone')
    await phone.repo.saveAccount(account)
    await phone.repo.saveTransaction(spend('t1', 1_250))
    expect(await planConnection(phone.db, cloud, USER)).toBe('upload')
    const first = await syncOnce(phone.db, cloud, phone.at(1))
    expect(first.pushed).toBe(2)

    const laptop = device('laptop')
    expect(await planConnection(laptop.db, cloud, USER)).toBe('download')
    const second = await syncOnce(laptop.db, cloud, laptop.at(2))
    expect(second.applied).toBe(2)
    expect(await laptop.repo.getAccounts()).toEqual([account])
    expect(await amounts(laptop)).toEqual(['t1:1250'])
  })

  it('does not merge two separate budgets: the person has to choose', async () => {
    const cloud = new MemoryRemote()
    const a = device('a'); const b = device('b')
    await a.repo.saveAccount(account)
    await planConnection(a.db, cloud, USER)
    await syncOnce(a.db, cloud, a.at(1))
    await b.repo.saveAccount({ ...account, openingBalance: 5 })
    expect(await planConnection(b.db, cloud, USER)).toBe('choose')
    // Nothing was touched while waiting for the choice.
    expect((await b.repo.getAccounts())[0].openingBalance).toBe(5)
    expect(await countPending(b.db)).toBe(0)
  })

  it('choosing the cloud copy replaces this device\'s data with it', async () => {
    const cloud = new MemoryRemote()
    const a = device('a'); const b = device('b')
    await a.repo.saveAccount(account)
    await a.repo.saveTransaction(spend('t1', 500))
    await planConnection(a.db, cloud, USER)
    await syncOnce(a.db, cloud, a.at(1))
    await b.repo.saveAccount({ ...account, openingBalance: 5 })
    await b.repo.saveTransaction(spend('local-only', 999))
    await discardLocalData(b.db)
    await connectTo(b.db, USER)
    await syncOnce(b.db, cloud, b.at(2))
    expect(await amounts(b)).toEqual(['t1:500'])
    expect((await b.repo.getAccounts())[0].openingBalance).toBe(100_000)
    expect(cloud.rows.has('transactions/local-only')).toBe(false)
  })

  it('a different person signing in on the same device starts clean and is asked, not mixed in', async () => {
    const cloud = new MemoryRemote()
    const a = device('a')
    await a.repo.saveAccount(account)
    await planConnection(a.db, cloud, 'user-1')
    await syncOnce(a.db, cloud, a.at(1))
    const other = new MemoryRemote() // user-2's cloud is empty
    expect(await planConnection(a.db, other, 'user-2')).toBe('upload')
    const result = await syncOnce(a.db, other, a.at(2))
    expect(result.pushed).toBe(1)
    expect(other.rows.size).toBe(1)
  })
})

describe('keeping devices in step', () => {
  async function pair() {
    const cloud = new MemoryRemote()
    const phone = device('phone'); const laptop = device('laptop')
    await phone.repo.saveAccount(account)
    await phone.repo.saveTransaction(spend('t1', 1_000))
    await sync(phone, cloud, 1)
    await sync(laptop, cloud, 2)
    return { cloud, phone, laptop }
  }

  it('an edit, an addition and a deletion all arrive', async () => {
    const { cloud, phone, laptop } = await pair()
    await phone.repo.saveTransaction(spend('t1', 2_000)) // edit
    await phone.repo.saveTransaction(spend('t2', 300)) // addition
    await sync(phone, cloud, 3)
    await sync(laptop, cloud, 4)
    expect(await amounts(laptop)).toEqual(['t1:2000', 't2:300'])

    await laptop.repo.deleteTransaction('t1')
    await sync(laptop, cloud, 5)
    await sync(phone, cloud, 6)
    expect(await amounts(phone)).toEqual(['t2:300'])
    expect(cloud.rows.get('transactions/t1')!.deleted).toBe(true) // kept as a tombstone
  })

  it('a second round with nothing new changes nothing and sends nothing', async () => {
    const { cloud, phone } = await pair()
    const again = await syncOnce(phone.db, cloud, phone.at(10))
    expect(again).toEqual({ applied: 0, skipped: 0, keptLocal: 0, pushed: 0 })
  })

  it('a conflict goes to the newest edit, whichever device syncs first', async () => {
    for (const phoneFirst of [true, false]) {
      const { cloud, phone, laptop } = await pair()
      await phone.repo.saveTransaction(spend('t1', 1_111)) // edited at minute 10
      phone.clock.t = 0
      await detectLocalChanges(phone.db, await getDeviceId(phone.db), phone.at(10))
      await laptop.repo.saveTransaction(spend('t1', 2_222)) // edited later, at minute 20
      await detectLocalChanges(laptop.db, await getDeviceId(laptop.db), laptop.at(20))
      if (phoneFirst) { await sync(phone, cloud, 30); await sync(laptop, cloud, 31); await sync(phone, cloud, 32) }
      else { await sync(laptop, cloud, 30); await sync(phone, cloud, 31); await sync(laptop, cloud, 32) }
      expect(await amounts(phone)).toEqual(['t1:2222'])
      expect(await amounts(laptop)).toEqual(['t1:2222'])
    }
  })

  it('an exact tie in time gives both devices the same winner', async () => {
    const { cloud, phone, laptop } = await pair()
    await phone.repo.saveTransaction(spend('t1', 111))
    await laptop.repo.saveTransaction(spend('t1', 222))
    await detectLocalChanges(phone.db, await getDeviceId(phone.db), phone.at(10))
    await detectLocalChanges(laptop.db, await getDeviceId(laptop.db), phone.at(10)) // same minute
    await sync(phone, cloud, 30); await sync(laptop, cloud, 31); await sync(phone, cloud, 32)
    expect(await amounts(phone)).toEqual(await amounts(laptop))
  })

  it('a deletion beats an older edit, but a newer edit brings the record back', async () => {
    const { cloud, phone, laptop } = await pair()
    await phone.repo.deleteTransaction('t1')
    await detectLocalChanges(phone.db, await getDeviceId(phone.db), phone.at(10))
    await laptop.repo.saveTransaction(spend('t1', 7_000))
    await detectLocalChanges(laptop.db, await getDeviceId(laptop.db), phone.at(5)) // older than the delete
    await sync(phone, cloud, 20); await sync(laptop, cloud, 21)
    expect(await amounts(laptop)).toEqual([])

    await laptop.repo.saveTransaction(spend('t1', 8_000)) // a newer edit after the delete
    await sync(laptop, cloud, 40); await sync(phone, cloud, 41)
    expect(await amounts(phone)).toEqual(['t1:8000'])
  })

  it('days offline: every change made meanwhile is sent when the connection is back', async () => {
    const { cloud, phone, laptop } = await pair()
    cloud.offline = true
    await phone.repo.saveTransaction(spend('o1', 100))
    await expect(syncOnce(phone.db, cloud, phone.at(60))).rejects.toThrow('Failed to fetch')
    await phone.repo.saveTransaction(spend('o2', 200))
    await expect(syncOnce(phone.db, cloud, phone.at(60 * 24))).rejects.toThrow()
    expect(await countPending(phone.db)).toBeGreaterThanOrEqual(1)
    cloud.offline = false
    await sync(phone, cloud, 60 * 48)
    await sync(laptop, cloud, 60 * 48 + 1)
    expect(await amounts(laptop)).toEqual(['o1:100', 'o2:200', 't1:1000'])
    expect(await countPending(phone.db)).toBe(0)
  })

  it('restoring a backup counts as editing everything and deleting what the backup lacks', async () => {
    const { cloud, phone, laptop } = await pair()
    await phone.repo.saveTransaction(spend('t2', 50))
    await sync(phone, cloud, 3); await sync(laptop, cloud, 4)
    const backup = await phone.repo.exportBackup(phone.at(5))
    backup.data.transactions = backup.data.transactions.filter((t) => t.id === 't1') // t2 is not in it
    await phone.repo.importBackup(backup)
    await sync(phone, cloud, 6); await sync(laptop, cloud, 7)
    expect(await amounts(laptop)).toEqual(['t1:1000'])
  })

  it('erasing all data on one device erases it on the others too', async () => {
    const { cloud, phone, laptop } = await pair()
    await eraseAllData(phone.repo, phone.at(5))
    await sync(phone, cloud, 6); await sync(laptop, cloud, 7)
    expect(await laptop.repo.getAccounts()).toEqual([])
    expect(await amounts(laptop)).toEqual([])
  })

  it('handles more records than fit in one upload or download', async () => {
    const cloud = new MemoryRemote()
    const phone = device('phone'); const laptop = device('laptop')
    await phone.repo.saveAccount(account)
    await phone.db.transactions.bulkPut(Array.from({ length: 1_203 }, (_, i) => spend(`bulk-${i}`, i + 1)))
    await sync(phone, cloud, 1)
    expect(cloud.pushes).toBe(3)
    await sync(laptop, cloud, 2)
    expect(await laptop.db.transactions.count()).toBe(1_203)
  })

  it('an edit made while uploading is not lost', async () => {
    const { cloud, phone } = await pair()
    await phone.repo.saveTransaction(spend('t1', 1_500))
    cloud.beforePush = async () => { await phone.repo.saveTransaction(spend('t1', 1_600)) }
    await syncOnce(phone.db, cloud, phone.at(10))
    expect(cloud.rows.get('transactions/t1')!.data).toMatchObject({ amount: 1_500 }) // what was ready when it started
    await syncOnce(phone.db, cloud, phone.at(11))
    expect(cloud.rows.get('transactions/t1')!.data).toMatchObject({ amount: 1_600 })
  })
})

describe('data from the cloud is not trusted', () => {
  it('skips records that break the rules, keeps the good ones, and does not get stuck', async () => {
    const cloud = new MemoryRemote()
    const d = device('d')
    await d.repo.saveAccount(account)
    const bad = { ...spend('bad', 100), amount: -5 }
    const huge = { ...spend('huge', 100), amount: 10 ** 15 }
    const wrongId = spend('claims-another-id', 100)
    const base = { updatedAt: '2026-12-22T00:00:00.000Z', deviceId: 'other', deleted: false }
    cloud.inject({ ...base, kind: 'transactions', id: 'bad', data: bad })
    cloud.inject({ ...base, kind: 'transactions', id: 'huge', data: huge })
    cloud.inject({ ...base, kind: 'transactions', id: 'different', data: wrongId })
    cloud.inject({ ...base, kind: 'passwords', id: 'x', data: { secret: 1 } })
    cloud.inject({ ...base, kind: 'transactions', id: 'good', data: spend('good', 321) })
    cloud.inject({ ...base, kind: 'transactions', id: 'junk', data: 'not even an object' })
    await planConnection(d.db, cloud, USER)
    const result = await syncOnce(d.db, cloud, d.at(5))
    expect(result.skipped).toBe(5)
    expect(await amounts(d)).toEqual(['good:321'])
    // Skipped ones do not make the next round re-download forever.
    expect((await syncOnce(d.db, cloud, d.at(6))).skipped).toBe(0)
  })

  it('only the profile setting syncs, never other settings', async () => {
    const cloud = new MemoryRemote()
    const d = device('d')
    await d.db.settings.put({ key: 'device-only', value: 'x' })
    await d.db.settings.put({ key: 'profile', value: { currency: 'MYR', timezone: 'Asia/Kuala_Lumpur' } })
    await planConnection(d.db, cloud, USER)
    await syncOnce(d.db, cloud, d.at(1))
    expect([...cloud.rows.keys()]).toEqual(['settings/profile'])
  })
})
__W12_END__
mkdir -p "tests/integration"
cat > "tests/integration/syncStore.test.ts" <<'__W12_END__'
import 'fake-indexeddb/auto'
import Dexie from 'dexie'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { BudgetDatabase } from '../../src/database/db'
import { LocalBudgetRepository } from '../../src/repositories/LocalBudgetRepository'
import { createSyncStore } from '../../src/sync/syncStore'
import type { Transaction } from '../../src/types'
import { MemoryRemote } from '../support/memoryRemote'
import { NOW, tx } from '../unit/helpers'

let counter = 0
const opened: BudgetDatabase[] = []
const names: string[] = []
afterEach(async () => {
  for (const db of opened.splice(0)) await db.delete()
  for (const name of names.splice(0)) await Dexie.delete(name)
})

const account = { id: 'a1', name: 'Main', openingBalance: 100_000, createdAt: NOW }
const spend = (id: string, amount: number): Transaction => tx({ id, type: 'expense', amount, date: '2026-12-21' })

function app(cloud: MemoryRemote, opts: { online?: boolean } = {}) {
  const name = `store-${++counter}`
  const db = new BudgetDatabase(name)
  opened.push(db)
  names.push(name)
  const repo = new LocalBudgetRepository(db)
  const env = { online: opts.online ?? true, refreshed: 0, safetyCopies: 0, minutes: 0 }
  const store = createSyncStore({
    getDb: () => db,
    makeRemote: async () => cloud,
    now: () => new Date(Date.parse('2026-12-21T04:00:00.000Z') + env.minutes * 60_000),
    online: () => env.online,
    refresh: async () => { env.refreshed++ },
    saveSafetyCopy: async () => { env.safetyCopies++ },
    debounceMs: 0,
  })
  return { db, repo, env, store }
}
const transactionIds = async (a: ReturnType<typeof app>) => (await a.repo.getTransactions()).map((t) => `${t.id}:${t.amount}`).sort()

describe('the sync controller', () => {
  it('starts, uploads a new budget and reports it is up to date', async () => {
    const cloud = new MemoryRemote()
    const a = app(cloud)
    await a.repo.saveAccount(account)
    await a.repo.saveTransaction(spend('t1', 100))
    expect(a.store.getState().status).toBe('off')
    await a.store.getState().start('u1')
    expect(a.store.getState()).toMatchObject({ status: 'idle', pending: 0, error: null })
    expect(a.store.getState().lastSyncedAt).not.toBeNull()
    expect(cloud.rows.size).toBe(2)
    expect(a.env.refreshed).toBe(0) // nothing came down, so the screen is not reloaded
  })

  it('a new device downloads everything and refreshes the screen', async () => {
    const cloud = new MemoryRemote()
    const a = app(cloud); const b = app(cloud)
    await a.repo.saveAccount(account)
    await a.repo.saveTransaction(spend('t1', 100))
    await a.store.getState().start('u1')
    await b.store.getState().start('u1')
    expect(await transactionIds(b)).toEqual(['t1:100'])
    expect(b.env.refreshed).toBe(1)
  })

  it('edits made while signed out are timed when they happen, so they lose to a later edit elsewhere', async () => {
    const cloud = new MemoryRemote()
    const a = app(cloud); const b = app(cloud)
    await a.repo.saveAccount(account)
    await a.repo.saveTransaction(spend('t1', 100))
    await a.store.getState().start('u1')
    await b.store.getState().start('u1')

    a.store.getState().stop() // signed out on the phone
    a.env.minutes = 10
    await a.repo.saveTransaction(spend('t1', 111)) // edited at minute 10, signed out
    a.store.getState().noteLocalChange()
    await vi.waitFor(async () => expect((await a.db.syncMeta.get('transactions/t1'))?.dirty).toBe(1))

    b.env.minutes = 20
    await b.repo.saveTransaction(spend('t1', 222)) // edited at minute 20 on the laptop
    b.store.getState().noteLocalChange()
    await vi.waitFor(() => expect(cloud.rows.get('transactions/t1')!.data).toMatchObject({ amount: 222 }))

    a.env.minutes = 60 // phone signs in much later
    await a.store.getState().start('u1')
    expect(await transactionIds(a)).toEqual(['t1:222']) // the later edit wins, not the later sync
  })

  it('offline: changes are noticed and kept, and go up when the connection returns', async () => {
    const cloud = new MemoryRemote()
    const a = app(cloud)
    await a.repo.saveAccount(account)
    await a.store.getState().start('u1')
    a.env.online = false
    await a.repo.saveTransaction(spend('t1', 100))
    a.store.getState().noteLocalChange()
    await vi.waitFor(() => expect(a.store.getState()).toMatchObject({ status: 'offline', pending: 1 }))
    expect(cloud.rows.has('transactions/t1')).toBe(false)

    a.env.online = true
    await a.store.getState().syncNow()
    expect(a.store.getState()).toMatchObject({ status: 'idle', pending: 0 })
    expect(cloud.rows.has('transactions/t1')).toBe(true)
  })

  it('a lost connection mid-sync shows as offline, a server problem as an error, and both recover', async () => {
    const cloud = new MemoryRemote()
    const a = app(cloud)
    await a.repo.saveAccount(account)
    await a.store.getState().start('u1')

    cloud.offline = true
    await a.store.getState().syncNow()
    expect(a.store.getState()).toMatchObject({ status: 'offline', error: null })

    cloud.offline = false
    cloud.pull = async () => { throw new Error('permission denied for table records') }
    await a.store.getState().syncNow()
    expect(a.store.getState().status).toBe('error')
    expect(a.store.getState().error).toMatch(/safe on this device/)
    expect(a.store.getState().error).not.toMatch(/permission denied/) // no database details on screen

    delete (cloud as unknown as { pull?: unknown }).pull
    await a.store.getState().syncNow()
    expect(a.store.getState().status).toBe('idle')
  })

  it('does not run two rounds at once', async () => {
    const cloud = new MemoryRemote()
    const a = app(cloud)
    await a.repo.saveAccount(account)
    await a.store.getState().start('u1')
    const before = cloud.pulls
    await Promise.all([a.store.getState().syncNow(), a.store.getState().syncNow(), a.store.getState().syncNow()])
    // One running round, plus one follow-up for the requests that arrived meanwhile.
    expect(cloud.pulls - before).toBeLessThanOrEqual(2)
  })
})

describe('when this device and the cloud both already have a budget', () => {
  async function both() {
    const cloud = new MemoryRemote()
    const a = app(cloud); const b = app(cloud)
    await a.repo.saveAccount(account)
    await a.repo.saveTransaction(spend('cloud-1', 100))
    await a.store.getState().start('u1')
    await b.repo.saveAccount({ ...account, openingBalance: 5 })
    await b.repo.saveTransaction(spend('mine', 999))
    await b.store.getState().start('u1')
    return { cloud, a, b }
  }

  it('waits for the person and changes nothing', async () => {
    const { cloud, b } = await both()
    expect(b.store.getState().status).toBe('choose')
    expect(await transactionIds(b)).toEqual(['mine:999'])
    expect(cloud.rows.has('transactions/mine')).toBe(false)
    await b.repo.saveTransaction(spend('another', 1))
    b.store.getState().noteLocalChange()
    await new Promise((r) => setTimeout(r, 30))
    expect(cloud.rows.has('transactions/another')).toBe(false) // still nothing uploaded
    expect(b.store.getState().status).toBe('choose')
  })

  it('choosing the cloud copy saves a backup first, then replaces this device\'s budget', async () => {
    const { b } = await both()
    await b.store.getState().useCloudCopy()
    expect(b.env.safetyCopies).toBe(1)
    expect(await transactionIds(b)).toEqual(['cloud-1:100'])
    expect(b.store.getState().status).toBe('idle')
    expect(b.env.refreshed).toBe(1)
  })

  it('if the cloud copy cannot be downloaded, nothing here is lost and the choice stays open', async () => {
    const { cloud, b } = await both()
    cloud.offline = true
    await b.store.getState().useCloudCopy()
    expect(b.store.getState().status).toBe('choose')
    expect(b.store.getState().error).toMatch(/No connection/)
    expect(await transactionIds(b)).toEqual(['mine:999'])
  })

  it('if the connection drops during the download, the next round finishes it', async () => {
    const { cloud, b } = await both()
    const realPull = cloud.pull.bind(cloud)
    cloud.pull = async () => { throw new TypeError('Failed to fetch') }
    await b.store.getState().useCloudCopy()
    expect(b.env.safetyCopies).toBe(1)
    expect(b.store.getState().status).toBe('offline')
    cloud.pull = realPull
    await b.store.getState().syncNow()
    expect(b.store.getState().status).toBe('idle')
    expect(await transactionIds(b)).toEqual(['cloud-1:100'])
  })
})
__W12_END__
mkdir -p "tests/support"
cat > "tests/support/memoryRemote.ts" <<'__W12_END__'
import { compareEdits } from '../../src/sync/engine'
import type { PushRow, RemoteRow, RemoteStore } from '../../src/sync/remote'

/**
 * A stand-in cloud that follows the same rules as supabase/migrations/0001_pocket_sync.sql
 * (which is tested separately in real Postgres): a record is kept only if it is newer than the
 * stored copy, every accepted change gets a higher `seq`, and deletions stay as tombstones.
 */
export class MemoryRemote implements RemoteStore {
  rows = new Map<string, RemoteRow>()
  private seq = 0
  /** Set to make the next calls throw, like a lost connection. */
  offline = false
  /** Runs just before an upload is accepted, to simulate something changing meanwhile. */
  beforePush: (() => Promise<void>) | null = null
  pushes = 0
  pulls = 0

  private guard() {
    if (this.offline) throw new TypeError('Failed to fetch')
  }

  async countLive() {
    this.guard()
    return [...this.rows.values()].filter((r) => !r.deleted).length
  }

  async pull(afterSeq: number, limit: number) {
    this.guard()
    this.pulls++
    return [...this.rows.values()]
      .filter((r) => r.seq > afterSeq)
      .sort((a, b) => a.seq - b.seq)
      .slice(0, limit)
      .map((r) => ({ ...r }))
  }

  async push(rows: PushRow[]) {
    this.guard()
    if (this.beforePush) {
      const hook = this.beforePush
      this.beforePush = null
      await hook()
    }
    if (rows.length > 500) throw new Error('Send at most 500 records')
    this.pushes++
    for (const row of rows) {
      const key = `${row.kind}/${row.id}`
      const existing = this.rows.get(key)
      if (existing && compareEdits(row.updatedAt, row.deviceId, existing.updatedAt, existing.deviceId) <= 0) continue
      this.rows.set(key, { ...row, data: structuredClone(row.data), seq: ++this.seq })
    }
  }

  /** Put a row in directly, as if another device or a tampered client had. */
  inject(row: Omit<RemoteRow, 'seq'>) {
    this.rows.set(`${row.kind}/${row.id}`, { ...row, seq: ++this.seq })
  }
}
__W12_END__
touch docs/financial-rules.md
cat >> docs/financial-rules.md <<'__W12R_END__'

## Cloud sync

- The device is the source of truth. The cloud is a synchronised copy of the same records, and the app works fully without it.
- Edits are noticed by comparing a fingerprint of each record with the one saved at the last sync, after every change. The edit time recorded is the time of the edit, even when the device is offline for days.
- Deleting a record leaves a marker (tombstone) so the deletion reaches other devices. Markers are kept.
- Two devices editing the same record: the newest edit wins. An exact tie goes to the higher device id, so every device reaches the same answer. A newer edit after a deletion brings the record back.
- Two separate budgets (this device and the cloud both already have one) are never merged. The person chooses; choosing the cloud copy downloads a backup of this device first, and nothing is changed before then.
- Only these records sync: accounts, transactions, bills, repeating bills, holds, budgets, pay cycles, goals, goal contributions and the profile. Device-only settings never do.
- Records from the cloud are checked with the same rules as anything typed in (limits, valid dates, positive amounts). One that fails is skipped and counted, never stored.
- The balance and the daily allowance are always calculated from the records, never synced, so devices cannot disagree about them.
- Erase and restore, while signed in, are edits of every record: they reach the cloud and the other devices.
__W12R_END__

echo
echo "Done. Now:"
echo "  npx tsc -b && npm test          (no cloud needed: the sync engine is tested against a stand-in cloud)"
echo "  npm run e2e                     (includes two simulated devices syncing through a pretend Supabase)"
echo "Then try it for real with two browsers (or a browser and your phone) once docs/cloud-setup.md is done."