-- 3.1 第 4 批（2026-12-10 確認，docs/3.1/待改進事項.md 題 7、7-e）：比賽抓取
-- 三層按鈕：總開關（system_params.crawl_enabled）→ 各來源的開關（crawl_sources.enabled）→ 立即抓取。
-- 抓到的只先存標題、連結、日期（competition_candidates），管理員按「轉成草稿」才讀那一頁；草稿核准後才上架。

CREATE TABLE crawl_sources (
  id SERIAL PRIMARY KEY,
  name VARCHAR(80) NOT NULL UNIQUE,
  category VARCHAR(12) NOT NULL CHECK (category IN ('GOV','SCHOOL','PRIVATE','AGGREGATOR')),   -- 政府機關、大專校院、民間單位、彙整平台
  kind VARCHAR(10) NOT NULL CHECK (kind IN ('RSS','HTML_LIST')),                               -- RSS／Atom，或一般的列表頁（挑出標題含關鍵字的連結）
  list_url TEXT NOT NULL,
  keywords VARCHAR(200) NOT NULL DEFAULT '',            -- 逗號分隔；標題含其中一個才收。空白表示全部都收
  link_filter VARCHAR(120),                             -- 列表頁：連結網址要含這段文字才算一筆（例如 events-list/?id=）
  builtin BOOLEAN NOT NULL DEFAULT FALSE,               -- 系統內建的來源不能刪除
  enabled BOOLEAN NOT NULL DEFAULT FALSE,               -- 來源開關：預設關
  auto_fetch BOOLEAN NOT NULL DEFAULT FALSE,            -- 「開啟自動抓取」：預設關
  auto_fetch_at TIMESTAMPTZ,                            -- 誰、什麼時候開啟自動抓取（關掉時清空）
  auto_fetch_by INT REFERENCES users(id),
  -- 授權依據（啟用前必填）：OPEN_LICENSE 官方開放宣告、CONSENT 已取得對方同意、TERMS_OK 條款與 robots.txt 檢查通過
  auth_basis VARCHAR(12) CHECK (auth_basis IN ('OPEN_LICENSE','CONSENT','TERMS_OK')),
  auth_note VARCHAR(300),
  consent_confirmed_at TIMESTAMPTZ,                     -- 「確認已取得平台同意」：誰、什麼時候按的
  consent_confirmed_by INT REFERENCES users(id),
  attribution VARCHAR(200),                             -- 上架後顯示在比賽頁的資料來源標示（開放授權條款要求註明出處）；{年份} 會換成那一則公告的年份
  last_fetch_at TIMESTAMPTZ, last_ok_at TIMESTAMPTZ, last_status VARCHAR(20), last_message VARCHAR(300),
  fail_count INT NOT NULL DEFAULT 0,                    -- 連續失敗次數；到上限自動停用
  created_by INT REFERENCES users(id),
  created_at TIMESTAMPTZ NOT NULL, updated_at TIMESTAMPTZ NOT NULL);

CREATE TABLE competition_candidates (
  id SERIAL PRIMARY KEY,
  source_id INT NOT NULL REFERENCES crawl_sources(id) ON DELETE CASCADE,
  title VARCHAR(300) NOT NULL,
  url TEXT NOT NULL,
  url_key VARCHAR(500) NOT NULL UNIQUE,                 -- 去重用：小寫、去掉 # 之後與結尾斜線
  published_on DATE,
  status VARCHAR(10) NOT NULL DEFAULT 'NEW' CHECK (status IN ('NEW','DRAFTED','SKIPPED')),
  competition_id INT REFERENCES competitions(id) ON DELETE SET NULL,
  fetched_at TIMESTAMPTZ NOT NULL,
  decided_at TIMESTAMPTZ, decided_by INT REFERENCES users(id));
CREATE INDEX competition_candidates_status ON competition_candidates (status, fetched_at DESC);

-- 上架後顯示的資料來源標示
ALTER TABLE competitions ADD COLUMN attribution VARCHAR(200);

INSERT INTO system_params (key, value, label) VALUES
  ('crawl_enabled', 0, '比賽抓取總開關（1 開、0 關）'),
  ('crawl_fail_limit', 3, '比賽抓取：來源連續失敗幾次就自動停用'),
  ('crawl_auto_hours', 24, '比賽抓取：自動抓取的間隔（小時）'),
  ('crawl_max_candidates', 50, '比賽抓取：每次抓取最多收幾筆候選')
ON CONFLICT (key) DO NOTHING;

-- 內建的兩個來源，都預設關閉。
-- 一、教育部全球資訊網的即時新聞 RSS：官網有〈政府網站資料開放宣告〉，依據先預填，啟用前請管理員自己再核對一次。
--     資料來源標示照「政府資料開放授權條款－第 1 版」附件的顯名聲明格式：提供機關、年份、資料名稱；聲明文字；條款網址。
-- 二、逢甲大學單位網站的校園活動列表（演講/課程/競賽）：網站沒有開放宣告，要先取得學校同意，所以授權依據留空。
INSERT INTO crawl_sources (name, category, kind, list_url, keywords, link_filter, builtin, auth_basis, auth_note, attribution, created_at, updated_at) VALUES
  ('教育部全球資訊網－即時新聞（RSS）', 'GOV', 'RSS', 'https://www.edu.tw/Rss_News.aspx?n=9E7AC85F1954DDA8', '競賽,比賽,徵件,徵選,黑客松', NULL, TRUE,
   'OPEN_LICENSE', '系統預填：教育部全球資訊網〈政府網站資料開放宣告〉採政府資料開放授權條款第 1 版，利用時要註明出處（2026-12-10 查閱）。啟用前請自己再核對一次宣告的範圍。',
   '教育部 {年份} 教育部全球資訊網即時新聞。此開放資料依政府資料開放授權條款 (Open Government Data License) 進行公眾釋出，使用者於遵守本條款各項規定之前提下，得利用之。政府資料開放授權條款：https://data.gov.tw/license',
   now(), now()),
  ('逢甲大學校園活動（演講/課程/競賽）', 'SCHOOL', 'HTML_LIST', 'https://rctaa.fcu.edu.tw/events-list/?category=%E6%BC%94%E8%AC%9B/%E8%AA%B2%E7%A8%8B/%E7%AB%B6%E8%B3%BD',
   '競賽,比賽,徵件,徵選,黑客松,提案', 'events-list/?id=', TRUE, NULL, NULL, NULL, now(), now());
