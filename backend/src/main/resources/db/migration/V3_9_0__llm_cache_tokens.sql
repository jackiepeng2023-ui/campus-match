-- 3.1（2026-12-12）：AI 助理改用提示快取（prompt caching）。快取讀取與寫入的單價和一般輸入不同，分開記，費用估算才準。
-- input_tokens 維持「沒有走快取的輸入」（Claude API usage.input_tokens）；三者相加才是這一次送出的全部輸入。
ALTER TABLE llm_calls ADD COLUMN cache_read_tokens INT NOT NULL DEFAULT 0, ADD COLUMN cache_write_tokens INT NOT NULL DEFAULT 0;
ALTER TABLE agent_messages ADD COLUMN cache_read_tokens INT NOT NULL DEFAULT 0, ADD COLUMN cache_write_tokens INT NOT NULL DEFAULT 0;
