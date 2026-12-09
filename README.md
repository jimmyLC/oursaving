# gather.（原名 OurSaving）

夫妻一起追蹤存錢進度的 iPhone App：存款像種子，進度越高、植物越茂盛，100% 開花。
規格見 [docs/SPEC.md](docs/SPEC.md)。

- 多個帳戶（活存、定存、台股證券、美股），可改名、分名下、多幣別（TWD/USD/JPY/EUR/SGD）
- 資金分配（隨時可動用／緊急預備金／投資）與支出計畫
- 兩人共用同一份資料（邀請連結加入）
- 銀行餘額與持股由使用者手動更新；股價每天自動抓取

## 結構

- `backend/`：Cloudflare Worker + D1
- `ios/`：SwiftUI App（用 XcodeGen 產生專案）

## 本機開發

```bash
cd backend && npm install
npx wrangler d1 migrations apply oursaving-db --local
printf 'DEV_MODE=1\n' > .dev.vars        # 允許 App 登入頁的「測試登入」按鈕（絕對不要設在正式環境）
npx wrangler dev --port 8787 --test-scheduled
curl "http://localhost:8787/__scheduled?cron=30+10+*+*+1-5"   # 抓一次收盤價與匯率
```

```bash
cd ios && xcodegen generate && open OurSaving.xcodeproj
```

Debug 版連 `http://localhost:8787`。測試：`cd backend && npm test`、Xcode ⌘U。

## 換成自己的設定

公開的程式碼只放預留位置，自己的值放在兩個**不會上傳**的檔案（已在 `.gitignore`）：

**`backend/wrangler.private.jsonc`**：複製 `wrangler.jsonc`，改成自己的值：

- `d1_databases[0].database_id`：`npx wrangler d1 create oursaving-db` 取得
- `vars`：`APPLE_AUDIENCE`、`APP_ID`（`<Team ID>.<Bundle ID>`）、`PUBLIC_BASE_URL`、`MAIL_FROM`
- `routes`：自己的網域

```bash
cd backend
npx wrangler d1 migrations apply oursaving-db --remote -c wrangler.private.jsonc
npx wrangler deploy -c wrangler.private.jsonc
npx wrangler secret put RESEND_API_KEY -c wrangler.private.jsonc   # 寄登入驗證碼用（Resend）
```

**`ios/Local.xcconfig`**：

```
APP_BUNDLE_ID = com.yourname.gather
DEVELOPMENT_TEAM = YOURTEAMID
PROD_API_BASE_URL = https:/$()/your.domain.example
```

（`xcconfig` 裡 `//` 要寫成 `/$()/`。）改完執行 `xcodegen generate`，用 Release 設定裝到手機。

## 備註

- 登入用 Email 驗證碼。免費的 Apple 開發者帳號不支援 Sign in with Apple 與網域連結，
  加入付費計畫後，可在 `ios/project.yml` 取消註解 entitlements，並接上 Apple 登入。
- 免費簽署的 App 7 天後失效，需要重新安裝；資料在雲端，不會遺失。
- 價格來源：台股用證交所與櫃買中心的公開資料；美股用 Yahoo Finance 的公開資料（非官方，可能失效，
  可手動輸入價格）；匯率用 open.er-api.com。
- 資金分配與預計達標日是依使用者自己設定的規則試算，**不是投資建議**。
