// Service worker for the Budget app. It keeps the app itself available offline.
// It never touches financial data: that lives in IndexedDB, which works offline on its own.
//
// vite.config.ts fills in VERSION and PRECACHE when the app is built, so this file is only
// useful from a build. Every file in PRECACHE is stored when the worker installs, which means
// the whole app, including lazily loaded screens, works offline after the first visit.

const VERSION = '__VERSION__'
const PRECACHE = /*__PRECACHE__*/[]

const CACHE_PREFIX = 'budget-shell-'
const CACHE = CACHE_PREFIX + VERSION

const inScope = (path) => new URL(path, self.registration.scope).href

self.addEventListener('install', (event) => {
  // If any file fails to download, the install fails and the previous version keeps running.
  // There is no skipWaiting() here: a new version waits until the person chooses to reload,
  // so a screen is never half old code and half new.
  event.waitUntil(caches.open(CACHE).then((cache) => cache.addAll(PRECACHE.map(inScope))))
})

self.addEventListener('message', (event) => {
  if (event.data && event.data.type === 'SKIP_WAITING') self.skipWaiting()
})

self.addEventListener('activate', (event) => {
  event.waitUntil(
    (async () => {
      for (const name of await caches.keys()) {
        if (name.startsWith(CACHE_PREFIX) && name !== CACHE) await caches.delete(name)
      }
      await self.clients.claim()
    })(),
  )
})

self.addEventListener('fetch', (event) => {
  const request = event.request
  if (request.method !== 'GET') return
  if (new URL(request.url).origin !== self.location.origin) return
  event.respondWith(answer(request))
})

async function answer(request) {
  const cache = await caches.open(CACHE)
  const hit = await cache.match(request, { ignoreSearch: true })
  if (hit) return hit
  // Opening the app from the home screen or a bookmark: always give the app shell.
  if (request.mode === 'navigate') {
    const shell = await cache.match(inScope('index.html'))
    if (shell) return shell
  }
  return fetch(request)
}
