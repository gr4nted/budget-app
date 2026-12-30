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
