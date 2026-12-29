import { useEffect, useState, useSyncExternalStore } from 'react'

function subscribeOnline(callback: () => void) {
  window.addEventListener('online', callback)
  window.addEventListener('offline', callback)
  return () => {
    window.removeEventListener('online', callback)
    window.removeEventListener('offline', callback)
  }
}

export function useOnlineStatus(): boolean {
  return useSyncExternalStore(subscribeOnline, () => navigator.onLine, () => true)
}

function subscribeController(callback: () => void) {
  if (!('serviceWorker' in navigator)) return () => {}
  navigator.serviceWorker.addEventListener('controllerchange', callback)
  return () => navigator.serviceWorker.removeEventListener('controllerchange', callback)
}

export type OfflineSupport = 'ready' | 'not-yet' | 'unsupported'

/** Is the app itself saved on this device so it opens without a connection? */
export function useOfflineSupport(): OfflineSupport {
  const controlled = useSyncExternalStore(
    subscribeController,
    () => ('serviceWorker' in navigator ? navigator.serviceWorker.controller !== null : null),
    () => null,
  )
  if (controlled === null) return 'unsupported'
  return controlled ? 'ready' : 'not-yet'
}

export interface StorageStatus {
  /** Has the browser promised not to clear this data when space runs low? Null if it cannot say. */
  persisted: boolean | null
  usage: number | null
  quota: number | null
}

export async function readStorageStatus(): Promise<StorageStatus> {
  const storage = navigator.storage
  if (!storage) return { persisted: null, usage: null, quota: null }
  const [persisted, estimate] = await Promise.all([
    storage.persisted?.().catch(() => null) ?? null,
    storage.estimate?.().catch(() => null) ?? null,
  ])
  return { persisted, usage: estimate?.usage ?? null, quota: estimate?.quota ?? null }
}

/** Asks the browser to keep this data. Some browsers decide by themselves and may say no. */
export async function requestPersistence(): Promise<boolean> {
  return (await navigator.storage?.persist?.().catch(() => false)) ?? false
}

export function useStorageStatus(): { status: StorageStatus | null; refresh: () => void } {
  const [status, setStatus] = useState<StorageStatus | null>(null)
  const [tick, setTick] = useState(0)
  useEffect(() => {
    let cancelled = false
    void readStorageStatus().then((s) => !cancelled && setStatus(s))
    return () => {
      cancelled = true
    }
  }, [tick])
  return { status, refresh: () => setTick((n) => n + 1) }
}

export function isStandalone(): boolean {
  const nav = navigator as Navigator & { standalone?: boolean }
  return window.matchMedia('(display-mode: standalone)').matches || nav.standalone === true
}

/** iPhones and iPads, including iPads that report themselves as Macs. */
export function isIos(): boolean {
  return /iphone|ipad|ipod/i.test(navigator.userAgent) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1)
}
