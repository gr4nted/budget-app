/** Cloud sync is optional: without both values Pocket works exactly as before, on this device. */
export const SUPABASE_URL = (import.meta.env.VITE_SUPABASE_URL ?? '').trim()
export const SUPABASE_ANON_KEY = (import.meta.env.VITE_SUPABASE_ANON_KEY ?? '').trim()

export function isCloudConfigured(url = SUPABASE_URL, key = SUPABASE_ANON_KEY): boolean {
  if (url === '' || key === '') return false
  try {
    return new URL(url).protocol === 'https:'
  } catch {
    return false
  }
}
