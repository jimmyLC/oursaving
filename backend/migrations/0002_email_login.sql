-- 免費開發者帳號不能用 Apple 登入：改用 Email 驗證碼。
-- Email 使用者的 apple_sub 存成 'email:<信箱>'（欄位是 NOT NULL）。
ALTER TABLE users ADD COLUMN email TEXT;
CREATE UNIQUE INDEX users_email ON users(email);

CREATE TABLE login_codes (
  email TEXT PRIMARY KEY,
  code_hash TEXT NOT NULL,
  expires_at INTEGER NOT NULL,
  attempts INTEGER NOT NULL DEFAULT 0,
  sent_count INTEGER NOT NULL DEFAULT 1,
  window_start INTEGER NOT NULL
);
