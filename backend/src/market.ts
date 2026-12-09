// 匯率與美股價格
// - 匯率：open.er-api.com（免費、免金鑰、每天更新；台灣銀行網站擋程式讀取）
// - 美股：Yahoo Finance 的公開圖表資料（非官方 API，可能失效；抓不到時 App 可手動輸入價格）
import type { Env } from './util'
import { taipeiDate } from './util'

export const CURRENCIES = ['TWD', 'USD', 'JPY', 'EUR', 'SGD'] as const
export type Currency = (typeof CURRENCIES)[number]
export const isCurrency = (v: unknown): v is Currency => typeof v === 'string' && (CURRENCIES as readonly string[]).includes(v)

/** USD 為基準的匯率表 → 每 1 單位外幣等於多少台幣 */
export function toTwdRates(usdRates: Record<string, number>): Partial<Record<Currency, number>> {
  const twd = usdRates.TWD
  if (!twd) return {}
  const out: Partial<Record<Currency, number>> = { TWD: 1 }
  for (const c of CURRENCIES) {
    if (c === 'TWD') continue
    const r = c === 'USD' ? 1 : usdRates[c]
    if (r && r > 0) out[c] = Math.round((twd / r) * 10000) / 10000
  }
  return out
}

export async function refreshFx(env: Env): Promise<number> {
  const res = await fetch('https://open.er-api.com/v6/latest/USD')
  if (!res.ok) throw new Error(`fx ${res.status}`)
  const body = (await res.json()) as { result?: string; rates?: Record<string, number> }
  if (body.result !== 'success' || !body.rates) throw new Error('fx bad body')
  const rates = toTwdRates(body.rates)
  const now = Date.now()
  const date = taipeiDate(now)
  const stmt = env.DB.prepare(
    `INSERT INTO fx_rates (currency, rate, date, updated_at) VALUES (?, ?, ?, ?)
     ON CONFLICT(currency) DO UPDATE SET rate = excluded.rate, date = excluded.date, updated_at = excluded.updated_at`,
  )
  const entries = Object.entries(rates).filter(([c]) => c !== 'TWD')
  if (entries.length) await env.DB.batch(entries.map(([c, r]) => stmt.bind(c, r, date, now)))
  return entries.length
}

/** 匯率超過兩天沒更新（或從來沒有）就當場抓一次；失敗不影響其他功能 */
export async function ensureFx(env: Env) {
  const row = await env.DB.prepare('SELECT MIN(updated_at) AS t, COUNT(*) AS n FROM fx_rates').first<{ t: number | null; n: number }>()
  if (row && row.n >= CURRENCIES.length - 1 && row.t && Date.now() - row.t < 2 * 86_400_000) return
  try {
    await refreshFx(env)
  } catch (e) {
    console.error('fx refresh failed', e)
  }
}

export async function loadFx(env: Env): Promise<Record<string, { rate: number; date: string }>> {
  const rows = await env.DB.prepare('SELECT currency, rate, date FROM fx_rates').all<{ currency: string; rate: number; date: string }>()
  const out: Record<string, { rate: number; date: string }> = { TWD: { rate: 1, date: '' } }
  for (const r of rows.results) out[r.currency] = { rate: r.rate, date: r.date }
  return out
}

// ---------- 美股 ----------

export const US_SYMBOL = /^[A-Z][A-Z0-9.\-]{0,9}$/

export interface UsQuote {
  symbol: string
  name: string
  close: number
  date: string
}

/** 解析 Yahoo chart API 的回應 */
export function parseYahooChart(body: unknown): UsQuote | null {
  const meta = (body as { chart?: { result?: { meta?: Record<string, unknown> }[] } })?.chart?.result?.[0]?.meta
  if (!meta) return null
  const price = Number(meta.regularMarketPrice)
  const time = Number(meta.regularMarketTime)
  const symbol = String(meta.symbol ?? '')
  if (!symbol || !(price > 0) || meta.currency !== 'USD') return null
  const name = String(meta.longName ?? meta.shortName ?? symbol)
  const date = time > 0 ? new Date(time * 1000 - 5 * 3600_000).toISOString().slice(0, 10) : taipeiDate()
  return { symbol, name, close: price, date }
}

export async function fetchUsQuote(symbol: string): Promise<UsQuote | null> {
  if (!US_SYMBOL.test(symbol)) return null
  const res = await fetch(`https://query1.finance.yahoo.com/v8/finance/chart/${encodeURIComponent(symbol)}?range=1d&interval=1d`, {
    headers: { 'User-Agent': 'Mozilla/5.0 (compatible; gather-app/1.0)', accept: 'application/json' },
  })
  if (!res.ok) return null
  return parseYahooChart(await res.json())
}

export async function saveUsQuote(env: Env, q: UsQuote) {
  await env.DB.prepare(
    `INSERT INTO prices (symbol, name, market, close, date, updated_at) VALUES (?, ?, 'US', ?, ?, ?)
     ON CONFLICT(symbol) DO UPDATE SET name = excluded.name, market = 'US', close = excluded.close, date = excluded.date,
       updated_at = excluded.updated_at`,
  )
    .bind(q.symbol, q.name, q.close, q.date, Date.now())
    .run()
}

/** 更新所有人持有的美股價格 */
export async function refreshUsPrices(env: Env): Promise<number> {
  const rows = await env.DB.prepare(
    `SELECT DISTINCT h.symbol FROM account_holdings h JOIN accounts a ON a.id = h.account_id WHERE a.kind = 'us_stock'`,
  ).all<{ symbol: string }>()
  let n = 0
  for (const { symbol } of rows.results) {
    try {
      const q = await fetchUsQuote(symbol)
      if (q) {
        await saveUsQuote(env, q)
        n++
      }
    } catch (e) {
      console.error('us quote failed', symbol, e)
    }
  }
  return n
}
