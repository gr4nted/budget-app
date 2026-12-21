import { Navigate, Route, Routes } from 'react-router'
import AppShell from '../components/layout/AppShell'
import { ComingSoon } from '../components/shared/ui'
import DashboardPage from '../features/dashboard/DashboardPage'
import SettingsPage from '../features/settings/SettingsPage'
import TransactionsPage from '../features/transactions/TransactionsPage'

export function AppRoutes() {
    return (
        <Routes>
            <Route element={<AppShell />}>
                <Route index element={<DashboardPage />} />
                <Route path="transactions" element={<TransactionsPage />} />
                <Route
                    path="budgets"
                    element={<ComingSoon title="Budgets" note="Category budgets arrive in Part 2." />}
                />
                <Route
                    path="goals"
                    element={<ComingSoon title="Savings goals" note="Savings goals arrive in Part 2." />}
                />
                <Route path="settings" element={<SettingsPage />} />
                <Route path="*" element={<Navigate to="/" replace />} />
            </Route>
        </Routes>
    )
}