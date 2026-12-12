-- 3.1（2026-12-13）：功能需求 FR-01、FR-19、FR-23、FR-24、FR-26 補齊。
--   FR-01 信箱驗證：users.email_verified_at、email_verifications（只存連結代碼的雜湊）
--   FR-19 檢舉與封鎖：user_blocks、message_reports（檢舉當下複製一份被檢舉的那則訊息，管理員只看得到這一則）
--   FR-24 停權：users.suspended_at／suspend_reason／suspended_by；messages.removed_at（管理員移除的訊息）
--   FR-23 推薦快照：recommendation_snapshots＋items，只新增不覆蓋；申請與邀請建立時各存一份
--   FR-26 權重調整：ranking_weight_changes（舊值、新值、原因、誰、什麼時候）

ALTER TABLE users
  ADD COLUMN email_verified_at TIMESTAMPTZ,
  ADD COLUMN suspended_at TIMESTAMPTZ,
  ADD COLUMN suspend_reason VARCHAR(200),
  ADD COLUMN suspended_by INT REFERENCES users(id);
-- 這個版本之前就有的帳號視為已驗證（示範帳號也在這裡：示範資料在遷移之前載入）
UPDATE users SET email_verified_at = created_at WHERE email_verified_at IS NULL;

CREATE TABLE email_verifications (
  id SERIAL PRIMARY KEY,
  user_id INT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  token_hash CHAR(64) NOT NULL UNIQUE,                           -- SHA-256（十六進位）；連結裡的代碼本身不存
  email VARCHAR(100) NOT NULL,                                   -- 寄出時的信箱；之後信箱改了，舊連結就不算數
  expires_at TIMESTAMPTZ NOT NULL,
  used_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL);
CREATE INDEX ix_email_verifications_user ON email_verifications (user_id, created_at);

CREATE TABLE user_blocks (
  blocker_id INT NOT NULL REFERENCES users(id),
  blocked_id INT NOT NULL REFERENCES users(id),
  created_at TIMESTAMPTZ NOT NULL,
  PRIMARY KEY (blocker_id, blocked_id),
  CHECK (blocker_id <> blocked_id));
CREATE INDEX ix_user_blocks_blocked ON user_blocks (blocked_id);

ALTER TABLE messages ADD COLUMN removed_at TIMESTAMPTZ;             -- 管理員處理檢舉時移除；內容不再回給任何人

CREATE TABLE message_reports (
  id SERIAL PRIMARY KEY,
  message_id BIGINT REFERENCES messages(id) ON DELETE SET NULL,
  conversation_id INT,                                           -- 只用來統計，不提供瀏覽整段對話
  sender_id INT REFERENCES users(id),
  reporter_id INT NOT NULL REFERENCES users(id),
  message_body VARCHAR(2000) NOT NULL,                           -- 檢舉當下那則訊息的內容（之後訊息到期清空，處理時仍看得到）
  message_at TIMESTAMPTZ NOT NULL,
  reason VARCHAR(12) NOT NULL CHECK (reason IN ('HARASSMENT','SPAM','INAPPROPRIATE','OTHER')),
  note VARCHAR(300) NOT NULL DEFAULT '',
  status VARCHAR(10) NOT NULL DEFAULT 'OPEN' CHECK (status IN ('OPEN','DISMISSED','ACTIONED')),
  action VARCHAR(10) CHECK (action IN ('DISMISS','REMOVE','SUSPEND')),
  handled_by INT REFERENCES users(id),
  handled_at TIMESTAMPTZ,
  handler_note VARCHAR(300),
  created_at TIMESTAMPTZ NOT NULL,
  UNIQUE (message_id, reporter_id));
CREATE INDEX ix_message_reports_status ON message_reports (status, created_at);
CREATE INDEX ix_message_reports_sender ON message_reports (sender_id);

CREATE TABLE recommendation_snapshots (
  id SERIAL PRIMARY KEY,
  case_role_id INT NOT NULL REFERENCES case_roles(id) ON DELETE CASCADE,
  trigger VARCHAR(8) NOT NULL CHECK (trigger IN ('VIEW','APPLY','INVITE')),   -- VIEW 隊長打開推薦名單（名單有變才存）；APPLY／INVITE 申請或邀請建立的當下
  engagement_id INT REFERENCES engagements(id) ON DELETE SET NULL,
  weights_json JSONB NOT NULL,                                   -- 當時的權重
  list_hash CHAR(64) NOT NULL,                                   -- 名單（人、名次、分數）的雜湊；VIEW 跟上一份一樣就不再存
  candidates INT NOT NULL,                                       -- 通過門檻的人數（名單只存前 20 名，外加申請／被邀請的那位）
  created_at TIMESTAMPTZ NOT NULL);
CREATE INDEX ix_snapshots_role ON recommendation_snapshots (case_role_id, created_at DESC);
CREATE INDEX ix_snapshots_engagement ON recommendation_snapshots (engagement_id);

CREATE TABLE recommendation_snapshot_items (
  snapshot_id INT NOT NULL REFERENCES recommendation_snapshots(id) ON DELETE CASCADE,
  user_id INT NOT NULL REFERENCES users(id),
  rank INT NOT NULL,                                             -- 在全部通過門檻的人裡的名次（1 起算）
  score NUMERIC(5,1) NOT NULL,
  active_cases INT NOT NULL DEFAULT 0,                           -- 同分時的次序依據
  breakdown_json JSONB NOT NULL,                                 -- 五個分項 S、T、R、P、C（0–1）與加權後的分數
  PRIMARY KEY (snapshot_id, user_id));
CREATE INDEX ix_snapshot_items_user ON recommendation_snapshot_items (user_id);

-- 舊的「最新一份」推薦表搬進快照（每個職缺一份），之後不再寫入
INSERT INTO recommendation_snapshots (case_role_id, trigger, weights_json, list_hash, candidates, created_at)
SELECT r.case_role_id, 'VIEW', (SELECT jsonb_object_agg(key, value) FROM ranking_weights), md5(string_agg(r.user_id || ':' || r.rank, ',' ORDER BY r.rank)) || md5(r.case_role_id::text),
       count(*), max(r.generated_at)
FROM recommendations r GROUP BY r.case_role_id;
INSERT INTO recommendation_snapshot_items (snapshot_id, user_id, rank, score, breakdown_json)
SELECT s.id, r.user_id, r.rank, r.score, r.breakdown_json
FROM recommendations r JOIN recommendation_snapshots s ON s.case_role_id = r.case_role_id;

CREATE TABLE ranking_weight_changes (
  id SERIAL PRIMARY KEY,
  admin_id INT REFERENCES users(id),
  old_json JSONB NOT NULL,
  new_json JSONB NOT NULL,
  reason VARCHAR(300) NOT NULL,
  created_at TIMESTAMPTZ NOT NULL);
