-- 3.1 第 1 批（2026-12-10 確認，docs/3.1/待改進事項.md 題 5、5-a、6）
-- 一、人數規定以官方報名公告為準：隊伍記下隊長確認的每隊人數。沒有值時沿用比賽資料（competitions.team_min／team_max）。
ALTER TABLE cases ADD COLUMN size_min SMALLINT;
ALTER TABLE cases ADD COLUMN size_max SMALLINT;
ALTER TABLE cases ADD COLUMN size_confirmed_at TIMESTAMPTZ;                         -- 隊長按「人數確認」的時間；沒按過不能標記報名
ALTER TABLE cases ADD COLUMN size_by_captain BOOLEAN NOT NULL DEFAULT FALSE;        -- 上下限是隊長依公告自己填的（比賽資料缺漏，或和資料不一樣）
ALTER TABLE cases ADD CONSTRAINT cases_size_check CHECK (size_min IS NULL OR size_max IS NULL OR (size_min >= 1 AND size_max >= size_min));
-- 這條規則之前就標記報名的隊伍：隊長當時已經照官方規定報完名，視為確認過，報名追蹤不再要求補按。還沒報名的隊伍要由隊長補按一次。
UPDATE cases SET size_confirmed_at = registered_at WHERE registered_at IS NOT NULL AND size_confirmed_at IS NULL;

-- 二、申請與邀請的三種新結束原因：
--     JOINED_OTHER 這個人已加入同場的其他隊伍；HOURS_FULL 這個人的每週時數排滿；
--     TEAM_CLOSED 隊伍自己停止招募（解散、報名截止、隊長提前成隊或標記報名）。
--     都是系統自動結束，不算拒絕，也不計入回應率（回應率只算 ACCEPTED／DECLINED 與 EXPIRED）。
--     TEAM_CLOSED 之前分別記成 DECLINED（解散）、EXPIRED（報名截止）、FULL（提前成隊、標記報名），前兩種會被算進回應率；已經存在的舊紀錄不回頭改。
ALTER TABLE engagements ALTER COLUMN status TYPE VARCHAR(16);
ALTER TABLE engagements DROP CONSTRAINT engagements_status_check;
ALTER TABLE engagements ADD CONSTRAINT engagements_status_check
  CHECK (status IN ('PENDING','ACCEPTED','DECLINED','WITHDRAWN','EXPIRED','FULL','JOINED_OTHER','HOURS_FULL','TEAM_CLOSED'));

-- 三、等待回覆的邀請可以多於名額，上限是缺額的幾倍、最多幾位；管理員可調。
INSERT INTO system_params (key, value, label) VALUES
  ('invite_factor', 3, '等待回覆的邀請上限：缺額的幾倍'),
  ('max_pending_invites', 10, '每支隊伍等待回覆的邀請上限（位）')
ON CONFLICT (key) DO NOTHING;
UPDATE system_params SET label = '開隊時每週需要時數的預設值（小時）' WHERE key = 'default_role_hours';
