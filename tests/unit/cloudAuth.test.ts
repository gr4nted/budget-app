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
