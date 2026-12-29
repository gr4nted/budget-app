import { CircleCheck, Info, TriangleAlert } from 'lucide-react'
import { Link } from 'react-router'
import type { Insight, InsightSeverity } from '../../engine/insights'

const STYLE: Record<InsightSeverity, { box: string; icon: string; Icon: typeof Info }> = {
  alert: { box: 'bg-alert/10', icon: 'text-alert', Icon: TriangleAlert },
  warning: { box: 'bg-lime/40', icon: 'text-ink', Icon: TriangleAlert },
  info: { box: 'bg-white border border-ink/10', icon: 'text-indigo', Icon: Info },
  good: { box: 'bg-mantis/30', icon: 'text-forest', Icon: CircleCheck },
}

export function InsightCard({ insight }: { insight: Insight }) {
  const { box, icon, Icon } = STYLE[insight.severity]
  const body = (
    <div className={`flex gap-3 rounded-2xl p-4 ${box}`}>
      <Icon className={`mt-0.5 size-5 shrink-0 ${icon}`} aria-hidden />
      <div className="min-w-0">
        <p className={`font-bold ${insight.severity === 'alert' ? 'text-alert' : ''}`}>{insight.title}</p>
        <p className="text-sm text-ink/70">{insight.detail}</p>
      </div>
    </div>
  )
  return insight.to ? (
    <Link to={insight.to} className="block">
      {body}
    </Link>
  ) : (
    body
  )
}
