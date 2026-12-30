/**
 * The Content Security Policy for the built app. It lives here, as plain code, so a test can check
 * it. `supabaseUrl` is added to `connect-src` (the only place the app may talk to) when cloud sync
 * is configured, and nothing else about the policy changes.
 */
export function buildContentSecurityPolicy(supabaseUrl = ''): string {
  const connect = ["'self'"]
  const origin = cloudOrigin(supabaseUrl)
  if (origin !== null) connect.push(origin)
  return [
    "default-src 'self'",
    "script-src 'self'",
    "style-src 'self' 'unsafe-inline'", // charts and React set inline style attributes
    "img-src 'self' data:",
    "font-src 'self'",
    `connect-src ${connect.join(' ')}`,
    "manifest-src 'self'",
    "worker-src 'self'",
    "object-src 'none'",
    "base-uri 'self'",
    "form-action 'self'",
  ].join('; ')
}

/** Just `https://abc.supabase.co`, with no path. Anything that is not https gives null. */
export function cloudOrigin(url: string): string | null {
  try {
    const parsed = new URL(url.trim())
    return parsed.protocol === 'https:' ? parsed.origin : null
  } catch {
    return null
  }
}
