import type { BrowserContext, Route } from '@playwright/test'

export const MOCK_URL = 'https://mock.supabase.co'

interface Row {
  kind: string; id: string; data: unknown; updated_at: string; device_id: string; deleted: boolean; seq: number
}

/**
 * A tiny pretend Supabase: sign-up, sign-in, sign-out, and the `records` table with the same rules
 * as the real SQL file. The real Supabase library in the real built app talks to it, so this
 * exercises everything except Supabase's servers themselves.
 */
export class MockSupabase {
  users = new Map<string, { id: string; password: string }>()
  rows = new Map<string, Map<string, Row>>() // user id -> "kind/id" -> row
  private seq = 0
  requestLog: string[] = []

  private base64url(value: unknown) {
    return Buffer.from(JSON.stringify(value)).toString('base64url')
  }
  private session(email: string) {
    const user = this.users.get(email)!
    const exp = Math.floor(Date.now() / 1000) + 3600
    const token = `${this.base64url({ alg: 'HS256', typ: 'JWT' })}.${this.base64url({ sub: user.id, email, role: 'authenticated', aud: 'authenticated', exp })}.sig`
    return {
      access_token: token, token_type: 'bearer', expires_in: 3600, expires_at: exp, refresh_token: `refresh-${user.id}`,
      user: { id: user.id, aud: 'authenticated', role: 'authenticated', email, app_metadata: {}, user_metadata: {}, created_at: new Date().toISOString() },
    }
  }
  private userFrom(route: Route): string | null {
    const header = route.request().headers()['authorization'] ?? ''
    const token = header.replace(/^Bearer /, '').split('.')[1]
    if (!token) return null
    try { return JSON.parse(Buffer.from(token, 'base64url').toString()).sub ?? null } catch { return null }
  }

  async attach(context: BrowserContext) {
    await context.route(`${MOCK_URL}/**`, (route) => this.handle(route))
  }

  private async handle(route: Route) {
    const request = route.request()
    const url = new URL(request.url())
    const cors = {
      'access-control-allow-origin': request.headers()['origin'] ?? '*',
      'access-control-allow-headers': '*',
      'access-control-allow-methods': 'GET,POST,PUT,PATCH,DELETE,OPTIONS',
      'access-control-expose-headers': 'content-range',
    }
    const json = (body: unknown, status = 200, extra: Record<string, string> = {}) =>
      route.fulfill({ status, contentType: 'application/json', headers: { ...cors, ...extra }, body: JSON.stringify(body) })
    this.requestLog.push(`${request.method()} ${url.pathname}`)

    if (request.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: cors })

    if (url.pathname === '/auth/v1/signup') {
      const { email, password } = request.postDataJSON()
      if (!this.users.has(email)) this.users.set(email, { id: `user-${this.users.size + 1}`, password })
      return json(this.session(email))
    }
    if (url.pathname === '/auth/v1/token') {
      const { email, password } = request.postDataJSON()
      if (this.users.get(email)?.password !== password) return json({ error: 'invalid_grant', error_description: 'Invalid login credentials' }, 400)
      return json(this.session(email))
    }
    if (url.pathname === '/auth/v1/logout') return route.fulfill({ status: 204, headers: cors })

    const user = this.userFrom(route)
    if (user === null) return json({ message: 'JWT missing' }, 401)
    const mine = this.rows.get(user) ?? new Map<string, Row>()
    this.rows.set(user, mine)

    if (url.pathname === '/rest/v1/records' && request.method() !== 'POST') {
      let rows = [...mine.values()]
      const after = url.searchParams.get('seq')
      if (after?.startsWith('gt.')) rows = rows.filter((r) => r.seq > Number(after.slice(3)))
      if (url.searchParams.get('deleted') === 'eq.false') rows = rows.filter((r) => !r.deleted)
      rows.sort((a, b) => a.seq - b.seq)
      const limit = Number(url.searchParams.get('limit') ?? rows.length)
      const page = rows.slice(0, limit)
      const head = request.method() === 'HEAD'
      return route.fulfill({
        status: 200, contentType: 'application/json',
        headers: { ...cors, 'content-range': `0-${Math.max(0, rows.length - 1)}/${rows.length}` },
        body: head ? '' : JSON.stringify(page),
      })
    }
    if (url.pathname === '/rest/v1/rpc/push_records') {
      const { rows } = request.postDataJSON() as { rows: Omit<Row, 'seq'>[] }
      let accepted = 0
      for (const r of rows) {
        const key = `${r.kind}/${r.id}`
        const old = mine.get(key)
        const isNewer = !old || Date.parse(r.updated_at) > Date.parse(old.updated_at) || (Date.parse(r.updated_at) === Date.parse(old.updated_at) && r.device_id > old.device_id)
        if (isNewer) { mine.set(key, { ...r, seq: ++this.seq }); accepted++ }
      }
      return json(accepted)
    }
    return json({ message: `Mock has no route for ${request.method()} ${url.pathname}` }, 404)
  }
}
