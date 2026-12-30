#!/bin/bash
# Week 11: optional cloud accounts with Supabase (sign up, sign in, sign out, password reset),
# the cloud database file with its security rules, and tests. Sync itself comes in Week 12.
# Run from the project root: bash apply-week11.sh
# vite.config.ts is replaced; your old copy is kept as vite.config.ts.before-week11.
set -e
test -f package.json || { echo "Run this from the budget-app folder (no package.json here)."; exit 1; }
if [ -f vite.config.ts ] && [ ! -f vite.config.ts.before-week11 ]; then cp vite.config.ts vite.config.ts.before-week11; fi

echo "Installing packages..."
npm i @supabase/supabase-js
npm i -D @electric-sql/pglite

mkdir -p "."
cat > ".env.example" <<'__W11_END__'
# Copy this file to .env.local and fill it in. .env.local is never committed.
# Leave both empty to use Pocket without cloud sync.
VITE_SUPABASE_URL=
VITE_SUPABASE_ANON_KEY=
__W11_END__
mkdir -p "docs"
cat > "docs/cloud-setup.md" <<'__W11_END__'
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
__W11_END__
mkdir -p "docs"
cat > "docs/security-review.md" <<'__W11_END__'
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
__W11_END__
mkdir -p "src/cloud"
cat > "src/cloud/auth.ts" <<'__W11_END__'
/** The few things Pocket needs from a sign-in service. Tests use a stand-in; the app uses Supabase. */
export interface CloudUser {
  id: string
  email: string
}

export type AuthEvent = 'signed-in' | 'signed-out' | 'password-recovery'

export interface CloudAuth {
  getUser(): Promise<CloudUser | null>
  /** Calls back whenever the person signs in or out, or opens a password reset link. Returns an unsubscribe. */
  onChange(listener: (event: AuthEvent, user: CloudUser | null) => void): () => void
  /** `needsConfirmation` is true when an email must be opened before the account works. */
  signUp(email: string, password: string): Promise<{ needsConfirmation: boolean }>
  signIn(email: string, password: string): Promise<void>
  signOut(): Promise<void>
  sendPasswordReset(email: string): Promise<void>
  setNewPassword(password: string): Promise<void>
}

export const MIN_PASSWORD_LENGTH = 8

const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/

/** Checks what can be checked before asking the server. Returns a message, or null when fine. */
export function validateCredentials(email: string, password?: string): string | null {
  if (!EMAIL.test(email.trim())) return 'Enter a valid email address, for example sam@example.com.'
  if (password !== undefined && password.length < MIN_PASSWORD_LENGTH) {
    return `Use a password of at least ${MIN_PASSWORD_LENGTH} characters.`
  }
  return null
}

/**
 * Turns a sign-in service error into something a person can act on. It never says whether an email
 * has an account, because that would let anyone check who uses the app.
 */
export function describeAuthError(error: unknown): string {
  const text = String((error as { message?: unknown })?.message ?? error ?? '').toLowerCase()
  if (text.includes('invalid login') || text.includes('invalid credentials')) {
    return 'That email and password do not match. Check them and try again, or reset your password.'
  }
  if (text.includes('email not confirmed')) return 'Open the confirmation email we sent first, then sign in.'
  if (text.includes('rate limit') || text.includes('too many') || text.includes('over_email_send_rate_limit')) {
    return 'Too many attempts. Wait a few minutes and try again.'
  }
  if (text.includes('same password') || text.includes('different from the old')) {
    return 'Choose a password you have not used for this account before.'
  }
  if (text.includes('password') && (text.includes('weak') || text.includes('at least') || text.includes('short'))) {
    return 'That password is too weak. Use a longer one with a mix of letters and numbers.'
  }
  if (text.includes('failed to fetch') || text.includes('network') || text.includes('load failed')) {
    return 'Could not reach the cloud service. Check your connection and try again.'
  }
  if (text.includes('session') && text.includes('missing')) {
    return 'Your sign-in expired. Open the reset link from your email again.'
  }
  return 'Something went wrong with sign-in. Try again in a moment.'
}
__W11_END__
mkdir -p "src/cloud"
cat > "src/cloud/authStore.ts" <<'__W11_END__'
import { create } from 'zustand'
import { describeAuthError, validateCredentials, type CloudAuth, type CloudUser } from './auth'
import { isCloudConfigured } from './config'

export interface AuthStore {
  /** False when the build has no Supabase address: the cloud card then explains how to set it up. */
  configured: boolean
  status: 'loading' | 'signed-out' | 'signed-in'
  user: CloudUser | null
  /** True after opening a reset link, until a new password is saved. */
  recovering: boolean
  busy: boolean
  error: string | null
  notice: string | null
  init: (auth?: CloudAuth) => Promise<void>
  signUp: (email: string, password: string) => Promise<void>
  signIn: (email: string, password: string) => Promise<void>
  signOut: () => Promise<void>
  sendPasswordReset: (email: string) => Promise<void>
  setNewPassword: (password: string) => Promise<void>
  dismissMessages: () => void
}

async function supabaseAuth(): Promise<CloudAuth> {
  const [{ getSupabase }, { SupabaseAuth }] = await Promise.all([import('./client'), import('./supabaseAuth')])
  return new SupabaseAuth(await getSupabase())
}

/** `auth` can be swapped for a stand-in in tests. */
export function createAuthStore(makeAuth: () => Promise<CloudAuth> = supabaseAuth, configured = isCloudConfigured) {
  let auth: CloudAuth | null = null
  let unsubscribe: (() => void) | null = null

  return create<AuthStore>()((set, get) => {
    /** Runs one action with the busy flag and friendly errors. Returns whether it worked. */
    async function attempt(action: (auth: CloudAuth) => Promise<void>): Promise<boolean> {
      if (auth === null) {
        set({ error: 'Cloud sync is not set up.' })
        return false
      }
      set({ busy: true, error: null, notice: null })
      try {
        await action(auth)
        return true
      } catch (e) {
        set({ error: describeAuthError(e) })
        return false
      } finally {
        set({ busy: false })
      }
    }

    return {
      configured: configured(),
      status: 'loading',
      user: null,
      recovering: false,
      busy: false,
      error: null,
      notice: null,

      init: async (override) => {
        if (override === undefined && !get().configured) {
          set({ status: 'signed-out' })
          return
        }
        try {
          auth = override ?? (await makeAuth())
        } catch {
          set({ configured: false, status: 'signed-out' })
          return
        }
        set({ configured: true })
        unsubscribe?.()
        unsubscribe = auth.onChange((event, user) => {
          if (event === 'password-recovery') set({ recovering: true, user, status: user ? 'signed-in' : 'signed-out' })
          else set({ user, status: user ? 'signed-in' : 'signed-out', ...(user ? {} : { recovering: false }) })
        })
        try {
          const user = await auth.getUser()
          set((s) => ({ user: s.user ?? user, status: (s.user ?? user) ? 'signed-in' : 'signed-out' }))
        } catch {
          set({ status: 'signed-out' })
        }
      },

      signUp: async (email, password) => {
        const problem = validateCredentials(email, password)
        if (problem !== null) return set({ error: problem, notice: null })
        await attempt(async (a) => {
          const { needsConfirmation } = await a.signUp(email, password)
          set({
            notice: needsConfirmation
              ? 'Check your email and open the confirmation link in this same browser, then sign in.'
              : 'Account created.',
          })
        })
      },

      signIn: async (email, password) => {
        const problem = validateCredentials(email)
        if (problem !== null) return set({ error: problem, notice: null })
        if (password === '') return set({ error: 'Enter your password.', notice: null })
        await attempt((a) => a.signIn(email, password))
      },

      signOut: async () => {
        await attempt(async (a) => {
          await a.signOut()
          set({ user: null, status: 'signed-out', recovering: false })
        })
      },

      sendPasswordReset: async (email) => {
        const problem = validateCredentials(email)
        if (problem !== null) return set({ error: problem, notice: null })
        // Same message whether or not the email has an account, so this cannot be used to find out.
        await attempt(async (a) => {
          await a.sendPasswordReset(email)
          set({ notice: 'If that email has an account, a reset link is on its way. Open it in this same browser.' })
        })
      },

      setNewPassword: async (password) => {
        const problem = validateCredentials('x@x.xx', password)
        if (problem !== null) return set({ error: problem, notice: null })
        const ok = await attempt((a) => a.setNewPassword(password))
        if (ok) set({ recovering: false, notice: 'Password changed. You are signed in.' })
      },

      dismissMessages: () => set({ error: null, notice: null }),
    }
  })
}

/** The one store the app uses. */
export const useAuthStore = createAuthStore()
__W11_END__
mkdir -p "src/cloud"
cat > "src/cloud/client.ts" <<'__W11_END__'
import type { SupabaseClient } from '@supabase/supabase-js'
import { isCloudConfigured, SUPABASE_ANON_KEY, SUPABASE_URL } from './config'

let client: Promise<SupabaseClient> | null = null

/**
 * Loads the Supabase library only when cloud sync is configured and needed, so people who never
 * turn it on never download it. One shared client, because two would fight over the sign-in.
 */
export function getSupabase(): Promise<SupabaseClient> {
  if (!isCloudConfigured()) return Promise.reject(new Error('Cloud sync is not set up.'))
  client ??= import('@supabase/supabase-js').then(({ createClient }) =>
    createClient(SUPABASE_URL, SUPABASE_ANON_KEY, {
      auth: {
        // PKCE: email links come back with ?code=... which suits an app that uses #/ addresses.
        flowType: 'pkce',
        persistSession: true,
        autoRefreshToken: true,
        detectSessionInUrl: true,
      },
    }),
  )
  return client
}
__W11_END__
mkdir -p "src/cloud"
cat > "src/cloud/config.ts" <<'__W11_END__'
/** Cloud sync is optional: without both values Pocket works exactly as before, on this device. */
export const SUPABASE_URL = (import.meta.env.VITE_SUPABASE_URL ?? '').trim()
export const SUPABASE_ANON_KEY = (import.meta.env.VITE_SUPABASE_ANON_KEY ?? '').trim()

export function isCloudConfigured(url = SUPABASE_URL, key = SUPABASE_ANON_KEY): boolean {
  if (url === '' || key === '') return false
  try {
    return new URL(url).protocol === 'https:'
  } catch {
    return false
  }
}
__W11_END__
mkdir -p "src/cloud"
cat > "src/cloud/csp.ts" <<'__W11_END__'
/**
 * The Content Security Policy for the built app. It lives here, as plain code, so a test can check
 * it. `supabaseUrl` is added to `connect-src` (the only place the app may talk to) when cloud sync
 * is configured, and nothing else about the policy changes.
 */
export function buildContentSecurityPolicy(supabaseUrl = ''): string {
  const connect = ["'self'"]
  const origin = cloudOrigin(supabaseUrl)
  if (origin !== null) connect.push(origin)
  return [
    "default-src 'self'",
    "script-src 'self'",
    "style-src 'self' 'unsafe-inline'", // charts and React set inline style attributes
    "img-src 'self' data:",
    "font-src 'self'",
    `connect-src ${connect.join(' ')}`,
    "manifest-src 'self'",
    "worker-src 'self'",
    "object-src 'none'",
    "base-uri 'self'",
    "form-action 'self'",
  ].join('; ')
}

/** Just `https://abc.supabase.co`, with no path. Anything that is not https gives null. */
export function cloudOrigin(url: string): string | null {
  try {
    const parsed = new URL(url.trim())
    return parsed.protocol === 'https:' ? parsed.origin : null
  } catch {
    return null
  }
}
__W11_END__
mkdir -p "src/cloud"
cat > "src/cloud/supabaseAuth.ts" <<'__W11_END__'
import type { SupabaseClient, User } from '@supabase/supabase-js'
import type { AuthEvent, CloudAuth, CloudUser } from './auth'

const toUser = (user: User | null | undefined): CloudUser | null =>
  user?.id && user.email ? { id: user.id, email: user.email } : null

/** Where email links (confirm, reset) bring the person back to: this app's own address. */
const returnAddress = () => `${window.location.origin}${window.location.pathname}`

export class SupabaseAuth implements CloudAuth {
  private readonly client: SupabaseClient

  constructor(client: SupabaseClient) {
    this.client = client
  }

  async getUser() {
    const { data } = await this.client.auth.getSession()
    return toUser(data.session?.user)
  }

  onChange(listener: (event: AuthEvent, user: CloudUser | null) => void) {
    const { data } = this.client.auth.onAuthStateChange((event, session) => {
      const user = toUser(session?.user)
      if (event === 'PASSWORD_RECOVERY') listener('password-recovery', user)
      else if (event === 'SIGNED_OUT') listener('signed-out', null)
      else if (event === 'SIGNED_IN' || event === 'INITIAL_SESSION') listener(user ? 'signed-in' : 'signed-out', user)
    })
    return () => data.subscription.unsubscribe()
  }

  async signUp(email: string, password: string) {
    const { data, error } = await this.client.auth.signUp({
      email: email.trim(),
      password,
      options: { emailRedirectTo: returnAddress() },
    })
    if (error) throw error
    return { needsConfirmation: data.session === null }
  }

  async signIn(email: string, password: string) {
    const { error } = await this.client.auth.signInWithPassword({ email: email.trim(), password })
    if (error) throw error
  }

  async signOut() {
    // 'local' signs out this device only. Other devices stay signed in.
    const { error } = await this.client.auth.signOut({ scope: 'local' })
    if (error) throw error
  }

  async sendPasswordReset(email: string) {
    const { error } = await this.client.auth.resetPasswordForEmail(email.trim(), { redirectTo: returnAddress() })
    if (error) throw error
  }

  async setNewPassword(password: string) {
    const { error } = await this.client.auth.updateUser({ password })
    if (error) throw error
  }
}
__W11_END__
mkdir -p "src/components/layout"
cat > "src/components/layout/StatusBanners.tsx" <<'__W11_END__'
import { Link } from 'react-router'
import { useAuthStore } from '../../cloud/authStore'
import { useOnlineStatus } from '../../pwa/deviceStatus'
import { usePwaStore } from '../../pwa/pwaStore'

/** Offline and new-version notices. They say what is true. */
export function StatusBanners() {
  const online = useOnlineStatus()
  const updateReady = usePwaStore((s) => s.updateReady)
  const applyUpdate = usePwaStore((s) => s.applyUpdate)

  const recovering = useAuthStore((s) => s.recovering)

  if (online && !updateReady && !recovering) return null
  return (
    <div className="space-y-2 pb-4">
      {!online && (
        <p role="status" className="rounded-2xl bg-ink/5 px-4 py-3 text-sm">
          You are offline. The app still works, and anything you add is saved on this device.
        </p>
      )}
      {recovering && (
        <p role="status" className="rounded-2xl bg-lime px-4 py-3 text-sm font-medium">
          You opened a password reset link.{' '}
          <Link to="/settings" className="underline underline-offset-4">
            Choose a new password
          </Link>
        </p>
      )}
      {updateReady && (
        <div role="status" className="flex items-center justify-between gap-3 rounded-2xl bg-lime px-4 py-3 text-sm font-medium">
          <span>A new version is ready. Your data is already saved.</span>
          <button type="button" onClick={applyUpdate} className="shrink-0 rounded-full bg-ink px-4 py-2 text-paper">
            Reload
          </button>
        </div>
      )}
    </div>
  )
}
__W11_END__
mkdir -p "src/features/settings"
cat > "src/features/settings/CloudCard.tsx" <<'__W11_END__'
import { useState, type FormEvent } from 'react'
import { Card, ErrorNote, Field, inputClass } from '../../components/shared/ui'
import { MIN_PASSWORD_LENGTH } from '../../cloud/auth'
import { useAuthStore } from '../../cloud/authStore'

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
        <p className="text-sm text-ink/60">Your data is still only on this device until syncing is switched on.</p>
        {messages}
        <button
          type="button"
          disabled={busy}
          onClick={() => void actions.signOut()}
          className="rounded-full border border-ink/20 px-5 py-3 font-medium disabled:opacity-60"
        >
          Sign out
        </button>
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
__W11_END__
mkdir -p "src/features/settings"
cat > "src/features/settings/SettingsPage.tsx" <<'__W11_END__'
import { useState } from 'react'
import { Link } from 'react-router'
import { CloudCard } from './CloudCard'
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
__W11_END__
mkdir -p "src"
cat > "src/main.tsx" <<'__W11_END__'
import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import '@fontsource-variable/dm-sans'
import './index.css'
import App from './app/App'
import { useAuthStore } from './cloud/authStore'
import { initPwa } from './pwa/register'

initPwa()
void useAuthStore.getState().init()

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <App />
  </StrictMode>,
)
__W11_END__
mkdir -p "src"
cat > "src/vite-env.d.ts" <<'__W11_END__'
/// <reference types="vite/client" />

interface ImportMetaEnv {
  /** Your Supabase project address, from Project Settings > API. Optional: without it Pocket stays local only. */
  readonly VITE_SUPABASE_URL?: string
  /** The public "anon" key from the same page. Never put the service_role key in the app. */
  readonly VITE_SUPABASE_ANON_KEY?: string
}
__W11_END__
mkdir -p "supabase/migrations"
cat > "supabase/migrations/0001_pocket_sync.sql" <<'__W11_END__'
-- Pocket cloud sync: one table of records, protected by Row Level Security.
-- Paste this whole file into Supabase > SQL Editor > New query, then press Run. Safe to run once.
--
-- Why one generic table instead of one table per kind of record:
--   * Pocket keeps its data in IndexedDB first. The cloud is a synchronised copy, so it only has
--     to store each record, say who changed it last, and remember deletions.
--   * Adding a field to a transaction later needs no cloud migration.
--   * It is much smaller, so there is less that can be wrong. Analytics tables for Python can be
--     built later with views over the `data` column.

create table public.records (
  user_id    uuid        not null references auth.users (id) on delete cascade,
  kind       text        not null check (kind in (
                'accounts', 'transactions', 'commitments', 'wishlistHolds', 'budgets',
                'payCycles', 'savingsGoals', 'savingsContributions', 'recurringCommitments', 'settings')),
  id         text        not null check (char_length(id) between 1 and 100),
  data       jsonb       not null default '{}'::jsonb check (pg_column_size(data) <= 20000),
  -- When the person last changed it, on their device. The newest edit wins a conflict.
  updated_at timestamptz not null,
  -- Which device made that edit. Breaks the tie if two edits have exactly the same time.
  device_id  text        not null check (char_length(device_id) between 1 and 64),
  -- A deleted record stays as a "tombstone" so the deletion reaches the other devices.
  deleted    boolean     not null default false,
  -- Ever increasing number given by the server, so a device can ask "what changed since #N?".
  seq        bigint      not null,
  primary key (user_id, kind, id)
);

create sequence public.records_seq;

create function public.records_set_seq() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.seq := nextval('public.records_seq');
  return new;
end $$;

create trigger records_set_seq
  before insert or update on public.records
  for each row execute function public.records_set_seq();

create index records_user_seq on public.records (user_id, seq);

-- Row Level Security: a signed-in person can read only their own rows, and nobody can write
-- directly. Writes go through push_records() below, which enforces the rules.
alter table public.records enable row level security;

create policy "read own records" on public.records
  for select to authenticated
  using (user_id = (select auth.uid()));

revoke all on public.records from anon, authenticated;
grant select on public.records to authenticated;

-- The only way to write. Takes a JSON array of records and returns how many were accepted.
-- A record is accepted only if it is newer than the copy already stored (last edit wins), so a
-- device that was offline for a week cannot overwrite someone else's later change.
create function public.push_records(rows jsonb) returns integer
language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := auth.uid();
  accepted integer;
begin
  if uid is null then
    raise exception 'Not signed in' using errcode = '28000';
  end if;
  if jsonb_typeof(rows) <> 'array' or jsonb_array_length(rows) > 500 then
    raise exception 'Send an array of at most 500 records' using errcode = '22023';
  end if;

  with incoming as (
    select r.kind, r.id, r.data, r.device_id, r.deleted,
           -- A device with a wrong clock cannot win every future conflict by dating edits ahead.
           least(r.updated_at, now()) as updated_at
    from jsonb_to_recordset(rows) as r (kind text, id text, data jsonb, updated_at timestamptz,
                                        device_id text, deleted boolean)
  ), written as (
    insert into public.records as t (user_id, kind, id, data, updated_at, device_id, deleted)
    select uid, kind, id, coalesce(data, '{}'::jsonb), updated_at, device_id, coalesce(deleted, false)
    from incoming
    on conflict (user_id, kind, id) do update
      set data = excluded.data, updated_at = excluded.updated_at,
          device_id = excluded.device_id, deleted = excluded.deleted
      where (excluded.updated_at, excluded.device_id) > (t.updated_at, t.device_id)
    returning 1
  )
  select count(*) into accepted from written;
  return accepted;
end $$;

revoke all on function public.push_records(jsonb) from public, anon;
grant execute on function public.push_records(jsonb) to authenticated;
__W11_END__
mkdir -p "tests/component"
cat > "tests/component/cloudCard.test.tsx" <<'__W11_END__'
// @vitest-environment jsdom
import { waitFor } from '@testing-library/react'
import { beforeEach, describe, expect, it } from 'vitest'
import { useAuthStore } from '../../src/cloud/authStore'
import { FakeAuth } from '../support/fakeAuth'
import { finishSetup, openApp, screen, useCleanApp } from './harness'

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
__W11_END__
mkdir -p "tests/sql"
cat > "tests/sql/sync.sql.test.ts" <<'__W11_END__'
import { PGlite } from '@electric-sql/pglite'
import migration from '../../supabase/migrations/0001_pocket_sync.sql?raw'
import { afterAll, beforeAll, describe, expect, it } from 'vitest'

/**
 * Runs the real migration in a real Postgres (PGlite) with a stand-in for Supabase's `auth`
 * schema, then checks the rules that matter: people only see their own rows, nobody writes
 * directly, and the newest edit wins.
 */
const ALICE = '11111111-1111-1111-1111-111111111111'
const BOB = '22222222-2222-2222-2222-222222222222'

let db: PGlite

async function as(user: string | null, sql: string, params: unknown[] = []) {
  await db.exec(`set role ${user === null ? 'anon' : 'authenticated'}`)
  await db.exec(`select set_config('request.jwt.claim.sub', '${user ?? ''}', false)`)
  try {
    return await db.query(sql, params)
  } finally {
    await db.exec('reset role')
  }
}

const row = (over: Record<string, unknown> = {}) => ({
  kind: 'transactions', id: 't1', data: { amount: 100 }, updated_at: '2026-12-21T04:00:00Z', device_id: 'phone', deleted: false, ...over,
})
const push = (user: string | null, rows: unknown[]) => as(user, 'select public.push_records($1::jsonb) as n', [JSON.stringify(rows)])
const mine = (user: string) => as(user, 'select kind, id, data, updated_at, device_id, deleted, seq from public.records order by seq')

beforeAll(async () => {
  db = new PGlite()
  await db.exec(`
    create role anon nologin; create role authenticated nologin;
    create schema auth;
    create table auth.users (id uuid primary key);
    create function auth.uid() returns uuid language sql stable as
      $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
    grant usage on schema auth to anon, authenticated;
    grant execute on function auth.uid() to anon, authenticated;
    grant usage on schema public to anon, authenticated;
    insert into auth.users values ('${ALICE}'), ('${BOB}');
  `)
  await db.exec(migration)
})
afterAll(async () => { await db.close() })

describe('push_records', () => {
  it('stores a record and returns how many were accepted', async () => {
    const r = await push(ALICE, [row(), row({ id: 't2' })])
    expect(r.rows[0]).toEqual({ n: 2 })
    expect((await mine(ALICE)).rows).toHaveLength(2)
  })

  it('the newest edit wins, whatever order they arrive in', async () => {
    await push(ALICE, [row({ id: 'c1', data: { v: 'new' }, updated_at: '2026-12-22T00:00:00Z' })])
    const late = await push(ALICE, [row({ id: 'c1', data: { v: 'old' }, updated_at: '2026-12-21T00:00:00Z', device_id: 'laptop' })])
    expect(late.rows[0]).toEqual({ n: 0 }) // an older edit arriving late is refused
    const rows = (await mine(ALICE)).rows as { id: string; data: { v: string } }[]
    expect(rows.find((r) => r.id === 'c1')!.data.v).toBe('new')
  })

  it('an exact tie goes to the higher device id, the same on every device', async () => {
    await push(ALICE, [row({ id: 'tie', data: { v: 'a' }, device_id: 'aaa' })])
    const second = await push(ALICE, [row({ id: 'tie', data: { v: 'z' }, device_id: 'zzz' })])
    expect(second.rows[0]).toEqual({ n: 1 })
    const third = await push(ALICE, [row({ id: 'tie', data: { v: 'a-again' }, device_id: 'aaa' })])
    expect(third.rows[0]).toEqual({ n: 0 })
  })

  it('keeps deletions as tombstones that can be undone by a newer edit', async () => {
    await push(ALICE, [row({ id: 'd1' })])
    await push(ALICE, [row({ id: 'd1', data: {}, deleted: true, updated_at: '2026-12-22T01:00:00Z' })])
    let d1 = ((await mine(ALICE)).rows as { id: string; deleted: boolean }[]).find((r) => r.id === 'd1')!
    expect(d1.deleted).toBe(true)
    await push(ALICE, [row({ id: 'd1', updated_at: '2026-12-23T01:00:00Z' })])
    d1 = ((await mine(ALICE)).rows as { id: string; deleted: boolean }[]).find((r) => r.id === 'd1')!
    expect(d1.deleted).toBe(false)
  })

  it('gives every accepted change a higher seq, so devices can ask what is new', async () => {
    await push(ALICE, [row({ id: 's1' })])
    const first = ((await mine(ALICE)).rows as { id: string; seq: number }[]).find((r) => r.id === 's1')!.seq
    await push(ALICE, [row({ id: 's1', updated_at: '2026-12-30T00:00:00Z' })])
    const second = ((await mine(ALICE)).rows as { id: string; seq: number }[]).find((r) => r.id === 's1')!.seq
    expect(Number(second)).toBeGreaterThan(Number(first))
  })

  it('cannot date an edit in the future to win every later conflict', async () => {
    await push(ALICE, [row({ id: 'future', updated_at: '2999-01-01T00:00:00Z' })])
    const stored = ((await mine(ALICE)).rows as { id: string; updated_at: string }[]).find((r) => r.id === 'future')!
    expect(new Date(stored.updated_at).getTime()).toBeLessThan(Date.now() + 60_000)
  })
})

describe('who can see and do what', () => {
  it('a person sees only their own records', async () => {
    await push(BOB, [row({ id: 'bob-only' })])
    expect(((await mine(BOB)).rows as { id: string }[]).map((r) => r.id)).toEqual(['bob-only'])
    expect(((await mine(ALICE)).rows as { id: string }[]).some((r) => r.id === 'bob-only')).toBe(false)
  })

  it('a person cannot write the table directly, or change someone else\'s rows', async () => {
    await expect(as(ALICE, `insert into public.records (user_id, kind, id, updated_at, device_id) values ('${ALICE}', 'budgets', 'x', now(), 'd')`)).rejects.toThrow()
    await expect(as(ALICE, `update public.records set data = '{"hacked":true}'`)).rejects.toThrow()
    await expect(as(ALICE, 'delete from public.records')).rejects.toThrow()
  })

  it('signed-out visitors can neither read nor push', async () => {
    await expect(as(null, 'select * from public.records')).rejects.toThrow()
    await expect(push(null, [row()])).rejects.toThrow()
  })

  it('refuses unknown kinds, giant records and huge batches', async () => {
    await expect(push(ALICE, [row({ kind: 'passwords' })])).rejects.toThrow()
    await expect(push(ALICE, [row({ id: 'big', data: { text: 'x'.repeat(25_000) } })])).rejects.toThrow()
    await expect(push(ALICE, Array.from({ length: 501 }, (_, i) => row({ id: `b${i}` })))).rejects.toThrow(/at most 500/)
  })
})
__W11_END__
mkdir -p "tests/support"
cat > "tests/support/fakeAuth.ts" <<'__W11_END__'
import type { AuthEvent, CloudAuth, CloudUser } from '../../src/cloud/auth'

/** A stand-in sign-in service. Accounts live in memory; `fail` makes the next call throw. */
export class FakeAuth implements CloudAuth {
  user: CloudUser | null = null
  accounts = new Map<string, string>()
  confirmationRequired = false
  fail: string | null = null
  resets: string[] = []
  private listeners = new Set<(event: AuthEvent, user: CloudUser | null) => void>()

  private check() {
    if (this.fail !== null) {
      const message = this.fail
      this.fail = null
      throw new Error(message)
    }
  }
  private emit(event: AuthEvent) {
    for (const l of this.listeners) l(event, this.user)
  }

  async getUser() { return this.user }
  onChange(listener: (event: AuthEvent, user: CloudUser | null) => void) {
    this.listeners.add(listener)
    return () => void this.listeners.delete(listener)
  }
  async signUp(email: string, password: string) {
    this.check()
    this.accounts.set(email, password)
    if (this.confirmationRequired) return { needsConfirmation: true }
    this.user = { id: `u-${email}`, email }
    this.emit('signed-in')
    return { needsConfirmation: false }
  }
  async signIn(email: string, password: string) {
    this.check()
    if (this.accounts.get(email) !== password) throw new Error('Invalid login credentials')
    this.user = { id: `u-${email}`, email }
    this.emit('signed-in')
  }
  async signOut() {
    this.check()
    this.user = null
    this.emit('signed-out')
  }
  async sendPasswordReset(email: string) { this.check(); this.resets.push(email) }
  async setNewPassword(password: string) {
    this.check()
    if (this.user === null) throw new Error('Auth session missing')
    this.accounts.set(this.user.email, password)
  }
  /** What happens when the person opens the reset link from their email. */
  openResetLink(email: string) {
    this.user = { id: `u-${email}`, email }
    this.emit('password-recovery')
  }
}
__W11_END__
mkdir -p "tests/unit"
cat > "tests/unit/cloudAuth.test.ts" <<'__W11_END__'
import { describe, expect, it } from 'vitest'
import { describeAuthError, validateCredentials } from '../../src/cloud/auth'
import { createAuthStore } from '../../src/cloud/authStore'
import { buildContentSecurityPolicy, cloudOrigin } from '../../src/cloud/csp'
import { isCloudConfigured } from '../../src/cloud/config'
import { FakeAuth } from '../support/fakeAuth'

async function store(auth = new FakeAuth()) {
  const s = createAuthStore(async () => auth, () => true)
  await s.getState().init()
  return { s, auth }
}

describe('checking what was typed', () => {
  it('accepts normal emails and rejects typos', () => {
    expect(validateCredentials('sam@example.com')).toBeNull()
    expect(validateCredentials(' sam@example.com ')).toBeNull()
    for (const bad of ['', 'sam', 'sam@', 'sam@example', 'sam @example.com']) expect(validateCredentials(bad)).toMatch(/valid email/)
  })
  it('wants a password of at least 8 characters when one is being chosen', () => {
    expect(validateCredentials('sam@example.com', '1234567')).toMatch(/at least 8/)
    expect(validateCredentials('sam@example.com', '12345678')).toBeNull()
  })
})

describe('error messages', () => {
  it('say what to do and never reveal whether an email has an account', () => {
    expect(describeAuthError(new Error('Invalid login credentials'))).toMatch(/do not match/)
    expect(describeAuthError(new Error('Email not confirmed'))).toMatch(/confirmation email/)
    expect(describeAuthError(new Error('Failed to fetch'))).toMatch(/connection/)
    expect(describeAuthError(new Error('email rate limit exceeded'))).toMatch(/Too many/)
    expect(describeAuthError(new Error('something odd'))).toMatch(/Something went wrong/)
    for (const e of ['Invalid login credentials', 'User not found', 'User already registered']) {
      expect(describeAuthError(new Error(e)).toLowerCase()).not.toMatch(/no account|already registered|not found|exists/)
    }
  })
})

describe('the sign-in store', () => {
  it('starts signed out and can create an account, sign out and sign in again', async () => {
    const { s } = await store()
    expect(s.getState().status).toBe('signed-out')
    await s.getState().signUp('sam@example.com', 'correct horse')
    expect(s.getState()).toMatchObject({ status: 'signed-in', error: null })
    expect(s.getState().user?.email).toBe('sam@example.com')
    await s.getState().signOut()
    expect(s.getState().status).toBe('signed-out')
    await s.getState().signIn('sam@example.com', 'correct horse')
    expect(s.getState().status).toBe('signed-in')
  })

  it('tells the person to confirm their email when the service requires it', async () => {
    const auth = new FakeAuth()
    auth.confirmationRequired = true
    const { s } = await store(auth)
    await s.getState().signUp('sam@example.com', 'correct horse')
    expect(s.getState().status).toBe('signed-out')
    expect(s.getState().notice).toMatch(/confirmation link/)
  })

  it('wrong password gives a friendly error and stays signed out', async () => {
    const { s, auth } = await store()
    auth.accounts.set('sam@example.com', 'right-password')
    await s.getState().signIn('sam@example.com', 'wrong-password')
    expect(s.getState().error).toMatch(/do not match/)
    expect(s.getState().status).toBe('signed-out')
    expect(s.getState().busy).toBe(false)
  })

  it('does not call the service for obviously bad input', async () => {
    const { s, auth } = await store()
    await s.getState().signUp('not-an-email', 'correct horse')
    await s.getState().signUp('sam@example.com', 'short')
    expect(s.getState().error).toMatch(/at least 8/)
    expect(auth.accounts.size).toBe(0)
  })

  it('password reset gives the same answer for any email', async () => {
    const { s, auth } = await store()
    await s.getState().sendPasswordReset('nobody@example.com')
    expect(s.getState().notice).toMatch(/If that email has an account/)
    expect(auth.resets).toEqual(['nobody@example.com'])
  })

  it('opening a reset link asks for a new password and then signs in with it', async () => {
    const { s, auth } = await store()
    auth.accounts.set('sam@example.com', 'old-password')
    auth.openResetLink('sam@example.com')
    expect(s.getState().recovering).toBe(true)
    await s.getState().setNewPassword('short')
    expect(s.getState().recovering).toBe(true)
    await s.getState().setNewPassword('brand-new-password')
    expect(s.getState().recovering).toBe(false)
    expect(auth.accounts.get('sam@example.com')).toBe('brand-new-password')
  })

  it('picks up a session that already exists when the app opens', async () => {
    const auth = new FakeAuth()
    auth.user = { id: 'u1', email: 'sam@example.com' }
    const { s } = await store(auth)
    expect(s.getState().status).toBe('signed-in')
  })

  it('is simply signed out, with no errors, when cloud sync is not configured', async () => {
    const s = createAuthStore(async () => { throw new Error('should not be called') }, () => false)
    await s.getState().init()
    expect(s.getState()).toMatchObject({ configured: false, status: 'signed-out', error: null })
  })
})

describe('cloud settings', () => {
  it('needs both values and a secure address', () => {
    expect(isCloudConfigured('https://abc.supabase.co', 'key')).toBe(true)
    expect(isCloudConfigured('', 'key')).toBe(false)
    expect(isCloudConfigured('https://abc.supabase.co', '')).toBe(false)
    expect(isCloudConfigured('http://abc.supabase.co', 'key')).toBe(false)
    expect(isCloudConfigured('not a url', 'key')).toBe(false)
  })

  it('the security policy only opens the one cloud address', () => {
    expect(buildContentSecurityPolicy()).toContain("connect-src 'self';")
    expect(buildContentSecurityPolicy('https://abc.supabase.co/rest/v1')).toContain("connect-src 'self' https://abc.supabase.co;")
    expect(buildContentSecurityPolicy('http://insecure.example')).toContain("connect-src 'self';")
    expect(buildContentSecurityPolicy('javascript:alert(1)')).toContain("connect-src 'self';")
    expect(cloudOrigin('https://abc.supabase.co/x?y=1')).toBe('https://abc.supabase.co')
    // Everything else stays locked down.
    expect(buildContentSecurityPolicy('https://abc.supabase.co')).toContain("script-src 'self';")
    expect(buildContentSecurityPolicy('https://abc.supabase.co')).toContain("object-src 'none'")
  })
})
__W11_END__
mkdir -p "."
cat > "vite.config.ts" <<'__W11_END__'
import { createHash } from 'node:crypto'
import { readdirSync, readFileSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import react from '@vitejs/plugin-react'
import tailwindcss from '@tailwindcss/vite'
import { loadEnv, type Plugin } from 'vite'
import { defineConfig } from 'vitest/config'
import { buildContentSecurityPolicy } from './src/cloud/csp.js'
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
 * Tells the browser what the app may load and connect to (see src/cloud/csp.ts). Added to the built
 * page only: the dev server needs inline scripts. Cloud sync adds the Supabase address, read from
 * .env.local, to `connect-src`.
 */
function contentSecurityPolicy(): Plugin {
  let supabaseUrl = ''
  return {
    name: 'budget-content-security-policy',
    apply: 'build',
    configResolved(config) {
      supabaseUrl = loadEnv(config.mode, config.root, 'VITE_').VITE_SUPABASE_URL ?? ''
    },
    transformIndexHtml() {
      return [
        { tag: 'meta', attrs: { 'http-equiv': 'Content-Security-Policy', content: buildContentSecurityPolicy(supabaseUrl) }, injectTo: 'head-prepend' },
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
__W11_END__

touch .gitignore
grep -qx ".env.local" .gitignore || echo ".env.local" >> .gitignore

echo
echo "Done. Now:"
echo "  1. npx tsc -b && npm test        (everything should pass without any cloud setup)"
echo "  2. Follow docs/cloud-setup.md    (about 10 minutes, to create your Supabase project)"
echo "  3. Restart the dev server, then try Settings > Cloud sync"