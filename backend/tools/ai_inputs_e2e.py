#!/usr/bin/env python3
"""
AI 功能的輸入與退路：沒有金鑰時的固定流程（規則模式）、模型給各種工具輸入時後端怎麼處理、課綱對照技能、簡章擷取。

  python3 tools/ai_inputs_e2e.py http://localhost:8080 rule      # 沒有設定金鑰的後端
  python3 tools/ai_inputs_e2e.py http://localhost:8080 llm       # 後端接上 tools/mock_anthropic.py（測試替身，不是 AI）

助理的主要流程、隱私與總開關在 napai_e2e.py。開始與結束都會重置示範資料，只能對 Demo 模式的環境執行。
"""
import json, os, re, sys, time, urllib.error, urllib.request

BASE, MODE = (sys.argv[1] if len(sys.argv) > 1 else "http://localhost:8080") + "/api/v1", sys.argv[2] if len(sys.argv) > 2 else "rule"
PW = os.environ.get("APP_DEMO_PASSWORD", "demo1234")
PASSED, FAILED = [], []
_opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))


def call(method, path, body=None, token=None, expect=None):
    req = urllib.request.Request(BASE + path, method=method, data=None if body is None else json.dumps(body).encode())
    req.add_header("Content-Type", "application/json")
    if token: req.add_header("Authorization", "Bearer " + token)
    try:
        with _opener.open(req, timeout=60) as r: status, data = r.status, r.read()
    except urllib.error.HTTPError as e: status, data = e.code, e.read()
    out = json.loads(data) if data else None
    if expect is not None and status != expect: print(f"FAIL {method} {path} → {status}（預期 {expect}）: {out}"); sys.exit(1)
    return status, out


def login(n): return call("POST", "/auth/login", {"account": n if isinstance(n, str) else "student%03d@example.edu" % n, "password": PW}, expect=200)[1]["token"]
def step(msg): print(f"\n=== {msg}")
def ok(name, cond, detail=""):
    (PASSED if cond else FAILED).append(name); print(f"  {'✓' if cond else '✗ FAIL'} {name}" + (f"　{str(detail)[:150]}" if detail else ""))
def bad(name, method, path, body, token, status, words):
    s, out = call(method, path, body, token); out = out or {}
    ok(name, s == status and words in f"{out.get('message', '')} {out.get('code', '')}", f"{s} {out.get('message', out)}")


def ask(token, text, sid=None):
    """送一則訊息，等到回覆完成；回傳（訊息, 對話編號）"""
    r = call("POST", "/assistant/messages", {"sessionId": sid, "text": text}, token, 200)[1]; sid = r["sessionId"]
    mid = r["assistantMessageId"]
    for _ in range(150):
        m = call("GET", f"/assistant/messages/{mid}", None, token, 200)[1]
        if m["status"] != "RUNNING": return m, sid
        time.sleep(0.1)
    raise SystemExit("助理沒有在時間內回覆")


admin = login("admin@example.edu"); call("POST", "/admin/reset", {}, admin, 200); admin = login("admin@example.edu")
meta = call("GET", "/meta", None, None, 200)[1]; SK = {s["name"]: s["id"] for s in meta["skills"]}
A, B = login(5), login(9)
st = call("GET", "/assistant/status", None, A, 200)[1]
if st["mode"] != ("LLM" if MODE == "llm" else "RULE"): raise SystemExit(f"後端目前是 {st['mode']} 模式，和指定的 {MODE} 不同")
COMPS = call("GET", "/competitions", None, A, 200)[1]; opened = [c for c in COMPS if c["status"] != "CLOSED"]; closed = [c for c in COMPS if c["status"] == "CLOSED"]
DEP = meta["departments"][0]["id"]
def course(name): return call("POST", "/admin/courses", {"name": name, "entryYear": 112, "departmentId": DEP}, admin, 200)[1]["id"]
MAP = "/admin/extract/course-skills"

if MODE == "rule":
    step("1 規則模式：看得懂幾種問法，答得出來")
    says = lambda text, *words, token=A, sid=None: (lambda m: ok(f"「{text[:26]}」", m["mode"] == "RULE" and m["status"] == "DONE" and all(w in m["content"] for w in words), m["content"].split("\n")[0]))(ask(token, text, sid)[0])
    says("你好", "我可以幫你做這幾件事"); says("What are my skills?", "項技能"); says("我的能力盤點", "項技能"); says("推薦比賽給我", "還能報名的有"); says("recommend a contest", "還能報名的有"); says("which data skills am I missing?", "項技能")
    says("幫我找隊友", "推薦的比賽", "互補的隊友"); says("誰可以指導我", "指導老師"); says("幫我開隊", "開隊草稿", "按「確認」"); says("帶我從頭規劃", "我的技能", "推薦的比賽", "互補的隊友", "指導老師", "開隊草稿")
    c = max(opened, key=lambda c: len(c["name"])); says(f"{c['name']} 適合我嗎", "這場比賽", "核心技能")
    short = next(c for c in opened if c["shortName"] and len(c["shortName"]) >= 3); m, sid = ask(A, f"{short['shortName'].upper()} 要找隊友"); ok("用簡稱點名比賽，接著找隊友", "這場比賽" in m["content"] and "互補的隊友" in m["content"], m["content"].split("\n")[0])
    m, _ = ask(A, "那老師呢", sid); ok("同一個對話接著問：沿用剛才的比賽，不再重新推薦", "指導老師" in m["content"] and "推薦的比賽" not in m["content"], m["content"].split("\n")[0])
    if closed: says(f"{closed[0]['name']} 幫我開隊", "已經截止")
    new = call("POST", "/auth/register", {"studentNo": "V0000009", "name": "全新同學", "email": "fresh@example.edu", "password": "Test-pass-9", "degree": "PHD", "year": 1, "departmentId": DEP, "expectedGraduation": "2030-06-30", "consent": True, "aiConsent": False}, None, 200)[1]["token"]
    says("我的技能有哪些", "還沒有任何技能紀錄", token=new); says("推薦比賽", "", token=new); says("幫我找隊友", "", token=new)
    m, sid = ask(A, "字" * 45); ok("對話標題最多 40 個字", len(next(s for s in call("GET", "/assistant/sessions", None, A, 200)[1] if s["id"] == sid)["title"]) == 40)
    for i, v in enumerate((None, 0, 2)): bad(f"回饋的值是 {v}", "POST", f"/assistant/messages/{m['id']}/feedback", {"value": v}, A, 400, "value")
    ok("回饋可以附說明（太長會截斷）", call("POST", f"/assistant/messages/{m['id']}/feedback", {"value": -1, "note": "字" * 400}, A)[0] == 200 and call("POST", f"/assistant/messages/{m['id']}/feedback", {"value": 1, "note": " "}, A)[0] == 200)
    bad("別人的訊息不能給回饋", "POST", f"/assistant/messages/{m['id']}/feedback", {"value": 1}, B, 403, ""); bad("別人的對話不能接著問", "POST", "/assistant/messages", {"sessionId": sid, "text": "嗨"}, B, 403, ""); bad("別人的軌跡不能看", "GET", f"/assistant/sessions/{sid}/trace", None, B, 403, "")
    call("PUT", "/me/locale", {"locale": "en"}, A, 200); m, _ = ask(A, "find me teammates and an advisor"); ok("英文介面用英文問，也走得完", m["status"] == "DONE" and m["mode"] == "RULE"); call("PUT", "/me/locale", {"locale": "zh-TW"}, A, 200)
    call("PUT", "/admin/params", {"params": {"assistant_daily_limit": 1}}, admin, 200); bad("超過每日上限", "POST", "/assistant/messages", {"text": "再問一題"}, A, 429, "上限"); call("PUT", "/admin/params", {"params": {"assistant_daily_limit": 60}}, admin, 200)

    step("2 沒有金鑰時的課綱對照：用關鍵字，結果一律等管理員核准")
    bad("沒選課程", "POST", MAP, {}, admin, 400, "必填"); bad("課程不存在", "POST", MAP, {"courseId": 999999}, admin, 404, "科目不存在")
    r = call("POST", MAP, {"courseId": course("Python 與資料視覺化實作")}, admin, 200)[1]
    ok("課名就有技能名稱：對得到，全部待核准", r["mode"] == "RULE" and r["syllabus"]["origin"] == "NONE" and {"Python", "資料視覺化"} <= {a["skill"] for a in r["added"]} and not any(a["approved"] for a in r["added"]) and "reprofiledStudents" not in r, [a["skill"] for a in r["added"]])
    r2 = call("POST", MAP, {"courseId": r["courseId"]}, admin, 200)[1]; ok("再對照一次：已經有的不重複新增", r2["added"] == [])
    r = call("POST", MAP, {"courseId": course("機器學習")}, admin, 200)[1]; ok("資料庫裡有這門課的課綱：用課綱內容對照", r["syllabus"]["origin"] == "CACHE" and r["syllabus"]["length"] > 0 and any("課綱出現" in a["evidence"] for a in r["added"]), [(a["skill"], a["evidence"]) for a in r["added"]][:2])
    r = call("POST", MAP, {"courseId": course("服務學習")}, admin, 200)[1]; ok("對不到任何技能：不亂猜", r["added"] == [])
    c1 = course("網頁設計與 Python 入門"); call("PUT", "/me/grades", [{"courseId": c1, "score": 90}], A, 200)
    for _ in range(50):
        note = [n for n in call("GET", "/me/notifications", None, A, 200)[1]["items"] if n["type"] == "SKILL_MAP"] if isinstance(call("GET", "/me/notifications", None, A, 200)[1], dict) else [n for n in call("GET", "/me/notifications", None, A, 200)[1] if n["type"] == "SKILL_MAP"]
        if note: break
        time.sleep(0.1)
    ok("同學填了還沒對照過的課：背景對照完成後通知本人", note and "待管理員核准" in note[0]["body"] and "依課名" in note[0]["body"], note and note[0]["body"])
    bad("簡章太短", "POST", "/admin/extract/competition", {"text": "太短"}, admin, 400, "50 字"); bad("沒貼簡章", "POST", "/admin/extract/competition", {}, admin, 400, "50 字"); bad("沒有金鑰不能擷取簡章", "POST", "/admin/extract/competition", {"text": "比賽簡章" * 20}, admin, 409, "金鑰")
else:
    step("1 模型給的工具輸入：對的照做，錯的把原因回給模型，不會壞掉")
    def tool(name, inp, token=A, sid=None):
        m, sid = ask(token, f"tool-test {name} {json.dumps(inp, ensure_ascii=False)}", sid); steps = call("GET", f"/assistant/sessions/{sid}/trace", None, token, 200)[1]["messages"][-1]["steps"]
        return steps[-1]["ok"], steps[-1]["output"], m, sid
    def yes(label, name, inp, check=lambda o: True, token=A, sid=None):
        good, out, m, sid = tool(name, inp, token, sid); ok(label, good and m["status"] == "DONE" and check(out), "" if good else out); return out, sid
    def no(label, name, inp, words, token=A, sid=None):
        good, out, m, _ = tool(name, inp, token, sid); ok(label, not good and words in out.get("error", "") and m["status"] == "DONE", out.get("error"))
    cid = next(c["id"] for c in opened if c["teamMax"] and c["teamMax"] >= 4)
    no("沒有這個工具", "delete_everything", {}, "沒有這個工具"); no("搜尋沒給關鍵字", "search_competitions", {}, "keyword"); no("搜尋關鍵字空白", "search_competitions", {"keyword": " "}, "keyword")
    yes("搜尋：找不到是空的", "search_competitions", {"keyword": "zzzz"}, lambda o: o["competitions"] == []); one = next(c for c in opened if sum(c["name"] in x["name"] for x in COMPS) == 1)
    yes("搜尋：剛好一場", "search_competitions", {"keyword": one["name"]}, lambda o: [x["competition_id"] for x in o["competitions"]] == [one["id"]])
    no("比賽詳情沒給編號", "get_competition", {}, "competition_id"); no("比賽編號不是數字", "get_competition", {"competition_id": "abc"}, "competition_id"); no("比賽不存在", "get_competition", {"competition_id": 999999}, "")
    for c in opened[:6] + closed[:2]: yes(f"比賽詳情：{c['shortName'] or c['name']}"[:34], "get_competition", {"competition_id": c["id"]}, lambda o: o["competition_id"] and "fit" not in o)
    yes("推薦比賽：指定分類", "recommend_competitions", {"category": opened[0]["category"], "limit": 99}, lambda o: all(x["category"] == opened[0]["category"] for x in o["recommended"])); yes("推薦比賽：沒有這個分類就是空的", "recommend_competitions", {"category": "沒有這個分類"}, lambda o: o["recommended"] == [])
    first = lambda o: {x["skill"] for x in o["team_coverage"]}
    yes("找隊友：技能名稱大小寫不同也認得", "recommend_teammates", {"skills": [{"skill": "python", "min_tier": 1, "importance": "SUPPORT"}]}, lambda o: first(o) == {"Python"}); yes("找隊友：只給一部分名稱也認得", "recommend_teammates", {"skills": [{"skill": "視覺化"}, {"skill": " "}]}, lambda o: first(o) == {"資料視覺化"})
    al = next(((s["name"], a.strip()) for s in meta["skills"] for a in str(s.get("aliases") or "").split(",") if a.strip() and a.strip().lower() not in {n.lower() for n in SK}), None)
    if al: yes(f"找隊友：用別名「{al[1]}」", "recommend_teammates", {"skills": [{"skill": al[1]}]}, lambda o: first(o) == {al[0]})
    no("找隊友：技能清單裡沒有", "recommend_teammates", {"skills": [{"skill": "魔法"}]}, "技能清單裡沒有"); no("找隊友：什麼都沒給", "recommend_teammates", {}, ""); no("找隊友：skills 不是清單、代號不認得", "recommend_teammates", {"skills": "Python", "member_tokens": ["[[S9]]"]}, "不認得的學生代號")
    no("找隊友：不是自己的隊伍", "recommend_teammates", {"case_id": next(c["id"] for c in call("GET", "/cases/wall", None, B, 200)[1])}, "", token=B)
    out, sid = yes("找隊友：依比賽", "recommend_teammates", {"competition_id": cid, "hours_per_week": 2, "limit": 0}); tk = out["candidates"][0]["student"] if out["candidates"] else None
    if tk: yes("找隊友：把其中一位算進隊伍（重複的代號只算一次）", "recommend_teammates", {"competition_id": cid, "member_tokens": [f"[[{tk.strip('[]')}]]", tk.strip("[]")]}, lambda o: tk not in [c["student"] for c in o["candidates"]], sid=sid)
    yes("同一個對話沒給條件：沿用剛才的比賽找老師", "recommend_teachers", {}, lambda o: isinstance(o["teachers"], list), sid=sid); yes("同一個對話沒給條件：沿用剛才的比賽找隊友", "recommend_teammates", {}, sid=sid)
    yes("找老師：主題", "recommend_teachers", {"topic": "人工智慧 影像"}); yes("找老師：技能", "recommend_teachers", {"skills": [{"skill": "Python"}], "limit": 1}, lambda o: len(o["teachers"]) <= 1); no("找老師：什麼都沒給", "recommend_teachers", {"topic": " "}, "請指定")
    no("起草：沒給比賽", "draft_team_case", {"title": "x"}, "competition_id"); no("起草：老師不存在", "draft_team_case", {"competition_id": cid, "advisor_teacher_id": 999999}, "找不到這位教師")
    if closed: no("起草：比賽已經截止", "draft_team_case", {"competition_id": closed[0]["id"]}, "已經截止")
    t0 = call("GET", "/teachers", None, A, 200)[1][0]
    o, _ = yes("起草：標題與說明太長會截斷、帶老師、時數夾在 1–40", "draft_team_case", {"competition_id": cid, "title": "標" * 150, "description": "說" * 600, "advisor_teacher_id": t0["id"], "hours_per_week": 99}, lambda o: len(o["draft"]["title"]) == 100 and o["draft"]["advisor"] == t0["name"])
    ac = call("GET", f"/assistant/actions/{o['action_id']}", None, A, 200)[1]["payload"]; ok("草稿裡的時數是 40、說明 500 個字", all(r["hoursPerWeek"] == 40 for r in ac["roles"]) and len(ac["description"]) == 500)
    r = call("POST", f"/assistant/actions/{o['action_id']}/confirm", {}, A, 200)[1]; ok("時數不夠：確認後開隊失敗，說得出原因", r["status"] == "FAILED" and "小時" in r["result"]["error"], r["result"].get("error"))
    for c in [c for c in opened if c["teamMax"] is None or c["teamMax"] >= 2][:12]: yes(f"起草：{c['shortName'] or c['name']}"[:30], "draft_team_case", {"competition_id": c["id"], "title": " ", "description": " "}, lambda o: o["draft"]["recruit_deadline"] <= (c["applyDeadline"] or "9999"), token=B)

    step("2 課綱對照：模型有把握的自動生效，其餘待核准")
    c1 = course("Python 與資料視覺化實作"); call("PUT", "/me/grades", [{"courseId": c1, "score": 90, "skillIds": [SK["簡報設計"]]}], A, 200); r = call("POST", MAP, {"courseId": c1}, admin, 200)[1]
    ok("信心 0.9 自動核准、低於門檻待核准；修過的同學重新盤點", r["mode"] == "LLM" and [a["approved"] for a in r["added"]][:2] == [True, False] and r.get("reprofiledStudents", 0) >= 1, [(a["skill"], a["confidence"], a["approved"]) for a in r["added"]])
    r = call("POST", MAP, {"courseId": course("機器學習")}, admin, 200)[1]; ok("有課綱時把課綱交給模型", r["mode"] == "LLM" and r["syllabus"]["origin"] == "CACHE")
    r = call("POST", MAP, {"courseId": course("500-test Python 課程")}, admin, 200)[1]; ok("模型失敗：退回關鍵字，並記下原因", r["mode"] == "RULE" and r["llmError"] and any(a["skill"] == "Python" and not a["approved"] for a in r["added"]), r["llmError"])
    ex = call("GET", "/admin/extract/status", None, admin, 200)[1]; ok("擷取狀態看得到對照筆數", ex["llmEnabled"] is True and ex["llmMappings"] >= 2)

    step("3 簡章擷取成比賽草稿")
    text = "AI 應用創意競賽\n主辦單位：測試大學。\n報名至 2027-01-15，每隊 2 至 5 人，需要指導老師。\n作品需使用 Python 進行資料視覺化，並以簡報設計呈現成果，歡迎跨系組隊參加，評審會看完成度與創意。"
    r = call("POST", "/admin/extract/competition", {"text": text, "sourceUrl": "https://example.edu/ai"}, admin, 200)[1]
    ok("草稿不會直接上架，欄位來自簡章", r["approved"] is False and r["teamMin"] == 2 and r["teamMax"] == 5 and r["applyDeadline"] == "2027-01-15" and r["advisorRequired"] is True and len(r["skills"]) >= 1, r["name"])
    bad("同名的草稿", "POST", "/admin/extract/competition", {"text": text}, admin, 409, "同名"); bad("對不到任何技能", "POST", "/admin/extract/competition", {"text": "這是一份沒有提到任何技能的公告，只有時間地點與注意事項，請大家踴躍參加，謝謝各位的支持與配合，詳情請見官方網站的說明。"}, admin, 422, "技能"); bad("模型沒有回應", "POST", "/admin/extract/competition", {"text": "500-test " + text}, admin, 502, "擷取失敗")

    step("4 成長建議送出前的輸入檢查")
    P, gb = "/me/growth-advice/preview", {"goal": "目標", "question": "問題"}
    for name, ch, w in (("沒填目標", {"goal": None}, "成長目標"), ("目標空白", {"goal": " "}, "成長目標"), ("沒填問題", {"question": None}, "成長目標"), ("問題 501 個字", {"question": "字" * 501}, "最多"), ("段落是 null", {"sections": [None]}, "段落")): bad(name, "POST", P, {**gb, **ch}, A, 400, w)
    two = call("POST", P, {**gb, "goal": "字" * 200, "question": "字" * 500, "sections": ["BASIC", "BASIC"]}, A, 200)[1]; ok("剛好 200 與 500 個字可以；重複的段落只送一次", len(two["sections"]) == 1)
    bad("指紋空白不送", "POST", "/me/growth-advice", {**gb, "digest": " "}, A, 400, "同意並送出")
    for n in (2, 13, 23, 33, 43): t = login(n); call("POST", "/me/consents/ai", {"agree": True}, t); s, o = call("POST", P, {**gb, "sections": ["BASIC", "SKILLS", "AWARDS", "EXPERIENCE"]}, t); ok(f"student{n:03d}：學制、得獎層級與名次都用白話", s == 200 and not re.search(r"BACHELOR|MASTER|PHD|CAMPUS|NATIONAL|FIRST|TOP3|HONORABLE|FINALIST", o["text"]))

call("POST", "/admin/reset", {}, login("admin@example.edu"), 200)
if FAILED: print(f"\n沒過 {len(FAILED)} 項（共 {len(PASSED) + len(FAILED)} 項）："); print("\n".join("  ✗ " + f for f in FAILED)); sys.exit(1)
print(f"\n全部通過：{len(PASSED)} 項")
