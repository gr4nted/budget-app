import { CircleCheck, CircleHelp, OctagonAlert, TriangleAlert } from 'lucide-react'
import { useMemo } from 'react'
import { Link } from 'react-router'
import { Card } from '../../components/shared/ui'
import { attentionCount, healthIndicators, type HealthStatus } from '../../engine/healthIndicators'
import { useBudgetStore } from '../../stores/useBudgetStore'

/** Each status has an icon and a word, so it never depends on colour alone. */
const STATUS = {
  good: { label: 'Looking good', Icon: CircleCheck, badge: 'bg-mantis/30 text-forest' },
  watch: { label: 'Keep an eye on it', Icon: TriangleAlert, badge: 'bg-lime/60 text-ink' },
  concern: { label: 'Needs attention', Icon: OctagonAlert, badge: 'bg-alert/10 text-alert' },
  unknown: { label: 'Not enough data', Icon: CircleHelp, badge: 'bg-ink/10 text-ink/70' },
} as const satisfies Record<HealthStatus, { label: string; Icon: unknown; badge: string }>

export default function HealthPage() {
  const state = useBudgetStore((s) => s.state)
  const snapshot = useBudgetStore((s) => s.snapshot)
  const budgets = useBudgetStore((s) => s.budgets)
  const goals = useBudgetStore((s) => s.goals)
  const todayLocal = useBudgetStore((s) => s.todayLocal)

  const indicators = useMemo(
    () => (state && snapshot ? healthIndicators({ state, snapshot, budgets, goals, todayLocal }) : null),
    [state, snapshot, budgets, goals, todayLocal],
  )
  if (!indicators) return null

  const attention = attentionCount(indicators)

  return (
    <section className="space-y-5">
      <div>
        <h1 className="text-3xl font-bold">Financial health</h1>
        <p className="text-ink/60">
          {attention === 0 ? 'Nothing needs attention right now.' : `${attention} of 5 worth a look.`}
        </p>
      </div>

      <div className="space-y-3">
        {indicators.map((i) => {
          const s = STATUS[i.status]
          return (
            <Card key={i.id}>
              <div className="flex items-start justify-between gap-3">
                <h2 className="font-bold">{i.title}</h2>
                <span className={`inline-flex shrink-0 items-center gap-1.5 rounded-full px-3 py-1 text-sm font-medium ${s.badge}`}>
                  <s.Icon aria-hidden className="size-4" />
                  {s.label}
                </span>
              </div>
              <p className="mt-3 text-xl font-bold">{i.headline}</p>
              <p className="mt-1 text-ink/70">{i.detail}</p>
              <Link to={i.link.to} className="mt-3 inline-block text-sm font-medium text-forest">
                {i.link.label}
              </Link>
            </Card>
          )
        })}
      </div>

      <p className="px-1 text-sm text-ink/60">
        These are five separate measures. There is no single score, because one number would hide which part needs
        attention. {'\u201C'}Not enough data{'\u201D'} means it is too early to judge, not that something is wrong.
      </p>
    </section>
  )
}
