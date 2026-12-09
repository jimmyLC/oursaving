import * as accounts from './accounts'
import * as api from './api'
import { refreshFx, refreshUsPrices } from './market'
import { refreshPrices } from './prices'
import { ApiError, type Env, json, readJson } from './util'

const HTML_HEADERS = { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store' }

function invitePage(token: string): Response {
  token = token.replace(/[^\w-]/g, '')
  return new Response(
    `<!doctype html><html lang="zh-Hant"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="robots" content="noindex"><title>gather. 邀請你一起存錢</title>
<style>
body{margin:0;background:#F7F2E9;color:#51453D;font-family:-apple-system,"PingFang TC",sans-serif;line-height:1.6}
main{max-width:26rem;margin:0 auto;padding:4rem 1.5rem;text-align:center}
.logo{font-family:"New York",Georgia,serif;font-size:2.6rem;font-weight:600;margin:.5rem 0 0}
.tag{letter-spacing:.15em;color:#8A7C72;font-size:.85rem;margin:0 0 2.5rem}
.card{background:#EFE2D2;border-radius:22px;padding:1.6rem}
h1{font-size:1.25rem;margin:0 0 .5rem}
a.btn{display:block;background:#BC7C60;color:#fff;padding:1rem;border-radius:16px;text-decoration:none;font-weight:600;margin:1.2rem 0 .8rem}
small{color:#8A7C72}
</style></head>
<body><main>
<svg width="96" height="96" viewBox="0 0 100 100" aria-hidden="true">
<path d="M16 78 Q50 56 84 78 Q50 69 16 78Z" fill="#E6CEB3"/>
<path d="M50.5 68 Q51.2 61 49.5 55" stroke="#BC7C60" stroke-width="2.6" stroke-linecap="round" fill="none"/>
<path d="M49.5 58 C38 55 18 45 18 31 C30 24 52 36 49.5 58Z" fill="#BC7C60"/>
<path d="M50 60 C58 63 80 52 80 37 C70 36 52 46 50 60Z" fill="#929F87"/>
<path d="M76 6 Q77.5 12.5 84 14 Q77.5 15.5 76 22 Q74.5 15.5 68 14 Q74.5 12.5 76 6Z" fill="#D9A54E"/>
</svg>
<p class="logo">gather.</p>
<p class="tag">一點一滴，共築未來。</p>
<div class="card">
<h1>另一半邀請你一起存錢</h1>
<p>請用已安裝 gather. 的 iPhone 打開這一頁，再按下面的按鈕。</p>
<a class="btn" href="oursaving://invite/${token}">打開 gather. 加入</a>
<small>按鈕沒反應？在 App 的「加入」畫面貼上這個網址也可以。<br>邀請連結 24 小時內有效，只能使用一次。</small>
</div>
</main></body></html>`,
    { headers: HTML_HEADERS },
  )
}

async function route(request: Request, env: Env): Promise<Response> {
  const url = new URL(request.url)
  const { pathname: path } = url
  const method = request.method

  // ---- 公開 ----
  if (method === 'GET' && path === '/.well-known/apple-app-site-association') {
    return new Response(
      JSON.stringify({ applinks: { details: [{ appIDs: [env.APP_ID], components: [{ '/': '/invite/*' }] }] } }),
      { headers: { 'Content-Type': 'application/json' } },
    )
  }
  if (method === 'GET' && path.startsWith('/invite/')) return invitePage(path.slice(8))
  if (method === 'GET' && path === '/') return new Response('gather. API', { headers: { 'Content-Type': 'text/plain' } })
  if (method === 'POST' && path === '/v1/auth/email/request') return json(200, await api.requestEmailCode(env, await readJson(request), request.headers.get('cf-connecting-ip') ?? 'unknown'))
  if (method === 'POST' && path === '/v1/auth/email/verify') return json(200, await api.verifyEmailCode(env, await readJson(request)))
  if (method === 'POST' && path === '/v1/auth/apple') return json(200, await api.signIn(env, await readJson(request)))

  if (!path.startsWith('/v1/')) throw new ApiError(404, 'not_found', '找不到')

  // ---- 需要登入 ----
  const user = await api.authenticate(env, request)

  if (method === 'POST' && path === '/v1/auth/signout') {
    await api.signOut(env, request)
    return json(200, { ok: true })
  }
  if (method === 'GET' && path === '/v1/me') {
    const householdId = await api.householdOf(env, user)
    return json(200, { user, state: householdId ? await accounts.loadState(env, householdId) : null })
  }
  if (method === 'PATCH' && path === '/v1/me') return json(200, await api.updateName(env, user, await readJson(request)))
  if (method === 'POST' && path === '/v1/household') return json(200, await api.createHousehold(env, user, await readJson(request)))
  if (method === 'PATCH' && path === '/v1/household') {
    return json(200, await api.updateSettings(env, await api.requireHousehold(env, user), await readJson(request)))
  }
  if (method === 'POST' && path === '/v1/household/invites') return json(200, await api.createInvite(env, user))
  if (method === 'POST' && path === '/v1/invites/accept') return json(200, await api.acceptInvite(env, user, await readJson(request)))

  if (method === 'GET' && path === '/v1/state') return json(200, await accounts.loadState(env, await api.requireHousehold(env, user)))
  if (method === 'GET' && path === '/v1/snapshots') return json(200, await accounts.listSnapshots(env, user))
  if (method === 'GET' && path === '/v1/securities') {
    return json(200, await accounts.searchSecurities(env, url.searchParams.get('q') ?? '', url.searchParams.get('market') ?? 'TW'))
  }

  if (method === 'POST' && path === '/v1/accounts') return json(200, await accounts.createAccount(env, user, await readJson(request)))
  const account = /^\/v1\/accounts\/([\w-]{1,64})$/.exec(path)
  if (account && method === 'PATCH') return json(200, await accounts.updateAccount(env, user, account[1], await readJson(request)))
  if (account && method === 'DELETE') return json(200, await accounts.deleteAccount(env, user, account[1]))
  const holding = /^\/v1\/accounts\/([\w-]{1,64})\/holdings\/([0-9A-Z.\-]{1,10})$/.exec(path)
  if (holding && method === 'PUT') return json(200, await accounts.setHolding(env, user, holding[1], holding[2], await readJson(request)))
  if (holding && method === 'DELETE') return json(200, await accounts.deleteHolding(env, user, holding[1], holding[2]))

  if (method === 'POST' && path === '/v1/plans') return json(200, await accounts.addPlan(env, user, await readJson(request)))
  const plan = /^\/v1\/plans\/([\w-]{1,64})$/.exec(path)
  if (plan && method === 'PUT') return json(200, await accounts.updatePlan(env, user, plan[1], await readJson(request)))
  if (plan && method === 'DELETE') return json(200, await accounts.deletePlan(env, user, plan[1]))

  if (method === 'POST' && path === '/v1/milestones') return json(200, await api.addMilestones(env, user, await readJson(request, 65_536)))
  const milestone = /^\/v1\/milestones\/([\w-]{1,64})$/.exec(path)
  if (milestone && method === 'PUT') return json(200, await api.updateMilestone(env, user, milestone[1], await readJson(request)))
  if (milestone && method === 'DELETE') return json(200, await api.deleteMilestone(env, user, milestone[1]))

  throw new ApiError(404, 'not_found', '找不到')
}

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    try {
      return await route(request, env)
    } catch (e) {
      if (e instanceof ApiError) return json(e.status, { error: { code: e.code, message: e.message } })
      console.error(e)
      return json(500, { error: { code: 'server_error', message: '伺服器發生錯誤，請稍後再試' } })
    }
  },

  /** 台股收盤後、美股收盤後：更新台股價、匯率、美股價，再幫每個家庭存當天快照 */
  async scheduled(_event: ScheduledController, env: Env, ctx: ExecutionContext) {
    ctx.waitUntil(
      (async () => {
        const results = await Promise.allSettled([refreshPrices(env), refreshFx(env), refreshUsPrices(env)])
        console.log('refresh', results.map((r) => (r.status === 'fulfilled' ? r.value : String(r.reason))))
        const rows = await env.DB.prepare('SELECT DISTINCT household_id AS id FROM accounts').all<{ id: string }>()
        for (const { id } of rows.results) await accounts.writeSnapshot(env, id)
      })(),
    )
  },
} satisfies ExportedHandler<Env>
