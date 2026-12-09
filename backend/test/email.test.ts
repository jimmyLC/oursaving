import { beforeEach, describe, expect, it } from 'vitest'
import { call, resetDb } from './helpers'

beforeEach(resetDb)

describe('email login', () => {
  it('signs in with a code, keeps the name, and rejects reuse and wrong codes', async () => {
    const r = await call('POST', '/v1/auth/email/request', { body: { email: 'Alice@Example.com ' } })
    expect(r.status).toBe(200)
    expect((await call('POST', '/v1/auth/email/verify', { body: { email: 'alice@example.com', code: '000000x' } })).status).toBe(401)
    const ok = await call('POST', '/v1/auth/email/verify', { body: { email: 'alice@example.com', code: r.json.devCode, name: 'Alice' } })
    expect(ok.status).toBe(200)
    expect(ok.json.user.name).toBe('Alice')
    expect((await call('GET', '/v1/me', { token: ok.json.token })).status).toBe(200)
    expect((await call('POST', '/v1/auth/email/verify', { body: { email: 'alice@example.com', code: r.json.devCode } })).status).toBe(401)
    const again = await call('POST', '/v1/auth/email/request', { body: { email: 'alice@example.com' } })
    const second = await call('POST', '/v1/auth/email/verify', { body: { email: 'alice@example.com', code: again.json.devCode } })
    expect(second.json.user.id).toBe(ok.json.user.id)
  })

  it('locks a code after 5 wrong tries and limits sends per hour', async () => {
    const r = await call('POST', '/v1/auth/email/request', { body: { email: 'a@b.co' } })
    for (let i = 0; i < 5; i++) await call('POST', '/v1/auth/email/verify', { body: { email: 'a@b.co', code: 'bad' } })
    expect((await call('POST', '/v1/auth/email/verify', { body: { email: 'a@b.co', code: r.json.devCode } })).json.error.code).toBe('code_expired')
    for (let i = 0; i < 4; i++) await call('POST', '/v1/auth/email/request', { body: { email: 'a@b.co' } })
    expect((await call('POST', '/v1/auth/email/request', { body: { email: 'a@b.co' } })).status).toBe(429)
    expect((await call('POST', '/v1/auth/email/request', { body: { email: 'nope' } })).status).toBe(400)
  })

  it('invite page links to the app', async () => {
    const page = await call('GET', '/invite/abc123')
    expect(page.json).toContain('oursaving://invite/abc123')
  })

  it('limits code requests per source address and in total', async () => {
    for (let i = 0; i < 20; i++) {
      const r = await call('POST', '/v1/auth/email/request', { body: { email: `u${i}@example.com` }, ip: '203.0.113.9' })
      expect(r.status).toBe(200)
    }
    const blocked = await call('POST', '/v1/auth/email/request', { body: { email: 'u99@example.com' }, ip: '203.0.113.9' })
    expect(blocked.status).toBe(429)
    // 別的來源不受影響
    expect((await call('POST', '/v1/auth/email/request', { body: { email: 'other@example.com' }, ip: '198.51.100.4' })).status).toBe(200)
  })

  it('allow() resets after the window', async () => {
    const { allow } = await import('../src/api')
    const { env } = await import('./helpers')
    expect(await allow(env, 'k', 2, 1000, 0)).toBe(true)
    expect(await allow(env, 'k', 2, 1000, 10)).toBe(true)
    expect(await allow(env, 'k', 2, 1000, 20)).toBe(false)
    expect(await allow(env, 'k', 2, 1000, 1500)).toBe(true)
  })
})
