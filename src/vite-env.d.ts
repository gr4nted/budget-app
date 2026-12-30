/// <reference types="vite/client" />

interface ImportMetaEnv {
  /** Your Supabase project address, from Project Settings > API. Optional: without it Pocket stays local only. */
  readonly VITE_SUPABASE_URL?: string
  /** The public "anon" key from the same page. Never put the service_role key in the app. */
  readonly VITE_SUPABASE_ANON_KEY?: string
}
