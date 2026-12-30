import { BudgetDatabase } from '../database/db'
import type { BudgetRepository } from './BudgetRepository'
import { LocalBudgetRepository } from './LocalBudgetRepository'

let database: BudgetDatabase | null = null
let instance: BudgetRepository | null = null

/** The one open database. Only storage code and the sync engine should need it. */
export function getDatabase(): BudgetDatabase {
  database ??= new BudgetDatabase()
  return database
}

/** The rest of the app calls this and never learns which implementation it received. */
export function getRepository(): BudgetRepository {
  instance ??= new LocalBudgetRepository(getDatabase())
  return instance
}
