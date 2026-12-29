import { useOnlineStatus } from '../../pwa/deviceStatus'
import { usePwaStore } from '../../pwa/pwaStore'

/** Offline and new-version notices. They say what is true, and nothing about cloud backups. */
export function StatusBanners() {
  const online = useOnlineStatus()
  const updateReady = usePwaStore((s) => s.updateReady)
  const applyUpdate = usePwaStore((s) => s.applyUpdate)

  if (online && !updateReady) return null
  return (
    <div className="space-y-2 pb-4">
      {!online && (
        <p role="status" className="rounded-2xl bg-ink/5 px-4 py-3 text-sm">
          You are offline. The app still works, and anything you add is saved on this device.
        </p>
      )}
      {updateReady && (
        <div role="status" className="flex items-center justify-between gap-3 rounded-2xl bg-lime px-4 py-3 text-sm font-medium">
          <span>A new version is ready. Your data is already saved.</span>
          <button type="button" onClick={applyUpdate} className="shrink-0 rounded-full bg-ink px-4 py-2 text-paper">
            Reload
          </button>
        </div>
      )}
    </div>
  )
}
