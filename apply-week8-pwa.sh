#!/bin/bash
# Week 8: installable PWA with offline support.
# Run from the budget-app project root: bash apply-week8-pwa.sh
# No new packages are needed. It replaces vite.config.ts and index.html; your old copies are kept
# next to them as vite.config.ts.before-pwa and index.html.before-pwa.
set -e
test -f package.json || { echo "Run this from the budget-app folder (no package.json here)."; exit 1; }
for f in vite.config.ts index.html; do
  if [ -f "$f" ] && [ ! -f "$f.before-pwa" ]; then cp "$f" "$f.before-pwa"; fi
done

mkdir -p "."
cat > "index.html" <<'__W8_END__'
<!doctype html>
<html lang="en">
  <head>
    <meta charset="UTF-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1.0, viewport-fit=cover" />
    <meta name="theme-color" content="#001F3F" />
    <meta name="color-scheme" content="light" />
    <meta name="description" content="A private budgeting app that works offline." />
    <meta name="mobile-web-app-capable" content="yes" />
    <meta name="apple-mobile-web-app-capable" content="yes" />
    <meta name="apple-mobile-web-app-title" content="Budget" />
    <meta name="apple-mobile-web-app-status-bar-style" content="default" />
    <link rel="manifest" href="/manifest.webmanifest" />
    <link rel="icon" type="image/svg+xml" href="/icons/icon.svg" />
    <link rel="apple-touch-icon" href="/icons/apple-touch-icon.png" />
    <title>Budget</title>
  </head>
  <body>
    <div id="root"></div>
    <script type="module" src="/src/main.tsx"></script>
  </body>
</html>
__W8_END__

mkdir -p "public/icons"
cat > "public/icons/icon.svg" <<'__W8_END__'
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512"><rect width="512" height="512" rx="113" fill="#001f3f"/><circle cx="256" cy="256" r="154" fill="#dbe64c"/><circle cx="256" cy="256" r="108" fill="#001f3f"/><circle cx="256" cy="256" r="65" fill="#74c365"/></svg>
__W8_END__

mkdir -p "public"
cat > "public/manifest.webmanifest" <<'__W8_END__'
{
  "name": "Budget",
  "short_name": "Budget",
  "description": "A private budgeting app that works offline. Your records stay on your device.",
  "id": "./",
  "start_url": "./",
  "scope": "./",
  "display": "standalone",
  "orientation": "portrait",
  "background_color": "#f6f7ed",
  "theme_color": "#001f3f",
  "lang": "en",
  "categories": ["finance"],
  "icons": [
    { "src": "icons/icon-192.png", "sizes": "192x192", "type": "image/png", "purpose": "any" },
    { "src": "icons/icon-512.png", "sizes": "512x512", "type": "image/png", "purpose": "any" },
    { "src": "icons/icon-maskable-512.png", "sizes": "512x512", "type": "image/png", "purpose": "maskable" }
  ]
}
__W8_END__

mkdir -p "public"
cat > "public/sw.js" <<'__W8_END__'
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
__W8_END__

mkdir -p "src/app"
cat > "src/app/App.tsx" <<'__W8_END__'
import { useEffect } from 'react'
import { HashRouter } from 'react-router'
import SetupPage from '../features/setup/SetupPage'
import { useBudgetStore } from '../stores/useBudgetStore'
import { AppRoutes } from './router'

export default function App() {
  const status = useBudgetStore((s) => s.status)
  const error = useBudgetStore((s) => s.error)
  const load = useBudgetStore((s) => s.load)

  useEffect(() => {
    void load()
  }, [load])

  // Coming back to the tab (maybe after midnight) recalculates the day and releases expired holds.
  useEffect(() => {
    const onVisible = () => {
      if (document.visibilityState === 'visible') void load()
    }
    document.addEventListener('visibilitychange', onVisible)
    return () => document.removeEventListener('visibilitychange', onVisible)
  }, [load])

  if (status === 'loading') {
    return <p className="p-8 text-ink/60">Loading...</p>
  }
  if (status === 'error') {
    return (
      <div className="mx-auto max-w-md space-y-3 p-8">
        <h1 className="text-2xl font-bold">Something went wrong</h1>
        <p className="text-alert">{error}</p>
        <button
          type="button"
          onClick={() => void load()}
          className="rounded-full bg-ink px-6 py-3 font-medium text-paper"
        >
          Try again
        </button>
      </div>
    )
  }
  if (status === 'needs-setup') {
    return <SetupPage />
  }
  return (
    <HashRouter>
      <AppRoutes />
    </HashRouter>
  )
}
__W8_END__

mkdir -p "src/components/layout"
cat > "src/components/layout/AppShell.tsx" <<'__W8_END__'
import { CirclePlus, House, ReceiptText, Target, Wallet } from 'lucide-react'
import { Link, NavLink, Outlet } from 'react-router'
import { StatusBanners } from './StatusBanners'
import { TransactionForm } from '../../features/transactions/TransactionForm'
import { useBudgetStore } from '../../stores/useBudgetStore'
import { useUiStore } from '../../stores/uiStore'
import { formatShortDate, getGreeting } from '../../utils/dates'

const NAV = [
  { to: '/', label: 'Home', Icon: House, end: true },
  { to: '/transactions', label: 'Activity', Icon: ReceiptText, end: false },
] as const

const NAV_AFTER = [
  { to: '/budgets', label: 'Budgets', Icon: Wallet, end: false },
  { to: '/goals', label: 'Goals', Icon: Target, end: false },
] as const

const linkClass = ({ isActive }: { isActive: boolean }) =>
  `flex flex-1 flex-col items-center gap-1 py-3 text-xs font-medium ${
    isActive ? 'text-forest' : 'text-ink/50'
  }`

export default function AppShell() {
  const profile = useBudgetStore((s) => s.profile)
  const nowIso = useBudgetStore((s) => s.nowIso)
  const cycle = useBudgetStore((s) => s.state?.payCycle)
  const openAdd = useUiStore((s) => s.openAdd)

  const name = profile?.name
  const greeting = getGreeting(new Date(nowIso), profile?.timezone)

  return (
    <div className="mx-auto min-h-dvh max-w-md pb-[calc(7rem+env(safe-area-inset-bottom))] md:max-w-2xl">
      <header className="flex items-center justify-between px-6 pb-4 pt-[max(2rem,env(safe-area-inset-top))]">
        <div>
          <p className="text-ink/60">{greeting}</p>
          {name && <p className="text-xl font-bold">{name}</p>}
        </div>
        <div className="flex items-center gap-3">
          {cycle && (
            <Link to="/cycle" aria-label="Pay cycle" className="text-sm text-ink/60 underline decoration-ink/20 underline-offset-4">
              {formatShortDate(cycle.startDate)} – {formatShortDate(cycle.endDate)}
            </Link>
          )}
          <Link
            to="/settings"
            aria-label="Settings"
            className="flex size-11 items-center justify-center rounded-full bg-mantis text-lg font-bold"
          >
            {(name ?? 'You').charAt(0).toUpperCase()}
          </Link>
        </div>
      </header>

      <main className="px-6">
        <StatusBanners />
        <Outlet />
      </main>

      <nav
        aria-label="Main"
        className="fixed inset-x-0 bottom-0 border-t border-ink/10 bg-paper/95 pb-[env(safe-area-inset-bottom)] backdrop-blur"
      >
        <div className="mx-auto flex max-w-md items-end px-2 md:max-w-2xl">
          {NAV.map(({ to, label, Icon, end }) => (
            <NavLink key={to} to={to} end={end} className={linkClass}>
              <Icon className="size-6" aria-hidden />
              {label}
            </NavLink>
          ))}
          <button
            type="button"
            onClick={openAdd}
            className="flex flex-1 flex-col items-center gap-1 py-3 text-xs font-medium text-ink/50"
          >
            <CirclePlus className="size-6" aria-hidden />
            Add
          </button>
          {NAV_AFTER.map(({ to, label, Icon, end }) => (
            <NavLink key={to} to={to} end={end} className={linkClass}>
              <Icon className="size-6" aria-hidden />
              {label}
            </NavLink>
          ))}
        </div>
      </nav>

      <TransactionForm />
    </div>
  )
}
__W8_END__

mkdir -p "src/components/layout"
cat > "src/components/layout/StatusBanners.tsx" <<'__W8_END__'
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
__W8_END__

mkdir -p "src/components/shared"
cat > "src/components/shared/Sheet.tsx" <<'__W8_END__'
import { useEffect, type ReactNode } from 'react'

/** A bottom sheet: dark overlay, Escape or a tap outside closes it. */
export function Sheet({
  label,
  onClose,
  children,
}: {
  label: string
  onClose: () => void
  children: ReactNode
}) {
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => e.key === 'Escape' && onClose()
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [onClose])

  return (
    <div
      className="fixed inset-0 z-50 flex items-end justify-center bg-ink/50"
      onClick={(e) => e.target === e.currentTarget && onClose()}
    >
      <div
        role="dialog"
        aria-modal="true"
        aria-label={label}
        className="max-h-[92dvh] w-full max-w-md space-y-4 overflow-y-auto rounded-t-[2rem] bg-paper p-6 pb-[max(1.5rem,env(safe-area-inset-bottom))] md:max-w-xl"
      >
        <h2 className="text-xl font-bold">{label}</h2>
        {children}
      </div>
    </div>
  )
}
__W8_END__

mkdir -p "src/features/settings"
cat > "src/features/settings/DeviceCard.tsx" <<'__W8_END__'
import { useState } from 'react'
import { Card } from '../../components/shared/ui'
import {
  isIos,
  isStandalone,
  requestPersistence,
  useOfflineSupport,
  useOnlineStatus,
  useStorageStatus,
} from '../../pwa/deviceStatus'
import { promptInstall, usePwaStore } from '../../pwa/pwaStore'
import { formatBytes } from '../../utils/bytes'

const buttonClass = 'rounded-full border border-ink/20 bg-white px-5 py-3 font-medium'

function Row({ label, value, note }: { label: string; value: string; note?: string }) {
  return (
    <div className="py-3">
      <div className="flex justify-between gap-4">
        <dt className="text-ink/70">{label}</dt>
        <dd className="text-right font-medium">{value}</dd>
      </div>
      {note && <p className="mt-1 text-sm text-ink/60">{note}</p>}
    </div>
  )
}

/**
 * Four different things people mix up, kept apart: the app opens offline, records are saved on this
 * device, the browser will not clear them, and nothing is backed up anywhere else yet.
 */
export function DeviceCard() {
  const online = useOnlineStatus()
  const offline = useOfflineSupport()
  const { status, refresh } = useStorageStatus()
  const installEvent = usePwaStore((s) => s.installEvent)
  const justInstalled = usePwaStore((s) => s.installed)
  const [refused, setRefused] = useState(false)
  const standalone = isStandalone() || justInstalled

  const protect = async () => {
    const granted = await requestPersistence()
    setRefused(!granted)
    refresh()
  }

  return (
    <Card className="space-y-3">
      <h2 className="font-bold">This device</h2>

      <dl className="divide-y divide-ink/10">
        <Row label="Connection" value={online ? 'Online' : 'Offline'} />
        <Row
          label="App works offline"
          value={offline === 'ready' ? 'Yes' : offline === 'not-yet' ? 'Not yet' : 'Not available'}
          note={
            offline === 'not-yet'
              ? 'Open the app once with a connection and it will save itself for offline use.'
              : offline === 'unsupported'
                ? 'This browser cannot keep the app offline, or you are running the development version.'
                : undefined
          }
        />
        <Row label="Your records" value="Saved on this device" note="They are stored in this browser and nowhere else." />
        <Row label="Cloud backup" value="Not set up" note="Export a backup to keep a copy somewhere safe." />
        {status?.persisted !== null && status !== null && (
          <Row
            label="Protected from clean-up"
            value={status.persisted ? 'Yes' : 'No'}
            note={
              status.persisted
                ? undefined
                : refused
                  ? 'The browser declined for now. Installing the app to your home screen usually helps.'
                  : 'If this device runs low on space, the browser may clear data it is not protecting.'
            }
          />
        )}
        {status?.usage != null && status.quota != null && (
          <Row label="Space used" value={`${formatBytes(status.usage)} of ${formatBytes(status.quota)}`} />
        )}
      </dl>

      <div className="flex flex-wrap gap-2">
        {status?.persisted === false && (
          <button type="button" className={buttonClass} onClick={() => void protect()}>
            Protect my data
          </button>
        )}
        {installEvent && (
          <button type="button" className={buttonClass} onClick={() => void promptInstall()}>
            Install app
          </button>
        )}
      </div>

      {standalone ? (
        <p className="text-sm text-ink/60">You are using the installed app.</p>
      ) : isIos() ? (
        <p className="text-sm text-ink/60">To install on an iPhone or iPad: tap Share, then Add to Home Screen.</p>
      ) : !installEvent ? (
        <p className="text-sm text-ink/60">To install, use your browser menu and choose Install app or Add to Home Screen.</p>
      ) : null}
    </Card>
  )
}
__W8_END__

mkdir -p "src/features/settings"
cat > "src/features/settings/SettingsPage.tsx" <<'__W8_END__'
import { useState } from 'react'
import { Link } from 'react-router'
import { DeviceCard } from './DeviceCard'
import { Card, ErrorNote } from '../../components/shared/ui'
import { getRepository } from '../../repositories/RepositoryFactory'
import { eraseAllData } from '../../services/budgetService'
import { useBudgetStore } from '../../stores/useBudgetStore'
import { downloadBackup, readBackupFile } from '../../utils/backupFile'
import { errorMessage } from '../../utils/errors'

const buttonClass = 'rounded-full bg-ink px-5 py-3 font-medium text-paper'

export default function SettingsPage() {
  const profile = useBudgetStore((s) => s.profile)
  const load = useBudgetStore((s) => s.load)
  const [error, setError] = useState<string | null>(null)
  const [notice, setNotice] = useState<string | null>(null)

  async function run(action: () => Promise<void>) {
    setError(null)
    setNotice(null)
    try {
      await action()
    } catch (e) {
      setError(errorMessage(e))
    }
  }

  const exportData = () =>
    run(async () => {
      downloadBackup(await getRepository().exportBackup(new Date().toISOString()))
      setNotice('Backup downloaded. Keep it somewhere safe, not just on this device.')
    })

  const importData = (file: File) =>
    run(async () => {
      if (!window.confirm('Importing replaces ALL data on this device. Continue?')) return
      await getRepository().importBackup(await readBackupFile(file))
      await load()
      setNotice('Backup restored.')
    })

  const eraseData = () =>
    run(async () => {
      const sure = window.confirm('Erase ALL data on this device? Export a backup first. This cannot be undone.')
      if (!sure) return
      await eraseAllData(getRepository(), new Date().toISOString())
      await load() // with no data left, the app returns to the setup screen
    })

  return (
    <section className="space-y-5">
      <h1 className="text-3xl font-bold">Settings</h1>

      <Card className="divide-y divide-ink/10 !py-2">
        <Link to="/cycle" className="flex items-center justify-between py-3 font-medium">
          Pay cycle <span className="text-forest">Manage</span>
        </Link>
        <Link to="/health" className="flex items-center justify-between py-3 font-medium">
          Financial health <span className="text-forest">Open</span>
        </Link>
        <Link to="/analytics" className="flex items-center justify-between py-3 font-medium">
          Analytics <span className="text-forest">Open</span>
        </Link>
        <Link to="/forecast" className="flex items-center justify-between py-3 font-medium">
          Forecast <span className="text-forest">Open</span>
        </Link>
        <Link to="/insights" className="flex items-center justify-between py-3 font-medium">
          Insights <span className="text-forest">Open</span>
        </Link>
        <Link to="/think" className="flex items-center justify-between py-3 font-medium">
          Purchase check and Cool-Off Vault <span className="text-forest">Open</span>
        </Link>
        <Link to="/bills" className="flex items-center justify-between py-3 font-medium">
          Bills and subscriptions <span className="text-forest">Manage</span>
        </Link>
      </Card>

      <Card>
        <h2 className="font-bold">Profile</h2>
        <p className="mt-1 text-ink/60">
          {profile?.name ?? 'No name set'} · {profile?.currency ?? 'MYR'} · {profile?.timezone}
        </p>
      </Card>

      <DeviceCard />

      <Card className="space-y-3">
        <h2 className="font-bold">Backup</h2>
        <p className="text-sm text-ink/60">
          Your data lives only in this browser. Export a backup regularly, because clearing site data
          deletes everything.
        </p>
        <div className="flex flex-wrap gap-2">
          <button type="button" className={buttonClass} onClick={() => void exportData()}>
            Export backup
          </button>
          <label className={`${buttonClass} cursor-pointer`}>
            Import backup
            <input
              type="file"
              accept="application/json"
              className="hidden"
              onChange={(e) => {
                const file = e.target.files?.[0]
                if (file) void importData(file)
                e.target.value = ''
              }}
            />
          </label>
        </div>
      </Card>

      <Card className="space-y-3">
        <h2 className="font-bold text-alert">Danger zone</h2>
        <button
          type="button"
          onClick={() => void eraseData()}
          className="rounded-full border border-alert px-5 py-3 font-medium text-alert"
        >
          Erase all data
        </button>
      </Card>

      <ErrorNote message={error} />
      {notice && <p className="rounded-2xl bg-forest/10 px-4 py-3 text-sm text-forest">{notice}</p>}
    </section>
  )
}
__W8_END__

mkdir -p "src"
cat > "src/main.tsx" <<'__W8_END__'
import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import '@fontsource-variable/dm-sans'
import './index.css'
import App from './app/App'
import { initPwa } from './pwa/register'

initPwa()

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <App />
  </StrictMode>,
)
__W8_END__

mkdir -p "src/pwa"
cat > "src/pwa/deviceStatus.ts" <<'__W8_END__'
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
__W8_END__

mkdir -p "src/pwa"
cat > "src/pwa/pwaStore.ts" <<'__W8_END__'
import { create } from 'zustand'

/** Chrome and Edge only. Safari and Firefox never send this event. */
export interface BeforeInstallPromptEvent extends Event {
  prompt(): Promise<void>
  userChoice: Promise<{ outcome: 'accepted' | 'dismissed' }>
}

interface PwaState {
  /** A new version has downloaded and is waiting for the person to reload. */
  updateReady: boolean
  applyUpdate: () => void
  /** The browser's install prompt, kept until the person taps Install. */
  installEvent: BeforeInstallPromptEvent | null
  installed: boolean
}

export const usePwaStore = create<PwaState>(() => ({
  updateReady: false,
  applyUpdate: () => {},
  installEvent: null,
  installed: false,
}))

export function announceUpdate(apply: () => void): void {
  usePwaStore.setState({ updateReady: true, applyUpdate: apply })
}

export function captureInstallPrompt(event: BeforeInstallPromptEvent): void {
  usePwaStore.setState({ installEvent: event })
}

export function markInstalled(): void {
  usePwaStore.setState({ installed: true, installEvent: null })
}

/** Shows the browser's install dialog. The event can only be used once. */
export async function promptInstall(): Promise<void> {
  const event = usePwaStore.getState().installEvent
  if (!event) return
  usePwaStore.setState({ installEvent: null })
  await event.prompt()
  const { outcome } = await event.userChoice
  if (outcome === 'accepted') markInstalled()
}
__W8_END__

mkdir -p "src/pwa"
cat > "src/pwa/register.ts" <<'__W8_END__'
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
__W8_END__

mkdir -p "src/pwa"
cat > "src/pwa/swBuild.ts" <<'__W8_END__'
/**
 * Build-time helpers for the service worker. vite.config.ts calls these after a build to fill the
 * list of files to cache into public/sw.js. They are plain functions so they can be tested.
 */

export const SW_FILE = 'sw.js'

const VERSION_TOKEN = "'__VERSION__'"
const PRECACHE_TOKEN = '/*__PRECACHE__*/[]'

/** Paths are relative to the build folder, with forward slashes. */
export function isPrecacheable(path: string): boolean {
  if (path === SW_FILE) return false // the worker is never cached by itself
  if (path.endsWith('.map')) return false // source maps are only for developers
  return !path.split('/').some((part) => part.startsWith('.')) // .DS_Store, .vite/ and the like
}

/** Puts the file list and version into the worker's source. Throws if the template has changed shape. */
export function renderServiceWorker(template: string, files: string[], version: string): string {
  if (!template.includes(VERSION_TOKEN) || !template.includes(PRECACHE_TOKEN)) {
    throw new Error('public/sw.js is missing its __VERSION__ or __PRECACHE__ placeholder.')
  }
  const list = [...new Set(files)].sort()
  return template
    .replace(VERSION_TOKEN, () => JSON.stringify(version))
    .replace(PRECACHE_TOKEN, () => JSON.stringify(list, null, 2))
}
__W8_END__

mkdir -p "src/utils"
cat > "src/utils/bytes.ts" <<'__W8_END__'
/** 1536 becomes '1.5 KB', 10240 becomes '10 KB'. One decimal under 10, none above. */
export function formatBytes(bytes: number): string {
  if (!Number.isFinite(bytes) || bytes < 0) return '0 B'
  const units = ['B', 'KB', 'MB', 'GB', 'TB']
  let value = bytes
  let unit = 0
  while (unit < units.length - 1 && Math.round(value) >= 1024) {
    value /= 1024
    unit++
  }
  if (unit === 0) return `${Math.round(value)} B`
  const rounded = value < 10 ? Math.round(value * 10) / 10 : Math.round(value)
  return `${rounded} ${units[unit]}`
}
__W8_END__

mkdir -p "src/utils"
cat > "src/utils/errors.ts" <<'__W8_END__'
import { ZodError } from 'zod'

const STORAGE_FULL =
  'This device is out of storage space, so your last change was not saved. Free up some space and try again.'
const STORAGE_BLOCKED =
  'This browser is not letting the app save data. Private browsing and some privacy settings block it. Open the app in a normal window, or allow site data for it.'
const STORAGE_CLOSED = 'The browser closed the local database. Reload the app and try again.'

/** Browsers and Dexie wrap the real cause, so look at the error and the one inside it. */
function errorNames(error: unknown): string[] {
  const names: string[] = []
  let current: unknown = error
  for (let depth = 0; depth < 3 && typeof current === 'object' && current !== null; depth++) {
    const e = current as { name?: unknown; inner?: unknown }
    if (typeof e.name === 'string') names.push(e.name)
    current = e.inner
  }
  return names
}

/** A readable message for the screen, instead of Zod's raw JSON dump or a browser's storage jargon. */
export function errorMessage(error: unknown): string {
  if (error instanceof ZodError) return error.issues[0]?.message ?? 'Invalid data'
  const names = errorNames(error)
  if (names.includes('QuotaExceededError')) return STORAGE_FULL
  if (names.includes('DatabaseClosedError')) return STORAGE_CLOSED
  if (['OpenFailedError', 'MissingAPIError', 'SecurityError', 'InvalidStateError'].some((n) => names.includes(n))) {
    return STORAGE_BLOCKED
  }
  if (error instanceof Error) return error.message
  return String(error)
}
__W8_END__

mkdir -p "tests/unit"
cat > "tests/unit/pwa.test.ts" <<'__W8_END__'
import { describe, expect, it } from 'vitest'
import { ZodError, z } from 'zod'
import { isPrecacheable, renderServiceWorker } from '../../src/pwa/swBuild'
import { formatBytes } from '../../src/utils/bytes'
import { errorMessage } from '../../src/utils/errors'

describe('isPrecacheable', () => {
  it('caches the app, its assets, icons and manifest', () => {
    for (const path of ['index.html', 'assets/index-abc.js', 'assets/font.woff2', 'icons/icon-192.png', 'manifest.webmanifest']) {
      expect(isPrecacheable(path)).toBe(true)
    }
  })
  it('leaves out the worker itself, source maps and hidden files', () => {
    for (const path of ['sw.js', 'assets/index-abc.js.map', '.DS_Store', '.vite/manifest.json', 'assets/.hidden']) {
      expect(isPrecacheable(path)).toBe(false)
    }
  })
  it('only excludes the worker at the top level', () => {
    expect(isPrecacheable('assets/sw.js')).toBe(true)
  })
})

describe('renderServiceWorker', () => {
  const template = "const VERSION = '__VERSION__'\nconst PRECACHE = /*__PRECACHE__*/[]\n"

  it('fills in the version and a sorted, de-duplicated file list', () => {
    const out = renderServiceWorker(template, ['index.html', 'assets/b.js', 'assets/a.js', 'index.html'], 'abc123')
    expect(out).toContain('const VERSION = "abc123"')
    expect(out).not.toContain('__')
    const list = JSON.parse(out.slice(out.indexOf('[')).trim()) as string[]
    expect(list).toEqual(['assets/a.js', 'assets/b.js', 'index.html'])
  })

  it('produces valid JavaScript even for awkward file names', () => {
    const out = renderServiceWorker(template, ['assets/it\'s "odd" $&.js'], 'v')
    const run = new Function(`${out.replace('const ', 'var ').replace('const ', 'var ')}; return PRECACHE`)
    expect(run()).toEqual(['assets/it\'s "odd" $&.js'])
  })

  it('refuses a worker file whose placeholders are gone', () => {
    expect(() => renderServiceWorker("const VERSION = 'x'\nconst PRECACHE = []", [], 'v')).toThrow('placeholder')
    expect(() => renderServiceWorker("const VERSION = '__VERSION__'", [], 'v')).toThrow('placeholder')
  })
})

describe('formatBytes', () => {
  it('uses one decimal under 10 and whole numbers above', () => {
    expect(formatBytes(0)).toBe('0 B')
    expect(formatBytes(512)).toBe('512 B')
    expect(formatBytes(1_536)).toBe('1.5 KB')
    expect(formatBytes(10_240)).toBe('10 KB')
    expect(formatBytes(1_048_576)).toBe('1 MB')
    expect(formatBytes(5.5 * 1_048_576)).toBe('5.5 MB')
    expect(formatBytes(123 * 1_048_576)).toBe('123 MB')
    expect(formatBytes(2 * 1_073_741_824)).toBe('2 GB')
  })
  it('moves up a unit instead of showing 1024 of the one below', () => {
    expect(formatBytes(1_048_000)).toBe('1023 KB') // 1023.4 KB rounds down
    expect(formatBytes(1_048_200)).toBe('1 MB') // 1023.6 KB would round to 1024
  })
  it('copes with nonsense', () => {
    expect(formatBytes(-5)).toBe('0 B')
    expect(formatBytes(Number.NaN)).toBe('0 B')
  })
})

describe('errorMessage', () => {
  const named = (name: string, message = 'raw browser text') => Object.assign(new Error(message), { name })

  it('says so plainly when the device is full', () => {
    expect(errorMessage(named('QuotaExceededError'))).toContain('out of storage space')
    expect(errorMessage(new DOMException('full', 'QuotaExceededError'))).toContain('out of storage space')
  })
  it('finds the cause inside a wrapping error', () => {
    const wrapped = Object.assign(named('AbortError'), { inner: named('QuotaExceededError') })
    expect(errorMessage(wrapped)).toContain('out of storage space')
  })
  it('explains blocked storage, such as private browsing', () => {
    expect(errorMessage(named('OpenFailedError'))).toContain('not letting the app save data')
    expect(errorMessage(named('MissingAPIError'))).toContain('not letting the app save data')
    const opening = Object.assign(named('OpenFailedError'), { inner: named('InvalidStateError') })
    expect(errorMessage(opening)).toContain('not letting the app save data')
  })
  it('tells the person to reload when the browser closed the database', () => {
    expect(errorMessage(named('DatabaseClosedError'))).toContain('Reload')
  })
  it('leaves ordinary messages and validation errors alone', () => {
    expect(errorMessage(new Error('Amount must be more than zero'))).toBe('Amount must be more than zero')
    expect(errorMessage('plain text')).toBe('plain text')
    const zodError = (() => {
      try {
        z.number().min(1, 'Too small').parse(0)
      } catch (e) {
        return e as ZodError
      }
      throw new Error('expected a failure')
    })()
    expect(errorMessage(zodError)).toBe('Too small')
  })
})
__W8_END__

mkdir -p "."
cat > "vite.config.ts" <<'__W8_END__'
import { createHash } from 'node:crypto'
import { readdirSync, readFileSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import react from '@vitejs/plugin-react'
import tailwindcss from '@tailwindcss/vite'
import type { Plugin } from 'vite'
import { defineConfig } from 'vitest/config'
import { isPrecacheable, renderServiceWorker, SW_FILE } from './src/pwa/swBuild.js'

/** Every file under a folder, as paths relative to it with forward slashes. */
function listFiles(root: string, folder = ''): string[] {
  return readdirSync(join(root, folder), { withFileTypes: true }).flatMap((entry) => {
    const path = folder === '' ? entry.name : `${folder}/${entry.name}`
    return entry.isDirectory() ? listFiles(root, path) : [path]
  })
}

/**
 * After a build, lists every output file inside public/sw.js so the whole app is cached for
 * offline use. The version is a hash of the contents, so any change makes browsers install the
 * new worker and clear the old cache.
 */
function offlineServiceWorker(): Plugin {
  let outDir = ''
  return {
    name: 'budget-offline-service-worker',
    apply: 'build',
    configResolved(config) {
      outDir = join(config.root, config.build.outDir)
    },
    closeBundle() {
      const files = listFiles(outDir).filter(isPrecacheable)
      if (!files.includes('index.html')) throw new Error('Offline cache: index.html is missing from the build.')
      const hash = createHash('sha256')
      for (const file of [...files].sort()) {
        hash.update(file)
        hash.update(readFileSync(join(outDir, file)))
      }
      const swPath = join(outDir, SW_FILE)
      writeFileSync(swPath, renderServiceWorker(readFileSync(swPath, 'utf8'), files, hash.digest('hex').slice(0, 12)))
    },
  }
}

export default defineConfig({
  // Relative paths, so the built app works from any folder or address.
  base: './',
  plugins: [react(), tailwindcss(), offlineServiceWorker()],
  test: {
    environment: 'node', // the engine is plain TypeScript, so no browser is needed
    include: ['tests/**/*.test.ts'],
  },
})
__W8_END__

mkdir -p "public/icons"
base64 -d > "public/icons/apple-touch-icon.png" <<'__W8_B64__'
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
oew1DSV6ldIAAAAASUVORK5CYII=
__W8_B64__

mkdir -p "public/icons"
base64 -d > "public/icons/icon-192.png" <<'__W8_B64__'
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
AElFTkSuQmCC
__W8_B64__

mkdir -p "public/icons"
base64 -d > "public/icons/icon-512.png" <<'__W8_B64__'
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
9/H/A7QUDI3Ny1QAAAAAAElFTkSuQmCC
__W8_B64__

mkdir -p "public/icons"
base64 -d > "public/icons/icon-maskable-512.png" <<'__W8_B64__'
iVBORw0KGgoAAAANSUhEUgAAAgAAAAIACAYAAAD0eNT6AABZl0lEQVR42u3deZyeVX3//9c513Xv
syYzCYRkEgTZwqbsIrtKwbpWgwtLtVJtLbVK9dHq16WK/tpvi1b5ti60UsANtEjdsYgLCrIpARJC
WLKwhCSTmcnM3Pt1nfP747rvzIBRg5DMdc+8n49HFDDIcM8113mfz/mccwxLT/GIiIjInGL1EYiI
iCgAiIiIiAKAiIiIKACIiIiIAoCIiIgoAIiIiIgCgIiIiCgAiIiIiAKAiIiIKACIiIiIAoCIiIgo
AIiIiIgCgIiIiCgAiIiIiAKAiIiIKACIiIiIAoCIiIgoAIiIiCgAiIiIiAKAiIiIKACIiIiIAoCI
iIgoAIiIiIgCgIiIiCgAiIiIiAKAiIiIKACIiIiIAoCIiIgoAIiIiIgCgIiIiCgAiIiIiAKAiIiI
KACIiIiIAoCIiIgoAIiIiCgAiIiIiAKAiIiIKACIiIiIAoCIiIgoAIiIiIgCgIiIiCgAiIiIiAKA
iIiIKACIiIiIAoCIiIgoAIiIiIgCgIiIiCgAiIiIiAKAiIiIKACIiIiIAoCIiIgoAIiIiCgAiIiI
iAKAiIiIKACIiIiIAoCIiIgoAIiIiIgCgIiIiCgAiIiIiAKAiIiIKACIiIiIAoCIiIgoAIiIiIgC
gIiIiCgAiIiIiAKAiIiIKACIiIiIAoCIiIgoAIiIiCgAiIiIiAKAiIiIKACIiIiIAoCIiIgoAIiI
iIgCgIiIiCgAiIiIiAKAiIiIKACIiIiIAoCIiIgoAIiIiIgCgIiIiCgAiIiIiAKAiIiIKACIiIiI
AoCIiIgoAIiIiCgA6CMQERFRABAREREFABEREVEAEBEREQUAERERUQAQERERBQARERFRABAREREF
ABEREVEAEBEREQUAERERUQAQERERBQARERFRABAREREFABEREVEAEBEREQUAERERUQAQERFRABAR
EREFABEREVEAEBEREQUAERERUQAQERERBQARERFRABAREREFABEREVEAEBEREQUAERERUQAQERER
BQARERFRABAREREFABEREVEAEBEREQUAERERUQAQERFRABAREREFABEREVEAEBERkVkk1EcgMvuZ
Hf+xa7zXZyaiACAi6RzUzdR/twf49hjvnjaAuxiIdiEEeMCCfdqbwZqp/xn/1H+GwoKIAoCI7KaB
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
oa/XsN+SJBQMDRkOWBYwf8Cw16ChpycJBkEwdalRHCf/v42GJ3atQd9M/W+7+nVlMkyN9AZyWbOj
6hAGySCdhBDPyJhnbDs8scnx6CbH+nWO+x5yPLTOMTLqqI21/p0CIDttwNcsX0QBQESmGgHbU/U4
AuJpocAkg2jQZeguGZYstnQX4YD9A/q6DHvtZVi6xNJseJYNBXR3tdbfHXR1G3q6zVQo+B1fQ73u
GRlNZujGQBTDg484DDA67nlgbUzk4Z7Vjnrd8/AGR6UCtTGXfL0xELYG+wBsOLVcoQFfRAFARHZh
yYCnNQJ637q73rWCgWsNuK416IbJH+f7Lblcq2Qfw+ACw14LLFHk+V29A9YaJiY9GzY6aFcnHExs
a+/XI+lhoPXPMq2B3k4N9IapTv+dLSeIiAKAiDzbYDDtj/209XMXtUJBe7CPgGgXf9Rta1Cf/pcy
0/7Y8JvNfxroRTpOqI9ApLP41n/8rgHXBCRr7u0/z4DZxTZAv7MmwGkH7ujsHREFABFJ+R783/bn
IiI6mVxEREQBQERERBQARERERAFAREREFABEREREAUBEREQUAEREREQBQERERBQARERERAFARERE
FABEREREAUBEREQUAEREREQBQERERBQARERERAFAREREFABEREREAUBEREQBQERERBQARERERAFA
REREFABEREREAUBEREQUAEREREQBQERERBQARERERAFAREREFABEREREAUBEREQUAEREREQBQERE
RBQARERERAFAREREFABEREREAUBEREQBQERERBQARERERAFAREREFABEREREAUBEREQUAEREREQB
QERERBQARERERAFAREREFABEREREAUBEREQUAEREREQBQERERBQARERERAFAREREFABEREREAUBE
REQBQERERBQARERERAFAREREFABEREREAUBEREQUAEREREQBQERERBQARERERAFAREREFABERERE
AUBEREQUAEREREQBQERERBQARERERAFAREREFABEREREAUBEREQBQERERBQARERERAFAREREFABE
REREAUBEREQUAEREREQBQERERBQARERERAFAREREFABEREREAUBEREQUAEREREQBQERERBQARERE
RAFAREREFABEREREAUBEREQUAERERBQARERERAFAREREFABEREREAUBEREQUAEREREQBQERERBQA
RERERAFAREREFABEREREAUBEREQUAEREREQBQERERBQARERERAFAREREFABEREREAUBEREQUAERE
RBQARERERAFAREREFABEREREAUBEREQUAEREREQBQERERBQARERERAFAREREFABEREREAUBEREQU
AEREREQBQERERBQARERERAFAREREFABEREREAUBEREQUAERERBQARERERAFAREREFABERERkNvn/
AaOp2H1emDz6AAAAAElFTkSuQmCC
__W8_B64__

echo
echo "Done. To try the offline version (the service worker only runs in a build):"
echo "  npm run build && npx vite preview"
