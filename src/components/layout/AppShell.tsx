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
