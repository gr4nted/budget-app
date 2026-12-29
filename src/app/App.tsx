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
