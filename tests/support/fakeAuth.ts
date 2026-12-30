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
