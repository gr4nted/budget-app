import { ZodError } from 'zod'

/** A readable message for the screen, instead of Zod's raw JSON dump. */
export function errorMessage(error: unknown): string {
    if (error instanceof ZodError) return error.issues[0]?.message ?? 'Invalid data'
    if (error instanceof Error) return error.message
    return String(error)
}