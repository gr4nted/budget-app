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
