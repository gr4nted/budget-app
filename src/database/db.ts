import Dexie, { type EntityTable } from 'dexie'
import type {
  Account,
  Budget,
  Commitment,
  PayCycle,
  RecurringCommitment,
  SavingsContribution,
  SavingsGoal,
  Transaction,
  WishlistHold,
} from '../types'
import { DEFAULT_DB_NAME, STORES_V1, STORES_V2, STORES_V3, type Setting } from './schema'

export class BudgetDatabase extends Dexie {
  accounts!: EntityTable<Account, 'id'>
  transactions!: EntityTable<Transaction, 'id'>
  commitments!: EntityTable<Commitment, 'id'>
  wishlistHolds!: EntityTable<WishlistHold, 'id'>
  budgets!: EntityTable<Budget, 'id'>
  payCycles!: EntityTable<PayCycle, 'id'>
  settings!: EntityTable<Setting, 'key'>
  savingsGoals!: EntityTable<SavingsGoal, 'id'>
  savingsContributions!: EntityTable<SavingsContribution, 'id'>
  recurringCommitments!: EntityTable<RecurringCommitment, 'id'>

  constructor(name: string = DEFAULT_DB_NAME) {
    super(name)
    this.version(1).stores(STORES_V1)
    // Browsers that already have version 1 upgrade automatically and keep all their data.
    this.version(2).stores(STORES_V2)
    this.version(3).stores(STORES_V3)
  }
}
