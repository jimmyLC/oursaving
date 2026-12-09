import { describe, expect, it } from 'vitest'
import { type AppleJwk, verifyAppleToken } from '../src/apple'
import { parseTpex, parseTwse, rocToIso } from '../src/prices'

const b64url = (bytes: Uint8Array) => btoa(String.fromCharCode(...bytes)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '')
const enc = (o: unknown) => b64url(new TextEncoder().encode(JSON.stringify(o)))

async function makeKey() {
  const pair = (await crypto.subtle.generateKey(
    { name: 'RSASSA-PKCS1-v1_5', modulusLength: 2048, publicExponent: new Uint8Array([1, 0, 1]), hash: 'SHA-256' },
    true,
    ['sign', 'verify'],
  )) as CryptoKeyPair
  const jwk = (await crypto.subtle.exportKey('jwk', pair.publicKey)) as JsonWebKey
  const pub: AppleJwk = { kty: 'RSA', kid: 'k1', alg: 'RS256', n: jwk.n!, e: jwk.e! }
  const sign = async (payload: Record<string, unknown>, kid = 'k1') => {
    const head = `${enc({ alg: 'RS256', kid })}.${enc(payload)}`
    const sig = await crypto.subtle.sign('RSASSA-PKCS1-v1_5', pair.privateKey, new TextEncoder().encode(head))
    return `${head}.${b64url(new Uint8Array(sig))}`
  }
  return { pub, sign }
}

describe('verifyAppleToken', () => {
  const now = 1_800_000_000
  const good = { iss: 'https://appleid.apple.com', aud: 'com.example.gather', exp: now + 600, sub: 'apple-user-1' }

  it('accepts a valid token and returns sub', async () => {
    const { pub, sign } = await makeKey()
    const token = await sign(good)
    expect(await verifyAppleToken(token, 'com.example.gather', async () => [pub], now)).toBe('apple-user-1')
  })

  it('rejects wrong audience, issuer, expiry, unknown key and forged signature', async () => {
    const { pub, sign } = await makeKey()
    const other = await makeKey()
    const keys = async () => [pub]
    const v = (t: string) => verifyAppleToken(t, 'com.example.gather', keys, now)
    expect(await v(await sign({ ...good, aud: 'com.other.app' }))).toBeNull()
    expect(await v(await sign({ ...good, iss: 'https://evil.example' }))).toBeNull()
    expect(await v(await sign({ ...good, exp: now - 1 }))).toBeNull()
    expect(await v(await sign(good, 'unknown-kid'))).toBeNull()
    expect(await v(await other.sign(good))).toBeNull()
    expect(await v('not.a.jwt')).toBeNull()
  })
})

describe('price parsing', () => {
  it('converts ROC dates', () => {
    expect(rocToIso('1151208')).toBe('2026-12-08')
    expect(rocToIso('991231')).toBe('2010-12-31')
    expect(rocToIso('abc')).toBeNull()
  })

  it('keeps stocks and ETFs, drops warrants and missing prices', () => {
    const twse = parseTwse([
      { Date: '1151208', Code: '0050', Name: '元大台灣50', ClosingPrice: '91.30' },
      { Date: '1151208', Code: '00400A', Name: '主動國泰動能高息', ClosingPrice: '11.06' },
      { Date: '1151208', Code: '2330', Name: '台積電', ClosingPrice: '1,500.00' },
      { Date: '1151208', Code: '030001', Name: '某權證', ClosingPrice: '1.2' },
      { Date: '1151208', Code: '1234', Name: '沒成交', ClosingPrice: '' },
    ])
    expect(twse.map((r) => [r.symbol, r.close])).toEqual([
      ['0050', 91.3],
      ['00400A', 11.06],
      ['2330', 1500],
    ])
    const tpex = parseTpex([
      { Date: '1151209', SecuritiesCompanyCode: '00679B', CompanyName: '元大美債20年', Close: '26.35' },
      { Date: '1151209', SecuritiesCompanyCode: '7000123', CompanyName: '權證', Close: '0.5' },
      { Date: '1151209', SecuritiesCompanyCode: '6488', CompanyName: '環球晶', Close: '----' },
    ])
    expect(tpex).toEqual([{ symbol: '00679B', name: '元大美債20年', market: 'TPEX', close: 26.35, date: '2026-12-09' }])
  })
})

describe('market data', async () => {
  const { toTwdRates, parseYahooChart } = await import('../src/market')

  it('turns USD-based rates into TWD per unit', () => {
    const r = toTwdRates({ USD: 1, TWD: 32, JPY: 160, EUR: 0.9, SGD: 1.3 })
    expect(r).toEqual({ TWD: 1, USD: 32, JPY: 0.2, EUR: 35.5556, SGD: 24.6154 })
    expect(toTwdRates({ USD: 1 })).toEqual({})
  })

  it('parses a Yahoo chart response and rejects non-USD or empty ones', () => {
    const body = { chart: { result: [{ meta: { symbol: 'VT', currency: 'USD', regularMarketPrice: 150.06, regularMarketTime: 1796838877, longName: 'Vanguard Total World' } }] } }
    expect(parseYahooChart(body)).toMatchObject({ symbol: 'VT', close: 150.06, name: 'Vanguard Total World' })
    expect(parseYahooChart({ chart: { result: [{ meta: { ...body.chart.result[0].meta, currency: 'JPY' } }] } })).toBeNull()
    expect(parseYahooChart({ chart: { result: [] } })).toBeNull()
  })
})
