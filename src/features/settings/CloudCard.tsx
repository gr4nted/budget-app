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
