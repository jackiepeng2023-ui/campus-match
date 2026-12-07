-- V3.2.0：五頁介面需要的欄位（找同學、個人履歷、互評標籤）。只加欄位，沒有新資料表。

-- ===== 開放被邀請（FR-03、D65）=====
-- 關掉的人不出現在「找同學」、推薦隊友、AI 助理的隊友建議，也不能被邀請；自己仍然可以申請加入別人的隊伍。
-- 既有帳號預設開放（3.1 之前沒有這個選項，行為等同開放）；新註冊時必須自己選。
ALTER TABLE users ADD COLUMN open_to_invite BOOLEAN NOT NULL DEFAULT TRUE;

-- ===== 個人履歷：自我介紹、頭像、合作偏好（FR-02、D73）=====
ALTER TABLE users ADD COLUMN intro VARCHAR(300);                                              -- 關於我（一段話）
ALTER TABLE users ADD COLUMN avatar VARCHAR(10) CHECK (avatar IN ('head','wink','phone','cheer','stand'));   -- 頭像：品牌松鼠圖的代號；空值用姓名第一個字
ALTER TABLE users ADD COLUMN pref_team VARCHAR(5) CHECK (pref_team IN ('TEAM','SOLO','BOTH'));   -- 合作形式：喜歡團隊合作／偏好獨立作業／兩者都可以
ALTER TABLE users ADD COLUMN pref_comm VARCHAR(5) CHECK (pref_comm IN ('TEXT','VOICE','BOTH'));  -- 溝通方式：偏好文字／偏好語音／兩者都可以
ALTER TABLE users ADD COLUMN pref_plan VARCHAR(5) CHECK (pref_plan IN ('PLAN','FLEX','BOTH'));   -- 規劃習慣：喜歡先規劃／偏好彈性調整／兩者都可以
ALTER TABLE users ADD COLUMN desired_roles VARCHAR(60);                                       -- 希望擔任的角色（自己寫）
ALTER TABLE users ADD COLUMN time_slots VARCHAR(200);                                         -- 可合作時段：「星期-時段」以逗號分隔，星期 0–6（一到日）、時段 0–3（上午、中午、下午、晚上）
-- 證照、作品集、得獎的名稱要不要放在別人看得到的履歷上。規格書第 12 節把這些明細列為只有本人看得到，所以預設不公開，由本人決定。
ALTER TABLE users ADD COLUMN show_records BOOLEAN NOT NULL DEFAULT FALSE;

-- ===== 互評改成標籤（FR-17、D72）=====
-- tags：最多 3 個標籤代號，以逗號分隔（HELPFUL 熱心助人、PROACTIVE 積極主動、COMMUNICATIVE 善於溝通、RELIABLE 準時可靠、TEAMWORK 團隊合作、PROBLEM_SOLVING 問題解決）。
-- match_score（相符度 1–5）保留，只用來算可信度係數與結案佐證，不公開。satisfaction、on_time、communication 三欄不再由新畫面寫入。
ALTER TABLE reviews ADD COLUMN tags VARCHAR(120);
-- 既有的四題評分換算成標籤，規則固定：準時 ≥ 4 →「準時可靠」、溝通 ≥ 4 →「善於溝通」、滿意度 ≥ 4 →「團隊合作」。
UPDATE reviews SET tags = concat_ws(',',
         CASE WHEN on_time >= 4 THEN 'RELIABLE' END,
         CASE WHEN communication >= 4 THEN 'COMMUNICATIVE' END,
         CASE WHEN satisfaction >= 4 THEN 'TEAMWORK' END)
WHERE submitted_at IS NOT NULL AND tags IS NULL;
