import { CirclePlus, House, ReceiptText, Target, Wallet } from 'lucide-react'
import { Link, NavLink, Outlet } from 'react-router'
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
    `flex flex-1 flex-col items-center gap-1 py-3 text-xs font-medium ${isActive ? 'text-forest' : 'text-ink/50'
    }`

export default function AppShell() {
    const profile = useBudgetStore((s) => s.profile)
    const nowIso = useBudgetStore((s) => s.nowIso)
    const cycle = useBudgetStore((s) => s.state?.payCycle)
    const openAdd = useUiStore((s) => s.openAdd)

    const name = profile?.name
    const greeting = getGreeting(new Date(nowIso), profile?.timezone)

    return (
        <div className="mx-auto min-h-dvh max-w-md pb-28">
            <header className="flex items-center justify-between px-6 pb-4 pt-8">
                <div>
                    <p className="text-ink/60">{greeting}</p>
                    {name && <p className="text-xl font-bold">{name}</p>}
                </div>
                <div className="flex items-center gap-3">
                    {cycle && (
                        <span className="text-sm text-ink/60">
                            {formatShortDate(cycle.startDate)} – {formatShortDate(cycle.endDate)}
                        </span>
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
                <Outlet />
            </main>

            <nav
                aria-label="Main"
                className="fixed inset-x-0 bottom-0 border-t border-ink/10 bg-paper/95 backdrop-blur"
            >
                <div className="mx-auto flex max-w-md items-end px-2">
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