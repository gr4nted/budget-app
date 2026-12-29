import { ZodError } from 'zod'
import type { BackupFile } from '../types/schemas'
import { errorMessage } from './errors'

/** A real backup is a few hundred KB. Anything this big is not one, and reading it could freeze the page. */
export const MAX_BACKUP_BYTES = 25 * 1024 * 1024

/** Browser only: saves the backup as a .json file in the user's downloads. */
export function downloadBackup(backup: BackupFile, prefix = 'pocket-backup'): void {
  const blob = new Blob([JSON.stringify(backup, null, 2)], { type: 'application/json' })
  const url = URL.createObjectURL(blob)
  const link = document.createElement('a')
  link.href = url
  link.download = `${prefix}-${backup.exportedAt.slice(0, 10)}.json`
  link.click()
  URL.revokeObjectURL(url)
}

/** Reads a chosen file as JSON. Validation happens in `repo.importBackup`. */
export async function readBackupFile(file: File): Promise<unknown> {
  if (file.size > MAX_BACKUP_BYTES) throw new Error('That file is far too large to be a Pocket backup.')
  try {
    return JSON.parse(await file.text())
  } catch {
    throw new Error('That is not a Pocket backup. The file could not be read.')
  }
}

/** 'data.transactions.3.amount' becomes 'transactions[3].amount'. */
function describePath(path: PropertyKey[]): string {
  return path
    .filter((part) => part !== 'data')
    .map((part, i) => (typeof part === 'number' ? `[${part}]` : i === 0 ? String(part) : `.${String(part)}`))
    .join('')
}

/** Explains a failed restore, and reassures that nothing was changed. */
export function describeBackupError(error: unknown): string {
  if (!(error instanceof ZodError)) return errorMessage(error)
  const issue = error.issues[0]
  if (issue?.path[0] === 'app' || issue?.path[0] === 'version') {
    return 'That is not a Pocket backup, or it is from a newer version of the app. Nothing on this device was changed.'
  }
  const where = issue && describePath(issue.path)
  return `This backup could not be restored, and nothing on this device was changed. ${where ? `Problem at ${where}: ` : ''}${issue?.message ?? 'invalid data'}.`
}
