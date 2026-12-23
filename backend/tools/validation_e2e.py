#!/usr/bin/env python3
"""
輸入檢查與狀態檢查（等價類的無效類、邊界值）：每一列只放一個錯的值，確認 API 拒絕、回正確的狀態碼，而且說得出原因。
主線走得通的情況在 fomo_e2e.py；這裡專門走「填錯、漏填、太早、太晚、不是你的」。

  python3 tools/validation_e2e.py http://localhost:8080

開始與結束都會重置示範資料，只能對 Demo 模式的環境執行。只用 Python 標準函式庫。
全部跑完才列出沒過的項目，一次看得到所有問題。
"""
import json, os, sys, urllib.error, urllib.parse, urllib.request

BASE = (sys.argv[1] if len(sys.argv) > 1 else "http://localhost:8080") + "/api/v1"
PW = os.environ.get("APP_DEMO_PASSWORD", "demo1234")
PASSED, FAILED = [], []
_opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))      # 本機測試不走代理


def call(method, path, body=None, token=None, expect=None):
    req = urllib.request.Request(BASE + path, method=method, data=None if body is None else json.dumps(body).encode())
    req.add_header("Content-Type", "application/json")
    if token: req.add_header("Authorization", "Bearer " + token)
    try:
        with _opener.open(req, timeout=60) as r: status, data = r.status, r.read()
    except urllib.error.HTTPError as e: status, data = e.code, e.read()
    try: out = json.loads(data) if data else None
    except ValueError: out = {"raw": data[:80].decode(errors="replace")}
    if expect is not None and status != expect:
        print(f"FAIL {method} {path} → {status}（預期 {expect}）: {out}"); sys.exit(1)
    return status, out


def login(n): return call("POST", "/auth/login", {"account": n if isinstance(n, str) else "student%03d@example.edu" % n, "password": PW}, expect=200)[1]["token"]
def step(msg): print(f"\n=== {msg}")
def ok(name, cond, detail=""):
    (PASSED if cond else FAILED).append(name); print(f"  {'✓' if cond else '✗ FAIL'} {name}" + (f"　{detail}" if detail else ""))
def bad(name, method, path, body, token, status, words):
    """預期被拒絕：狀態碼要對，訊息或代碼要含 words（說得出原因）"""
    s, out = call(method, path, body, token); out = out or {}
    ok(name, s == status and words in f"{out.get('message', '')} {out.get('code', '')}", f"{s} {out.get('message', out)}"[:110])
def cases(prefix, method, path, base, token, rows):
    """以正常的 base 為底，一次只換一個欄位。rows：(說明, {要換的欄位}, 狀態碼, 訊息裡要有的字)"""
    for i, (name, change, status, words) in enumerate(rows, 1): bad(f"{prefix}{i} {name}", method, path, {**base, **change}, token, status, words)
def good(name, method, path, body, token, check=lambda o: True):
    s, out = call(method, path, body, token); ok(name, s == 200 and bool(check(out)), "" if s == 200 else f"{s} {out}"[:160]); return out


admin = login("admin@example.edu"); call("POST", "/admin/reset", {}, admin, 200); admin = login("admin@example.edu")
meta = call("GET", "/meta", None, None, 200)[1]
SK = {s["name"]: s["id"] for s in meta["skills"]}; K = SK["簡報設計"]; K2 = SK["資料視覺化"]
COMPS = call("GET", "/competitions", None, login(1), 200)[1]
teamable = [c for c in COMPS if c["status"] != "CLOSED" and c["applyDeadline"] and c["teamMin"] and (c["teamMax"] or 0) >= 4 and c["daysLeft"] > 5]
teamable.sort(key=lambda c: (c["teamMin"], c["id"]))                         # 下限低的在前：一個人也能成隊，測得到後面的狀態
NONE = 999999


# ---------------------------------------------------------------- 1 帳號
step("1 註冊與登入（FR-01）")
reg = {"studentNo": "V0000001", "name": "輸入測試生", "email": "validation1@example.edu", "password": "Test-pass-1", "degree": "BACHELOR", "year": 2,
       "departmentId": meta["departments"][0]["id"], "expectedGraduation": "2029-06-30", "consent": True}
cases("VA-R", "POST", "/auth/register", reg, None, [
    ("沒有同意條款", {"consent": None}, 400, "必須同意"), ("不同意條款", {"consent": False}, 400, "必須同意"),
    ("沒填學號", {"studentNo": None}, 400, "必填"), ("學號是空白", {"studentNo": "  "}, 400, "必填"),
    ("沒填姓名", {"name": None}, 400, "必填"), ("沒填 Email", {"email": ""}, 400, "必填"), ("沒填密碼", {"password": None}, 400, "必填"),
    ("Email 沒有網域", {"email": "abc"}, 400, "Email 格式"),
    ("沒選學制", {"degree": None}, 400, "學制"), ("學制不在清單", {"degree": "HIGH"}, 400, "學制"),
    ("沒填年級", {"year": None}, 400, "年級"), ("年級 0", {"year": 0}, 400, "年級"), ("年級 8", {"year": 8}, 400, "年級"),
    ("沒選系所", {"departmentId": None}, 400, "系所"), ("系所不存在", {"departmentId": NONE}, 400, "系所"),
    ("入學年度 89", {"entryYear": 89}, 400, "入學學年度"), ("入學年度太晚", {"entryYear": 150}, 400, "入學學年度"),
    ("沒填畢業日", {"expectedGraduation": None}, 400, "預計畢業日"), ("畢業日格式錯", {"expectedGraduation": "2029/6/30"}, 400, "預計畢業日")])
r = good("VA-R20 年級 7、選填都填：註冊成功，照填的設定", "POST", "/auth/register", {**reg, "year": 7, "entryYear": 112, "hoursPerWeek": 5, "openToInvite": False, "aiConsent": True}, None)
N = r["token"]; me = call("GET", "/me", None, N, 200)[1]
ok("VA-R21 時數、開放被邀請、入學年度都照填的存", me["availability"]["hoursPerWeek"] == 5 and me["profile"]["openToInvite"] is False and me["entryYear"] == 112)
bad("VA-R22 同一個學號再註冊", "POST", "/auth/register", {**reg, "email": "validation2@example.edu"}, None, 409, "已註冊")
bad("VA-R23 同一個 Email 再註冊（大小寫不同也算）", "POST", "/auth/register", {**reg, "studentNo": "V0000002", "email": "VALIDATION1@example.edu"}, None, 409, "已註冊")
for i, (name, body) in enumerate([("沒填帳號", {"password": PW}), ("沒填密碼", {"account": "student001@example.edu"}), ("帳號不存在", {"account": "nobody@example.edu", "password": PW}),
                                  ("密碼錯", {"account": "student001@example.edu", "password": "x"})], 1): bad(f"VA-L{i} {name}", "POST", "/auth/login", body, None, 401, "")
good("VA-L5 用學號也能登入", "POST", "/auth/login", {"account": "V0000001", "password": reg["password"]}, None, lambda o: o["token"])
for i, v in enumerate([None, "", "fr", 1], 1): bad(f"VA-G{i} 語言設成 {v!r}", "PUT", "/me/locale", {"locale": v}, N, 400, "locale")

# ---------------------------------------------------------------- 2 個人資料
step("2 個人資料（FR-02、FR-25）")
A = login(1); meA = call("GET", "/me", None, A, 200)[1]
opts = call("GET", "/courses/options", None, A, 200)[1]
ok("VA-C1 科目表預設帶出自己的系所與學制", opts["departmentId"] == meA["departmentId"] and opts["degree"] == meA["degree"] and opts["nearestYear"] in (opts["years"] or [None]))
o2 = call("GET", f"/courses/options?departmentId={meta['departments'][-1]['id']}&degree=PHD", None, A, 200)[1]
ok("VA-C2 指定別的系所與學制", o2["departmentId"] == meta["departments"][-1]["id"] and o2["degree"] == "PHD")
bad("VA-C3 沒給入學年度也沒給關鍵字", "GET", "/courses", None, A, 400, "entryYear")
bad("VA-C4 沒給系所", "GET", f"/courses?entryYear={opts['nearestYear'] or 112}", None, A, 400, "departmentId")
Y = opts["nearestYear"] or 112; q = f"departmentId={opts['departmentId']}&entryYear={Y}"
allc = call("GET", f"/courses?{q}", None, A, 200)[1]; req_ = call("GET", f"/courses?{q}&requirement=REQUIRED&degree=BACHELOR", None, A, 200)[1]
gen = call("GET", f"/courses?{q}&requirement=GENERAL", None, A, 200)[1]
ok("VA-C5 必修只列必修、通識只列通識", all(c["requirement"] == "REQUIRED" for c in req_) and all(c["requirement"] == "GENERAL" for c in gen) and len(allc) >= len(req_), f"全部 {len(allc)}、必修 {len(req_)}、通識 {len(gen)}")
hit = call("GET", "/courses?q=" + urllib.parse.quote("程式"), None, A, 200)[1]; ok("VA-C6 關鍵字搜尋全校科目", hit and all("程式" in c["name"] for c in hit), f"{len(hit)} 門")
ok("VA-C7 空白關鍵字等於沒給", call("GET", f"/courses?q=%20&{q}", None, A, 200)[1] == allc)
course = next(c for c in hit if not c["skills"]) if any(not c["skills"] for c in hit) else hit[0]
for i, (name, g, words) in enumerate([("沒選課程", {"score": 80}, "必填"), ("沒填分數", {"courseId": course["id"]}, "必填"), ("分數 −1", {"courseId": course["id"], "score": -1}, "必填"),
        ("分數 101", {"courseId": course["id"], "score": 101}, "必填"), ("科目不存在", {"courseId": NONE, "score": 80}, "科目不存在"),
        ("學期格式錯", {"courseId": course["id"], "score": 80, "semester": "115-3"}, "學期格式")], 1): bad(f"VA-S{i} {name}", "PUT", "/me/grades", [g], N, 400, words)
for score in (0, 100):
    good(f"VA-S 分數 {score}（邊界）", "PUT", "/me/grades", [{"courseId": course["id"], "score": score, "skillIds": [K, None]}], N, lambda o: next(g for g in o["grades"] if g["courseId"] == course["id"])["score"] == score)
good("VA-S9 學期自己填", "PUT", "/me/grades", [{"courseId": course["id"], "score": 88, "semester": "114-2"}], N, lambda o: next(g for g in o["grades"] if g["courseId"] == course["id"])["semester"] == "114-2")
good("VA-S10 學期空白：依入學年度推算", "PUT", "/me/grades", [{"courseId": course["id"], "score": 88, "semester": " "}], N, lambda o: next(g for g in o["grades"] if g["courseId"] == course["id"])["semester"].startswith("11"))
for i, (name, b, words) in enumerate([("沒選技能", {"level": 1}, "必填"), ("沒選階級", {"skillId": K}, "必填"), ("階級 0", {"skillId": K, "level": 0}, "階級"), ("階級 4", {"skillId": K, "level": 4}, "階級"),
        ("佐證 101 個字", {"skillId": K, "level": 1, "note": "字" * 101}, "100 個字"), ("技能不存在", {"skillId": NONE, "level": 1}, "技能不存在")], 1): bad(f"VA-K{i} 技能自評：{name}", "PUT", "/me/skills", [b], N, 400, words)
lv = lambda o, k: next((s for s in o["skills"] if s["skillId"] == k), None)
good("VA-K7 佐證剛好 100 個字", "PUT", "/me/skills", [{"skillId": K, "level": 1, "note": "字" * 100}], N, lambda o: lv(o, K)["level"] == 1)
good("VA-K8 改成 3 進階、不重填佐證", "PUT", "/me/skills", [{"skillId": K, "level": 3}], N, lambda o: lv(o, K)["level"] >= 2)
good("VA-K9 佐證空白也可以", "PUT", "/me/skills", [{"skillId": K2, "level": 1, "note": " "}], N, lambda o: lv(o, K2) is not None)
good("VA-K10 刪掉一項自評，另一項還在", "DELETE", f"/me/skills/{K2}", None, N, lambda o: lv(o, K2) is None and lv(o, K) is not None)
cred = {"type": "PORTFOLIO", "title": "課程網站", "tier": 2, "skillIds": [K]}
cases("VA-P", "POST", "/me/credentials", cred, N, [
    ("沒選類型", {"type": None}, 400, "type"), ("類型不在清單", {"type": "GAME"}, 400, "type"), ("沒選階級", {"tier": None}, 400, "階級"), ("階級 0", {"tier": 0}, 400, "階級"), ("階級 4", {"tier": 4}, 400, "階級"),
    ("沒填名稱", {"title": None}, 400, "名稱"), ("名稱空白", {"title": " "}, 400, "名稱"), ("沒選技能", {"skillIds": []}, 400, "技能"), ("沒給技能欄位", {"skillIds": None}, 400, "技能"),
    ("技能 6 項", {"skillIds": list(SK.values())[:6]}, 400, "技能"), ("技能不存在", {"skillIds": [NONE]}, 400, "技能不存在"), ("日期格式錯", {"obtainedOn": "2026/1/1"}, 400, "日期格式"),
    ("連結不是網址", {"proofUrl": "ftp://x"}, 400, "http"), ("連結有空白", {"proofUrl": "https://a b"}, 400, "http"), ("證照對照表沒有這一項", {"type": "CERTIFICATE", "catalogId": NONE}, 404, "證照對照表")])
o = good("VA-P16 技能 5 項、名稱超長：收下並截到 120 個字", "POST", "/me/credentials", {**cred, "title": "長" * 130, "skillIds": list(SK.values())[:5], "obtainedOn": "2026-01-01", "proofUrl": "https://example.edu/a", "note": "備註", "issuer": "系上"}, N)
ok("VA-P17 名稱截到 120 個字", max(len(c["title"]) for c in o["credentials"]) == 120)
good("VA-P18 日期與連結是空白：當成沒填", "POST", "/me/credentials", {**cred, "title": "空白欄位", "obtainedOn": " ", "proofUrl": " "}, N, lambda o: next(c for c in o["credentials"] if c["title"] == "空白欄位")["proofUrl"] is None)
cert = next(iter(meta.get("certificates") or meta.get("certificateCatalog") or []), None)
if cert: good("VA-P19 選對照表的證照：名稱由對照表決定", "POST", "/me/credentials", {"type": "CERTIFICATE", "title": "隨便寫", "catalogId": cert["id"]}, N, lambda o: any(c["title"] == cert["name"] for c in o["credentials"]))
good("VA-P20 證照不在對照表：自己選階級與技能", "POST", "/me/credentials", {**cred, "type": "CERTIFICATE", "title": "社團證書"}, N, lambda o: any(c["title"] == "社團證書" for c in o["credentials"]))
aw = {"competition": "測試競賽", "level": "CAMPUS", "rank": "FIRST", "awardDate": "2026-05-01", "skillIds": [K]}
cases("VA-W", "POST", "/me/awards", aw, N, [
    ("沒填競賽名稱", {"competition": None}, 400, "必填"), ("名稱空白", {"competition": ""}, 400, "必填"), ("沒選層級", {"level": None}, 400, "必填"), ("層級不在清單", {"level": "CITY"}, 400, "必填"),
    ("沒選名次", {"rank": None}, 400, "必填"), ("名次不在清單", {"rank": "FOURTH"}, 400, "必填"), ("沒填日期", {"awardDate": None}, 400, "日期格式"), ("日期格式錯", {"awardDate": "5/1"}, 400, "日期格式"),
    ("技能 6 項", {"skillIds": list(SK.values())[:6]}, 400, "最多對應"), ("連結不是網址", {"proofUrl": "abc"}, 400, "http")])
good("VA-W11 不選技能、連結空白", "POST", "/me/awards", {**aw, "competition": "沒選技能", "skillIds": None, "proofUrl": " "}, N, lambda o: any(a["competition"] == "沒選技能" for a in o["awards"]))
good("VA-W12 有連結", "POST", "/me/awards", {**aw, "competition": "有連結", "proofUrl": "https://example.edu/p"}, N, lambda o: next(a for a in o["awards"] if a["competition"] == "有連結")["proofUrl"] == "https://example.edu/p")
av = {"hoursPerWeek": 10, "availableFrom": "2026-12-01", "availableTo": "2027-06-30"}
cases("VA-H", "PUT", "/me/availability", av, N, [("沒填時數", {"hoursPerWeek": None}, 400, "0–80"), ("時數 −1", {"hoursPerWeek": -1}, 400, "0–80"), ("時數 81", {"hoursPerWeek": 81}, 400, "0–80"),
    ("沒填開始日", {"availableFrom": None}, 400, "日期格式"), ("結束早於開始", {"availableTo": "2026-11-30"}, 400, "結束日")])
for h in (0, 80): good(f"VA-H 時數 {h}（邊界）", "PUT", "/me/availability", {**av, "hoursPerWeek": h, "availableTo": av["availableFrom"]}, N, lambda o: o["availability"]["hoursPerWeek"] == h)
good("VA-H8 改回來", "PUT", "/me/availability", {**av, "availableTo": "2027-12-31"}, N)
cases("VA-F", "PUT", "/me/profile", {}, N, [("自我介紹 301 個字", {"intro": "字" * 301}, 400, "300"), ("角色 61 個字", {"desiredRoles": "字" * 61}, 400, "60"), ("頭像不在清單", {"avatar": "cat"}, 400, "頭像"),
    ("偏好不在清單", {"prefTeam": "X"}, 400, "合作偏好"), ("時段是 7-0", {"timeSlots": ["7-0"]}, 400, "時段"), ("時段是 null", {"timeSlots": [None]}, 400, "時段"), ("時數 −1", {"hoursPerWeek": -1}, 400, "0–80"), ("時數 81", {"hoursPerWeek": 81}, 400, "0–80")])
good("VA-F9 剛好 300 與 60 個字", "PUT", "/me/profile", {"intro": "字" * 300, "desiredRoles": "字" * 60, "avatar": "wink", "prefComm": "TEXT", "timeSlots": ["6-3", "0-0", "0-0"]}, N,
     lambda o: len(o["profile"]["intro"]) == 300 and o["profile"]["timeSlots"] == ["0-0", "6-3"])
good("VA-F10 送空字串：清空", "PUT", "/me/profile", {"intro": "", "avatar": "", "prefComm": "", "timeSlots": []}, N, lambda o: o["profile"]["intro"] is None and o["profile"]["avatar"] is None and o["profile"]["timeSlots"] == [])
cases("VA-U", "POST", "/me/graduation", {}, N, [("沒給狀態", {}, 400, "status"), ("狀態不在清單", {"status": "QUIT"}, 400, "status"), ("延畢沒給日期", {"status": "EXTENDED"}, 400, "預計畢業日"),
    ("升學沒給學制", {"status": "CONTINUING", "expectedGraduation": "2031-06-30"}, 400, "升學"), ("升學的學制不能是學士", {"status": "CONTINUING", "expectedGraduation": "2031-06-30", "degree": "BACHELOR"}, 400, "升學")])
good("VA-U6 延畢：只改日期", "POST", "/me/graduation", {"status": "EXTENDED", "expectedGraduation": "2030-01-31"}, N, lambda o: o["expectedGraduation"] == "2030-01-31" and o["degree"] == "BACHELOR")
good("VA-U7 升學：改學制，年級回到 1", "POST", "/me/graduation", {"status": "CONTINUING", "expectedGraduation": "2032-06-30", "degree": "MASTER"}, N, lambda o: o["degree"] == "MASTER" and o["year"] == 1)
today = meta["now"][:10]
good("VA-U8 已畢業：預計畢業日改成今天", "POST", "/me/graduation", {"status": "GRADUATED"}, N, lambda o: o["expectedGraduation"] <= today)
call("POST", "/me/graduation", {"status": "EXTENDED", "expectedGraduation": "2030-01-31"}, N, 200)
bad("VA-Z1 看不存在的人的履歷", "GET", f"/users/{NONE}/resume", None, A, 404, "找不到")
bad("VA-Z2 看管理員的履歷", "GET", f"/users/{call('GET', '/me', None, admin, 200)[1]['id']}/resume", None, A, 404, "找不到")

# ---------------------------------------------------------------- 3 開隊
step("3 開隊與完整表單（FR-06）")
c0 = teamable[0]; lo, hi = c0["teamMin"], c0["teamMax"]
free = lambda n: login(n)
def nobody_in(comp, start=20):
    """找一個還沒參加這場比賽、時數夠的同學"""
    for n in range(start, 51):
        t = login(n); m = call("GET", "/me", None, t, 200)[1]
        joined = any((x.get("competition") or {}).get("id") == comp["id"] and x["status"] not in ("CANCELLED", "EXPIRED", "CLOSED") for x in call("GET", "/cases?member=true", None, t, 200)[1])
        if not joined and (m["availability"] or {}).get("hoursPerWeek", 0) - (m.get("committedHours") or 0) >= 6: return n, t, m
    raise SystemExit("找不到合適的同學")
n1, P, meP = nobody_in(c0)
team = {"competitionId": c0["id"], "title": "輸入檢查隊", "need": hi - 1, "skills": [{"skillId": K, "required": False, "minLevel": 1}], "intro": "測試", "hoursPerWeek": 2, "sizeConfirmed": True}
nodate = next((c for c in COMPS if not c["applyDeadline"]), None); solo = next((c for c in COMPS if c["teamMax"] == 1 and c["status"] != "CLOSED" and c["applyDeadline"]), None)
nosize = next((c for c in COMPS if c["teamMin"] is None and c["teamMax"] is None and c["applyDeadline"] and c["status"] != "CLOSED"), None)
half = next((c for c in COMPS if (c["teamMin"] is None) != (c["teamMax"] is None) and c["applyDeadline"] and c["status"] != "CLOSED"), None)
rows = [("沒選比賽", {"competitionId": None}, 400, "請先選"), ("比賽不存在", {"competitionId": NONE}, 400, "找不到"), ("沒填隊名", {"title": None}, 400, "隊名"), ("隊名空白", {"title": " "}, 400, "隊名"),
    ("隊名 41 個字", {"title": "隊" * 41}, 400, "40"), ("介紹 201 個字", {"intro": "字" * 201}, 400, "200"), ("沒按人數確認", {"sizeConfirmed": None}, 400, "人數確認"),
    ("沒填缺幾人", {"need": None}, 400, "還缺幾人"), ("缺太多人", {"need": hi}, 400, "還缺幾人"), ("缺 0 人", {"need": 0}, 400, "還缺幾人"), ("時數 0", {"hoursPerWeek": 0}, 400, "1–40"), ("時數 41", {"hoursPerWeek": 41}, 400, "1–40"),
    ("沒選技能", {"skills": []}, 400, "至少選 1 項"), ("沒給技能欄位", {"skills": None}, 400, "至少選 1 項"), ("技能 7 項", {"skills": [{"skillId": i} for i in list(SK.values())[:7]]}, 400, "最多 6"),
    ("技能重複", {"skills": [{"skillId": K}, {"skillId": K}]}, 400, "重複"), ("技能沒有編號", {"skills": [{"skillId": None}]}, 400, "重複或格式"), ("技能等級 0", {"skills": [{"skillId": K, "minLevel": 0}]}, 400, "最低等級"),
    ("技能等級 4", {"skills": [{"skillId": K, "minLevel": 4}]}, 400, "最低等級"), ("技能不存在", {"skills": [{"skillId": NONE}]}, 400, "技能表"),
    ("下限 0", {"sizeMin": 0}, 400, "不合理"), ("上限比下限小", {"sizeMin": 3, "sizeMax": 2}, 400, "不合理"), ("上限 51", {"sizeMax": 51}, 400, "不合理"), ("上限 1：是個人賽", {"sizeMin": 1, "sizeMax": 1}, 400, "個人賽")]
if nodate: rows.append(("比賽還沒公告截止日", {"competitionId": nodate["id"]}, 400, "截止日"))
if solo: rows.append(("個人賽", {"competitionId": solo["id"]}, 400, "個人賽"))
if nosize: rows.append(("比賽沒有人數資料", {"competitionId": nosize["id"]}, 400, "還沒有資料"))
if half: rows.append(("比賽人數資料只有一半", {"competitionId": half["id"]}, 400, "不完整"))
cases("VA-T", "POST", "/cases", team, P, rows)
bad("VA-T40 need 不是數字：請求格式錯誤", "POST", "/cases", {**team, "need": "三"}, P, 400, "格式錯誤")
bad("VA-T41 管理員不能開隊", "POST", "/cases", team, admin, 403, "學生")
T = good("VA-T42 隊名 40 個字、介紹 200 個字（邊界）：開隊成功", "POST", "/cases", {**team, "title": "隊" * 40, "intro": "字" * 200}, P); tid = T["id"]; role = T["roles"][0]["id"]
full = {"title": "草稿隊", "type": "COMPETITION", "description": "說明", "teamSize": 3, "applyDeadline": "2026-12-20", "startDate": "2026-12-21", "endDate": "2027-01-31", "competitionId": teamable[1]["id"],
        "roles": [{"roleName": "美編", "headcount": 2, "hoursPerWeek": 2, "skills": [{"skillId": K, "minLevel": 1}]}]}
one = lambda **kw: {"roles": [{**full["roles"][0], **kw}]}
n2, D, meD = nobody_in(teamable[1], n1 + 1)
cases("VA-Y", "POST", "/cases", full, D, [("沒填標題", {"title": None}, 400, "標題"), ("標題空白", {"title": " "}, 400, "標題"), ("不是比賽", {"type": "RESEARCH"}, 400, "只開放比賽"), ("沒選比賽", {"competitionId": None}, 400, "請先選"),
    ("沒填人數", {"teamSize": None}, 400, "至少 2 人"), ("人數 1", {"teamSize": 1}, 400, "至少 2 人"), ("日期格式錯", {"startDate": "12/21"}, 400, "日期格式"), ("截止日格式錯", {"applyDeadline": "明天"}, 400, "截止日格式"),
    ("結束早於開始", {"endDate": "2026-12-20"}, 400, "結束日"), ("比賽不存在", {"competitionId": NONE}, 400, "競賽不存在"), ("老師不存在", {"advisorTeacherId": NONE}, 400, "教師不存在"),
    ("沒有角色", {"roles": []}, 400, "至少一個角色"), ("沒給角色欄位", {"roles": None}, 400, "至少一個角色"), ("角色沒名稱", one(roleName=None), 400, "角色名稱"), ("角色名稱空白", one(roleName=""), 400, "角色名稱"),
    ("沒填名額", one(headcount=None), 400, "角色名稱與名額"), ("名額 0", one(headcount=0), 400, "角色名稱與名額"), ("角色沒技能", one(skills=[]), 400, "至少一項技能"), ("沒給角色技能欄位", one(skills=None), 400, "至少一項技能"),
    ("技能沒編號", one(skills=[{"minLevel": 1}]), 400, "技能條件"), ("技能沒等級", one(skills=[{"skillId": K}]), 400, "技能條件"), ("技能等級 0", one(skills=[{"skillId": K, "minLevel": 0}]), 400, "技能條件"),
    ("技能等級 4", one(skills=[{"skillId": K, "minLevel": 4}]), 400, "技能條件"), ("名額總和對不上", {"teamSize": 5}, 400, "總和")])
dr = good("VA-Y25 存成草稿", "POST", "/cases", {**full, "description": None, "applyDeadline": "2026-12-20T18:00:00", "roles": [{**full["roles"][0], "hoursPerWeek": None, "skills": [{"skillId": K, "minLevel": 1, "isRequired": False}, {"skillId": K2, "minLevel": 1, "isRequired": True}]}]}, D, lambda o: o["status"] == "DRAFT")
bad("VA-Y26 別人看不到草稿", "GET", f"/cases/{dr['id']}", None, P, 404, "找不到隊伍")
good("VA-Y27 管理員看得到草稿", "GET", f"/cases/{dr['id']}", None, admin)
bad("VA-Y28 別人不能改草稿", "PUT", f"/cases/{dr['id']}", full, P, 403, "只有隊長")
good("VA-Y29 改草稿（截止時間帶時區）", "PUT", f"/cases/{dr['id']}", {**full, "title": "改過的草稿", "applyDeadline": "2026-12-20T10:00:00Z"}, D, lambda o: o["title"] == "改過的草稿")
good("VA-Y30 改草稿（+08:00）", "PUT", f"/cases/{dr['id']}", {**full, "applyDeadline": "2026-12-20T18:00:00+08:00", "description": None}, D)
bad("VA-Y31 還沒成隊不能標開始執行", "POST", f"/cases/{dr['id']}/start", {}, D, 409, "成案後")
call("PUT", f"/cases/{dr['id']}", {**full, "applyDeadline": "2026-12-01"}, D, 200); bad("VA-Y32 截止日已過的草稿不能發布", "POST", f"/cases/{dr['id']}/publish", {}, D, 400, "晚於現在")
call("PUT", f"/cases/{dr['id']}", full, D, 200); good("VA-Y33 發布", "POST", f"/cases/{dr['id']}/publish", {}, D, lambda o: o["status"] == "OPEN")
bad("VA-Y34 發布過的不能再發布", "POST", f"/cases/{dr['id']}/publish", {}, D, 409, "只有草稿")
bad("VA-Y35 發布之後不能用草稿的方式改", "PUT", f"/cases/{dr['id']}", full, D, 409, "只有草稿")
call("POST", f"/cases/{dr['id']}/form", {}, D); good("VA-Y36 成隊之後可以標開始執行", "POST", f"/cases/{dr['id']}/start", {}, D, lambda o: o["status"] == "IN_PROGRESS")
n3, D2, _ = nobody_in(teamable[2], 30); d2 = call("POST", "/cases", {**full, "competitionId": teamable[2]["id"]}, D2, 200)[1]
good("VA-Y37 草稿可以直接作廢", "POST", f"/cases/{d2['id']}/cancel", {}, D2, lambda o: o["status"] == "CANCELLED")
call("PUT", "/admin/params", {"params": {"max_open_cases": 1}}, admin, 200)
other = next(c for c in teamable if c["id"] not in (c0["id"], teamable[1]["id"], teamable[2]["id"]))
bad("VA-T43 招募中的隊伍到上限", "POST", "/cases", {**team, "competitionId": other["id"], "need": other["teamMax"] - 1}, P, 409, "上限")
d3 = call("POST", "/cases", {**full, "competitionId": other["id"]}, P, 200)[1]; bad("VA-T44 草稿發布時也看上限", "POST", f"/cases/{d3['id']}/publish", {}, P, 409, "上限"); call("POST", f"/cases/{d3['id']}/cancel", {}, P, 200)
call("PUT", "/admin/params", {"params": {"max_open_cases": 0}}, admin, 200)
for i, qs in enumerate(["status=OPEN", "type=COMPETITION", f"skillId={K}", "q=" + urllib.parse.quote("隊"), "q=%20", "mine=true"], 1): good(f"VA-Q{i} 隊伍清單：{urllib.parse.unquote(qs)}", "GET", f"/cases?{qs}", None, P, lambda o: isinstance(o, list) and o)
for i, qs in enumerate([f"competitionId={c0['id']}", f"skillId={K}", "q=" + urllib.parse.quote("隊隊"), "q=%20", "mine=true"], 1): good(f"VA-Q{i + 6} 隊伍牆：{urllib.parse.unquote(qs)}", "GET", f"/cases/wall?{qs}", None, P, lambda o: o)
good("VA-Q12 隊伍牆：找不到就是空的", "GET", "/cases/wall?q=zzzz", None, P, lambda o: o == [])

# ---------------------------------------------------------------- 4 申請與邀請
step("4 申請、邀請與回覆（FR-10）")
n4, Q1, meQ1 = nobody_in(c0, n1 + 1); n5, Q2, meQ2 = nobody_in(c0, n4 + 1); n6, Q3, meQ3 = nobody_in(c0, n5 + 1)
E = f"/roles/{role}/engagements"
bad("VA-E1 沒說是申請還是邀請", "POST", E, {}, Q1, 400, "direction"); bad("VA-E2 方向不在清單", "POST", E, {"direction": "BOTH"}, Q1, 400, "direction")
bad("VA-E3 附的話 301 個字", "POST", E, {"direction": "APPLY", "message": "字" * 301}, Q1, 400, "300")
bad("VA-E4 邀請沒指定同學", "POST", E, {"direction": "INVITE"}, P, 400, "userId"); bad("VA-E5 邀請不存在的同學", "POST", E, {"direction": "INVITE", "userId": NONE}, P, 404, "找不到")
bad("VA-E6 不是隊長不能邀請", "POST", E, {"direction": "INVITE", "userId": meQ2["id"]}, Q1, 403, "隊長"); bad("VA-E7 職缺不存在", "POST", f"/roles/{NONE}/engagements", {"direction": "APPLY"}, Q1, 404, "")
bad("VA-E8 不能邀請自己", "POST", E, {"direction": "INVITE", "userId": meP["id"]}, P, 422, "")
ea = good("VA-E9 附的話剛好 300 個字", "POST", E, {"direction": "APPLY", "message": "字" * 300}, Q1)["id"]
bad("VA-E10 重複申請", "POST", E, {"direction": "APPLY"}, Q1, 422, "") if call("POST", E, {"direction": "APPLY"}, Q1)[0] == 422 else bad("VA-E10 重複申請", "POST", E, {"direction": "APPLY"}, Q1, 409, "")
bad("VA-E11 申請人不能自己接受", "POST", f"/engagements/{ea}/accept", {}, Q1, 403, ""); bad("VA-E12 不相干的人不能婉拒", "POST", f"/engagements/{ea}/decline", {}, Q2, 403, "回覆")
bad("VA-E13 隊長不能取消別人的申請", "POST", f"/engagements/{ea}/withdraw", {}, P, 403, ""); bad("VA-E14 申請不存在", "POST", f"/engagements/{NONE}/accept", {}, P, 404, "找不到")
good("VA-E15 接受", "POST", f"/engagements/{ea}/accept", {}, P)
for i, act in enumerate(("accept", "decline"), 16): bad(f"VA-E{i} 接受過的再{act}", "POST", f"/engagements/{ea}/{act}", {}, P, 409, "")
bad("VA-E18 接受過的不能取消", "POST", f"/engagements/{ea}/withdraw", {}, Q1, 409, "處理過")
eb = call("POST", E, {"direction": "APPLY"}, Q2, 200)[1]["id"]; call("POST", f"/engagements/{eb}/withdraw", {}, Q2, 200); bad("VA-E19 取消掉的申請不能再接受", "POST", f"/engagements/{eb}/accept", {}, P, 409, "")
eb = call("POST", E, {"direction": "APPLY"}, Q2, 200)[1]["id"]; call("POST", f"/engagements/{eb}/decline", {}, P, 200); bad("VA-E20 婉拒過的不能再接受", "POST", f"/engagements/{eb}/accept", {}, P, 409, "")
call("PUT", "/admin/params", {"params": {"max_pending_applications": 1}}, admin, 200)
role_other = next((r for c in call("GET", "/cases/wall?fit=true", None, Q3, 200)[1] for r in c["roles"] if c["id"] != tid), None)

# ---------------------------------------------------------------- 5 招募調整
step("5 人數確認、招募調整、退出、報名標記（FR-06、FR-13、FR-14、FR-16）")
S = f"/cases/{tid}"
bad("VA-N1 不是隊長不能確認人數", "POST", f"{S}/size-confirm", {}, Q1, 403, "只有隊長"); bad("VA-N2 上限比下限小", "POST", f"{S}/size-confirm", {"sizeMin": 4, "sizeMax": 2}, P, 400, "不合理")
bad("VA-N3 上限比現在的人數少", "POST", f"{S}/size-confirm", {"sizeMin": 1, "sizeMax": 1}, P, 409, "超過每隊上限")
good("VA-N4 照比賽資料確認", "POST", f"{S}/size-confirm", None, P); good("VA-N5 上限調小：缺額跟著收", "POST", f"{S}/size-confirm", {"sizeMin": 2, "sizeMax": 3}, P, lambda o: sum(r["headcount"] - r["filledCount"] for r in o["roles"]) == 1)
for i, (name, b, st, w) in enumerate([("什麼都沒給", {}, 400, "請給要調整"), ("時數 0", {"hoursPerWeek": 0}, 400, "1–40"), ("時數 41", {"hoursPerWeek": 41}, 400, "1–40"), ("有隊友後調高時數", {"hoursPerWeek": 30}, 409, "只能調低"),
        ("缺 −1 人", {"need": -1}, 400, "負的"), ("缺太多人", {"need": 9}, 400, "最多"),], 6): bad(f"VA-N{i} {name}", "PUT", f"{S}/recruit", b, P, st, w)
good("VA-N12 時數沒變也可以送", "PUT", f"{S}/recruit", {"hoursPerWeek": 2, "need": 1}, P); good("VA-N13 時數調低", "PUT", f"{S}/recruit", {"hoursPerWeek": 1}, P, lambda o: o["roles"][0]["hoursPerWeek"] == 1)
bad("VA-N14 不是隊長不能調整", "PUT", f"{S}/recruit", {"need": 1}, Q1, 403, "只有隊長"); bad("VA-N15 不是隊長不能勾指導老師", "PUT", f"{S}/advisor", {"found": True}, Q1, 403, "")
bad("VA-N16 指導老師沒給 found", "PUT", f"{S}/advisor", {}, P, 400, "found"); good("VA-N17 勾「已找到」", "PUT", f"{S}/advisor", {"found": True}, P); good("VA-N18 再勾一次：沒有變化", "PUT", f"{S}/advisor", {"found": True}, P)
bad("VA-N19 隊長不能退出", "POST", f"{S}/leave", {}, P, 409, "隊長不能退出"); bad("VA-N20 不在隊伍裡不能退出", "POST", f"{S}/leave", {}, Q2, 404, "不在這支隊伍"); bad("VA-N21 請離不在隊伍裡的人", "DELETE", f"{S}/members/{meQ2['id']}", None, P, 404, "不在隊伍")
bad("VA-N22 還沒報名不能取消標記", "DELETE", f"{S}/registration", None, P, 409, "沒有標記"); bad("VA-N23 不是隊長不能標記報名", "POST", f"{S}/registration", {}, Q1, 403, "隊長")
good("VA-N24 缺額調成 0：成隊", "PUT", f"{S}/recruit", {"need": 0}, P, lambda o: o["status"] == "FORMED"); bad("VA-N25 成隊後不用再確認成隊", "POST", f"{S}/form", {}, P, 409, "不在招募中")
good("VA-N26 缺額調回 1：回到招募中", "PUT", f"{S}/recruit", {"need": 1}, P, lambda o: o["status"] == "OPEN"); good("VA-N27 上限改成現有人數：直接成隊", "POST", f"{S}/size-confirm", {"sizeMin": 2, "sizeMax": 2}, P, lambda o: o["status"] == "FORMED")
bad("VA-N28 成隊後不能再申請", "POST", E, {"direction": "APPLY"}, Q3, 409, "招募"); good("VA-N29 標記報名", "POST", f"{S}/registration", {}, P, lambda o: o["status"] == "IN_PROGRESS"); good("VA-N30 重複標記：沒有變化", "POST", f"{S}/registration", {}, P)
for i, (name, m, p, b) in enumerate([("改人數", "POST", "size-confirm", {}), ("調招募", "PUT", "recruit", {"need": 1}), ("改指導老師", "PUT", "advisor", {"found": False}), ("解散", "POST", "cancel", {})], 31): bad(f"VA-N{i} 報名後不能{name}", m, f"{S}/{p}", b, P, 409, "")
bad("VA-N35 報名後不能退出", "POST", f"{S}/leave", {}, Q1, 409, ""); bad("VA-N36 不是隊長不能取消標記", "DELETE", f"{S}/registration", None, Q1, 403, "只有隊長"); bad("VA-N37 比賽還沒結束不能互評", "POST", f"{S}/reviews", [], P, 409, "結案後")

# ---------------------------------------------------------------- 6 推薦與查詢
step("6 推薦、找老師、找同學的條件（FR-03、FR-08、FR-09、FR-20）")
c1 = teamable[0]["id"]; need = [{"skillId": K, "minLevel": 1}]
bad("VA-A1 職缺的推薦名單只有隊長看得到", "GET", f"/roles/{role}/recommendations", None, Q1, 403, ""); bad("VA-A2 職缺不存在", "GET", f"/roles/{NONE}/recommendations", None, P, 404, "")
good("VA-A3 給我的隊伍推薦：只有分數以外的理由", "GET", "/me/recommended-cases", None, login(12), lambda o: len(o) <= 10 and all(x["score"] is None and x["breakdown"] == {} for x in o))
ok("VA-A4 管理員沒有給自己的隊伍推薦", call("GET", "/me/recommended-cases", None, admin)[1] == [])
TM = "/agents/teammates"
bad("VA-A5 找隊友：成員不存在", "POST", TM, {"competitionId": c1, "memberIds": [NONE]}, Q3, 400, "成員不存在"); bad("VA-A6 找隊友：什麼條件都沒給", "POST", TM, {}, Q3, 400, "")
bad("VA-A7 找隊友：不是那支隊伍的成員", "POST", TM, {"caseId": tid}, Q3, 403, "成員"); bad("VA-A8 找隊友：技能超過 12 項", "POST", TM, {"skills": [{"skillId": i} for i in list(SK.values())[:13]]}, Q3, 400, "12")
bad("VA-A9 找隊友：技能不存在", "POST", TM, {"skills": [{"skillId": NONE}]}, Q3, 400, "技能不存在"); bad("VA-A10 找隊友：等級 0", "POST", TM, {"skills": [{"skillId": K, "minLevel": 0}]}, Q3, 400, "minLevel")
bad("VA-A11 找隊友：等級 4", "POST", TM, {"skills": [{"skillId": K, "minLevel": 4}]}, Q3, 400, "minLevel"); bad("VA-A12 找隊友：比賽不存在", "POST", TM, {"competitionId": NONE}, Q3, 404, "")
r = good("VA-A13 找隊友：自訂技能、重複的只算一次、名額與時數有上下限", "POST", TM, {"skills": [{"skillId": K}, {"skillId": K}, {"skillId": None}, {"skillId": K2, "minLevel": 3, "importance": "SUPPORT"}], "hoursPerWeek": 99, "seats": 2, "limit": 3, "memberIds": [None, meQ2["id"]]}, Q3)
rr = call("POST", TM, {"skills": [{"skillId": K}, {"skillId": K2, "minLevel": 2}]}, login(5), 200)[1]
ok("VA-A13b 回應裡沒有其他同學的分數、分項與互評得出的理由（DEF-007）", rr["candidates"] and not any(w in json.dumps([rr["candidates"], rr["blocked"], rr["suggestedTeam"]], ensure_ascii=False) for w in ('"score"', '"breakdown"', "合作標籤", "可信度係數", "得獎加成", "互評")))
ok("VA-A14 自己與已指定的成員不會出現在推薦裡", not {meQ3["id"], meQ2["id"]} & {x["userId"] for x in r["candidates"]} and len(r["candidates"]) <= 3)
good("VA-A15 找隊友：用自己的隊伍", "POST", TM, {"caseId": tid, "seats": 1}, P); good("VA-A16 找隊友：需求都已經會了，改列可加強的人", "POST", TM, {"skills": need}, N)
bad("VA-A17 管理員不能用找隊友", "POST", TM, {"skills": need}, admin, 403, "學生")
TC = "/agents/teachers"
bad("VA-A18 找老師：什麼條件都沒給", "POST", TC, {}, Q3, 400, "請指定"); bad("VA-A19 找老師：主題只有一個字", "POST", TC, {"topic": "a"}, Q3, 400, "請指定")
good("VA-A20 找老師：用主題找", "POST", TC, {"topic": "人工智慧、影像", "limit": 99}, Q3, lambda o: o); good("VA-A21 找老師：用技能找", "POST", TC, {"skills": need, "topic": " ", "limit": 0}, Q3)
good("VA-A22 找老師：用隊伍找", "POST", TC, {"caseId": tid}, P); bad("VA-A23 找老師：隊伍不存在", "POST", TC, {"caseId": NONE}, P, 404, "")
rk = good("VA-A24 老師名單：找不到就是 0 筆", "GET", "/teachers/ranking?q=zzzz&page=9&size=0", None, Q3, lambda o: o["items"] == [] and o["from"] == 0 and o["page"] == 1)
dep = rk["departments"][0]; good("VA-A25 老師名單：依系所、每頁 50 筆", "GET", f"/teachers/ranking?departmentId={dep['id']}&size=99&q=%20", None, Q3, lambda o: o["size"] == 50 and all(t["departmentId"] == dep["id"] for t in o["items"]))
tl = good("VA-A26 老師清單：依系所", "GET", f"/teachers?departmentId={dep['id']}&q=%20", None, Q3, lambda o: o and all(t["departmentId"] == dep["id"] for t in o))
good("VA-A27 老師清單：依技能", "GET", f"/teachers?skillId={K}", None, Q3, lambda o: all(any(s["skillId"] == K for s in t["skills"]) for t in o)); good("VA-A28 老師清單：關鍵字", "GET", "/teachers?q=" + urllib.parse.quote(tl[0]["name"]), None, Q3, lambda o: any(t["id"] == tl[0]["id"] for t in o))
cat = COMPS[0]["category"]; up = urllib.parse.quote
for i, (qs, chk) in enumerate([("status=open", lambda o: all(c["status"] != "CLOSED" for c in o)), ("status=closed", lambda o: all(c["status"] == "CLOSED" for c in o)), ("status=all", lambda o: len(o) == len(COMPS)), ("status=%20&category=%20&q=%20", lambda o: len(o) == len(COMPS)),
        ("category=" + up(cat), lambda o: o and all(c["category"] == cat for c in o)), ("q=" + up(COMPS[0]["name"][:4]), lambda o: any(c["id"] == COMPS[0]["id"] for c in o)), ("q=zzzz", lambda o: o == [])], 29): good(f"VA-A{i} 比賽清單：{urllib.parse.unquote(qs)}", "GET", f"/competitions?{qs}", None, Q3, chk)
good("VA-A36 推薦比賽：指定分類與筆數", "GET", f"/agents/competitions?limit=2&category={up(cat)}", None, Q3, lambda o: len(o["recommended"]) <= 2 and all(c["category"] == cat for c in o["recommended"])); good("VA-A37 推薦比賽：分類空白、筆數 0 當成 1", "GET", "/agents/competitions?limit=0&category=%20", None, Q3, lambda o: len(o["recommended"]) <= 1)
bad("VA-A38 比賽不存在", "GET", f"/competitions/{NONE}", None, Q3, 404, ""); bad("VA-A39 管理員沒有「想參加」", "GET", "/me/wanted-competitions", None, admin, 403, "學生")
bad("VA-A40 管理員不能用找同學", "GET", "/people", None, admin, 403, "學生"); good("VA-A41 找同學：關鍵字空白", "GET", "/people?q=%20&page=0&size=0", None, Q3, lambda o: o["page"] == 1); good("VA-A42 找同學：找不到", "GET", "/people?q=zzzz&page=9", None, Q3, lambda o: o["items"] == [])
bad("VA-A43 找同學：不是自己當隊長的隊伍", "GET", f"/people?caseId={tid}", None, Q3, 403, "隊長")

# ---------------------------------------------------------------- 7 投稿與通知
step("7 投稿比賽（FR-05）")
sub = {"name": "輸入檢查盃", "url": "https://example.edu/cup", "organizer": "測試單位", "description": "說明", "applyDeadline": "2027-03-01", "teamMin": 2, "teamMax": 4}
cases("VA-B", "POST", "/me/competition-submissions", sub, Q3, [("沒填名稱", {"name": None}, 400, "比賽名稱"), ("名稱 1 個字", {"name": "盃"}, 400, "比賽名稱"), ("名稱 161 個字", {"name": "盃" * 161}, 400, "160"), ("主辦 201 個字", {"organizer": "單" * 201}, 400, "200"),
    ("簡介 601 個字", {"description": "字" * 601}, 400, "600"), ("截止日格式錯", {"applyDeadline": "3/1"}, 400, "YYYY-MM-DD"), ("已經截止", {"applyDeadline": "2026-12-01"}, 400, "已經截止"), ("下限 0", {"teamMin": 0}, 400, "1 到 50"), ("下限 51", {"teamMin": 51, "teamMax": None}, 400, "1 到 50"),
    ("上限 0", {"teamMin": None, "teamMax": 0}, 400, "1 到 50"), ("上限 51", {"teamMax": 51}, 400, "1 到 50"), ("下限比上限大", {"teamMin": 5}, 400, "下限"), ("沒填網址", {"url": None}, 400, ""), ("網址帶帳號密碼", {"url": "https://a:b@example.edu/x"}, 400, ""), ("已經在清單裡的比賽", {"name": COMPS[0]["name"]}, 409, "已經在")])
s1 = good("VA-B16 只填必要的欄位", "POST", "/me/competition-submissions", {"name": "只填必要", "url": "https://example.edu/min", "applyDeadline": " ", "category": " "}, Q3, lambda o: o["status"] == "PENDING")
s2 = good("VA-B17 名稱 160 個字、分類照填", "POST", "/me/competition-submissions", {**sub, "name": "盃" * 160, "category": cat}, Q3)
bad("VA-B18 自己投過同一場", "POST", "/me/competition-submissions", {**sub, "name": "只填必要"}, Q3, 409, "你已經投稿過"); bad("VA-B19 別人投過同一場（同一個網址）", "POST", "/me/competition-submissions", {**sub, "name": "別的名稱", "url": "https://example.edu/min/"}, Q2, 409, "已經有同學投稿")
bad("VA-B20 不是自己的投稿不能收回", "DELETE", f"/me/competition-submissions/{s1['id']}", None, Q2, 404, "找不到"); bad("VA-B21 管理員不能投稿", "POST", "/me/competition-submissions", sub, admin, 403, "學生")
AC = "/admin/competitions"
bad("VA-B22 退回沒寫原因", "PUT", f"{AC}/{s1['id']}/reject", {}, admin, 400, "原因"); bad("VA-B23 退回原因 201 個字", "PUT", f"{AC}/{s1['id']}/reject", {"note": "字" * 201}, admin, 400, "200"); bad("VA-B24 退回不存在的比賽", "PUT", f"{AC}/{NONE}/reject", {"note": "x"}, admin, 404, "找不到")
bad("VA-B25 不是投稿的比賽不能退回", "PUT", f"{AC}/{COMPS[0]['id']}/reject", {"note": "x"}, admin, 409, "等待審核"); good("VA-B26 退回", "PUT", f"{AC}/{s1['id']}/reject", {"note": "請補官方公告"}, admin)
bad("VA-B27 退回過的不能再退", "PUT", f"{AC}/{s1['id']}/reject", {"note": "x"}, admin, 409, "等待審核"); bad("VA-B28 審核過的不能收回", "DELETE", f"/me/competition-submissions/{s1['id']}", None, Q3, 409, "審核過")
good("VA-B29 改好再投一次：沿用同一筆", "POST", "/me/competition-submissions", {**sub, "name": "只填必要", "url": "https://example.edu/min2"}, Q3, lambda o: o["id"] == s1["id"] and o["status"] == "PENDING")
bad("VA-B30 還沒有核心技能不能上架", "PUT", f"{AC}/{s1['id']}/approval", {}, admin, 409, "核心技能"); bad("VA-B31 上架不存在的比賽", "PUT", f"{AC}/{NONE}/approval", {"approved": True}, admin, 404, "找不到")

# ---------------------------------------------------------------- 8 管理
step("8 管理：比賽、老師、技能對照、參數（FR-22、FR-23）")
comp = {"name": "管理員新增盃", "skills": [{"skillId": K, "minLevel": 1, "importance": "CORE"}], "level": "NATIONAL", "eligibleDegrees": ["BACHELOR"], "teamMin": 2, "teamMax": 4, "applyDeadline": "2027-03-01"}
cases("VA-D", "POST", AC, comp, admin, [("沒填名稱", {"name": None}, 400, "必填"), ("名稱空白", {"name": " "}, 400, "必填"), ("層級不在清單", {"level": "CITY"}, 400, "level"), ("學制不在清單", {"eligibleDegrees": ["HIGH"]}, 400, "eligibleDegrees"), ("下限比上限大", {"teamMin": 5}, 400, "下限"),
    ("沒有技能", {"skills": []}, 400, "至少一項"), ("沒給技能欄位", {"skills": None}, 400, "至少一項"), ("技能不存在", {"skills": [{"skillId": NONE}]}, 400, "技能不存在"), ("技能沒編號", {"skills": [{"skillId": None}]}, 400, "技能不存在"), ("等級 0", {"skills": [{"skillId": K, "minLevel": 0}]}, 400, "1–3"),
    ("等級 4", {"skills": [{"skillId": K, "minLevel": 4}]}, 400, "1–3"), ("沒有核心技能", {"skills": [{"skillId": K, "importance": "SUPPORT"}]}, 400, "核心"), ("日期格式錯", {"eventDate": "3/1"}, 400, "日期格式"), ("同名", {"name": COMPS[0]["name"]}, 409, "同名")])
nc = good("VA-D15 只填必要：層級與學制用預設", "POST", AC, {"name": "只填必要盃", "skills": [{"skillId": K}], "eligibleDegrees": [], "category": " ", "approved": False}, admin, lambda o: o["level"] == "NATIONAL" and o["approved"] is False)
bad("VA-D16 沒上架的比賽學生看不到", "GET", f"/competitions/{nc['id']}", None, Q3, 404, "找不到"); bad("VA-D17 沒上架的比賽學生不能拿來找老師", "POST", TC, {"competitionId": nc["id"]}, Q3, 404, "")
bad("VA-D18 改不存在的比賽", "PUT", f"{AC}/{NONE}", comp, admin, 404, "找不到"); good("VA-D19 改一場比賽", "PUT", f"{AC}/{nc['id']}", {**comp, "prize": "獎" * 400, "description": "字" * 700}, admin, lambda o: len(o["description"]) == 600)
bad("VA-D20 有隊伍的比賽不能刪", "DELETE", f"{AC}/{c0['id']}", None, admin, 409, "停用"); good("VA-D21 停用", "PUT", f"{AC}/{nc['id']}/approval", {"approved": False}, admin, lambda o: o["approved"] is False); good("VA-D22 刪除", "DELETE", f"{AC}/{nc['id']}", None, admin)
tch = {"name": "測試老師", "departmentId": dep["id"], "expertise": "資料分析", "skills": [{"skillId": K}]}; AT = "/admin/teachers"
cases("VA-O", "POST", AT, tch, admin, [("沒填姓名", {"name": None}, 400, "姓名"), ("姓名空白", {"name": ""}, 400, "姓名"), ("系所不存在", {"departmentId": NONE}, 400, "系所"), ("專長裡有 Email", {"expertise": "a@fcu.edu.tw"}, 400, "Email"), ("研究方向裡有電話", {"research": "04-2451-7250"}, 400, "電話"),
    ("技能不存在", {"skills": [{"skillId": NONE}]}, 400, "技能不存在"), ("技能沒編號", {"skills": [{"skillId": None}]}, 400, "技能不存在"), ("同系所同名", {"name": tl[0]["name"], "departmentId": tl[0]["departmentId"]}, 409, "同名")])
nt = good("VA-O9 新增老師（專長太長會截斷、信心夾在 0.01–1）", "POST", AT, {**tch, "expertise": "專" * 1100, "skills": [{"skillId": K, "confidence": 5}, {"skillId": K2, "confidence": -1}], "active": False, "title": " "}, admin, lambda o: len(o["expertise"]) == 1000 and o["active"] is False)
bad("VA-O10 下架的老師學生看不到", "GET", f"/teachers/{nt['id']}", None, Q3, 404, "找不到"); good("VA-O11 改老師資料", "PUT", f"{AT}/{nt['id']}", {**tch, "departmentId": None, "skills": None}, admin, lambda o: o["departmentId"] is None and len(o["allSkills"]) == 2)
bad("VA-O12 改不存在的老師", "PUT", f"{AT}/{NONE}", tch, admin, 404, "找不到"); bad("VA-O13 下架不存在的老師", "PUT", f"{AT}/{NONE}/active", {"active": False}, admin, 404, "找不到"); good("VA-O14 恢復（沒給值就是恢復）", "PUT", f"{AT}/{nt['id']}/active", {}, admin, lambda o: o["active"] is True)
good("VA-O15 退回一項技能", "PUT", f"{AT}/{nt['id']}/skills/{K2}", {"approved": False}, admin, lambda o: [s["skillId"] for s in o["allSkills"]] == [K]); good("VA-O16 核准一項技能", "PUT", f"{AT}/{nt['id']}/skills/{K}", {}, admin, lambda o: o["allSkills"][0]["approved"])
AP = "/admin/params"; p0 = call("GET", AP, None, admin, 200)[1]
bad("VA-I1 權重不能從這裡改", "PUT", AP, {"weights": {"S": 50}}, admin, 400, "權重調整器")
for i, (name, b, w) in enumerate([("參數是空的", {"params": {"response_hours": None}}, ""), ("參數名稱不存在", {"params": {"no_such_param": 1}}, ""), ("參數是負數", {"params": {"response_hours": -1}}, ""), ("可信度的相符度不是數字", {"credibility": {"abc": 1.0}}, ""), ("可信度係數超出範圍", {"credibility": {"5": 9.0}}, ""),
        ("得獎分數的格式錯", {"awardMatrix": {"FIRST": 1.0}}, ""), ("得獎分數超出範圍", {"awardMatrix": {"FIRST/CAMPUS": 9.0}}, ""), ("門檻沒給學制", {"levelBands": [{"tier": 1, "minScore": 50}]}, "levelBands"), ("門檻的學制不存在", {"levelBands": [{"degreeGroup": "X", "tier": 1, "minScore": 50}]}, "levelBands"),
        ("門檻沒給階級", {"levelBands": [{"degreeGroup": "BACHELOR", "minScore": 50}]}, "levelBands"), ("門檻階級 0", {"levelBands": [{"degreeGroup": "BACHELOR", "tier": 0, "minScore": 50}]}, "levelBands"), ("門檻階級 4", {"levelBands": [{"degreeGroup": "BACHELOR", "tier": 4, "minScore": 50}]}, "levelBands"),
        ("門檻沒給分數", {"levelBands": [{"degreeGroup": "BACHELOR", "tier": 1}]}, "levelBands"), ("初階門檻 0", {"levelBands": [{"degreeGroup": "BACHELOR", "tier": 1, "minScore": 0}]}, "遞增"), ("進階門檻 101", {"levelBands": [{"degreeGroup": "BACHELOR", "tier": 3, "minScore": 101}]}, "遞增"),
        ("初階比中階高", {"levelBands": [{"degreeGroup": "BACHELOR", "tier": 1, "minScore": 90}]}, "遞增"), ("中階比進階高", {"levelBands": [{"degreeGroup": "BACHELOR", "tier": 2, "minScore": 99}]}, "遞增")], 2): bad(f"VA-I{i} {name}", "PUT", AP, b, admin, 400, w)
ok("VA-I19 被拒絕的都沒有改到資料", call("GET", AP, None, admin, 200)[1] == p0)
good("VA-I20 門檻與名稱可以改，全部同學重新盤點", "PUT", AP, {"levelBands": [{"degreeGroup": "BACHELOR", "tier": 1, "minScore": 55, "name": "入門"}, {"degreeGroup": "BACHELOR", "tier": 2, "minScore": 70, "name": " "}]}, admin, lambda o: o["reprofiledStudents"] > 0 and any(b["name"] == "入門" and b["minScore"] == 55 for b in o["levelBands"]))
good("VA-I21 其他參數、可信度、得獎分數", "PUT", AP, {"params": {"response_hours": 48, "ai_enabled": 0, "max_skills_per_evidence": 5}, "credibility": {"5": 1.0}, "awardMatrix": {"FIRST/CAMPUS": 0.5}}, admin, lambda o: next(p["value"] for p in o["params"] if p["key"] == "response_hours") == 48)
ok("VA-I22 AI 總開關不能從參數改", call("GET", "/admin/ai", None, admin, 200)[1].get("on", True) is not False)
call("PUT", AP, {"params": {p["key"]: p["value"] for p in p0["params"]}, "levelBands": p0["levelBands"], "awardMatrix": {f"{a['rank']}/{a['level']}": a["score"] for a in p0["awardMatrix"]}}, admin, 200)
MP = "/admin/course-skills"
for i, (name, b, w) in enumerate([("沒選課程", {"skillId": K}, "必填"), ("沒選技能", {"courseId": course["id"]}, "必填"), ("課程不存在", {"courseId": NONE, "skillId": K}, "科目不存在"), ("技能不存在", {"courseId": course["id"], "skillId": NONE}, "技能不存在")], 1): bad(f"VA-M{i} 課程對照：{name}", "PUT", MP, b, admin, 400, w)
good("VA-M5 核准對照：修過這門課的同學重新盤點", "PUT", MP, {"courseId": course["id"], "skillId": K}, admin, lambda o: o["recomputedStudents"] >= 1); good("VA-M6 退回核准", "PUT", MP, {"courseId": course["id"], "skillId": K, "approved": False, "confidence": 0.5}, admin)
good("VA-M7 待核准清單可以搜尋", "GET", f"{MP}?q={up(course['name'][:3])}&limit=5", None, admin, lambda o: any(x["courseId"] == course["id"] for x in o)); good("VA-M8 搜尋空白、指定來源", "GET", f"{MP}?approved=true&q=%20&source=RULE", None, admin, lambda o: all(x["source"] == "RULE" for x in o)); good("VA-M9 刪除對照", "DELETE", f"{MP}/{course['id']}/{K}", None, admin)
cn = {"name": "手動新增的課", "entryYear": 112, "departmentId": dep["id"]}
cases("VA-J", "POST", "/admin/courses", cn, admin, [("沒填名稱", {"name": None}, 400, "必填"), ("名稱空白", {"name": " "}, 400, "必填"), ("沒填年度", {"entryYear": None}, 400, "必填"), ("學制不在清單", {"degree": "X"}, 400, "不合法"), ("修別不在清單", {"requirement": "X"}, 400, "不合法")])
good("VA-J6 新增科目並對照技能", "POST", "/admin/courses", {**cn, "degree": "MASTER", "requirement": "REQUIRED", "skillIds": [K]}, admin, lambda o: o["id"]); bad("VA-J7 同系所同年度同名", "POST", "/admin/courses", {**cn, "degree": "MASTER"}, admin, 409, "同名"); good("VA-J8 學制與修別用預設", "POST", "/admin/courses", {**cn, "name": "另一門課"}, admin)
ce = {"name": "測試證照", "score": 80, "skillIds": [K]}
cases("VA-V", "POST", "/admin/certificates", ce, admin, [("沒填名稱", {"name": None}, 400, "必填"), ("名稱空白", {"name": ""}, 400, "必填"), ("沒填分數", {"score": None}, 400, "必填"), ("分數 0", {"score": 0}, 400, "必填"), ("分數 101", {"score": 101}, 400, "必填"), ("沒選技能", {"skillIds": []}, 400, "技能"), ("沒給技能欄位", {"skillIds": None}, 400, "技能"), ("技能 6 項", {"skillIds": list(SK.values())[:6]}, 400, "技能")])
cid = good("VA-V9 新增證照（分數 100）", "POST", "/admin/certificates", {**ce, "score": 100}, admin)["id"]; bad("VA-V10 同名", "POST", "/admin/certificates", ce, admin, 409, "同名")
good("VA-V11 同學選這張證照：名稱與技能由對照表決定", "POST", "/me/credentials", {"type": "CERTIFICATE", "title": "隨便寫", "catalogId": cid}, N, lambda o: any(c["title"] == "測試證照" for c in o["credentials"])); bad("VA-V12 有人用的證照不能刪", "DELETE", f"/admin/certificates/{cid}", None, admin, 409, "不能刪除")
cid2 = call("POST", "/admin/certificates", {**ce, "name": "沒人用的證照"}, admin, 200)[1]["id"]; good("VA-V13 沒人用的可以刪", "DELETE", f"/admin/certificates/{cid2}", None, admin)
ev = [e for e in call("GET", "/admin/evidence", None, admin, 200)[1] if e["userName"] == "輸入測試生"]; pf = next(e for e in ev if e["kind"] == "CREDENTIAL"); awd = next(e for e in ev if e["kind"] == "AWARD")
for kind, e in (("credential", pf), ("award", awd)):
    good(f"VA-X {kind}：標成已驗證（沒給值就是已驗證）", "PUT", f"/admin/evidence/{kind}/{e['id']}", {}, admin); ok(f"VA-X {kind}：出現在已驗證清單", any(x["id"] == e["id"] and x["userName"] == "輸入測試生" for x in call("GET", "/admin/evidence?verified=true", None, admin, 200)[1]))
    good(f"VA-X {kind}：取消驗證", "PUT", f"/admin/evidence/{kind}/{e['id']}", {"verified": False}, admin)
dn = call("GET", "/admin/courses/summary", None, admin, 200)[1]; ok("VA-X7 科目表總覽有各系所的數字", dn["totals"]["courses"] > 0 and dn["programs"])
good("VA-X8 改系所名稱與學院", "PUT", f"/admin/departments/{dep['id']}", {"name": dep["name"], "collegeId": None}, admin, lambda o: o["name"] == dep["name"]); good("VA-X9 名稱空白：不改", "PUT", f"/admin/departments/{dep['id']}", {"name": " ", "collegeId": 1}, admin, lambda o: o["name"] == dep["name"] and o["collegeId"] == 1); bad("VA-X10 系所不存在", "PUT", f"/admin/departments/{NONE}", {"name": None}, admin, 404, "系所不存在")
for i, h in enumerate([None, -1, 8761], 11): bad(f"VA-X{i} 時鐘快轉 {h} 小時", "POST", "/admin/clock", {"hours": h}, admin, 400, "hours")
good("VA-X14 時鐘快轉 0 小時（邊界）", "POST", "/admin/clock", {"hours": 0}, admin); good("VA-X15 時鐘歸零", "POST", "/admin/clock/reset", {}, admin, lambda o: o["offsetHours"] == 0); bad("VA-X16 學生不能用管理功能", "GET", AP, None, Q3, 403, "")

# ---------------------------------------------------------------- 9 比賽來源
step("9 比賽來源的設定（FR-28）")
CR = "/admin/crawl/sources"; src = {"name": "測試來源", "category": "GOV", "kind": "LIST", "listUrl": "https://example.edu/list", "keywords": "比賽"}
opt = call("GET", "/admin/crawl", None, admin, 200)[1]; src["category"] = next(s["category"] for s in opt["sources"]); src["kind"] = next(s["kind"] for s in opt["sources"])
cases("VA-CR", "POST", CR, src, admin, [("沒填名稱", {"name": None}, 400, "2 到 80"), ("名稱 1 個字", {"name": "來"}, 400, "2 到 80"), ("名稱 81 個字", {"name": "來" * 81}, 400, "2 到 80"), ("沒選類別", {"category": None}, 400, "類別"), ("類別不在清單", {"category": "X"}, 400, "類別"), ("沒選抓法", {"kind": None}, 400, "抓法"), ("抓法不在清單", {"kind": "X"}, 400, "抓法"),
    ("沒填網址", {"listUrl": None}, 400, "列表網址"), ("網址不是 http", {"listUrl": "file:///etc/passwd"}, 400, "列表網址"), ("網址指定別的埠", {"listUrl": "http://example.edu:8080/"}, 400, "埠"), ("網址太長", {"listUrl": "https://example.edu/" + "a" * 2000}, 400, "太長"), ("關鍵字太長", {"keywords": "字" * 201}, 400, "關鍵字"),
    ("連結條件 121 個字", {"linkFilter": "a" * 121}, 400, "120"), ("依據不在清單", {"authBasis": "X"}, 400, "授權依據"), ("說明 301 個字", {"authNote": "字" * 301}, 400, "300"), ("標示 201 個字", {"attribution": "字" * 201}, 400, "200"), ("彙整平台要有對方同意", {"category": "AGGREGATOR", "authBasis": "OPEN_DATA"}, 400, "")])
sr = good("VA-CR18 新增來源：預設是關的", "POST", CR, {**src, "keywords": "比賽、競賽 比賽", "linkFilter": " ", "attribution": " ", "authNote": " "}, admin, lambda o: o["enabled"] is False)
bad("VA-CR19 同名來源", "POST", CR, src, admin, 409, "同名"); bad("VA-CR20 改成別的來源的名稱", "PUT", f"{CR}/{sr['id']}", {**src, "name": opt["sources"][0]["name"]}, admin, 409, "同名"); good("VA-CR21 只改關鍵字", "PUT", f"{CR}/{sr['id']}", {**src, "keywords": None}, admin)
bad("VA-CR22 沒有授權依據不能啟用", "PUT", f"{CR}/{sr['id']}/enabled", {"on": True}, admin, 409, ""); bad("VA-CR23 沒給開或關", "PUT", f"{CR}/{sr['id']}/enabled", {}, admin, 400, "on"); bad("VA-CR24 自動抓取沒給開或關", "PUT", f"{CR}/{sr['id']}/auto", {}, admin, 400, "on"); bad("VA-CR25 沒啟用不能開自動抓取", "PUT", f"{CR}/{sr['id']}/auto", {"on": True}, admin, 409, "啟用")
bad("VA-CR26 總開關沒給值", "PUT", "/admin/crawl/switch", {}, admin, 400, "on"); bad("VA-CR27 總開關沒開不能抓", "POST", f"{CR}/{sr['id']}/fetch", {}, admin, 409, ""); bad("VA-CR28 總開關沒開不能貼網址", "POST", "/admin/crawl/paste", {"url": "https://example.edu/a"}, admin, 409, ""); bad("VA-CR29 依據不是同意的不用按確認同意", "POST", f"{CR}/{sr['id']}/consent", {}, admin, 409, "不用按")
bad("VA-CR30 內建的來源不能刪", "DELETE", f"{CR}/{next(s['id'] for s in opt['sources'] if s['builtin'])}", None, admin, 409, "內建"); good("VA-CR31 自己加的可以刪", "DELETE", f"{CR}/{sr['id']}", None, admin); bad("VA-CR32 來源不存在", "PUT", f"{CR}/{NONE}", src, admin, 404, "找不到"); bad("VA-CR33 候選不存在", "PUT", f"/admin/crawl/candidates/{NONE}", {"status": "NEW"}, admin, 404, "")
good("VA-CR34 候選清單：狀態空白當成新的", "GET", "/admin/crawl/candidates?status=%20", None, admin, lambda o: isinstance(o, list))

# ---------------------------------------------------------------- 10 對話、檢舉、停權
step("10 對話、檢舉與停權（FR-11、FR-19、FR-24）")
G = call("GET", f"/cases/{tid}/conversation", None, P, 200)[1]["conversationId"]; M = f"/conversations/{G}/messages"
bad("VA-MS1 對話不存在", "GET", f"/conversations/{NONE}", None, P, 404, "找不到對話"); bad("VA-MS2 不是成員看不到隊伍群組", "GET", f"/cases/{tid}/conversation", None, Q3, 404, "找不到對話"); bad("VA-MS3 沒有內容", "POST", M, {}, P, 400, "空的")
bad("VA-MS4 clientId 空白", "POST", M, {"body": "嗨", "clientId": " "}, P, 400, "clientId"); bad("VA-MS5 clientId 41 個字", "POST", M, {"body": "嗨", "clientId": "a" * 41}, P, 400, "clientId")
m1 = good("VA-MS6 clientId 40 個字、內容 2,000 個字（邊界）", "POST", M, {"body": "長" * 2000, "clientId": "a" * 40}, P)["id"]
lst = next(c for c in call("GET", "/conversations", None, Q1, 200)[1] if c["id"] == G); ok("VA-MS7 列表的預覽最多 60 個字", lst["lastMessage"]["body"] == "長" * 60 + "…" and lst["unread"] >= 1)
good("VA-MS8 標已讀沒給編號：全部已讀", "POST", f"/conversations/{G}/read", None, Q1, lambda o: o["lastReadMessageId"] == m1); good("VA-MS9 標已讀給很大的編號：以最後一則為準", "POST", f"/conversations/{G}/read", {"messageId": 10 ** 9}, Q1, lambda o: o["lastReadMessageId"] == m1)
good("VA-MS10 一次讀 0 則當成 1 則", "GET", f"{M}?limit=0", None, Q1, lambda o: len(o) == 1); good("VA-MS11 往前翻", "GET", f"{M}?before={m1}&limit=999", None, Q1, lambda o: all(x["id"] < m1 for x in o))
bad("VA-MS12 檢舉沒給原因", "POST", f"/messages/{m1}/report", {}, Q1, 400, "檢舉原因"); bad("VA-MS13 檢舉不存在的訊息", "POST", f"/messages/{NONE}/report", {"reason": "SPAM"}, Q1, 404, "找不到")
rp = good("VA-MS14 檢舉並封鎖（原因小寫也可以）", "POST", f"/messages/{m1}/report", {"reason": "spam", "block": True}, Q1)["id"]; ok("VA-MS15 對方在封鎖名單裡", meP["id"] in [b.get("id", b.get("userId")) for b in call("GET", "/me/blocks", None, Q1, 200)[1]])
RP = "/admin/reports"
bad("VA-MS16 檢舉清單的狀態不在清單", "GET", f"{RP}?status=X", None, admin, 400, "status"); good("VA-MS17 狀態空白當成待處理", "GET", f"{RP}?status=%20", None, admin, lambda o: any(x["id"] == rp for x in o)); good("VA-MS18 全部狀態", "GET", f"{RP}?status=all", None, admin, lambda o: any(x["id"] == rp for x in o))
bad("VA-MS19 處理方式沒給", "POST", f"{RP}/{rp}/resolve", {}, admin, 400, "處理方式"); bad("VA-MS20 處理說明 301 個字", "POST", f"{RP}/{rp}/resolve", {"action": "REMOVE", "note": "字" * 301}, admin, 400, "300"); bad("VA-MS21 停權沒寫原因", "POST", f"{RP}/{rp}/resolve", {"action": "SUSPEND"}, admin, 400, "原因"); bad("VA-MS22 檢舉不存在", "POST", f"{RP}/{NONE}/resolve", {"action": "DISMISS"}, admin, 404, "找不到")
good("VA-MS23 移除訊息", "POST", f"{RP}/{rp}/resolve", {"action": "remove", "note": "廣告"}, admin); lst = next(c for c in call("GET", "/conversations", None, Q1, 200)[1] if c["id"] == G); ok("VA-MS24 移除之後列表與內容都看不到原文", lst["lastMessage"]["removed"] and lst["lastMessage"]["body"] == "" and call("GET", f"{M}?limit=1", None, Q1, 200)[1][0]["body"] == "")
bad("VA-MS25 移除過的不能再檢舉", "POST", f"/messages/{m1}/report", {"reason": "SPAM"}, Q1, 409, "移除"); bad("VA-MS26 不能封鎖管理員", "POST", f"/users/{call('GET', '/me', None, admin, 200)[1]['id']}/block", {}, Q1, 404, "找不到這位同學"); bad("VA-MS27 封鎖不存在的人", "POST", f"/users/{NONE}/block", {}, Q1, 404, "找不到這位同學")
US = "/admin/users"; good("VA-MS28 找使用者：關鍵字空白回空的", "GET", f"{US}?q=%20", None, admin, lambda o: o == []); u3 = meQ3["id"]
bad("VA-MS29 停權沒寫原因", "POST", f"{US}/{u3}/suspend", {}, admin, 400, "原因"); bad("VA-MS30 停權原因 201 個字", "POST", f"{US}/{u3}/suspend", {"reason": "字" * 201}, admin, 400, "200"); bad("VA-MS31 停權不存在的人", "POST", f"{US}/{NONE}/suspend", {"reason": "x"}, admin, 404, "找不到"); bad("VA-MS32 沒停權的不能恢復", "POST", f"{US}/{u3}/unsuspend", {}, admin, 409, "沒有停權")
good("VA-MS33 停權原因剛好 200 個字", "POST", f"{US}/{u3}/suspend", {"reason": "字" * 200}, admin); bad("VA-MS34 停權過的不能再停", "POST", f"{US}/{u3}/suspend", {"reason": "x"}, admin, 409, "已經停權"); bad("VA-MS35 停權的人不能用", "GET", "/me", None, Q3, 403, ""); bad("VA-MS36 恢復說明 201 個字", "POST", f"{US}/{u3}/unsuspend", {"reason": "字" * 201}, admin, 400, "200"); good("VA-MS37 恢復", "POST", f"{US}/{u3}/unsuspend", {"reason": "誤判"}, admin)

# ---------------------------------------------------------------- 11 互評、助理
step("11 互評、AI 助理的輸入（FR-17、FR-21、FR-27）")
Q3 = login(n6); closed = next(c for n in (1, 2, 3, 4, 5) for c in call("GET", "/cases?member=true", None, login(n), 200)[1] if c["status"] == "CLOSED" and c.get("pendingReviews")); own = next(n for n in range(1, 51) if any(c["id"] == closed["id"] and c.get("pendingReviews") for c in call("GET", "/cases?member=true", None, login(n), 200)[1])); RV = f"/cases/{closed['id']}/reviews"; R = login(own)
mates = [i["revieweeId"] for i in call("GET", f"{RV}/pending", None, R, 200)[1]["items"]]; rv = {"revieweeId": mates[0], "tags": ["RELIABLE"], "matchScore": 5}
for i, (name, ch, st, w) in enumerate([("沒選隊友", {"revieweeId": None}, 400, "指定"), ("沒答相符度", {"matchScore": None}, 400, "1–5"), ("相符度 0", {"matchScore": 0}, 400, "1–5"), ("相符度 6", {"matchScore": 6}, 400, "1–5"), ("標籤不在清單", {"tags": ["X"]}, 400, ""), ("留言 501 個字", {"comment": "字" * 501}, 400, "500"), ("不是隊友", {"revieweeId": NONE}, 409, "不存在"),
        ("四題格式少一題", {"tags": None, "satisfaction": 5, "onTime": 5}, 400, "四題"), ("四題格式有 6 分", {"tags": None, "satisfaction": 5, "onTime": 6, "communication": 5}, 400, "四題"), ("四題格式有 0 分", {"tags": None, "satisfaction": 0, "onTime": 5, "communication": 5}, 400, "四題")], 1): bad(f"VA-RV{i} {name}", "POST", RV, [{**rv, **ch}], R, st, w)
good("VA-RV11 四題格式（舊版 App）也收", "POST", RV, [{"revieweeId": mates[0], "satisfaction": 5, "matchScore": 5, "onTime": 5, "communication": 5, "comment": " "}], R); bad("VA-RV12 送過的不能再送", "POST", RV, [rv], R, 409, "已送出")
for i, (name, b, w) in enumerate([("沒有內容", {}, "請輸入"), ("空白", {"text": " "}, "請輸入"), ("2,001 個字", {"text": "字" * 2001}, "2000")], 1): bad(f"VA-AI{i} 助理訊息：{name}", "POST", "/assistant/messages", b, Q2, 400, w)
bad("VA-AI4 別人的對話", "GET", f"/assistant/sessions/{NONE}", None, Q2, 404, ""); bad("VA-AI5 訊息不存在", "GET", f"/assistant/messages/{NONE}", None, Q2, 404, "找不到"); bad("VA-AI6 對不存在的訊息給回饋", "POST", f"/assistant/messages/{NONE}/feedback", {"value": 1}, Q2, 404, "找不到"); bad("VA-AI7 動作不存在", "POST", f"/assistant/actions/{NONE}/confirm", {}, Q2, 404, "找不到")
closedc = next((c for c in COMPS if c["status"] == "CLOSED"), None)
if closedc: bad("VA-AI8 已截止的比賽不能起草組隊", "POST", "/assistant/actions/draft-team", {"competitionId": closedc["id"]}, Q2, 400, "截止")
bad("VA-AI9 起草時受邀者不存在", "POST", "/assistant/actions/draft-team", {"competitionId": teamable[1]["id"], "inviteUserIds": [NONE]}, Q2, 400, "不存在"); bad("VA-AI10 起草時老師不存在", "POST", "/assistant/actions/draft-team", {"competitionId": teamable[1]["id"], "advisorTeacherId": NONE}, Q2, 404, "教師")
ac = good("VA-AI11 起草組隊：老師與時數", "POST", "/assistant/actions/draft-team", {"competitionId": other["id"], "advisorTeacherId": tl[0]["id"], "hoursPerWeek": 99}, Q2, lambda o: o["status"] == "PENDING")["id"]
for i, a in enumerate(("confirm", "cancel"), 12): bad(f"VA-AI{i} 別人不能{a}", "POST", f"/assistant/actions/{ac}/{a}", {}, Q1, 403, "本人")
bad("VA-AI14 別人不能查看", "GET", f"/assistant/actions/{ac}", None, Q1, 403, "本人"); good("VA-AI15 取消", "POST", f"/assistant/actions/{ac}/cancel", {}, Q2, lambda o: o["status"] == "CANCELLED"); bad("VA-AI16 取消過的不能再取消", "POST", f"/assistant/actions/{ac}/cancel", {}, Q2, 409, "處理過"); bad("VA-AI17 取消過的不能確認", "POST", f"/assistant/actions/{ac}/confirm", {}, Q2, 409, "處理過")
for i, d in enumerate((0, 999), 18): good(f"VA-AI{i} 用量統計 {d} 天：夾在 1–365", "GET", f"/admin/assistant/metrics?days={d}", None, admin, lambda o: o["days"] in (1, 365))
GP = "/me/growth-prompt"; gb = {"goal": "目標", "question": "問題"}
cases("VA-GP", "POST", GP, gb, Q2, [("沒填目標", {"goal": None}, 400, "成長目標"), ("目標空白", {"goal": " "}, 400, "成長目標"), ("沒填問題", {"question": None}, 400, "成長目標"), ("問題空白", {"question": ""}, 400, "成長目標")])
bad("VA-GA0 沒接 AI 時說清楚", "POST", "/me/growth-advice/preview", gb, Q2, 409, "沒有接上 AI")      # 有接 AI 時的輸入檢查在 napai_e2e.py
for n in (1, 7, 13, 23, 33, 43): good(f"VA-GP student{n:03d} 的 Prompt 組得出來，不含姓名", "POST", GP, gb, login(n), (lambda nm: lambda o: nm not in json.dumps(o, ensure_ascii=False))(call("GET", "/me", None, login(n), 200)[1]["name"]))

call("POST", "/admin/reset", {}, login("admin@example.edu"), 200)
if FAILED: print(f"\n沒過 {len(FAILED)} 項（共 {len(PASSED) + len(FAILED)} 項）："); print("\n".join("  ✗ " + f for f in FAILED)); sys.exit(1)
print(f"\n全部通過：{len(PASSED)} 項")
