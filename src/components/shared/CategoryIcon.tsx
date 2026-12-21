import {
    Banknote,
    Car,
    Ellipsis,
    Film,
    GraduationCap,
    ShoppingBag,
    Utensils,
    Zap,
    type LucideIcon,
} from 'lucide-react'

const ICONS: Record<string, LucideIcon> = {
    Food: Utensils,
    Shopping: ShoppingBag,
    Transport: Car,
    Education: GraduationCap,
    Entertainment: Film,
    Bills: Zap,
    Allowance: Banknote,
    Salary: Banknote,
}

export function CategoryIcon({ category }: { category: string }) {
    const Icon = ICONS[category] ?? Ellipsis
    return (
        <span className="flex size-11 shrink-0 items-center justify-center rounded-full bg-ink/8">
            <Icon className="size-5" aria-hidden />
        </span>
    )
}