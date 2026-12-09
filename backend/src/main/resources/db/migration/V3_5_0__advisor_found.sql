-- 3.1 第 2 批（2026-12-10 確認，docs/3.1/待改進事項.md 題 4）
-- 隊長可以在報名追蹤勾「已找到指導老師」。只記有沒有找到、什麼時候勾的，不記是哪位老師（系統不存老師的聯絡方式，也不代為聯絡）。
-- 標記已報名後鎖定；沒有勾也可以報名。
ALTER TABLE cases ADD COLUMN advisor_found_at TIMESTAMPTZ;
