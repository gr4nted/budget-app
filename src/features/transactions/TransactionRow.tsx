import { CategoryIcon } from '../../components/shared/CategoryIcon'
import type { Transaction } from '../../types'
import { formatMYR } from '../../utils/money'

const TYPE_LABEL = { expense: 'Expense', income: 'Income', refund: 'Refund' } as const

export function TransactionRow({
    transaction,
    onClick,
}: {
    transaction: Transaction
    onClick: () => void
}) {
    const incoming = transaction.type !== 'expense'
    return (
        <button
            type="button"
            onClick={onClick}
            className="flex w-full items-center gap-3 py-3 text-left"
        >
            <CategoryIcon category={transaction.category} />
            <span className="min-w-0 flex-1">
                <span className="block truncate font-medium">
                    {transaction.description || transaction.category}
                </span>
                <span className="block text-sm text-ink/60">
                    {transaction.category} · {TYPE_LABEL[transaction.type]}
                </span>
            </span>
            <span className={`font-bold ${incoming ? 'text-forest' : ''}`}>
                {incoming ? '+' : '-'}
                {formatMYR(transaction.amount)}
            </span>
        </button>
    )
}