import type { ReactNode } from 'react'

export function Card({ children, className = '' }: { children: ReactNode; className?: string }) {
    return (
        <div className={`rounded-3xl border border-ink/10 bg-white p-5 ${className}`}>{children}</div>
    )
}

export function SectionTitle({ title, action }: { title: string; action?: ReactNode }) {
    return (
        <div className="mb-3 flex items-baseline justify-between">
            <h2 className="text-lg font-bold">{title}</h2>
            {action}
        </div>
    )
}

const FILL = {
    forest: 'bg-forest',
    lime: 'bg-lime',
    mantis: 'bg-mantis',
    alert: 'bg-alert',
} as const

export function ProgressBar({
    value,
    tone = 'forest',
    onDark = false,
}: {
    value: number // 0 to 100, clamped
    tone?: keyof typeof FILL
    onDark?: boolean
}) {
    const clamped = Math.min(100, Math.max(0, value))
    return (
        <div
            role="progressbar"
            aria-valuemin={0}
            aria-valuemax={100}
            aria-valuenow={Math.round(clamped)}
            className={`h-2 w-full overflow-hidden rounded-full ${onDark ? 'bg-paper/15' : 'bg-ink/10'}`}
        >
            <div className={`h-full rounded-full ${FILL[tone]}`} style={{ width: `${clamped}%` }} />
        </div>
    )
}

export const inputClass =
    'w-full rounded-2xl border border-ink/15 bg-white px-4 py-3 text-base outline-none focus:border-forest focus:ring-2 focus:ring-forest/25'

export function Field({
    label,
    hint,
    children,
}: {
    label: string
    hint?: string
    children: ReactNode
}) {
    return (
        <label className="block space-y-1.5">
            <span className="text-sm font-medium">{label}</span>
            {children}
            {hint && <span className="block text-sm text-ink/60">{hint}</span>}
        </label>
    )
}

export function ErrorNote({ message }: { message: string | null }) {
    if (!message) return null
    return (
        <p role="alert" className="rounded-2xl bg-alert/10 px-4 py-3 text-sm text-alert">
            {message}
        </p>
    )
}

export function ComingSoon({ title, note }: { title: string; note: string }) {
    return (
        <section className="space-y-2 py-6">
            <h1 className="text-3xl font-bold">{title}</h1>
            <p className="text-ink/60">{note}</p>
        </section>
    )
}