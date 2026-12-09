-- 使用者（Apple 帳號登入；apple_sub 是 Apple 給的穩定使用者 ID）
CREATE TABLE users (
  id TEXT PRIMARY KEY,
  apple_sub TEXT NOT NULL UNIQUE,
  name TEXT NOT NULL DEFAULT '',
  created_at INTEGER NOT NULL
);

-- 登入 session；只存 token 的雜湊
CREATE TABLE sessions (
  token_hash TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  created_at INTEGER NOT NULL,
  expires_at INTEGER NOT NULL
);
CREATE INDEX sessions_user ON sessions(user_id);

-- 家庭與設定（金額單位：新台幣元）
CREATE TABLE households (
  id TEXT PRIMARY KEY,
  goal_amount INTEGER NOT NULL DEFAULT 10000000,
  deadline TEXT NOT NULL,                       -- YYYY-MM-DD
  return_rate REAL NOT NULL DEFAULT 0.06,       -- 年報酬率
  monthly_contribution INTEGER NOT NULL DEFAULT 100000,
  monthly_expense INTEGER NOT NULL DEFAULT 50000,
  reserve_months INTEGER NOT NULL DEFAULT 6,
  created_at INTEGER NOT NULL
);

-- 一個使用者只屬於一個家庭；一個家庭最多 2 人（程式檢查）
CREATE TABLE members (
  user_id TEXT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  household_id TEXT NOT NULL REFERENCES households(id) ON DELETE CASCADE,
  joined_at INTEGER NOT NULL
);
CREATE INDEX members_household ON members(household_id);

-- 邀請連結；只存 token 的雜湊，24 小時有效、用一次
CREATE TABLE invites (
  token_hash TEXT PRIMARY KEY,
  household_id TEXT NOT NULL REFERENCES households(id) ON DELETE CASCADE,
  created_by TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  expires_at INTEGER NOT NULL,
  used_at INTEGER
);

-- 台新銀行餘額（每個家庭一筆）
CREATE TABLE bank (
  household_id TEXT PRIMARY KEY REFERENCES households(id) ON DELETE CASCADE,
  balance INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  updated_by TEXT NOT NULL
);

-- 台新證券持股
CREATE TABLE holdings (
  household_id TEXT NOT NULL REFERENCES households(id) ON DELETE CASCADE,
  symbol TEXT NOT NULL,
  shares INTEGER NOT NULL,
  avg_cost REAL NOT NULL,
  updated_at INTEGER NOT NULL,
  PRIMARY KEY (household_id, symbol)
);

-- 每日收盤價（證交所 + 櫃買中心）
CREATE TABLE prices (
  symbol TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  market TEXT NOT NULL,                         -- TWSE | TPEX
  close REAL NOT NULL,
  date TEXT NOT NULL,                           -- YYYY-MM-DD
  updated_at INTEGER NOT NULL
);

-- 每日資產快照（同一天只留最後一筆）
CREATE TABLE snapshots (
  household_id TEXT NOT NULL REFERENCES households(id) ON DELETE CASCADE,
  date TEXT NOT NULL,                           -- YYYY-MM-DD（台北時間）
  cash INTEGER NOT NULL,
  holdings_value INTEGER NOT NULL,
  total INTEGER NOT NULL,
  holdings_json TEXT NOT NULL,                  -- [{symbol, shares, close}]，第二版算「實際存了多少」用
  updated_at INTEGER NOT NULL,
  PRIMARY KEY (household_id, date)
);

-- 小目標
CREATE TABLE milestones (
  id TEXT PRIMARY KEY,
  household_id TEXT NOT NULL REFERENCES households(id) ON DELETE CASCADE,
  date TEXT NOT NULL,
  amount INTEGER NOT NULL,
  label TEXT NOT NULL DEFAULT '',
  created_at INTEGER NOT NULL
);
CREATE INDEX milestones_household ON milestones(household_id, date);
