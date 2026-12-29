import type { BackupFile } from '../types/schemas'

/** Browser only: saves the backup as a .json file in the user's downloads. */
export function downloadBackup(backup: BackupFile): void {
    const blob = new Blob([JSON.stringify(backup, null, 2)], { type: 'application/json' })
    const url = URL.createObjectURL(blob)
    const link = document.createElement('a')
    link.href = url
    link.download = `budget-backup-${backup.exportedAt.slice(0, 10)}.json`
    link.click()
    URL.revokeObjectURL(url)
}

/** Reads a chosen file as JSON. Validation happens in `repo.importBackup`. */
export async function readBackupFile(file: File): Promise<unknown> {
    return JSON.parse(await file.text())
}