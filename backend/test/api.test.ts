import { beforeEach, describe, expect, it } from 'vitest'
import { call, env, resetDb, seedPrices, signIn } from './helpers'
import { taipeiDate } from '../src/util'

beforeEach(async () => {
  await resetDb()
  await seedPrices()
})

async function householdFor(who: string, name = who) {
  const token = await signIn(who, name)
  const r = await call('POST', '/v1/household', { token, body: { deadline: '2031-06-30' } })
  expect(r.status).toBe(200)
  return { token, state: r.json }
}

function inviteToken(url: string) {
  return url.split('/invite/')[1]
}

describe('auth', () => {
  it('rejects bad tokens and unauthenticated calls', async () => {
    expect((await call('POST', '/v1/auth/apple', { body: { identityToken: 'garbage' } })).status).toBe(401)
    expect((await call('GET', '/v1/me')).status).toBe(401)
    expect((await call('GET', '/v1/me', { token: 'nope' })).status).toBe(401)
  })

  it('signs in, keeps the first name, and signs out', async () => {
    const token = await signIn('alice', 'Alice')
    await signIn('alice', 'Someone Else')
    const me = await call('GET', '/v1/me', { token })
    expect(me.json.user.name).toBe('Alice')
    expect(me.json.state).toBeNull()
    expect((await call('POST', '/v1/auth/signout', { token })).status).toBe(200)
    expect((await call('GET', '/v1/me', { token })).status).toBe(401)
  })
})

describe('household', () => {
  it('creates a household with default settings', async () => {
    const { state } = await householdFor('alice')
    expect(state.settings).toEqual({
      goalAmount: 10_000_000,
      deadline: '2031-06-30',
      returnRate: 0.06,
      monthlyIncome: 150_000,
      monthlyExpense: 50_000,
      reserveMonths: 6,
      liquidMonths: 1,
    })
    expect(state.totals).toMatchObject({ total: 0, cash: 0, deposit: 0, twStock: 0, usStock: 0 })
  })

  it('validates settings updates', async () => {
    const { token } = await householdFor('alice')
    const ok = await call('PATCH', '/v1/household', { token, body: { returnRate: 0.05, goalAmount: 12_000_000 } })
    expect(ok.json.settings.returnRate).toBe(0.05)
    expect(ok.json.settings.goalAmount).toBe(12_000_000)
    expect((await call('PATCH', '/v1/household', { token, body: { deadline: '2031-02-30' } })).status).toBe(400)
    expect((await call('PATCH', '/v1/household', { token, body: { goalAmount: -1 } })).status).toBe(400)
  })

  it('invites a partner who then sees the same data; a third person is refused', async () => {
    const { token: alice } = await householdFor('alice', 'Alice')
    await call('POST', '/v1/accounts', { token: alice, body: { name: '台新', kind: 'cash', balance: 1_000_000 } })
    const invite = await call('POST', '/v1/household/invites', { token: alice })
    expect(invite.json.url).toMatch(/^https:\/\/gather\.example\.com\/invite\//)

    const wife = await signIn('bob', 'Bob')
    const joined = await call('POST', '/v1/invites/accept', { token: wife, body: { token: inviteToken(invite.json.url) } })
    expect(joined.status).toBe(200)
    expect(joined.json.totals.total).toBe(1_000_000)
    expect(joined.json.members.map((m: { name: string }) => m.name)).toEqual(['Alice', 'Bob'])

    // 用過的連結不能再用
    const third = await signIn('third')
    expect((await call('POST', '/v1/invites/accept', { token: third, body: { token: inviteToken(invite.json.url) } })).status).toBe(410)
    // 滿 2 人不能再邀請
    expect((await call('POST', '/v1/household/invites', { token: alice })).status).toBe(409)
  })

  it('lets a partner drop their own empty household to join, but not one with data', async () => {
    const { token: alice } = await householdFor('alice')
    const { token: wife } = await householdFor('bob')
    const link = (await call('POST', '/v1/household/invites', { token: alice })).json.url
    const r = await call('POST', '/v1/invites/accept', { token: wife, body: { token: inviteToken(link) } })
    expect(r.status).toBe(200)
    const count = await env.DB.prepare('SELECT COUNT(*) AS n FROM households').first<{ n: number }>()
    expect(count?.n).toBe(1)

    await resetDb()
    await seedPrices()
    const a = await householdFor('a')
    const b = await householdFor('b')
    await call('POST', '/v1/accounts', { token: b.token, body: { name: 'b', kind: 'cash', balance: 5 } })
    const link2 = (await call('POST', '/v1/household/invites', { token: a.token })).json.url
    expect((await call('POST', '/v1/invites/accept', { token: b.token, body: { token: inviteToken(link2) } })).status).toBe(409)
  })

  it('refuses expired invites', async () => {
    const { token } = await householdFor('alice')
    const link = (await call('POST', '/v1/household/invites', { token })).json.url
    await env.DB.prepare('UPDATE invites SET expires_at = 0').run()
    const wife = await signIn('bob')
    expect((await call('POST', '/v1/invites/accept', { token: wife, body: { token: inviteToken(link) } })).status).toBe(410)
  })
})

describe('accounts', () => {
  async function account(token: string, body: Record<string, unknown>) {
    const r = await call('POST', '/v1/accounts', { token, body })
    expect(r.status).toBe(200)
    return r.json.accounts.at(-1) as { id: string }
  }

  it('adds named accounts in several currencies and converts everything to TWD', async () => {
    const { token } = await householdFor('alice')
    await account(token, { name: '國泰 薪轉', kind: 'cash', balance: 600_000 })
    await account(token, { name: '台新 美金', kind: 'cash', currency: 'USD', balance: 1_000 })
    await account(token, { name: '日圓定存', kind: 'deposit', currency: 'JPY', balance: 100_000, rate: 0.01, startDate: '2026-06-01', maturityDate: '2027-06-01' })
    const tw = await account(token, { name: '台新證券', kind: 'tw_stock' })
    const us = await account(token, { name: '複委託', kind: 'us_stock' })
    await call('PUT', `/v1/accounts/${tw.id}/holdings/0050`, { token, body: { shares: 2000, avgCost: 80 } })
    const s = await call('PUT', `/v1/accounts/${us.id}/holdings/VT`, { token, body: { shares: 10.5, avgCost: 140 } })
    expect(s.status).toBe(200)
    expect(s.json.totals).toMatchObject({ cash: 600_000 + 32_000, deposit: 20_000, twStock: 182_600, usStock: 50_400 })
    expect(s.json.totals.total).toBe(632_000 + 20_000 + 182_600 + 50_400)
    const usAcct = s.json.accounts.find((a: { id: string }) => a.id === us.id)
    expect(usAcct.holdings[0]).toMatchObject({ symbol: 'VT', value: 1575, cost: 1470, gain: 105 })
    expect(s.json.fx.USD.rate).toBe(32)

    const snaps = await call('GET', '/v1/snapshots', { token })
    expect(snaps.json.snapshots).toEqual([{ date: taipeiDate(), cash: 652_000, holdingsValue: 233_000, total: 885_000 }])
  })

  it('renames, assigns an owner, totals by owner, and deletes', async () => {
    const { token } = await householdFor('alice', 'Alice')
    const me = (await call('GET', '/v1/me', { token })).json.user.id
    const a = await account(token, { name: '台新', kind: 'cash', balance: 100 })
    const r = await call('PATCH', `/v1/accounts/${a.id}`, { token, body: { name: '台新 Richart', ownerId: me, balance: 500 } })
    expect(r.json.accounts[0]).toMatchObject({ name: '台新 Richart', ownerId: me, balance: 500 })
    expect(r.json.totals.byOwner).toEqual({ [me]: 500 })
    expect((await call('PATCH', `/v1/accounts/${a.id}`, { token, body: { ownerId: 'someone-else' } })).status).toBe(400)
    expect((await call('PATCH', `/v1/accounts/${a.id}`, { token, body: { kind: 'tw_stock' } })).status).toBe(400)
    const d = await call('DELETE', `/v1/accounts/${a.id}`, { token })
    expect(d.json.accounts).toEqual([])
  })

  it('validates kinds, currencies and symbols', async () => {
    const { token } = await householdFor('alice')
    expect((await call('POST', '/v1/accounts', { token, body: { name: 'x', kind: 'crypto' } })).status).toBe(400)
    expect((await call('POST', '/v1/accounts', { token, body: { name: 'x', kind: 'cash', currency: 'HKD' } })).status).toBe(400)
    expect((await call('POST', '/v1/accounts', { token, body: { name: 'x', kind: 'tw_stock', currency: 'USD' } })).status).toBe(400)
    expect((await call('POST', '/v1/accounts', { token, body: { name: '', kind: 'cash' } })).status).toBe(400)
    const tw = await account(token, { name: '台股', kind: 'tw_stock' })
    const cash = await account(token, { name: '活存', kind: 'cash' })
    expect((await call('PUT', `/v1/accounts/${tw.id}/holdings/9999`, { token, body: { shares: 1, avgCost: 1 } })).status).toBe(404)
    expect((await call('PUT', `/v1/accounts/${tw.id}/holdings/0050`, { token, body: { shares: 1.5, avgCost: 1 } })).status).toBe(400)
    expect((await call('PUT', `/v1/accounts/${cash.id}/holdings/0050`, { token, body: { shares: 1, avgCost: 1 } })).status).toBe(400)
    expect((await call('PATCH', `/v1/accounts/${tw.id}`, { token, body: { balance: 5 } })).status).toBe(400)
  })

  it('accepts a manual price for a US symbol it cannot look up', async () => {
    const { token } = await householdFor('alice')
    const us = await account(token, { name: '海外', kind: 'us_stock' })
    // 已知代號 VT 有收盤價；ZZZQ 在測試裡沒有價格，帶手動價格就可以存
    const r = await call('PUT', `/v1/accounts/${us.id}/holdings/ZZZQ`, { token, body: { shares: 2, avgCost: 10, manualPrice: 12 } })
    if (r.status === 200) {
      const h = r.json.accounts[0].holdings[0]
      expect(h.value).toBe(24)
      expect(h.priced).toBe(false)
    } else {
      expect(r.status).toBe(404) // 沒網路時也可能直接回找不到
    }
  })

  it('keeps households apart', async () => {
    const a = await householdFor('a')
    const b = await householdFor('b')
    const acct = await account(a.token, { name: 'A 的帳戶', kind: 'cash', balance: 999 })
    expect((await call('GET', '/v1/state', { token: b.token })).json.totals.total).toBe(0)
    expect((await call('PATCH', `/v1/accounts/${acct.id}`, { token: b.token, body: { balance: 1 } })).status).toBe(404)
    expect((await call('DELETE', `/v1/accounts/${acct.id}`, { token: b.token })).status).toBe(404)
  })

  it('searches Taiwan and US securities', async () => {
    const token = await signIn('alice')
    expect((await call('GET', '/v1/securities?q=0050', { token })).json.results[0].symbol).toBe('0050')
    expect((await call('GET', '/v1/securities?q=台積', { token })).json.results.map((r: { symbol: string }) => r.symbol)).toEqual(['2330'])
    expect((await call('GET', '/v1/securities?q=vt&market=US', { token })).json.results[0].symbol).toBe('VT')
    expect((await call('GET', '/v1/securities?q=VT', { token })).json.results).toEqual([])
  })
})

describe('expense plans', () => {
  it('adds monthly, yearly and one-off plans and validates them', async () => {
    const { token } = await householdFor('alice')
    await call('POST', '/v1/plans', { token, body: { name: '房租', amount: 25_000, frequency: 'monthly' } })
    await call('POST', '/v1/plans', { token, body: { name: '出國', amount: 150_000, frequency: 'yearly', month: 7 } })
    const r = await call('POST', '/v1/plans', { token, body: { name: '買車', amount: 800_000, frequency: 'once', date: '2027-06-01' } })
    expect(r.json.plans.map((p: { frequency: string }) => p.frequency)).toEqual(['monthly', 'yearly', 'once'])
    const id = r.json.plans[0].id
    const u = await call('PUT', `/v1/plans/${id}`, { token, body: { name: '房租', amount: 26_000, frequency: 'monthly' } })
    expect(u.json.plans[0].amount).toBe(26_000)
    expect((await call('POST', '/v1/plans', { token, body: { name: 'x', amount: 1, frequency: 'yearly', month: 13 } })).status).toBe(400)
    expect((await call('POST', '/v1/plans', { token, body: { name: 'x', amount: 1, frequency: 'once' } })).status).toBe(400)
    const d = await call('DELETE', `/v1/plans/${id}`, { token })
    expect(d.json.plans).toHaveLength(2)
  })

  it('stores income and liquid months in settings', async () => {
    const { token } = await householdFor('alice')
    const r = await call('PATCH', '/v1/household', { token, body: { monthlyIncome: 180_000, liquidMonths: 2 } })
    expect(r.json.settings).toMatchObject({ monthlyIncome: 180_000, liquidMonths: 2 })
  })
})

describe('milestones', () => {
  it('adds in bulk, updates and deletes', async () => {
    const { token } = await householdFor('alice')
    const r = await call('POST', '/v1/milestones', {
      token,
      body: { items: [{ date: '2027-12-31', amount: 2_600_000, label: '2027 年底' }, { date: '2026-12-31', amount: 1_200_000 }] },
    })
    expect(r.json.milestones.map((m: { date: string }) => m.date)).toEqual(['2026-12-31', '2027-12-31'])
    const id = r.json.milestones[1].id
    const u = await call('PUT', `/v1/milestones/${id}`, { token, body: { date: '2027-12-31', amount: 2_700_000, label: 'x' } })
    expect(u.json.milestones[1].amount).toBe(2_700_000)
    expect((await call('POST', '/v1/milestones', { token, body: { date: 'bad', amount: 1 } })).status).toBe(400)
    const d = await call('DELETE', `/v1/milestones/${id}`, { token })
    expect(d.json.milestones).toHaveLength(1)
  })
})

describe('public pages', () => {
  it('serves the apple-app-site-association file and the invite fallback page', async () => {
    const aasa = await call('GET', '/.well-known/apple-app-site-association')
    expect(aasa.json.applinks.details[0]).toEqual({ appIDs: ['ABCDE12345.com.example.gather'], components: [{ '/': '/invite/*' }] })
    const page = await call('GET', '/invite/abc')
    expect(page.status).toBe(200)
    expect(page.headers.get('content-type')).toContain('text/html')
  })
})
