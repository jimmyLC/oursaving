// 第二版：帳戶、持股、支出計畫、狀態彙整與快照
import { requireHousehold, type User } from './api'
import { ensureFx, fetchUsQuote, isCurrency, loadFx, saveUsQuote, US_SYMBOL } from './market'
import { ApiError, type Env, intIn, isDate, newId, numIn, taipeiDate } from './util'

const KINDS = ['cash', 'deposit', 'tw_stock', 'us_stock'] as const
type Kind = (typeof KINDS)[number]
const TW_SYMBOL = /^(\d{4}|00\d{3,4}[A-Z]?)$/
const MAX_ACCOUNTS = 50
const MAX_PLANS = 100

interface AccountRow {
  id: string
  name: string
  kind: Kind
  currency: string
  owner_id: string | null
  balance: number
  rate: number | null
  start_date: string | null
  maturity_date: string | null
  sort: number
  updated_at: number
  updated_by_name: string | null
}

interface HoldingRow {
  account_id: string
  symbol: string
  shares: number
  avg_cost: number
  manual_price: number | null
  name: string | null
  close: number | null
  date: string | null
}

// ---------- 狀態 ----------

export async function loadState(env: Env, householdId: string) {
  await ensureFx(env)
  const [h, accounts, holdings, milestones, members, plans] = await env.DB.batch([
    env.DB.prepare('SELECT * FROM households WHERE id = ?').bind(householdId),
    env.DB.prepare(
      `SELECT a.*, u.name AS updated_by_name FROM accounts a LEFT JOIN users u ON u.id = a.updated_by
       WHERE a.household_id = ? ORDER BY a.sort, a.created_at`,
    ).bind(householdId),
    env.DB.prepare(
      `SELECT h.account_id, h.symbol, h.shares, h.avg_cost, h.manual_price, p.name, p.close, p.date
       FROM account_holdings h JOIN accounts a ON a.id = h.account_id LEFT JOIN prices p ON p.symbol = h.symbol
       WHERE a.household_id = ? ORDER BY h.symbol`,
    ).bind(householdId),
    env.DB.prepare('SELECT id, date, amount, label FROM milestones WHERE household_id = ? ORDER BY date').bind(householdId),
    env.DB.prepare(
      'SELECT u.id, u.name FROM members m JOIN users u ON u.id = m.user_id WHERE m.household_id = ? ORDER BY m.joined_at',
    ).bind(householdId),
    env.DB.prepare('SELECT id, name, amount, frequency, month, date FROM expense_plans WHERE household_id = ? ORDER BY created_at').bind(householdId),
  ])
  const hh = h.results[0] as Record<string, number & string> | undefined
  if (!hh) throw new ApiError(404, 'no_household', '找不到家庭')
  const fx = await loadFx(env)
  const rateOf = (c: string) => fx[c]?.rate ?? null

  const byAccount = new Map<string, HoldingRow[]>()
  for (const r of holdings.results as unknown as HoldingRow[]) {
    byAccount.set(r.account_id, [...(byAccount.get(r.account_id) ?? []), r])
  }

  const totals = { total: 0, cash: 0, deposit: 0, twStock: 0, usStock: 0, byOwner: {} as Record<string, number> }
  let missingFx = false
  const priceDates: string[] = []

  const list = (accounts.results as unknown as AccountRow[]).map((a) => {
    const items = (byAccount.get(a.id) ?? []).map((r) => {
      const price = r.close ?? r.manual_price ?? r.avg_cost
      const value = r.shares * price
      const cost = r.shares * r.avg_cost
      if (r.date) priceDates.push(r.date)
      return {
        symbol: r.symbol,
        name: r.name ?? r.symbol,
        shares: r.shares,
        avgCost: r.avg_cost,
        close: r.close,
        manualPrice: r.manual_price,
        priceDate: r.date,
        priced: r.close !== null,
        value: round2(value),
        cost: round2(cost),
        gain: round2(value - cost),
      }
    })
    const isStock = a.kind === 'tw_stock' || a.kind === 'us_stock'
    const value = isStock ? items.reduce((s, x) => s + x.value, 0) : a.balance
    const rate = rateOf(a.currency)
    if (rate === null) missingFx = true
    const valueTwd = Math.round(value * (rate ?? 0))

    totals.total += valueTwd
    if (a.kind === 'cash') totals.cash += valueTwd
    if (a.kind === 'deposit') totals.deposit += valueTwd
    if (a.kind === 'tw_stock') totals.twStock += valueTwd
    if (a.kind === 'us_stock') totals.usStock += valueTwd
    const owner = a.owner_id ?? 'joint'
    totals.byOwner[owner] = (totals.byOwner[owner] ?? 0) + valueTwd

    return {
      id: a.id,
      name: a.name,
      kind: a.kind,
      currency: a.currency,
      ownerId: a.owner_id,
      balance: a.balance,
      rate: a.rate,
      startDate: a.start_date,
      maturityDate: a.maturity_date,
      updatedAt: a.updated_at,
      updatedBy: a.updated_by_name ?? '',
      holdings: items,
      value: round2(value),
      valueTwd,
    }
  })

  return {
    householdId,
    settings: {
      goalAmount: hh.goal_amount,
      deadline: hh.deadline,
      returnRate: hh.return_rate,
      monthlyIncome: hh.monthly_income,
      monthlyExpense: hh.monthly_expense,
      reserveMonths: hh.reserve_months,
      liquidMonths: hh.liquid_months,
    },
    members: members.results as unknown as User[],
    accounts: list,
    plans: plans.results,
    milestones: milestones.results,
    fx: Object.fromEntries(Object.entries(fx).filter(([c]) => c !== 'TWD')),
    missingFx,
    totals,
    priceDate: priceDates.length ? priceDates.sort().at(-1)! : null,
  }
}

const round2 = (n: number) => Math.round(n * 100) / 100

/** 存當天快照（台北時間；同一天覆蓋） */
export async function writeSnapshot(env: Env, householdId: string, now = Date.now()) {
  const s = await loadState(env, householdId)
  const detail = s.accounts.map((a) => ({ id: a.id, kind: a.kind, valueTwd: a.valueTwd, holdings: a.holdings.map((x) => ({ symbol: x.symbol, shares: x.shares, close: x.close })) }))
  const safe = s.totals.cash + s.totals.deposit
  await env.DB.prepare(
    `INSERT INTO snapshots (household_id, date, cash, holdings_value, total, holdings_json, updated_at)
     VALUES (?, ?, ?, ?, ?, ?, ?)
     ON CONFLICT(household_id, date) DO UPDATE SET cash = excluded.cash, holdings_value = excluded.holdings_value,
       total = excluded.total, holdings_json = excluded.holdings_json, updated_at = excluded.updated_at`,
  )
    .bind(householdId, taipeiDate(now), safe, s.totals.total - safe, s.totals.total, JSON.stringify(detail), now)
    .run()
  return s
}

export async function listSnapshots(env: Env, user: User) {
  const householdId = await requireHousehold(env, user)
  const rows = await env.DB.prepare(
    'SELECT date, cash, holdings_value AS holdingsValue, total FROM snapshots WHERE household_id = ? ORDER BY date LIMIT 5000',
  )
    .bind(householdId)
    .all()
  return { snapshots: rows.results }
}

// ---------- 帳戶 ----------

async function memberIds(env: Env, householdId: string) {
  const rows = await env.DB.prepare('SELECT user_id FROM members WHERE household_id = ?').bind(householdId).all<{ user_id: string }>()
  return new Set(rows.results.map((r) => r.user_id))
}

async function ownAccount(env: Env, householdId: string, id: string) {
  const a = await env.DB.prepare('SELECT id, kind, currency FROM accounts WHERE id = ? AND household_id = ?')
    .bind(id, householdId)
    .first<{ id: string; kind: Kind; currency: string }>()
  if (!a) throw new ApiError(404, 'not_found', '找不到這個帳戶')
  return a
}

/** 驗證帳戶欄位；partial = 修改時只檢查有給的欄位 */
async function parseAccount(env: Env, householdId: string, body: Record<string, unknown>, existing?: { kind: Kind; currency: string }) {
  const out: Record<string, unknown> = {}
  const kind = (body.kind ?? existing?.kind) as Kind
  if (!KINDS.includes(kind)) throw new ApiError(400, 'invalid_field', '帳戶類型不正確')
  if (existing && body.kind !== undefined && body.kind !== existing.kind) throw new ApiError(400, 'invalid_field', '帳戶類型不能修改')
  if (!existing) out.kind = kind

  if (body.name !== undefined || !existing) {
    const name = typeof body.name === 'string' ? body.name.trim().slice(0, 30) : ''
    if (!name) throw new ApiError(400, 'invalid_field', '帳戶名稱不能空白')
    out.name = name
  }
  if (body.currency !== undefined || !existing) {
    const currency = body.currency ?? (kind === 'us_stock' ? 'USD' : 'TWD')
    if (!isCurrency(currency)) throw new ApiError(400, 'invalid_field', '幣別不正確')
    if (kind === 'tw_stock' && currency !== 'TWD') throw new ApiError(400, 'invalid_field', '台股帳戶只能是台幣')
    if (kind === 'us_stock' && currency !== 'USD') throw new ApiError(400, 'invalid_field', '海外證券帳戶目前只支援美金')
    if (existing && currency !== existing.currency && (kind === 'tw_stock' || kind === 'us_stock')) {
      throw new ApiError(400, 'invalid_field', '證券帳戶不能改幣別')
    }
    out.currency = currency
  }
  if (body.ownerId !== undefined) {
    if (body.ownerId === null) out.owner_id = null
    else if (typeof body.ownerId === 'string' && (await memberIds(env, householdId)).has(body.ownerId)) out.owner_id = body.ownerId
    else throw new ApiError(400, 'invalid_field', '名下的人不正確')
  }
  if (body.balance !== undefined) {
    if (kind === 'tw_stock' || kind === 'us_stock') throw new ApiError(400, 'invalid_field', '證券帳戶請用持股記錄')
    out.balance = numIn(body.balance, 0, 100_000_000_000, '金額')
  }
  if (kind === 'deposit') {
    if (body.rate !== undefined) out.rate = body.rate === null ? null : numIn(body.rate, 0, 0.3, '利率')
    for (const [key, col] of [['startDate', 'start_date'], ['maturityDate', 'maturity_date']] as const) {
      if (body[key] === undefined) continue
      if (body[key] !== null && !isDate(body[key])) throw new ApiError(400, 'invalid_field', '日期不正確')
      out[col] = body[key]
    }
  }
  return out
}

export async function createAccount(env: Env, user: User, body: Record<string, unknown>) {
  const householdId = await requireHousehold(env, user)
  const count = await env.DB.prepare('SELECT COUNT(*) AS n, COALESCE(MAX(sort), -1) AS s FROM accounts WHERE household_id = ?')
    .bind(householdId)
    .first<{ n: number; s: number }>()
  if ((count?.n ?? 0) >= MAX_ACCOUNTS) throw new ApiError(409, 'too_many', `帳戶最多 ${MAX_ACCOUNTS} 個`)
  const fields = await parseAccount(env, householdId, body)
  const now = Date.now()
  const row: Record<string, unknown> = {
    id: newId(),
    household_id: householdId,
    owner_id: null,
    balance: 0,
    sort: (count?.s ?? -1) + 1,
    created_at: now,
    updated_at: now,
    updated_by: user.id,
    ...fields,
  }
  const cols = Object.keys(row)
  await env.DB.prepare(`INSERT INTO accounts (${cols.join(', ')}) VALUES (${cols.map(() => '?').join(', ')})`)
    .bind(...cols.map((c) => row[c]))
    .run()
  return writeSnapshot(env, householdId)
}

export async function updateAccount(env: Env, user: User, id: string, body: Record<string, unknown>) {
  const householdId = await requireHousehold(env, user)
  const existing = await ownAccount(env, householdId, id)
  const fields = await parseAccount(env, householdId, body, existing)
  if (body.sort !== undefined) fields.sort = intIn(body.sort, 0, 1000, '排序')
  const cols = Object.keys(fields)
  if (cols.length) {
    await env.DB.prepare(`UPDATE accounts SET ${cols.map((c) => `${c} = ?`).join(', ')}, updated_at = ?, updated_by = ? WHERE id = ?`)
      .bind(...cols.map((c) => fields[c]), Date.now(), user.id, id)
      .run()
  }
  return writeSnapshot(env, householdId)
}

export async function deleteAccount(env: Env, user: User, id: string) {
  const householdId = await requireHousehold(env, user)
  await ownAccount(env, householdId, id)
  await env.DB.batch([
    env.DB.prepare('DELETE FROM account_holdings WHERE account_id = ?').bind(id),
    env.DB.prepare('DELETE FROM accounts WHERE id = ?').bind(id),
  ])
  return writeSnapshot(env, householdId)
}

// ---------- 持股 ----------

export async function setHolding(env: Env, user: User, accountId: string, symbol: string, body: Record<string, unknown>) {
  const householdId = await requireHousehold(env, user)
  const account = await ownAccount(env, householdId, accountId)
  if (account.kind !== 'tw_stock' && account.kind !== 'us_stock') throw new ApiError(400, 'invalid_field', '這不是證券帳戶')
  const manualPrice = body.manualPrice === undefined || body.manualPrice === null ? null : numIn(body.manualPrice, 0, 1_000_000, '手動價格')

  if (account.kind === 'tw_stock') {
    if (!TW_SYMBOL.test(symbol)) throw new ApiError(400, 'invalid_field', '股票代號不正確')
    const known = await env.DB.prepare("SELECT 1 FROM prices WHERE symbol = ? AND market != 'US'").bind(symbol).first()
    if (!known) throw new ApiError(404, 'unknown_symbol', '找不到這個股票代號')
  } else {
    if (!US_SYMBOL.test(symbol)) throw new ApiError(400, 'invalid_field', '美股代號不正確')
    const known = await env.DB.prepare("SELECT 1 FROM prices WHERE symbol = ? AND market = 'US'").bind(symbol).first()
    if (!known) {
      const q = await fetchUsQuote(symbol).catch(() => null)
      if (q) await saveUsQuote(env, q)
      else if (manualPrice === null) throw new ApiError(404, 'unknown_symbol', '抓不到這個代號的價格，請確認代號，或手動輸入目前價格')
    }
  }

  const shares = numIn(body.shares, 0.0001, 1_000_000_000, '股數')
  if (account.kind === 'tw_stock' && !Number.isInteger(shares)) throw new ApiError(400, 'invalid_field', '台股股數要是整數')
  const avgCost = numIn(body.avgCost, 0, 1_000_000, '平均成本')
  await env.DB.prepare(
    `INSERT INTO account_holdings (account_id, symbol, shares, avg_cost, manual_price, updated_at) VALUES (?, ?, ?, ?, ?, ?)
     ON CONFLICT(account_id, symbol) DO UPDATE SET shares = excluded.shares, avg_cost = excluded.avg_cost,
       manual_price = excluded.manual_price, updated_at = excluded.updated_at`,
  )
    .bind(accountId, symbol, shares, avgCost, manualPrice, Date.now())
    .run()
  await env.DB.prepare('UPDATE accounts SET updated_at = ?, updated_by = ? WHERE id = ?').bind(Date.now(), user.id, accountId).run()
  return writeSnapshot(env, householdId)
}

export async function deleteHolding(env: Env, user: User, accountId: string, symbol: string) {
  const householdId = await requireHousehold(env, user)
  await ownAccount(env, householdId, accountId)
  await env.DB.prepare('DELETE FROM account_holdings WHERE account_id = ? AND symbol = ?').bind(accountId, symbol).run()
  return writeSnapshot(env, householdId)
}

export async function searchSecurities(env: Env, q: string, market: string) {
  if (market === 'US') {
    const sym = q.trim().toUpperCase()
    if (!US_SYMBOL.test(sym)) return { results: [] }
    let row = await env.DB.prepare("SELECT symbol, name, market, close, date FROM prices WHERE symbol = ? AND market = 'US'").bind(sym).first()
    if (!row) {
      const quote = await fetchUsQuote(sym).catch(() => null)
      if (quote) {
        await saveUsQuote(env, quote)
        row = { ...quote, market: 'US' }
      }
    }
    return { results: row ? [row] : [] }
  }
  const term = q.replace(/[%_]/g, '').trim().slice(0, 20)
  if (!term) return { results: [] }
  const rows = await env.DB.prepare(
    `SELECT symbol, name, market, close, date FROM prices
     WHERE market != 'US' AND (symbol LIKE ?1 || '%' OR name LIKE '%' || ?1 || '%')
     ORDER BY (symbol = ?1) DESC, length(symbol), symbol LIMIT 20`,
  )
    .bind(term)
    .all()
  return { results: rows.results }
}

// ---------- 支出計畫 ----------

function parsePlan(body: Record<string, unknown>) {
  const name = typeof body.name === 'string' ? body.name.trim().slice(0, 30) : ''
  if (!name) throw new ApiError(400, 'invalid_field', '名稱不能空白')
  const amount = intIn(body.amount, 1, 100_000_000_000, '金額')
  const frequency = body.frequency
  if (frequency === 'monthly') return { name, amount, frequency, month: null, date: null }
  if (frequency === 'yearly') return { name, amount, frequency, month: intIn(body.month, 1, 12, '月份'), date: null }
  if (frequency === 'once') {
    if (!isDate(body.date)) throw new ApiError(400, 'invalid_field', '日期不正確')
    return { name, amount, frequency, month: null, date: body.date }
  }
  throw new ApiError(400, 'invalid_field', '頻率不正確')
}

export async function addPlan(env: Env, user: User, body: Record<string, unknown>) {
  const householdId = await requireHousehold(env, user)
  const n = await env.DB.prepare('SELECT COUNT(*) AS n FROM expense_plans WHERE household_id = ?').bind(householdId).first<{ n: number }>()
  if ((n?.n ?? 0) >= MAX_PLANS) throw new ApiError(409, 'too_many', `支出計畫最多 ${MAX_PLANS} 筆`)
  const p = parsePlan(body)
  await env.DB.prepare('INSERT INTO expense_plans (id, household_id, name, amount, frequency, month, date, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)')
    .bind(newId(), householdId, p.name, p.amount, p.frequency, p.month, p.date, Date.now())
    .run()
  return loadState(env, householdId)
}

export async function updatePlan(env: Env, user: User, id: string, body: Record<string, unknown>) {
  const householdId = await requireHousehold(env, user)
  const p = parsePlan(body)
  const r = await env.DB.prepare('UPDATE expense_plans SET name = ?, amount = ?, frequency = ?, month = ?, date = ? WHERE id = ? AND household_id = ?')
    .bind(p.name, p.amount, p.frequency, p.month, p.date, id, householdId)
    .run()
  if (!r.meta.changes) throw new ApiError(404, 'not_found', '找不到這筆支出計畫')
  return loadState(env, householdId)
}

export async function deletePlan(env: Env, user: User, id: string) {
  const householdId = await requireHousehold(env, user)
  await env.DB.prepare('DELETE FROM expense_plans WHERE id = ? AND household_id = ?').bind(id, householdId).run()
  return loadState(env, householdId)
}
