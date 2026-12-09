-- 3.1 的示範資料（只在 Demo 模式載入，於遷移之後執行）
-- 內容：把 2.0 遺留的非比賽招募結束掉；建立最多 11 支對應到競賽清單的比賽隊伍；補上隊伍群組、幾則群組訊息、一筆等待回覆的邀請。
-- 人名、隊名、介紹都是虛構的；比賽取自 ref-competitions.sql，只對報名尚未截止的比賽建立隊伍。
-- 注意：比賽的報名截止日是真實日期，所以示範隊伍的數量會隨日期減少（截止的那幾支不會建立）。
--   2026-12-07 補了三支報名期較晚的隊伍（金矽獎 1/11、瓩設計獎 2/25、雙語短片 3/22），讓示範帳號在 2027-02-25 之前都看得到至少兩支「適合我」的隊伍。
--   之後要再 Demo，請依當時還能報名的比賽補隊伍，或更新 ref-competitions.sql。
-- AI 助理的端到端測試（tools/napai_e2e.py）用 student002 與他的第一位推薦隊友在 AI CUP 開新隊，這兩個人不要放進 AI CUP 的示範隊伍。

-- 2.0 的招募中案件沒有對應到競賽清單（專題、短期支援、研究協作，或未連結比賽的競賽）。3.1 只做比賽，示範資料把它們結束掉。
UPDATE engagements e SET status = 'DECLINED', decided_at = now()
FROM case_roles r JOIN cases c ON c.id = r.case_id
WHERE e.case_role_id = r.id AND e.status = 'PENDING' AND c.status = 'OPEN' AND c.competition_id IS NULL;
DELETE FROM conversations v USING cases c WHERE c.id = v.case_id AND c.status = 'OPEN' AND c.competition_id IS NULL;
UPDATE case_members m SET active = FALSE FROM cases c WHERE c.id = m.case_id AND c.status = 'OPEN' AND c.competition_id IS NULL;
UPDATE cases SET status = 'CANCELLED' WHERE status = 'OPEN' AND competition_id IS NULL;

-- 建立一支示範隊伍：p_skills 每一項是「技能名稱:最低階級:是否必要」；p_members 是已經加入的成員 Email
CREATE FUNCTION demo_team(p_owner TEXT, p_comp TEXT, p_title TEXT, p_intro TEXT, p_need INT, p_days_ago INT, p_skills TEXT[], p_members TEXT[])
RETURNS VOID AS $$
DECLARE
  v_comp competitions%ROWTYPE; v_owner INT; v_case INT; v_role INT; v_uid INT; v_item TEXT; v_parts TEXT[];
  v_joined INT := coalesce(array_length(p_members, 1), 0); v_hours INT; v_days INT;
BEGIN
  SELECT * INTO v_comp FROM competitions WHERE short_name = p_comp OR name = p_comp LIMIT 1;
  IF NOT FOUND OR NOT v_comp.approved OR v_comp.apply_deadline IS NULL OR v_comp.apply_deadline < current_date THEN RETURN; END IF;
  SELECT id INTO v_owner FROM users WHERE email = p_owner;
  IF NOT FOUND THEN RETURN; END IF;
  SELECT value INTO v_hours FROM system_params WHERE key = 'default_role_hours';
  SELECT value INTO v_days FROM system_params WHERE key = 'team_days_without_event_date';
  INSERT INTO cases (owner_id, title, type, description, team_size, apply_deadline, start_date, end_date, status, created_at, competition_id)
  VALUES (v_owner, p_title, 'COMPETITION', p_intro, 1 + v_joined + p_need,
          (v_comp.apply_deadline + time '23:59') AT TIME ZONE 'Asia/Taipei', current_date - p_days_ago,
          greatest(coalesce(v_comp.event_date, v_comp.apply_deadline + coalesce(v_days, 120)), v_comp.apply_deadline), 'OPEN', now() - make_interval(days => p_days_ago), v_comp.id)
  RETURNING id INTO v_case;
  INSERT INTO case_members (case_id, user_id, is_owner, joined_at, competition_id, active)
  VALUES (v_case, v_owner, TRUE, now() - make_interval(days => p_days_ago), v_comp.id, TRUE);
  INSERT INTO case_roles (case_id, role_name, headcount, filled_count, hours_per_week)
  VALUES (v_case, '隊友', v_joined + p_need, v_joined, coalesce(v_hours, 4)) RETURNING id INTO v_role;
  FOREACH v_item IN ARRAY p_skills LOOP
    v_parts := string_to_array(v_item, ':');
    INSERT INTO case_role_skills (case_role_id, skill_id, min_level, is_required)
    SELECT v_role, s.id, v_parts[2]::INT, v_parts[3] = 'Y' FROM skills s WHERE s.name = v_parts[1];
  END LOOP;
  IF p_members IS NOT NULL THEN
    FOREACH v_item IN ARRAY p_members LOOP
      SELECT id INTO v_uid FROM users WHERE email = v_item;
      IF FOUND THEN
        INSERT INTO case_members (case_id, user_id, case_role_id, joined_at, competition_id, active)
        VALUES (v_case, v_uid, v_role, now() - make_interval(days => greatest(p_days_ago - 1, 0)), v_comp.id, TRUE);
      END IF;
    END LOOP;
  END IF;
END $$ LANGUAGE plpgsql;

SELECT demo_team('student012@example.edu', 'AI CUP 2026 秋季賽（太陽能板瑕疵檢測）', '太陽能小隊',
  '想把瑕疵檢測做到能上線，缺會訓練模型的人。每週固定討論兩次。', 2, 5,
  ARRAY['深度學習:2:Y', '資料分析:1:N'], ARRAY['student019@example.edu']);
SELECT demo_team('student039@example.edu', '為桃園做研究', '桃園觀察隊',
  '做桃園青年返鄉的研究，缺會跑統計、整理問卷的夥伴。', 2, 4,
  ARRAY['統計:1:Y', '問卷設計:1:N'], NULL);
SELECT demo_team('student003@example.edu', 'AIS3 EOF CTF', 'Root 練習生',
  '第一次打 CTF，想找一起練題目的人，新手也歡迎。', 3, 3,
  ARRAY['程式設計基礎:2:Y', '資訊安全:1:N'], NULL);
SELECT demo_team('student005@example.edu', '技嘉奇想設計大賽', '奇想工作室',
  '已經有產品概念和草模，缺會寫企劃、算成本的隊友。', 2, 6,
  ARRAY['商業企劃:2:Y', '行銷企劃:1:N'], ARRAY['student029@example.edu']);
SELECT demo_team('student037@example.edu', '國道智慧創意競賽', '國道數據組',
  '手上有國道流量資料，缺能把分析結果畫清楚的人。', 2, 2,
  ARRAY['資料視覺化:2:Y', '機器學習:1:N'], NULL);
SELECT demo_team('student009@example.edu', 'E化系統創意應用競賽', 'E 化小組',
  '流程和資料表都想好了，缺介面設計。', 3, 1,
  ARRAY['UI/UX 設計:2:Y', '簡報設計:1:N'], NULL);
SELECT demo_team('student024@example.edu', 'Coding101 大學軟體創作競賽', 'Prompt 工坊',
  '想做一個幫同學整理筆記的小工具，已經有後端。', 2, 7,
  ARRAY['生成式 AI 應用:2:Y', 'UI/UX 設計:1:N'], ARRAY['student007@example.edu']);

SELECT demo_team('student008@example.edu', '微軟 Imagine Cup', 'Imagine 提案組',
  '技術原型做好了，缺能把商業模式講清楚的人。', 2, 2,
  ARRAY['商業企劃:2:Y', '簡報設計:2:N'], NULL);

-- 報名期較晚的三支（2026-12-07 補）：前面幾場比賽陸續截止之後，隊伍牆還有內容
SELECT demo_team('student041@example.edu', '旺宏金矽獎', '金矽實作組',
  '題目是低功耗的感測節點，電路板洗好了，缺會寫韌體的人。', 2, 4,
  ARRAY['嵌入式與物聯網:2:Y', '電子電路:1:N'], NULL);
SELECT demo_team('student033@example.edu', '瓩設計獎 kW Design Award', '瓩瓦設計室',
  '作品做到第二版模型，缺會整理提案簡報、把設計理念講清楚的隊友。', 2, 3,
  ARRAY['簡報設計:2:Y', '商業企劃:1:N'], NULL);
SELECT demo_team('student038@example.edu', '全國大專校院雙語創意短片競賽', '雙語短片組',
  '腳本和分鏡寫好了，缺能把英文旁白順過一遍、也能幫忙排拍攝進度的人。', 2, 1,
  ARRAY['英文溝通:2:Y', '專案管理:1:N'], NULL);

DROP FUNCTION demo_team(TEXT, TEXT, TEXT, TEXT, INT, INT, TEXT[], TEXT[]);

-- 示範隊伍的隊伍群組（和遷移腳本裡的補建相同）
DO $$
DECLARE r RECORD; v_conv INT; v_msg BIGINT;
BEGIN
  FOR r IN SELECT c.id, c.created_at FROM cases c WHERE c.status IN ('OPEN','FORMED','IN_PROGRESS')
             AND NOT EXISTS (SELECT 1 FROM conversations v WHERE v.case_id = c.id AND v.kind = 'TEAM') LOOP
    INSERT INTO conversations (kind, case_id, created_at) VALUES ('TEAM', r.id, r.created_at) RETURNING id INTO v_conv;
    INSERT INTO conversation_members (conversation_id, user_id, joined_at)
      SELECT v_conv, m.user_id, m.joined_at FROM case_members m WHERE m.case_id = r.id;
    INSERT INTO messages (conversation_id, kind, body, created_at) VALUES (v_conv, 'SYSTEM', '隊伍群組已建立', r.created_at) RETURNING id INTO v_msg;
    UPDATE conversations SET last_message_id = v_msg, last_message_at = r.created_at WHERE id = v_conv;
  END LOOP;
END $$;

-- 隊伍群組裡的幾則示範訊息（依時間先後呼叫；說話的人自己算已讀，隊友看到未讀）
CREATE FUNCTION demo_say(p_team TEXT, p_email TEXT, p_body TEXT, p_minutes_ago INT) RETURNS VOID AS $$
DECLARE v_conv INT; v_uid INT; v_msg BIGINT; v_at TIMESTAMPTZ := now() - make_interval(mins => p_minutes_ago);
BEGIN
  SELECT v.id INTO v_conv FROM conversations v JOIN cases c ON c.id = v.case_id WHERE c.title = p_team AND v.kind = 'TEAM' AND c.status = 'OPEN';
  SELECT id INTO v_uid FROM users WHERE email = p_email;
  IF v_conv IS NULL OR v_uid IS NULL THEN RETURN; END IF;
  INSERT INTO messages (conversation_id, sender_id, kind, body, created_at) VALUES (v_conv, v_uid, 'TEXT', p_body, v_at) RETURNING id INTO v_msg;
  UPDATE conversations SET last_message_id = v_msg, last_message_at = v_at WHERE id = v_conv;
  UPDATE conversation_members SET last_read_message_id = v_msg WHERE conversation_id = v_conv AND user_id = v_uid;
END $$ LANGUAGE plpgsql;

SELECT demo_say('太陽能小隊', 'student012@example.edu', '資料集我先整理好放雲端了，瑕疵類別有六種。', 2900);
SELECT demo_say('太陽能小隊', 'student019@example.edu', '收到。我這週先跑一版基準模型，週四給大家看結果。', 2860);
SELECT demo_say('太陽能小隊', 'student012@example.edu', '好，還缺一個人幫忙做資料前處理，我繼續找。', 2850);
SELECT demo_say('奇想工作室', 'student005@example.edu', '草模照片傳上去了，大家看一下握把的比例。', 4300);
SELECT demo_say('奇想工作室', 'student029@example.edu', '握把可以再短一點。另外成本那一頁我不太會算。', 4250);
SELECT demo_say('奇想工作室', 'student005@example.edu', '所以才要找會寫企劃的隊友，我已經開缺了。', 4240);
SELECT demo_say('Prompt 工坊', 'student024@example.edu', '後端的 API 文件我放在共用資料夾。', 1500);
SELECT demo_say('Prompt 工坊', 'student007@example.edu', '看到了，我先把登入頁接起來。', 1440);
DROP FUNCTION demo_say(TEXT, TEXT, TEXT, INT);

-- 一筆等待回覆的邀請：隊長邀請示範帳號加入，洽談對話裡已經有邀請時附的那句話
CREATE FUNCTION demo_invite(p_team TEXT, p_invitee TEXT, p_note TEXT, p_hours_ago INT) RETURNS VOID AS $$
DECLARE v_case INT; v_owner INT; v_role INT; v_uid INT; v_eng INT; v_conv INT; v_msg BIGINT;
        v_owner_name TEXT; v_name TEXT; v_at TIMESTAMPTZ := now() - make_interval(hours => p_hours_ago);
BEGIN
  SELECT c.id, c.owner_id INTO v_case, v_owner FROM cases c WHERE c.title = p_team AND c.status = 'OPEN';
  SELECT id, name INTO v_uid, v_name FROM users WHERE email = p_invitee;
  IF v_case IS NULL OR v_uid IS NULL THEN RETURN; END IF;
  SELECT id INTO v_role FROM case_roles WHERE case_id = v_case ORDER BY id LIMIT 1;
  SELECT name INTO v_owner_name FROM users WHERE id = v_owner;
  INSERT INTO engagements (case_role_id, user_id, direction, status, message, due_at, created_at)
  VALUES (v_role, v_uid, 'INVITE', 'PENDING', p_note, v_at + interval '72 hours', v_at) RETURNING id INTO v_eng;
  INSERT INTO conversations (kind, case_id, engagement_id, created_at) VALUES ('TALK', v_case, v_eng, v_at) RETURNING id INTO v_conv;
  INSERT INTO conversation_members (conversation_id, user_id, joined_at) VALUES (v_conv, v_uid, v_at), (v_conv, v_owner, v_at);
  INSERT INTO messages (conversation_id, kind, body, created_at)
  VALUES (v_conv, 'SYSTEM', v_owner_name || ' 邀請 ' || v_name || ' 加入「' || p_team || '」。可以先在這裡聊聊，再決定要不要接受。', v_at);
  INSERT INTO messages (conversation_id, sender_id, kind, body, created_at) VALUES (v_conv, v_owner, 'TEXT', p_note, v_at) RETURNING id INTO v_msg;
  UPDATE conversations SET last_message_id = v_msg, last_message_at = v_at WHERE id = v_conv;
  UPDATE conversation_members SET last_read_message_id = v_msg WHERE conversation_id = v_conv AND user_id = v_owner;
  INSERT INTO notifications (user_id, type, title, body, link, created_at)
  VALUES (v_uid, 'INVITE', '收到組隊邀請', '「' || p_team || '」邀請你加入。可以先聊聊，再決定要不要接受', '/messages?e=' || v_eng, v_at);
END $$ LANGUAGE plpgsql;

SELECT demo_invite('Imagine 提案組', 'student001@example.edu', '看到你會商業企劃和簡報。我們的原型做好了，想請你幫忙把商業模式講清楚，有興趣聊聊嗎？', 3);
DROP FUNCTION demo_invite(TEXT, TEXT, TEXT, INT);

-- 一支「已經結束、等互評」的示範隊伍（待改進事項 題 2）：Demo 互評時不必快轉時鐘。
-- 掛在最近一場已經比完的比賽上。結束時間寫成 3 小時前，所以 72 小時的互評期還沒到；真實的流程是比賽日隔天由排程結束隊伍。
-- 三個人三個系：隊長 student003（資工）、示範帳號 student001（企管）、student004（統計）。隊長已經先送出他的回饋：
-- 示範帳號送出之後，她和隊長這一對就同時公開，履歷多出標籤；另一位隊友還沒送，示範「雙方都送出才公開」。
DO $$
DECLARE
  v_comp competitions%ROWTYPE; v_case INT; v_plan INT; v_data INT; v_conv INT; v_msg BIGINT;
  v_owner INT; v_demo INT; v_mate INT; v_hours INT; v_review INT;
  v_closed TIMESTAMPTZ := now() - interval '3 hours'; v_opened TIMESTAMPTZ; v_due TIMESTAMPTZ; v_title TEXT := '跨系三人組';
BEGIN
  SELECT * INTO v_comp FROM competitions
   WHERE approved AND event_date IS NOT NULL AND event_date < current_date AND apply_deadline IS NOT NULL
     AND coalesce(team_min, 1) <= 3 AND coalesce(team_max, 99) >= 3
   ORDER BY event_date DESC, id LIMIT 1;
  SELECT id INTO v_owner FROM users WHERE email = 'student003@example.edu';
  SELECT id INTO v_demo FROM users WHERE email = 'student001@example.edu';
  SELECT id INTO v_mate FROM users WHERE email = 'student004@example.edu';
  IF v_comp.id IS NULL OR v_owner IS NULL OR v_demo IS NULL OR v_mate IS NULL THEN RETURN; END IF;
  SELECT value INTO v_hours FROM system_params WHERE key = 'default_role_hours';
  SELECT value INTO v_review FROM system_params WHERE key = 'review_hours';
  v_due := v_closed + make_interval(hours => coalesce(v_review, 72));
  v_opened := ((v_comp.apply_deadline - 20) + time '10:00') AT TIME ZONE 'Asia/Taipei';

  INSERT INTO cases (owner_id, title, type, description, team_size, apply_deadline, start_date, end_date, status, close_result, created_at, closed_at,
                     competition_id, registered_at, registered_by, roster_locked, size_confirmed_at)
  VALUES (v_owner, v_title, 'COMPETITION', '企管、資工、統計三個系一起參賽：企劃與簡報、程式、資料分析各一位。', 3,
          (v_comp.apply_deadline + time '23:59') AT TIME ZONE 'Asia/Taipei', v_comp.apply_deadline - 20, v_comp.event_date, 'CLOSED', 'COMPLETED', v_opened, v_closed,
          v_comp.id, ((v_comp.apply_deadline - 2) + time '21:00') AT TIME ZONE 'Asia/Taipei', v_owner, TRUE, v_opened)
  RETURNING id INTO v_case;
  INSERT INTO close_requests (case_id, result, auto, status, requested_at, due_at, decided_at) VALUES (v_case, 'COMPLETED', TRUE, 'PASSED', v_closed, v_closed, v_closed);

  -- 兩個缺口各一人；結束的隊伍不計入「同一場比賽一人一隊」，也不佔每週時數
  INSERT INTO case_roles (case_id, role_name, headcount, filled_count, hours_per_week) VALUES (v_case, '企劃與簡報', 1, 1, coalesce(v_hours, 4)) RETURNING id INTO v_plan;
  INSERT INTO case_roles (case_id, role_name, headcount, filled_count, hours_per_week) VALUES (v_case, '資料分析', 1, 1, coalesce(v_hours, 4)) RETURNING id INTO v_data;
  INSERT INTO case_role_skills (case_role_id, skill_id, min_level, is_required) SELECT v_plan, id, 2, name = '商業企劃' FROM skills WHERE name IN ('商業企劃', '簡報設計');
  INSERT INTO case_role_skills (case_role_id, skill_id, min_level, is_required) SELECT v_data, id, 2, name = '資料分析' FROM skills WHERE name IN ('資料分析', '資料視覺化');
  INSERT INTO case_members (case_id, user_id, is_owner, joined_at, competition_id, active) VALUES (v_case, v_owner, TRUE, v_opened, v_comp.id, FALSE);
  INSERT INTO case_members (case_id, user_id, case_role_id, joined_at, competition_id, active) VALUES
    (v_case, v_demo, v_plan, v_opened + interval '2 days', v_comp.id, FALSE),
    (v_case, v_mate, v_data, v_opened + interval '3 days', v_comp.id, FALSE);

  -- 隊伍群組：比賽結束後唯讀。三個人都讀過了，不產生未讀數
  INSERT INTO conversations (kind, case_id, created_at, read_only) VALUES ('TEAM', v_case, v_opened, TRUE) RETURNING id INTO v_conv;
  INSERT INTO conversation_members (conversation_id, user_id, joined_at)
    SELECT v_conv, m.user_id, m.joined_at FROM case_members m WHERE m.case_id = v_case;
  INSERT INTO messages (conversation_id, kind, body, created_at) VALUES (v_conv, 'SYSTEM', '隊伍群組已建立', v_opened);
  INSERT INTO messages (conversation_id, sender_id, kind, body, created_at) VALUES
    (v_conv, v_owner, 'TEXT', '報名表我送出了。決賽的簡報請筱涵主講，可以嗎？', v_closed - interval '9 days'),
    (v_conv, v_demo, 'TEXT', '可以，我把商業模式那一段再順一次。', v_closed - interval '9 days' + interval '20 minutes'),
    (v_conv, v_mate, 'TEXT', '分析的圖我今晚更新，數字會再對一次。', v_closed - interval '8 days'),
    (v_conv, v_owner, 'TEXT', '比完了，大家辛苦！評審說我們的分工很清楚。', v_closed - interval '1 day');
  INSERT INTO messages (conversation_id, kind, body, created_at) VALUES (v_conv, 'SYSTEM', '比賽結束了，這個群組改成唯讀。辛苦了！', v_closed) RETURNING id INTO v_msg;
  UPDATE conversations SET last_message_id = v_msg, last_message_at = v_closed WHERE id = v_conv;
  UPDATE conversation_members SET last_read_message_id = v_msg WHERE conversation_id = v_conv;

  -- 互評：每一對成員各一列，期限是結束後 72 小時。隊長的兩則已經送出、還沒公開；其他四則還沒填
  INSERT INTO reviews (case_id, reviewer_id, reviewee_id, due_at)
    SELECT v_case, a.user_id, b.user_id, v_due FROM case_members a JOIN case_members b ON b.case_id = a.case_id AND b.user_id <> a.user_id WHERE a.case_id = v_case;
  UPDATE reviews SET tags = 'HELPFUL,COMMUNICATIVE,RELIABLE', match_score = 5, comment = '簡報把商業模式講得很清楚，評審的問題都接得住。', submitted_at = v_closed + interval '40 minutes'
   WHERE case_id = v_case AND reviewer_id = v_owner AND reviewee_id = v_demo;
  UPDATE reviews SET tags = 'PROACTIVE,PROBLEM_SOLVING', match_score = 4, submitted_at = v_closed + interval '45 minutes'
   WHERE case_id = v_case AND reviewer_id = v_owner AND reviewee_id = v_mate;

  INSERT INTO notifications (user_id, type, title, body, link, created_at)
    SELECT m.user_id, 'REVIEW', '比賽結束了，給隊友一點回饋', '「' || v_title || '」已經結束，請在 72 小時內評價隊友；雙方都送出後才會同時公開', '/cases/' || v_case || '/review', v_closed
    FROM case_members m WHERE m.case_id = v_case;
END $$;

-- 每週時數（待改進事項 題 6-b）：加入或開隊會佔用履歷上的每週時數，剩下的不夠就不能再加入。
-- 示範帳號原本每週 4 小時，開一支隊伍（預設每週 4 小時）就排滿，上面那筆等待回覆的邀請會跟著自動結束，示範不出「8 小時可以參加兩隊」。
-- 這裡調成 8 小時：開一隊之後還能再加入一隊，第三隊才會被擋下來。
UPDATE user_availability SET hours_per_week = 8
WHERE user_id = (SELECT id FROM users WHERE email = 'student001@example.edu') AND hours_per_week < 8;

-- 人數確認（待改進事項 題 5）：示範隊伍的隊長都對照過官方公告。比賽資料沒有每隊人數的隊伍留著沒確認，示範「隊長自己填再確認」。
UPDATE cases c SET size_confirmed_at = c.created_at
FROM competitions cp
WHERE cp.id = c.competition_id AND cp.team_min IS NOT NULL AND cp.team_max IS NOT NULL AND c.size_confirmed_at IS NULL;
