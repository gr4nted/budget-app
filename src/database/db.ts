import Dexie, { type EntityTable } from 'dexie'
import type {
    Account,
    Budget,
    Commitment,
    PayCycle,
    Transaction,
    WishlistHold,
} from '../types'
import { DEFAULT_DB_NAME, STORES_V1, type Setting } from './schema'

export class BudgetDatabase extends Dexie {
    accounts!: EntityTable<Account, 'id'>
    transactions!: EntityTable<Transaction, 'id'>
    commitments!: EntityTable<Commitment, 'id'>
    wishlistHolds!: EntityTable<WishlistHold, 'id'>
    budgets!: EntityTable<Budget, 'id'>
    payCycles!: EntityTable<PayCycle, 'id'>
    settings!: EntityTable<Setting, 'key'>

    constructor(name: string = DEFAULT_DB_NAME) {
        super(name)
        // When the schema changes later, add `this.version(2).stores({...})` below.
        // Never edit version 1 once real data exists.
        this.version(1).stores(STORES_V1)
    }
}