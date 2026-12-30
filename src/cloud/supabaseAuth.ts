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
