import { getRepository } from '../repositories/RepositoryFactory'
import { createBudgetStore } from './budgetStore'

/** The one store the real app uses. Tests build their own with `createBudgetStore`. */
export const useBudgetStore = createBudgetStore(getRepository())