-- 通用的簡易限流：同一個 key 在時間窗內最多幾次（例如同一個來源 IP 一小時最多寄幾封驗證碼）
CREATE TABLE rate_limits (
  key TEXT PRIMARY KEY,
  window_start INTEGER NOT NULL,
  count INTEGER NOT NULL
);
