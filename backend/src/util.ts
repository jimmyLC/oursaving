export interface Env {
  DB: D1Database
  APPLE_AUDIENCE: string
  APP_ID: string
  PUBLIC_BASE_URL: string
  SESSION_DAYS: string
  MAIL_FROM: string
  RESEND_API_KEY?: string
  /** 只能在 .dev.vars／測試設定：允許 "dev:<名字>" 假登入 */
  DEV_MODE?: string
}

/** 回給 App 的錯誤：`{ "error": { "code", "message" } }` */
export class ApiError extends Error {
  constructor(public status: number, public code: string, message: string) {
    super(message)
  }
}

export function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' },
  })
}

export async function readJson(request: Request, maxBytes = 16_384): Promise<Record<string, unknown>> {
  const length = Number(request.headers.get('content-length') ?? 0)
  if (length > maxBytes) throw new ApiError(413, 'too_large', '內容太大')
  try {
    const body = await request.json()
    if (body && typeof body === 'object' && !Array.isArray(body)) return body as Record<string, unknown>
  } catch {
    // 下面統一回錯
  }
  throw new ApiError(400, 'bad_request', '內容格式不正確')
}

const enc = new TextEncoder()
const hex = (buf: ArrayBuffer) => [...new Uint8Array(buf)].map((b) => b.toString(16).padStart(2, '0')).join('')

export async function sha256Hex(text: string): Promise<string> {
  return hex(await crypto.subtle.digest('SHA-256', enc.encode(text)))
}

/** 隨機 URL-safe token（預設 256 bits） */
export function randomToken(byteLength = 32): string {
  const bytes = crypto.getRandomValues(new Uint8Array(byteLength))
  return btoa(String.fromCharCode(...bytes)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '')
}

export const newId = () => crypto.randomUUID()

/** 台北時間的日期 YYYY-MM-DD */
export function taipeiDate(ms = Date.now()): string {
  return new Date(ms + 8 * 3600_000).toISOString().slice(0, 10)
}

export function isDate(v: unknown): v is string {
  if (typeof v !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(v)) return false
  const d = new Date(`${v}T00:00:00Z`)
  return !Number.isNaN(d.getTime()) && d.toISOString().slice(0, 10) === v
}

/** 整數金額或數量，範圍內才接受 */
export function intIn(v: unknown, min: number, max: number, field: string): number {
  if (typeof v !== 'number' || !Number.isInteger(v) || v < min || v > max) {
    throw new ApiError(400, 'invalid_field', `${field} 不正確`)
  }
  return v
}

export function numIn(v: unknown, min: number, max: number, field: string): number {
  if (typeof v !== 'number' || !Number.isFinite(v) || v < min || v > max) {
    throw new ApiError(400, 'invalid_field', `${field} 不正確`)
  }
  return v
}
