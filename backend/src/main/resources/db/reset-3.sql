-- 3.x 遷移新增的資料表與遷移紀錄。重建（Demo 模式或首次初始化）時先刪掉，schema.sql 才能回到 2.0 基準版，
-- 之後再由遷移腳本重新建立。新增資料表的遷移腳本要同步把資料表加到這裡。
DROP TABLE IF EXISTS ranking_weight_changes CASCADE;
DROP TABLE IF EXISTS recommendation_snapshot_items CASCADE;
DROP TABLE IF EXISTS recommendation_snapshots CASCADE;
DROP TABLE IF EXISTS message_reports CASCADE;
DROP TABLE IF EXISTS user_blocks CASCADE;
DROP TABLE IF EXISTS email_verifications CASCADE;
DROP TABLE IF EXISTS competition_candidates CASCADE;
DROP TABLE IF EXISTS crawl_sources CASCADE;
DROP TABLE IF EXISTS wanted_competitions CASCADE;
DROP TABLE IF EXISTS messages CASCADE;
DROP TABLE IF EXISTS conversation_members CASCADE;
DROP TABLE IF EXISTS conversations CASCADE;
DROP TABLE IF EXISTS flyway_schema_history CASCADE;
