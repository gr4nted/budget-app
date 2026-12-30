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
