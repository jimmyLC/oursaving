// 驗證 Sign in with Apple 的 identity token（RS256 JWT）。
// 規則：https://developer.apple.com/documentation/signinwithapple/verifying-a-user

export interface AppleJwk {
  kty: string
  kid: string
  use?: string
  alg?: string
  n: string
  e: string
}

export type KeyFetcher = () => Promise<AppleJwk[]>

let cache: { keys: AppleJwk[]; at: number } | null = null

export const fetchAppleKeys: KeyFetcher = async () => {
  if (cache && Date.now() - cache.at < 3600_000) return cache.keys
  const res = await fetch('https://appleid.apple.com/auth/keys')
  if (!res.ok) throw new Error(`apple keys ${res.status}`)
  const body = (await res.json()) as { keys: AppleJwk[] }
  cache = { keys: body.keys, at: Date.now() }
  return body.keys
}

function b64urlDecode(s: string): Uint8Array {
  const pad = s.length % 4 === 0 ? '' : '='.repeat(4 - (s.length % 4))
  const bin = atob(s.replace(/-/g, '+').replace(/_/g, '/') + pad)
  return Uint8Array.from(bin, (c) => c.charCodeAt(0))
}

const decodeJson = (s: string) => JSON.parse(new TextDecoder().decode(b64urlDecode(s)))

/** 成功回傳 Apple 使用者 ID（sub），失敗回 null。 */
export async function verifyAppleToken(
  token: string,
  audience: string,
  getKeys: KeyFetcher = fetchAppleKeys,
  nowSec = Math.floor(Date.now() / 1000),
): Promise<string | null> {
  const parts = token.split('.')
  if (parts.length !== 3) return null
  let header: { kid?: string; alg?: string }
  let payload: { iss?: string; aud?: string | string[]; exp?: number; sub?: string }
  try {
    header = decodeJson(parts[0])
    payload = decodeJson(parts[1])
  } catch {
    return null
  }
  if (header.alg !== 'RS256' || !header.kid) return null

  let jwk = (await getKeys()).find((k) => k.kid === header.kid)
  if (!jwk && getKeys === fetchAppleKeys) {
    cache = null // Apple 換了金鑰：重抓一次
    jwk = (await getKeys()).find((k) => k.kid === header.kid)
  }
  if (!jwk) return null

  const key = await crypto.subtle.importKey(
    'jwk',
    { kty: jwk.kty, n: jwk.n, e: jwk.e, alg: 'RS256', ext: true },
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
    false,
    ['verify'],
  )
  const ok = await crypto.subtle.verify(
    'RSASSA-PKCS1-v1_5',
    key,
    b64urlDecode(parts[2]),
    new TextEncoder().encode(`${parts[0]}.${parts[1]}`),
  )
  if (!ok) return null

  const auds = Array.isArray(payload.aud) ? payload.aud : [payload.aud]
  if (payload.iss !== 'https://appleid.apple.com') return null
  if (!auds.includes(audience)) return null
  if (typeof payload.exp !== 'number' || payload.exp <= nowSec) return null
  if (typeof payload.sub !== 'string' || !payload.sub) return null
  return payload.sub
}
