-- 第二版：多個帳戶（可改名、分名下、多幣別）、定存、美股、匯率、支出計畫。

-- 帳戶
--   kind: cash（活存／外幣存款）、deposit（一筆定存）、tw_stock（台股證券）、us_stock（海外證券）
--   currency: TWD / USD / JPY / EUR / SGD
--   owner_id: 名下的成員；NULL = 共同
--   balance: 現金與定存的金額（該幣別）；證券帳戶不用
CREATE TABLE accounts (
  id TEXT PRIMARY KEY,
  household_id TEXT NOT NULL REFERENCES households(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  kind TEXT NOT NULL,
  currency TEXT NOT NULL DEFAULT 'TWD',
  owner_id TEXT,
  balance REAL NOT NULL DEFAULT 0,
  rate REAL,                 -- 定存年利率
  start_date TEXT,           -- 定存起始日
  maturity_date TEXT,        -- 定存到期日
  sort INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  updated_by TEXT
);
CREATE INDEX accounts_household ON accounts(household_id, sort);

-- 證券帳戶的持股
CREATE TABLE account_holdings (
  account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  symbol TEXT NOT NULL,
  shares REAL NOT NULL,          -- 美股可以有零股小數
  avg_cost REAL NOT NULL,        -- 該帳戶幣別
  manual_price REAL,             -- 抓不到價格時手動輸入
  updated_at INTEGER NOT NULL,
  PRIMARY KEY (account_id, symbol)
);

-- 匯率：1 單位外幣 = rate 台幣
CREATE TABLE fx_rates (
  currency TEXT PRIMARY KEY,
  rate REAL NOT NULL,
  date TEXT NOT NULL,
  updated_at INTEGER NOT NULL
);

-- 支出計畫
--   frequency: monthly（每月固定）、yearly（每年一次，month = 1~12）、once（一次性，date）
CREATE TABLE expense_plans (
  id TEXT PRIMARY KEY,
  household_id TEXT NOT NULL REFERENCES households(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  amount INTEGER NOT NULL,       -- 台幣
  frequency TEXT NOT NULL,
  month INTEGER,
  date TEXT,
  created_at INTEGER NOT NULL
);
CREATE INDEX expense_plans_household ON expense_plans(household_id);

ALTER TABLE households ADD COLUMN monthly_income INTEGER NOT NULL DEFAULT 150000;
ALTER TABLE households ADD COLUMN liquid_months INTEGER NOT NULL DEFAULT 1;

-- 舊資料搬家：每個家庭的「台新銀行」餘額 → 一個活存帳戶；「台新證券」持股 → 一個台股證券帳戶（都是共同名下）
INSERT INTO accounts (id, household_id, name, kind, currency, owner_id, balance, sort, created_at, updated_at, updated_by)
SELECT 'acct-bank-' || household_id, household_id, '台新銀行', 'cash', 'TWD', NULL, balance, 0, updated_at, updated_at, updated_by
FROM bank;

INSERT INTO accounts (id, household_id, name, kind, currency, owner_id, balance, sort, created_at, updated_at)
SELECT DISTINCT 'acct-tw-' || household_id, household_id, '台新證券', 'tw_stock', 'TWD', NULL, 0, 1, MAX(updated_at), MAX(updated_at)
FROM holdings GROUP BY household_id;

INSERT INTO account_holdings (account_id, symbol, shares, avg_cost, updated_at)
SELECT 'acct-tw-' || household_id, symbol, shares, avg_cost, updated_at FROM holdings;
