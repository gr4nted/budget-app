import type { ReactNode } from 'react'
import type { Sen } from '../../types'

/**
 * Chart colours. Spending and income pass the palette validator together (lightness band, colour-blind
 * separation and 3:1 contrast on white). The grey is the quiet "for comparison" series.
 */
export const SPEND_COLOR = '#2a59a8'
export const INCOME_COLOR = '#00804c'
export const CONTEXT_COLOR = '#7c8896'
export const GRID_COLOR = 'rgba(0, 31, 63, 0.08)'
export const AXIS_TICK = { fill: 'rgba(0, 31, 63, 0.6)', fontSize: 12 }

/** 'RM50', 'RM1.2k'. Short enough for a narrow axis. */
export function axisMYR(sen: Sen): string {
  const rm = sen / 100
  if (Math.abs(rm) >= 1000) {
    const k = rm / 1000
    return `RM${Number.isInteger(k) ? k : k.toFixed(1)}k`
  }
  return `RM${Math.round(rm)}`
}

export interface TooltipRow {
  name: string
  value: string
  color: string
}

/** The box that follows the pointer. The value leads and the name is secondary. */
export function ChartTooltipBox({ title, rows, note }: { title: string; rows: TooltipRow[]; note?: string }) {
  return (
    <div className="rounded-2xl border border-ink/10 bg-white px-3 py-2 text-sm shadow-lg">
      <p className="mb-1 text-ink/60">{title}</p>
      {rows.map((r) => (
        <p key={r.name} className="flex items-center gap-2">
          <span aria-hidden className="inline-block h-0.5 w-3 rounded" style={{ background: r.color }} />
          <span className="font-bold">{r.value}</span>
          <span className="text-ink/60">{r.name}</span>
        </p>
      ))}
      {note && <p className="mt-1 text-xs text-ink/60">{note}</p>}
    </div>
  )
}

export function Legend({ items }: { items: { name: string; color: string }[] }) {
  return (
    <ul className="mb-2 flex flex-wrap gap-x-4 gap-y-1 text-sm text-ink/80">
      {items.map((i) => (
        <li key={i.name} className="flex items-center gap-2">
          <span aria-hidden className="inline-block size-3 rounded-sm" style={{ background: i.color }} />
          {i.name}
        </li>
      ))}
    </ul>
  )
}

export interface TableData {
  columns: string[]
  rows: string[][]
}

/** Every number a chart shows is also here, so nothing depends on hovering or on colour. */
export function ChartTable({ data }: { data: TableData }) {
  return (
    <details className="mt-3 text-sm">
      <summary className="cursor-pointer font-medium text-forest">View as table</summary>
      <div className="mt-2 max-h-64 overflow-auto">
        <table className="w-full text-left">
          <thead className="sticky top-0 bg-white text-ink/60">
            <tr>
              {data.columns.map((c, i) => (
                <th key={c} className={`py-1 font-medium ${i > 0 ? 'text-right' : ''}`}>
                  {c}
                </th>
              ))}
            </tr>
          </thead>
          <tbody className="divide-y divide-ink/10">
            {data.rows.map((row, r) => (
              <tr key={r}>
                {row.map((cell, i) => (
                  <td key={i} className={`py-1 ${i > 0 ? 'text-right' : ''}`}>
                    {cell}
                  </td>
                ))}
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </details>
  )
}

export function ChartCard({
  title,
  subtitle,
  children,
  table,
}: {
  title: string
  subtitle?: string
  children: ReactNode
  table?: TableData
}) {
  return (
    <section className="rounded-3xl border border-ink/10 bg-white p-5">
      <h2 className="text-lg font-bold">{title}</h2>
      {subtitle && <p className="mb-3 text-sm text-ink/60">{subtitle}</p>}
      {children}
      {table && <ChartTable data={table} />}
    </section>
  )
}
