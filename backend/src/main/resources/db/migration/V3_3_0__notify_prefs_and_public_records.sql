-- V3.3.0：通知開關（D93）與履歷上公開名稱的預設（D89 改成預設公開）。只加欄位、改預設值，沒有新資料表。

-- ===== 通知開關（FR-18、D93）=====
-- notify_team：隊伍動態，也就是有人加入、退出隊伍的通知（MEMBER_JOINED、MEMBER_LEFT）。關掉之後不寫站內通知、不寄信、不推播。
-- notify_message：新訊息的提醒，也就是不在線上時的 Email 與手機推播。訊息頁上的未讀數不受影響。
-- 申請、邀請、報名截止提醒、成隊、互評等其他通知固定開著，沒有開關。既有帳號與新帳號都預設開啟。
ALTER TABLE users ADD COLUMN notify_team BOOLEAN NOT NULL DEFAULT TRUE;
ALTER TABLE users ADD COLUMN notify_message BOOLEAN NOT NULL DEFAULT TRUE;

-- ===== 履歷上證照、作品、得獎的名稱：預設公開，本人可以關（D89，2026-12-08 改）=====
-- show_records 是 V3.2.0 才加的欄位，那一版還沒有上線，沒有人在正式環境做過這個選擇，所以既有帳號一併改成新的預設。
-- 已經去識別化的帳號不動。證明連結、成績、分數仍然一律不公開。
ALTER TABLE users ALTER COLUMN show_records SET DEFAULT TRUE;
UPDATE users SET show_records = TRUE WHERE deidentified_at IS NULL;
