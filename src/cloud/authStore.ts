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
