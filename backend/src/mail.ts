import type { Env } from './util'

/** 用 Resend 寄驗證碼；DEV_MODE 不寄。沒設定金鑰回 false。 */
export async function sendCode(env: Env, to: string, code: string): Promise<boolean> {
  if (!env.RESEND_API_KEY) return env.DEV_MODE === '1'
  const res = await fetch('https://api.resend.com/emails', {
    method: 'POST',
    headers: { Authorization: `Bearer ${env.RESEND_API_KEY}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      from: env.MAIL_FROM,
      to,
      subject: `gather. 驗證碼 ${code}`,
      text: `你的 gather. 驗證碼是 ${code}\n\n10 分鐘內有效。如果不是你本人操作，請忽略這封信。`,
      html:
        `<div style="background:#F7F2E9;padding:32px 24px;font-family:-apple-system,'PingFang TC',sans-serif;color:#51453D">` +
        `<p style="font-family:Georgia,serif;font-size:28px;font-weight:600;margin:0 0 16px">gather.</p>` +
        `<p style="margin:0 0 8px">你的登入驗證碼是</p>` +
        `<p style="font-size:34px;font-weight:700;letter-spacing:8px;color:#BC7C60;margin:0 0 16px">${code}</p>` +
        `<p style="color:#8A7C72;font-size:14px;margin:0">10 分鐘內有效。如果不是你本人操作，請忽略這封信。<br>一點一滴，共築未來。</p></div>`,
    }),
  })
  if (!res.ok) throw new Error(`resend ${res.status}`)
  return true
}
