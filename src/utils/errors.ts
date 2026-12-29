import { ZodError } from 'zod'

const STORAGE_FULL =
  'This device is out of storage space, so your last change was not saved. Free up some space and try again.'
const STORAGE_BLOCKED =
  'This browser is not letting the app save data. Private browsing and some privacy settings block it. Open the app in a normal window, or allow site data for it.'
const STORAGE_CLOSED = 'The browser closed the local database. Reload the app and try again.'

/** Browsers and Dexie wrap the real cause, so look at the error and the one inside it. */
function errorNames(error: unknown): string[] {
  const names: string[] = []
  let current: unknown = error
  for (let depth = 0; depth < 3 && typeof current === 'object' && current !== null; depth++) {
    const e = current as { name?: unknown; inner?: unknown }
    if (typeof e.name === 'string') names.push(e.name)
    current = e.inner
  }
  return names
}

/** A readable message for the screen, instead of Zod's raw JSON dump or a browser's storage jargon. */
export function errorMessage(error: unknown): string {
  if (error instanceof ZodError) return error.issues[0]?.message ?? 'Invalid data'
  const names = errorNames(error)
  if (names.includes('QuotaExceededError')) return STORAGE_FULL
  if (names.includes('DatabaseClosedError')) return STORAGE_CLOSED
  if (['OpenFailedError', 'MissingAPIError', 'SecurityError', 'InvalidStateError'].some((n) => names.includes(n))) {
    return STORAGE_BLOCKED
  }
  if (error instanceof Error) return error.message
  return String(error)
}
