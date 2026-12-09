import { verifyAppleToken } from './apple'
import { loadState } from './accounts'
import { sendCode } from './mail'
import { ApiError, type Env, intIn, isDate, newId, numIn, randomToken, sha256Hex, taipeiDate } from './util'

export interface User {
  id: string
  name: string
}

const DAY = 86_400_000
const INVITE_TTL = DAY
const MAX_MEMBERS = 2
const MAX_MILESTONES = 50
const SYMBOL = /^(\d{4}|00\d{3,4}[A-Z]?)$/

// ---------- 登入 ----------

export async function signIn(env: Env, body: Record<string, unknown>) {
  const token = typeof body.identityToken === 'string' ? body.identityToken : ''
  let sub: string | null = null
  if (env.DEV_MODE === '1' && /^dev:[\w-]{1,40}$/.test(token)) sub = `dev-${token.slice(4)}`
  else if (token) sub = await verifyAppleToken(token, env.APPLE_AUDIENCE)
  if (!sub) throw new ApiError(401, 'invalid_token', 'Apple 登入驗證失敗')

  // Apple 只在第一次登入時給名字
  const name = typeof body.name === 'string' ? body.name.trim().slice(0, 40) : ''
  const now = Date.now()
  let user = await env.DB.prepare('SELECT id, name FROM users WHERE apple_sub = ?').bind(sub).first<User>()
  if (!user) {
    user = { id: newId(), name }
    await env.DB.prepare('INSERT INTO users (id, apple_sub, name, created_at) VALUES (?, ?, ?, ?)')
      .bind(user.id, sub, name, now)
      .run()
  } else if (name && !user.name) {
    await env.DB.prepare('UPDATE users SET name = ? WHERE id = ?').bind(name, user.id).run()
    user.name = name
  }

  const session = randomToken()
  const expiresAt = now + Number(env.SESSION_DAYS || '180') * DAY
  await env.DB.prepare('INSERT INTO sessions (token_hash, user_id, created_at, expires_at) VALUES (?, ?, ?, ?)')
    .bind(await sha256Hex(session), user.id, now, expiresAt)
    .run()
  return { token: session, expiresAt, user }
}

// ---------- Email 驗證碼登入 ----------

const EMAIL = /^[^\s@]{1,64}@[^\s@]{1,190}\.[^\s@]{2,}$/
const CODE_TTL = 10 * 60_000

function parseEmail(v: unknown): string {
  const email = typeof v === 'string' ? v.trim().toLowerCase() : ''
  if (!EMAIL.test(email)) throw new ApiError(400, 'invalid_email', 'Email 格式不正確')
  return email
}

function randomCode(): string {
  const buf = new Uint32Array(1)
  do crypto.getRandomValues(buf)
  while (buf[0] >= 4_294_000_000)
  return String(buf[0] % 1_000_000).padStart(6, '0')
}

/** 時間窗內第 N 次呼叫；超過 limit 回 false。每次呼叫都會計數。 */
export async function allow(env: Env, key: string, limit: number, windowMs: number, now = Date.now()): Promise<boolean> {
  const row = await env.DB.prepare(
    `INSERT INTO rate_limits (key, window_start, count) VALUES (?1, ?2, 1)
     ON CONFLICT(key) DO UPDATE SET
       count = CASE WHEN ?2 - window_start >= ?3 THEN 1 ELSE count + 1 END,
       window_start = CASE WHEN ?2 - window_start >= ?3 THEN ?2 ELSE window_start END
     RETURNING count`,
  )
    .bind(key, now, windowMs)
    .first<{ count: number }>()
  return (row?.count ?? 1) <= limit
}

export async function requestEmailCode(env: Env, body: Record<string, unknown>, ip = 'unknown') {
  const email = parseEmail(body.email)
  const now = Date.now()
  // 同一個來源一小時最多 20 封；全站一天最多 300 封（保護寄信額度與寄件網域的信譽）
  if (!(await allow(env, `code:ip:${ip}`, 20, 3600_000, now)) || !(await allow(env, 'code:all', 300, 86_400_000, now))) {
    throw new ApiError(429, 'too_many', '寄太多次了，請稍後再試')
  }
  const prev = await env.DB.prepare('SELECT sent_count, window_start FROM login_codes WHERE email = ?').bind(email)
    .first<{ sent_count: number; window_start: number }>()
  const inWindow = prev && now - prev.window_start < 3600_000
  if (inWindow && prev.sent_count >= 5) throw new ApiError(429, 'too_many', '寄太多次了，請一小時後再試')
  const code = randomCode()
  await env.DB.prepare(
    `INSERT INTO login_codes (email, code_hash, expires_at, attempts, sent_count, window_start) VALUES (?, ?, ?, 0, ?, ?)
     ON CONFLICT(email) DO UPDATE SET code_hash = excluded.code_hash, expires_at = excluded.expires_at, attempts = 0,
       sent_count = excluded.sent_count, window_start = excluded.window_start`,
  ).bind(email, await sha256Hex(`${email}:${code}`), now + CODE_TTL, inWindow ? prev.sent_count + 1 : 1, inWindow ? prev.window_start : now).run()
  if (!(await sendCode(env, email, code))) throw new ApiError(503, 'mail_unavailable', '目前無法寄信，請稍後再試')
  return env.DEV_MODE === '1' ? { ok: true, devCode: code } : { ok: true }
}

export async function verifyEmailCode(env: Env, body: Record<string, unknown>) {
  const email = parseEmail(body.email)
  const code = typeof body.code === 'string' ? body.code.trim() : ''
  const row = await env.DB.prepare('SELECT code_hash, expires_at, attempts FROM login_codes WHERE email = ?').bind(email)
    .first<{ code_hash: string; expires_at: number; attempts: number }>()
  if (!row || row.expires_at < Date.now() || row.attempts >= 5) throw new ApiError(401, 'code_expired', '驗證碼已失效，請重新寄送')
  if ((await sha256Hex(`${email}:${code}`)) !== row.code_hash) {
    await env.DB.prepare('UPDATE login_codes SET attempts = attempts + 1 WHERE email = ?').bind(email).run()
    throw new ApiError(401, 'wrong_code', '驗證碼不正確')
  }
  await env.DB.prepare('UPDATE login_codes SET expires_at = 0 WHERE email = ?').bind(email).run()
  const name = typeof body.name === 'string' ? body.name.trim().slice(0, 40) : ''
  let user = await env.DB.prepare('SELECT id, name FROM users WHERE email = ?').bind(email).first<User>()
  if (!user) {
    user = { id: newId(), name }
    await env.DB.prepare('INSERT INTO users (id, apple_sub, email, name, created_at) VALUES (?, ?, ?, ?, ?)')
      .bind(user.id, `email:${email}`, email, name, Date.now()).run()
  } else if (name && !user.name) {
    await env.DB.prepare('UPDATE users SET name = ? WHERE id = ?').bind(name, user.id).run()
    user.name = name
  }
  return createSession(env, user)
}

async function createSession(env: Env, user: User) {
  const now = Date.now()
  const session = randomToken()
  const expiresAt = now + Number(env.SESSION_DAYS || '180') * DAY
  await env.DB.prepare('INSERT INTO sessions (token_hash, user_id, created_at, expires_at) VALUES (?, ?, ?, ?)')
    .bind(await sha256Hex(session), user.id, now, expiresAt).run()
  return { token: session, expiresAt, user }
}

export async function authenticate(env: Env, request: Request): Promise<User> {
  const m = /^Bearer (\S+)$/.exec(request.headers.get('authorization') ?? '')
  if (m) {
    const user = await env.DB.prepare(
      `SELECT u.id, u.name FROM sessions s JOIN users u ON u.id = s.user_id
       WHERE s.token_hash = ? AND s.expires_at > ?`,
    )
      .bind(await sha256Hex(m[1]), Date.now())
      .first<User>()
    if (user) return user
  }
  throw new ApiError(401, 'unauthorized', '請重新登入')
}

export async function signOut(env: Env, request: Request) {
  const m = /^Bearer (\S+)$/.exec(request.headers.get('authorization') ?? '')
  if (m) await env.DB.prepare('DELETE FROM sessions WHERE token_hash = ?').bind(await sha256Hex(m[1])).run()
}

export async function updateName(env: Env, user: User, body: Record<string, unknown>) {
  const name = typeof body.name === 'string' ? body.name.trim().slice(0, 40) : ''
  if (!name) throw new ApiError(400, 'invalid_field', '名字不正確')
  await env.DB.prepare('UPDATE users SET name = ? WHERE id = ?').bind(name, user.id).run()
  return { user: { ...user, name } }
}

// ---------- 家庭 ----------

export async function householdOf(env: Env, user: User): Promise<string | null> {
  const row = await env.DB.prepare('SELECT household_id FROM members WHERE user_id = ?').bind(user.id).first<{ household_id: string }>()
  return row?.household_id ?? null
}

export async function requireHousehold(env: Env, user: User): Promise<string> {
  const id = await householdOf(env, user)
  if (!id) throw new ApiError(409, 'no_household', '還沒有加入家庭')
  return id
}

export async function createHousehold(env: Env, user: User, body: Record<string, unknown>) {
  if (await householdOf(env, user)) throw new ApiError(409, 'already_in_household', '你已經在一個家庭裡了')
  if (!isDate(body.deadline)) throw new ApiError(400, 'invalid_field', '截止日不正確')
  const id = newId()
  const now = Date.now()
  await env.DB.batch([
    env.DB.prepare('INSERT INTO households (id, deadline, created_at) VALUES (?, ?, ?)').bind(id, body.deadline, now),
    env.DB.prepare('INSERT INTO members (user_id, household_id, joined_at) VALUES (?, ?, ?)').bind(user.id, id, now),
  ])
  if (body.goalAmount !== undefined) await updateSettings(env, id, { goalAmount: body.goalAmount })
  return loadState(env, id)
}

const SETTINGS: Record<string, { column: string; parse: (v: unknown) => unknown }> = {
  goalAmount: { column: 'goal_amount', parse: (v) => intIn(v, 1, 100_000_000_000, '目標金額') },
  deadline: {
    column: 'deadline',
    parse: (v) => {
      if (!isDate(v)) throw new ApiError(400, 'invalid_field', '截止日不正確')
      return v
    },
  },
  returnRate: { column: 'return_rate', parse: (v) => numIn(v, -0.5, 0.5, '年報酬率') },
  monthlyIncome: { column: 'monthly_income', parse: (v) => intIn(v, 0, 100_000_000, '每月收入') },
  liquidMonths: { column: 'liquid_months', parse: (v) => intIn(v, 0, 24, '隨時可動用月數') },
  monthlyExpense: { column: 'monthly_expense', parse: (v) => intIn(v, 0, 100_000_000, '每月生活費') },
  reserveMonths: { column: 'reserve_months', parse: (v) => intIn(v, 0, 60, '預備金月數') },
}

export async function updateSettings(env: Env, householdId: string, body: Record<string, unknown>) {
  const sets: string[] = []
  const values: unknown[] = []
  for (const [key, def] of Object.entries(SETTINGS)) {
    if (body[key] === undefined) continue
    sets.push(`${def.column} = ?`)
    values.push(def.parse(body[key]))
  }
  if (sets.length) {
    await env.DB.prepare(`UPDATE households SET ${sets.join(', ')} WHERE id = ?`)
      .bind(...values, householdId)
      .run()
  }
  return loadState(env, householdId)
}

export async function createInvite(env: Env, user: User) {
  const householdId = await requireHousehold(env, user)
  const count = await memberCount(env, householdId)
  if (count >= MAX_MEMBERS) throw new ApiError(409, 'household_full', '家庭已經有 2 位成員')
  const token = randomToken(24)
  const now = Date.now()
  await env.DB.prepare('INSERT INTO invites (token_hash, household_id, created_by, created_at, expires_at) VALUES (?, ?, ?, ?, ?)')
    .bind(await sha256Hex(token), householdId, user.id, now, now + INVITE_TTL)
    .run()
  return { url: `${env.PUBLIC_BASE_URL}/invite/${token}`, expiresAt: now + INVITE_TTL }
}

async function memberCount(env: Env, householdId: string) {
  const row = await env.DB.prepare('SELECT COUNT(*) AS n FROM members WHERE household_id = ?').bind(householdId).first<{ n: number }>()
  return row?.n ?? 0
}

export async function acceptInvite(env: Env, user: User, body: Record<string, unknown>) {
  const token = typeof body.token === 'string' ? body.token : ''
  const invite = token
    ? await env.DB.prepare('SELECT household_id, expires_at, used_at FROM invites WHERE token_hash = ?')
        .bind(await sha256Hex(token))
        .first<{ household_id: string; expires_at: number; used_at: number | null }>()
    : null
  if (!invite || invite.used_at || invite.expires_at < Date.now()) {
    throw new ApiError(410, 'invite_invalid', '邀請連結已失效，請對方重新產生')
  }

  const current = await householdOf(env, user)
  if (current === invite.household_id) return loadState(env, current)
  if (current) {
    // 自己先建了一個空家庭（只有自己、沒有任何資料）：自動丟掉，改加入對方的
    const alone = (await memberCount(env, current)) === 1
    const hasData = await env.DB.prepare(
      `SELECT (SELECT COUNT(*) FROM accounts WHERE household_id = ?1) + (SELECT COUNT(*) FROM expense_plans WHERE household_id = ?1)
        + (SELECT COUNT(*) FROM milestones WHERE household_id = ?1) AS n`,
    )
      .bind(current)
      .first<{ n: number }>()
    if (!alone || (hasData?.n ?? 0) > 0) {
      throw new ApiError(409, 'already_in_household', '你已經在另一個有資料的家庭裡，無法加入')
    }
    await env.DB.prepare('DELETE FROM households WHERE id = ?').bind(current).run()
    await env.DB.prepare('DELETE FROM members WHERE user_id = ?').bind(user.id).run()
  }
  if ((await memberCount(env, invite.household_id)) >= MAX_MEMBERS) {
    throw new ApiError(409, 'household_full', '家庭已經有 2 位成員')
  }
  const now = Date.now()
  await env.DB.batch([
    env.DB.prepare('UPDATE invites SET used_at = ? WHERE token_hash = ?').bind(now, await sha256Hex(token)),
    env.DB.prepare('INSERT INTO members (user_id, household_id, joined_at) VALUES (?, ?, ?)').bind(user.id, invite.household_id, now),
  ])
  return loadState(env, invite.household_id)
}

// ---------- 小目標 ----------

function parseMilestone(body: Record<string, unknown>) {
  if (!isDate(body.date)) throw new ApiError(400, 'invalid_field', '日期不正確')
  const amount = intIn(body.amount, 1, 100_000_000_000, '金額')
  const label = typeof body.label === 'string' ? body.label.trim().slice(0, 40) : ''
  return { date: body.date, amount, label }
}

export async function addMilestones(env: Env, user: User, body: Record<string, unknown>) {
  const householdId = await requireHousehold(env, user)
  const raw = Array.isArray(body.items) ? body.items : [body]
  const items = raw.map((x) => parseMilestone((x ?? {}) as Record<string, unknown>))
  const existing = await env.DB.prepare('SELECT COUNT(*) AS n FROM milestones WHERE household_id = ?').bind(householdId).first<{ n: number }>()
  if ((existing?.n ?? 0) + items.length > MAX_MILESTONES) throw new ApiError(409, 'too_many', `小目標最多 ${MAX_MILESTONES} 個`)
  const now = Date.now()
  if (items.length) {
    await env.DB.batch(
      items.map((m) =>
        env.DB.prepare('INSERT INTO milestones (id, household_id, date, amount, label, created_at) VALUES (?, ?, ?, ?, ?, ?)')
          .bind(newId(), householdId, m.date, m.amount, m.label, now),
      ),
    )
  }
  return loadState(env, householdId)
}

export async function updateMilestone(env: Env, user: User, id: string, body: Record<string, unknown>) {
  const householdId = await requireHousehold(env, user)
  const m = parseMilestone(body)
  const r = await env.DB.prepare('UPDATE milestones SET date = ?, amount = ?, label = ? WHERE id = ? AND household_id = ?')
    .bind(m.date, m.amount, m.label, id, householdId)
    .run()
  if (!r.meta.changes) throw new ApiError(404, 'not_found', '找不到這個小目標')
  return loadState(env, householdId)
}

export async function deleteMilestone(env: Env, user: User, id: string) {
  const householdId = await requireHousehold(env, user)
  await env.DB.prepare('DELETE FROM milestones WHERE id = ? AND household_id = ?').bind(id, householdId).run()
  return loadState(env, householdId)
}
