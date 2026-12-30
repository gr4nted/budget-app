import { create } from 'zustand'
import type { BudgetDatabase } from '../database/db'
import {
  connectTo, countPending, detectLocalChanges, discardLocalData, getConnection, getDeviceId, planConnection, syncOnce,
  type SyncResult,
} from './engine'
import type { RemoteStore } from './remote'

export type SyncStatus =
  | 'off' // not signed in, or sync not started
  | 'checking' // looking at the cloud copy for the first time
  | 'choose' // this device and the cloud both have a budget: waiting for the person
  | 'idle'
  | 'syncing'
  | 'offline'
  | 'error'

export interface SyncState {
  status: SyncStatus
  userId: string | null
  lastSyncedAt: string | null
  /** Changes made here that the cloud has not received yet. */
  pending: number
  /** Cloud records ignored because they did not pass the checks, in the latest round. */
  skipped: number
  error: string | null
  start: (userId: string) => Promise<void>
  stop: () => void
  /** Call after any local change. Cheap: it only notes the edit, then syncs a moment later. */
  noteLocalChange: () => void
  /** Sync as soon as possible (button, coming back online, returning to the tab). */
  syncNow: () => Promise<void>
  /** The person chose to replace this device's budget with the cloud copy. */
  useCloudCopy: () => Promise<void>
}

export interface SyncDeps {
  getDb: () => BudgetDatabase
  makeRemote: () => Promise<RemoteStore>
  now?: () => Date
  online?: () => boolean
  /** Reload what is on screen after the cloud changed something here. */
  refresh: () => Promise<void>
  /** Download a backup of this device's data (before it is replaced). */
  saveSafetyCopy: () => Promise<void>
  debounceMs?: number
}

const looksOffline = (e: unknown) => /failed to fetch|network|load failed|offline|fetch/i.test(String((e as Error)?.message ?? e))

export function createSyncStore(deps: SyncDeps) {
  const now = deps.now ?? (() => new Date())
  const online = deps.online ?? (() => (typeof navigator === 'undefined' ? true : navigator.onLine))
  const debounceMs = deps.debounceMs ?? 1_500

  let remote: RemoteStore | null = null
  let connected = false // this device has been matched with the signed-in account
  let running = false
  let again = false
  let timer: ReturnType<typeof setTimeout> | null = null

  return create<SyncState>()((set, get) => {
    /** Record local edits with the time they happened. Runs whether or not we are online. */
    async function track() {
      const db = deps.getDb()
      if ((await getConnection(db)).userId === undefined) return // never connected: nothing to track yet
      await detectLocalChanges(db, await getDeviceId(db), now().toISOString())
      set({ pending: await countPending(db) })
    }

    async function cycle() {
      const { userId } = get()
      if (userId === null || get().status === 'choose') return
      if (!online()) {
        await track()
        set({ status: 'offline', error: null })
        return
      }
      const db = deps.getDb()
      set({ status: connected ? 'syncing' : 'checking', error: null })
      try {
        remote ??= await deps.makeRemote()
        if (!connected) {
          if ((await planConnection(db, remote, userId)) === 'choose') {
            set({ status: 'choose' })
            return
          }
          connected = true
        }
        const result: SyncResult = await syncOnce(db, remote, now().toISOString())
        if (result.applied > 0) await deps.refresh()
        set({ status: 'idle', lastSyncedAt: now().toISOString(), pending: await countPending(db), skipped: result.skipped })
      } catch (e) {
        await track().catch(() => undefined)
        set(
          looksOffline(e)
            ? { status: 'offline', error: null }
            : { status: 'error', error: 'Syncing stopped. Your data is safe on this device, and Pocket will try again.' },
        )
      }
    }

    async function run() {
      if (running) {
        again = true
        return
      }
      running = true
      try {
        do {
          again = false
          await cycle()
        } while (again)
      } finally {
        running = false
      }
    }

    return {
      status: 'off',
      userId: null,
      lastSyncedAt: null,
      pending: 0,
      skipped: 0,
      error: null,

      start: async (userId) => {
        if (get().userId === userId) return
        remote = null
        connected = false
        set({ userId, status: 'checking', error: null })
        await run()
      },

      stop: () => {
        if (timer) clearTimeout(timer)
        timer = null
        remote = null
        connected = false
        set({ userId: null, status: 'off', error: null, pending: 0 })
      },

      noteLocalChange: () => {
        if (timer) clearTimeout(timer)
        timer = setTimeout(() => {
          timer = null
          void track()
            .then(() => (get().userId !== null ? run() : undefined))
            .catch(() => undefined)
        }, debounceMs)
      },

      syncNow: async () => {
        if (timer) clearTimeout(timer)
        timer = null
        if (get().userId !== null) await run()
      },

      useCloudCopy: async () => {
        const { userId } = get()
        if (userId === null || get().status !== 'choose') return
        set({ status: 'syncing', error: null })
        const db = deps.getDb()
        try {
          remote ??= await deps.makeRemote()
          // Make sure the cloud can be reached BEFORE anything here is replaced.
          await remote.countLive()
          await deps.saveSafetyCopy()
        } catch (e) {
          set({
            status: 'choose',
            error: looksOffline(e) ? 'No connection. Try again when you are online.' : 'Could not reach the cloud copy. Nothing on this device was changed.',
          })
          return
        }
        await discardLocalData(db)
        await connectTo(db, userId)
        connected = true // from here the normal rounds finish the download, even after a dropped connection
        try {
          await syncOnce(db, remote, now().toISOString())
          set({ status: 'idle', lastSyncedAt: now().toISOString(), pending: await countPending(db), error: null })
        } catch {
          set({ status: 'offline', error: null })
        } finally {
          await deps.refresh()
        }
      },
    }
  })
}
