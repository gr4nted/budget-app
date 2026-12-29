import { BudgetDatabase } from '../database/db'
import type { BudgetRepository } from './BudgetRepository'
import { LocalBudgetRepository } from './LocalBudgetRepository'

let instance: BudgetRepository | null = null

/** The rest of the app calls this and never learns which implementation it received. */
export function getRepository(): BudgetRepository {
    instance ??= new LocalBudgetRepository(new BudgetDatabase())
    return instance
}