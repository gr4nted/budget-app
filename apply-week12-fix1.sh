#!/bin/bash
# Week 12 fix 1: sign-in errors now say what is actually wrong. Run from the project root.
set -e
test -d src/cloud || { echo "Run this from the budget-app folder."; exit 1; }
cat > "src/cloud/auth.ts" <<'__FIX_END__'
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
  const code = String((error as { code?: unknown })?.code ?? (error as { status?: unknown })?.status ?? '')
  const haystack = `${text} ${code.toLowerCase()}`
  if (haystack.includes('signup_disabled') || haystack.includes('signups not allowed') || haystack.includes('signups are disabled')) {
    return 'New sign-ups are switched off for this Supabase project. In Supabase, open Authentication, then Sign In / Providers, and turn on Email and "Allow new users to sign up".'
  }
  if (haystack.includes('api key') || haystack.includes('apikey') || haystack.includes('secret api key')) {
    return 'Supabase did not accept the key in .env.local. Use the anon (publishable) key from Project Settings > API, never the secret or service_role key, then restart the dev server.'
  }
  if (haystack.includes('error sending') && haystack.includes('email')) {
    return 'The confirmation email could not be sent. Wait a few minutes and try again.'
  }
  if (haystack.includes('email_address_invalid') || (haystack.includes('email address') && haystack.includes('invalid'))) {
    return 'Supabase did not accept that email address. Try a different one.'
  }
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
  return `Something went wrong with sign-in. Try again in a moment.${code ? ` (${code})` : ''}`
}
__FIX_END__
cat > "src/cloud/authStore.ts" <<'__FIX_END__'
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
        console.warn('Pocket sign-in problem:', e) // shown in the browser console to help find the cause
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
__FIX_END__
cat > "tests/unit/cloudAuth.test.ts" <<'__FIX_END__'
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
    expect(describeAuthError({ message: 'Signups not allowed for this instance', code: 'signup_disabled', status: 422 })).toMatch(/sign-ups are switched off/)
    expect(describeAuthError({ message: 'Invalid API key', status: 401 })).toMatch(/anon \(publishable\) key/)
    expect(describeAuthError({ message: 'Forbidden use of secret API key in browser' })).toMatch(/never the secret/)
    expect(describeAuthError({ message: 'Error sending confirmation email', code: 'unexpected_failure', status: 500 })).toMatch(/could not be sent/)
    expect(describeAuthError({ message: 'weird', code: 'some_code', status: 500 })).toMatch(/\(some_code\)/)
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
__FIX_END__
echo "Done. Reload the app, try Create account again, and read the message."