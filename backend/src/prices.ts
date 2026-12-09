// 每日收盤價：證交所（上市）+ 櫃買中心（上櫃）OpenAPI，免費、不需金鑰。
import type { Env } from './util'

const TWSE_URL = 'https://openapi.twse.com.tw/v1/exchangeReport/STOCK_DAY_ALL'
const TPEX_URL = 'https://www.tpex.org.tw/openapi/v1/tpex_mainboard_daily_close_quotes'

export interface PriceRow {
  symbol: string
  name: string
  market: 'TWSE' | 'TPEX'
  close: number
  date: string
}

/** 股票（4 碼）與 ETF（00 開頭）；排除權證等 */
const SYMBOL = /^(\d{4}|00\d{3,4}[A-Z]?)$/

/** 民國日期 "1151208" → "2026-12-08" */
export function rocToIso(roc: string): string | null {
  const m = /^(\d{2,3})(\d{2})(\d{2})$/.exec(roc.trim())
  if (!m) return null
  return `${Number(m[1]) + 1911}-${m[2]}-${m[3]}`
}

function toPrice(v: unknown): number | null {
  const n = Number(String(v ?? '').replace(/,/g, '').trim())
  return Number.isFinite(n) && n > 0 ? n : null
}

export function parseTwse(rows: Record<string, string>[]): PriceRow[] {
  const out: PriceRow[] = []
  for (const r of rows) {
    const symbol = (r.Code ?? '').trim()
    const close = toPrice(r.ClosingPrice)
    const date = rocToIso(r.Date ?? '')
    if (SYMBOL.test(symbol) && close && date) out.push({ symbol, name: (r.Name ?? '').trim(), market: 'TWSE', close, date })
  }
  return out
}

export function parseTpex(rows: Record<string, string>[]): PriceRow[] {
  const out: PriceRow[] = []
  for (const r of rows) {
    const symbol = (r.SecuritiesCompanyCode ?? '').trim()
    const close = toPrice(r.Close)
    const date = rocToIso(r.Date ?? '')
    if (SYMBOL.test(symbol) && close && date) out.push({ symbol, name: (r.CompanyName ?? '').trim(), market: 'TPEX', close, date })
  }
  return out
}

export async function savePrices(db: D1Database, rows: PriceRow[], now = Date.now()) {
  const stmt = db.prepare(
    `INSERT INTO prices (symbol, name, market, close, date, updated_at) VALUES (?, ?, ?, ?, ?, ?)
     ON CONFLICT(symbol) DO UPDATE SET name = excluded.name, market = excluded.market, close = excluded.close,
       date = excluded.date, updated_at = excluded.updated_at
     WHERE excluded.date >= prices.date`,
  )
  for (let i = 0; i < rows.length; i += 200) {
    await db.batch(rows.slice(i, i + 200).map((r) => stmt.bind(r.symbol, r.name, r.market, r.close, r.date, now)))
  }
}

/** 抓兩個市場並寫入；一邊失敗不影響另一邊。回傳各自筆數。 */
export async function refreshPrices(env: Env): Promise<{ twse: number; tpex: number }> {
  const get = async (url: string) => {
    const res = await fetch(url, { headers: { accept: 'application/json' } })
    if (!res.ok) throw new Error(`${url} ${res.status}`)
    return (await res.json()) as Record<string, string>[]
  }
  const [twse, tpex] = await Promise.allSettled([get(TWSE_URL).then(parseTwse), get(TPEX_URL).then(parseTpex)])
  const result = { twse: 0, tpex: 0 }
  if (twse.status === 'fulfilled') {
    await savePrices(env.DB, twse.value)
    result.twse = twse.value.length
  } else console.error('twse failed', twse.reason)
  if (tpex.status === 'fulfilled') {
    await savePrices(env.DB, tpex.value)
    result.tpex = tpex.value.length
  } else console.error('tpex failed', tpex.reason)
  return result
}
