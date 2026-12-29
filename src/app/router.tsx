import { lazy, Suspense } from 'react'
import { Navigate, Route, Routes } from 'react-router'
import AppShell from '../components/layout/AppShell'
import BudgetsPage from '../features/budgets/BudgetsPage'
import CommitmentsPage from '../features/commitments/CommitmentsPage'
import CyclePage from '../features/cycle/CyclePage'
import DashboardPage from '../features/dashboard/DashboardPage'
import ForecastPage from '../features/forecast/ForecastPage'
import HealthPage from '../features/health/HealthPage'
import GoalsPage from '../features/goals/GoalsPage'
import InsightsPage from '../features/insights/InsightsPage'
import SimulatorPage from '../features/simulator/SimulatorPage'
import SettingsPage from '../features/settings/SettingsPage'
import TransactionsPage from '../features/transactions/TransactionsPage'

// Recharts is large, so the analytics screen is only downloaded when it is opened.
const AnalyticsPage = lazy(() => import('../features/analytics/AnalyticsPage'))

export function AppRoutes() {
  return (
    <Routes>
      <Route element={<AppShell />}>
        <Route index element={<DashboardPage />} />
        <Route path="analytics" element={
            <Suspense fallback={null}>
              <AnalyticsPage />
            </Suspense>
          } />
        <Route path="transactions" element={<TransactionsPage />} />
        <Route path="budgets" element={<BudgetsPage />} />
        <Route path="goals" element={<GoalsPage />} />
        <Route path="bills" element={<CommitmentsPage />} />
        <Route path="cycle" element={<CyclePage />} />
        <Route path="health" element={<HealthPage />} />
        <Route path="forecast" element={<ForecastPage />} />
        <Route path="insights" element={<InsightsPage />} />
        <Route path="think" element={<SimulatorPage />} />
        <Route path="settings" element={<SettingsPage />} />
        <Route path="*" element={<Navigate to="/" replace />} />
      </Route>
    </Routes>
  )
}
