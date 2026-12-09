import { exports, env as rawEnv } from 'cloudflare:workers'
import type { D1Migration } from 'cloudflare:test'
import type { Env } from '../src/util'

export const env = rawEnv as unknown as Env & { TEST_MIGRATIONS: D1Migration[] }

/** 像 App 一樣呼叫 Worker */
export async function call(method: string, path: string, opts: { body?: unknown; token?: string; ip?: string } = {}) {
  const headers: Record<string, string> = {}
  if (opts.ip) headers['cf-connecting-ip'] = opts.ip
  if (opts.body !== undefined) headers['content-type'] = 'application/json'
  if (opts.token) headers.authorization = `Bearer ${opts.token}`
  const res = await (exports as unknown as { default: { fetch(r: Request): Promise<Response> } }).default.fetch(
    new Request(`https://api.test${path}`, { method, headers, body: opts.body === undefined ? undefined : JSON.stringify(opts.body) }),
  )
  const text = await res.text()
  let body: any = null
  try {
    body = text ? JSON.parse(text) : null
  } catch {
    body = text
  }
  return { status: res.status, headers: res.headers, json: body }
}

/** DEV_MODE 假登入，回傳 session token */
export async function signIn(who: string, name = '') {
  const r = await call('POST', '/v1/auth/apple', { body: { identityToken: `dev:${who}`, name } })
  if (r.status !== 200) throw new Error(`sign-in failed: ${r.status} ${JSON.stringify(r.json)}`)
  return r.json.token as string
}

export async function seedPrices() {
  const stmt = env.DB.prepare('INSERT OR REPLACE INTO prices (symbol, name, market, close, date, updated_at) VALUES (?, ?, ?, ?, ?, 0)')
  await env.DB.batch([
    stmt.bind('0050', '元大台灣50', 'TWSE', 91.3, '2026-12-08'),
    stmt.bind('2330', '台積電', 'TWSE', 1500, '2026-12-08'),
    stmt.bind('00679B', '元大美債20年', 'TPEX', 26.35, '2026-12-09'),
    stmt.bind('VT', 'Vanguard Total World', 'US', 150, '2026-12-09'),
  ])
  // 匯率（新鮮的，loadState 就不會上網抓）
  const fx = env.DB.prepare('INSERT OR REPLACE INTO fx_rates (currency, rate, date, updated_at) VALUES (?, ?, ?, ?)')
  const now = Date.now()
  await env.DB.batch([fx.bind('USD', 32, '2026-12-09', now), fx.bind('JPY', 0.2, '2026-12-09', now), fx.bind('EUR', 35, '2026-12-09', now), fx.bind('SGD', 24, '2026-12-09', now)])
}

export async function resetDb() {
  await env.DB.batch(
    ['rate_limits', 'login_codes', 'expense_plans', 'account_holdings', 'accounts', 'fx_rates', 'milestones', 'snapshots', 'holdings', 'bank', 'invites', 'members', 'households', 'sessions', 'users', 'prices'].map((t) =>
      env.DB.prepare(`DELETE FROM ${t}`),
    ),
  )
}
