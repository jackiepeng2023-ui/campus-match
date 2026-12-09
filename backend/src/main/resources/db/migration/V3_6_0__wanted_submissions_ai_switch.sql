-- 3.1 第 3 批（2026-12-10 確認，docs/3.1/待改進事項.md 題 1、3、9 與「想參加的比賽」）

-- 一、想參加的比賽：學生自己選的清單。個人頁的成長方向先列這些，沒選才列系統推薦。
CREATE TABLE wanted_competitions (
  user_id INT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  competition_id INT NOT NULL REFERENCES competitions(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL,
  PRIMARY KEY (user_id, competition_id));

-- 二、學生投稿比賽：先以未核准存進來，管理員核准後才上架、才能用來開隊（題 1 選 1A）。
--     review_status 只有學生投稿的比賽才有值：PENDING 等待審核、APPROVED 已上架、REJECTED 沒有通過（review_note 是給投稿人的說明）。
ALTER TABLE competitions DROP CONSTRAINT competitions_source_check;
ALTER TABLE competitions ADD CONSTRAINT competitions_source_check CHECK (source IN ('MANUAL','SEED','LLM','STUDENT'));
ALTER TABLE competitions ADD COLUMN submitted_by INT REFERENCES users(id);
ALTER TABLE competitions ADD COLUMN submitted_at TIMESTAMPTZ;
ALTER TABLE competitions ADD COLUMN review_status VARCHAR(10) CHECK (review_status IN ('PENDING','APPROVED','REJECTED'));
ALTER TABLE competitions ADD COLUMN review_note VARCHAR(200);
ALTER TABLE competitions ADD COLUMN reviewed_at TIMESTAMPTZ;

-- 三、AI 總開關（題 3）與成長建議請 AI 回答（題 9）。金鑰仍然只放環境變數；開關關掉時，AI 助理、AI 擷取、成長建議都走固定流程。
INSERT INTO system_params (key, value, label) VALUES
  ('ai_enabled', 1, 'AI 功能總開關（1 開、0 關）'),
  ('growth_advice_daily_limit', 5, '成長建議請 AI 回答：每人每日次數上限'),
  ('max_pending_submissions', 3, '每位學生等待審核的比賽投稿上限（筆）'),
  ('max_wanted_competitions', 20, '每位學生「想參加的比賽」上限（場）')
ON CONFLICT (key) DO NOTHING;
