import { announceUpdate, captureInstallPrompt, markInstalled, type BeforeInstallPromptEvent } from './pwaStore'

/** Called once at startup. The install listeners are harmless anywhere; the worker only runs in a build. */
export function initPwa(): void {
  window.addEventListener('beforeinstallprompt', (e) => {
    e.preventDefault() // keep it so Settings can offer Install at a good moment
    captureInstallPrompt(e as BeforeInstallPromptEvent)
  })
  window.addEventListener('appinstalled', markInstalled)

  // Not in `npm run dev`: a cached app would hide your edits.
  if (!import.meta.env.PROD || !('serviceWorker' in navigator)) return

  // Reload once a waiting version has taken over, but only when the person asked for it. The first
  // install also fires this event, and reloading then would be a pointless flicker.
  let applying = false
  navigator.serviceWorker.addEventListener('controllerchange', () => {
    if (applying) window.location.reload()
  })

  window.addEventListener('load', () => {
    navigator.serviceWorker
      .register(`${import.meta.env.BASE_URL}sw.js`)
      .then((registration) => {
        const offer = (worker: ServiceWorker) =>
          announceUpdate(() => {
            applying = true
            worker.postMessage({ type: 'SKIP_WAITING' })
          })

        // A version that finished downloading in an earlier visit.
        if (registration.waiting && navigator.serviceWorker.controller) offer(registration.waiting)

        registration.addEventListener('updatefound', () => {
          const worker = registration.installing
          worker?.addEventListener('statechange', () => {
            // With no controller this is the very first install, not an update.
            if (worker.state === 'installed' && navigator.serviceWorker.controller) offer(worker)
          })
        })

        // Look for a new version whenever the person comes back to the app.
        document.addEventListener('visibilitychange', () => {
          if (document.visibilityState === 'visible') void registration.update().catch(() => {})
        })
      })
      .catch(() => {
        // Offline support is a bonus. The app works without it, so say nothing.
      })
  })
}
