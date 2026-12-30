import type { SupabaseClient } from '@supabase/supabase-js'
import { isCloudConfigured, SUPABASE_ANON_KEY, SUPABASE_URL } from './config'

let client: Promise<SupabaseClient> | null = null

/**
 * Loads the Supabase library only when cloud sync is configured and needed, so people who never
 * turn it on never download it. One shared client, because two would fight over the sign-in.
 */
export function getSupabase(): Promise<SupabaseClient> {
  if (!isCloudConfigured()) return Promise.reject(new Error('Cloud sync is not set up.'))
  client ??= import('@supabase/supabase-js').then(({ createClient }) =>
    createClient(SUPABASE_URL, SUPABASE_ANON_KEY, {
      auth: {
        // PKCE: email links come back with ?code=... which suits an app that uses #/ addresses.
        flowType: 'pkce',
        persistSession: true,
        autoRefreshToken: true,
        detectSessionInUrl: true,
      },
    }),
  )
  return client
}
