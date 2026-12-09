#!/usr/bin/env python3
"""
比賽抓取的端到端測試（3.1 第 4 批，D108 至 D111）。全部連到本機的假來源站，不會連到任何真實網站。

  # 1. 啟動假來源站、Claude API 測試替身與後端
  python3 tools/mock_sources.py 8090 8091 8092 8093 &
  python3 tools/mock_anthropic.py 8089 &
  APP_CRAWL_CONTACT=crawl-test@campus.test APP_CRAWL_ALLOW_HOSTS=localhost:8090,localhost:8091,localhost:8092,localhost:8093 \\
    APP_CRAWL_GAP_MS=300 APP_CRAWL_TIMEOUT=3 APP_CRAWL_MAX_BYTES=262144 \\
    APP_ANTHROPIC_BASE_URL=http://localhost:8089 APP_ANTHROPIC_API_KEY=test-key java -jar target/campus-match-1.0.0.jar &
  # 2. 執行
  python3 tools/crawl_e2e.py [http://localhost:8080] [http://localhost:8090] [http://localhost:8089]

涵蓋：三層按鈕（總開關、各來源的開關、立即抓取）、授權依據、兩顆按鈕（確認已取得平台同意 → 開啟自動抓取）、彙整平台只能貼網址、
候選清單只存標題連結日期、轉成草稿才讀內頁、草稿核准才上架、AI 關閉時帶進人工表單、貼網址、去重、自我約束
（robots.txt、User-Agent、限速、401／403／429 立即放棄、內部位址、大小與格式、轉址、連續失敗自動停用）、自動抓取。
內建的兩個真實來源只測開關，從頭到尾不對它們按「立即抓取」。
"""
import json, os, sys, time, urllib.request

BASE = (sys.argv[1] if len(sys.argv) > 1 else "http://localhost:8080") + "/api/v1"
SRC = sys.argv[2] if len(sys.argv) > 2 else "http://localhost:8090"
MOCK = sys.argv[3] if len(sys.argv) > 3 else "http://localhost:8089"
SRC2, SRC3, SRC4 = (SRC.rsplit(":", 1)[0] + ":" + p for p in ("8091", "8092", "8093"))
PW = os.environ.get("APP_DEMO_PASSWORD", "demo1234")
PASSED = []
ATTR = "測試機關 2026 測試公告。授權條款：https://example.org/license"      # 來源的標示寫 {年份}，轉成比賽時換成那一則公告的年份
urllib.request.install_opener(urllib.request.build_opener(urllib.request.ProxyHandler({})))      # 全部是本機：不走代理


def http(method, url, body=None, token=None):
    req = urllib.request.Request(url, method=method, data=None if body is None else json.dumps(body).encode())
    req.add_header("Content-Type", "application/json")
    if token: req.add_header("Authorization", "Bearer " + token)
    try:
        with urllib.request.urlopen(req, timeout=120) as r: status, data = r.status, r.read()
    except urllib.error.HTTPError as e: status, data = e.code, e.read()
    return status, (json.loads(data) if data else None)


def call(method, path, body=None, token=None, expect=None):
    status, out = http(method, BASE + path, body, token)
    if expect is not None and status != expect:
        print(f"FAIL {method} {path} → {status}: {out}"); sys.exit(1)
    return status, out


def login(email): return call("POST", "/auth/login", {"account": email, "password": PW}, expect=200)[1]["token"]
def ok(name, cond, detail=""):
    if not cond: print(f"FAIL {name} {detail}"); sys.exit(1)
    PASSED.append(name); print(f"  ✓ {name}" + (f"　{detail}" if detail else ""))
def step(n, msg): print(f"\n=== {n}：{msg}")
def src_requests(): return http("GET", SRC + "/__requests")[1]
def src_paths(port=None): return [r["path"] for r in src_requests() if port is None or r["port"] == port]
def llm_requests(): return http("GET", MOCK + "/__requests")[1]
def overview(): return call("GET", "/admin/crawl", None, admin, 200)[1]
def source(sid): return next(s for s in overview()["sources"] if s["id"] == sid)
def cands(status="NEW"): return call("GET", "/admin/crawl/candidates?status=" + status, None, admin, 200)[1]
def logs(): return call("GET", "/admin/event-logs?limit=5000", None, admin, 200)[1]
def notices(type_): return [n for n in call("GET", "/me/notifications", None, admin, 200)[1]["items"] if n["type"] == type_]
def add_source(name, path, **kw):
    body = {"name": name, "category": "PRIVATE", "kind": "RSS", "listUrl": path if path.startswith("http") else SRC + path, "keywords": "競賽,比賽,徵件,徵選,黑客松",
            "authBasis": "TERMS_OK", "authNote": "測試站：條款與 robots.txt 都沒有禁止", "attribution": "測試機關 {年份} 測試公告。授權條款：https://example.org/license"}
    body.update(kw)
    return call("POST", "/admin/crawl/sources", body, admin, 200)[1]
def enable(sid, on=True): return call("PUT", f"/admin/crawl/sources/{sid}/enabled", {"on": on}, admin)
def fetch(sid): return call("POST", f"/admin/crawl/sources/{sid}/fetch", {}, admin)
def paste(url): return call("POST", "/admin/crawl/paste", {"url": url}, admin)


http("POST", SRC + "/__reset", {}); http("POST", MOCK + "/__reset", {})
admin = login("admin@example.edu"); student = login("student001@example.edu")
call("PUT", "/admin/ai", {"on": True}, admin, 200)
call("POST", "/admin/clock/reset", {}, admin)
if overview()["enabled"]: call("PUT", "/admin/crawl/switch", {"on": False}, admin, 200)
for s in overview()["sources"]:                                                # 前一次執行留下的測試來源先清掉
    if not s["builtin"]: call("DELETE", f"/admin/crawl/sources/{s['id']}", None, admin, 200)
    elif s["enabled"]: enable(s["id"], False)
http("POST", SRC + "/__reset", {})

step(1, "預設值與權限：全部關閉、只有管理員能用")
o = overview()
gov = next(s for s in o["sources"] if s["category"] == "GOV"); fcu = next(s for s in o["sources"] if s["category"] == "SCHOOL")
ok("總開關預設關閉，伺服器已設定聯絡方式", o["enabled"] is False and o["hasContact"] is True and "CampusMatchBot" in o["userAgent"] and "crawl-test@campus.test" in o["userAgent"], o["userAgent"])
ok("內建兩個來源：教育部 RSS、逢甲活動列表，都預設關閉、沒有開自動抓取", len([s for s in o["sources"] if s["builtin"]]) == 2 and gov["kind"] == "RSS" and "edu.tw/Rss_News.aspx" in gov["listUrl"]
   and fcu["kind"] == "HTML_LIST" and "fcu.edu.tw" in fcu["listUrl"] and not any(s["enabled"] or s["autoFetch"] for s in o["sources"]))
ok("教育部來源預填授權依據；資料來源標示照開放授權條款的顯名格式（機關、年份、資料名稱、聲明、條款網址）", gov["authBasis"] == "OPEN_LICENSE" and "開放宣告" in gov["authNote"] and gov["canEnable"] is True
   and gov["attribution"].startswith("教育部 {年份} 教育部全球資訊網即時新聞") and "政府資料開放授權條款" in gov["attribution"] and gov["attribution"].endswith("https://data.gov.tw/license") and len(gov["attribution"]) <= 200)
ok("逢甲來源沒有授權依據：不能啟用，畫面拿得到原因", fcu["authBasis"] is None and fcu["canEnable"] is False and "授權依據" in fcu["enableBlockedBy"] and fcu["canAuto"] is False)
for m, p, b in [("GET", "/admin/crawl", None), ("PUT", "/admin/crawl/switch", {"on": True}), ("POST", "/admin/crawl/paste", {"url": SRC + "/news/1"}),
                ("POST", f"/admin/crawl/sources/{gov['id']}/fetch", {}), ("GET", "/admin/crawl/candidates", None), ("POST", "/admin/crawl/sources", {"name": "x"})]:
    s, r = call(m, p, b, student)
    if s != 403: ok(f"學生不能呼叫 {m} {p}", False, str(s))
ok("學生呼叫任何一個比賽抓取的 API 都被拒絕（403）", True)
s, r = call("GET", "/admin/crawl", None, None); ok("沒有登入也不行", s in (401, 403), str(s))
pkeys = {p["key"] for p in call("GET", "/admin/params", None, admin, 200)[1]["params"]}
call("PUT", "/admin/params", {"params": {"crawl_enabled": 1}}, admin, 200)
ok("總開關不在一般參數裡，也不能從一般參數改", "crawl_enabled" not in pkeys and {"crawl_fail_limit", "crawl_auto_hours", "crawl_max_candidates"} <= pkeys and overview()["enabled"] is False)

step(2, "總開關關著：什麼都不對外讀")
rss = add_source("測試 RSS", "/rss.xml")
ok("新增的來源預設關閉", rss["enabled"] is False and rss["autoFetch"] is False and rss["builtin"] is False and rss["canEnable"] is True)
ok("啟用來源不需要總開關（只是設定）", enable(rss["id"])[0] == 200 and source(rss["id"])["enabled"] is True)
s, r = fetch(rss["id"]); ok("立即抓取被擋下", s == 409 and r["code"] == "CRAWL_DISABLED" and "總開關" in r["message"], r["message"])
s, r = paste(SRC + "/news/1"); ok("貼網址被擋下", s == 409 and r["code"] == "CRAWL_DISABLED")
call("PUT", f"/admin/crawl/sources/{rss['id']}/auto", {"on": True}, admin, 200)
jobs = call("POST", "/admin/clock", {"hours": 0}, admin, 200)[1]
ok("排程也不抓（開了自動抓取的來源也一樣）", jobs["crawl"] == 0, str(jobs["crawl"]))
call("PUT", f"/admin/crawl/sources/{rss['id']}/auto", {"on": False}, admin, 200)
ok("假來源站沒有收到任何請求", src_requests() == [], str(len(src_requests())))

step(3, "來源的規則：授權依據、兩顆按鈕、彙整平台")
bad = lambda **kw: call("POST", "/admin/crawl/sources", {**{"name": "壞的來源", "category": "PRIVATE", "kind": "RSS", "listUrl": SRC + "/rss.xml"}, **kw}, admin)
ok("欄位檢查：名稱、類別、讀法、網址、授權依據", [bad(name="x")[0], bad(category="OTHER")[0], bad(kind="API")[0], bad(listUrl="ftp://example.org/a")[0], bad(listUrl="不是網址")[0],
   bad(listUrl="https://user:pw@example.org/")[0], bad(listUrl="https://example.org:8443/")[0], bad(authBasis="NONE")[0]] == [400] * 8)
s, r = bad(name="測試 RSS"); ok("名稱不能重複", s == 409 and r["code"] == "DUPLICATE")
school = add_source("測試大學活動列表", "/events-list/?category=演講/課程/競賽", category="SCHOOL", kind="HTML_LIST", linkFilter="events-list/?id=",
                    keywords="競賽，比賽、徵件 徵選,黑客松,提案,競賽", authBasis=None, authNote=None, attribution="資料來源：測試大學課外活動組")
ok("列表網址裡的中文轉成 %XX，關鍵字整理成逗號分隔且不重複", "%E6%BC%94%E8%AC%9B" in school["listUrl"] and school["keywords"] == "競賽,比賽,徵件,徵選,黑客松,提案", school["keywords"])
s, r = enable(school["id"]); ok("沒填授權依據不能啟用", s == 409 and r["code"] == "AUTH_REQUIRED" and "授權依據" in r["message"], r["message"])
s, r = call("PUT", f"/admin/crawl/sources/{school['id']}/auto", {"on": True}, admin); ok("沒啟用不能開自動抓取", s == 409 and r["code"] == "AUTH_REQUIRED" and "啟用" in r["message"], r["message"])
s, r = call("POST", f"/admin/crawl/sources/{school['id']}/consent", {}, admin); ok("依據不是「已取得對方同意」的來源，不用也不能按確認同意", s == 409 and r["code"] == "NOT_CONSENT_BASED")
upd = lambda sid, **kw: call("PUT", f"/admin/crawl/sources/{sid}", {**{k: source(sid)[k] for k in ("name", "category", "kind", "listUrl", "keywords", "linkFilter", "authBasis", "authNote", "attribution")}, **kw}, admin)
s, r = upd(school["id"], authBasis="TERMS_OK", authNote=""); ok("選了依據但沒寫說明：還是不能啟用", s == 200 and r["canEnable"] is False and enable(school["id"])[0] == 409)
s, r = upd(school["id"], authBasis="TERMS_OK", authNote="2026-12-10 檢查使用條款沒有禁止自動讀取，robots.txt 沒有排除列表頁")
ok("填了依據與說明就能啟用", s == 200 and r["canEnable"] is True and enable(school["id"])[0] == 200 and source(school["id"])["enabled"] is True)

s, r = bad(name="測試彙整平台", category="AGGREGATOR", authBasis="TERMS_OK", authNote="條款沒有禁止"); ok("彙整平台不接受「條款檢查通過」這種依據", s == 400 and "已取得對方同意" in r["message"], r["message"])
agg = add_source("測試彙整平台", "/atom.xml", category="AGGREGATOR", authBasis=None, authNote=None, attribution="資料來源：測試彙整平台（已取得同意）")
s, r = enable(agg["id"]); ok("彙整平台沒取得同意前不能啟用，提示只能貼網址", s == 409 and "貼網址" in r["message"] and "貼網址" in source(agg["id"])["enableBlockedBy"], r["message"])
s, r = upd(agg["id"], authBasis="CONSENT", authNote=""); ok("選了「已取得對方同意」但沒寫說明：不能按確認", s == 200 and r["canConfirmConsent"] is False
   and call("POST", f"/admin/crawl/sources/{agg['id']}/consent", {}, admin)[1]["code"] == "AUTH_REQUIRED")
s, r = upd(agg["id"], authBasis="CONSENT", authNote="2026-12-15 以 Email 取得測試彙整平台同意，信件留存")
ok("寫了說明：第一顆按鈕可以按，但還不能啟用、不能開自動抓取", s == 200 and r["needsConsent"] is True and r["canConfirmConsent"] is True and r["canEnable"] is False and r["canAuto"] is False
   and "確認已取得平台同意" in r["enableBlockedBy"] and "確認已取得平台同意" in r["autoBlockedBy"], r["autoBlockedBy"])
s, r = enable(agg["id"]); ok("還沒按第一顆：不能啟用", s == 409 and "確認已取得平台同意" in r["message"])
s, r = call("PUT", f"/admin/crawl/sources/{agg['id']}/auto", {"on": True}, admin); ok("還沒按第一顆：第二顆「開啟自動抓取」不能按", s == 409 and "確認已取得平台同意" in r["message"], r["message"])
s, r = call("POST", f"/admin/crawl/sources/{agg['id']}/consent", {}, admin)
ok("按第一顆「確認已取得平台同意」：記下誰、什麼時候", s == 200 and r["consentConfirmedAt"] and r["consentBy"] and r["canEnable"] is True and r["canConfirmConsent"] is False, f"{r['consentBy']} {r['consentConfirmedAt']}")
first_at = r["consentConfirmedAt"]
ok("再按一次不會改掉原本的紀錄", call("POST", f"/admin/crawl/sources/{agg['id']}/consent", {}, admin, 200)[1]["consentConfirmedAt"] == first_at)
s, r = call("PUT", f"/admin/crawl/sources/{agg['id']}/auto", {"on": True}, admin); ok("按了第一顆但來源還沒啟用：第二顆還是不能按", s == 409 and "啟用" in r["message"])
auto = (enable(agg["id"])[0], call("PUT", f"/admin/crawl/sources/{agg['id']}/auto", {"on": True}, admin, 200)[1])
ok("啟用之後，第二顆「開啟自動抓取」可以按：也記下誰、什麼時候開的", auto[0] == 200 and auto[1]["autoFetch"] is True and auto[1]["autoFetchBy"] == auto[1]["consentBy"] and auto[1]["autoFetchAt"], f"{auto[1]['autoFetchBy']} {auto[1]['autoFetchAt']}")
ok("再按一次開啟不會改掉原本的紀錄", call("PUT", f"/admin/crawl/sources/{agg['id']}/auto", {"on": True}, admin, 200)[1]["autoFetchAt"] == auto[1]["autoFetchAt"])
s, r = upd(agg["id"], keywords="設計")
ok("只改關鍵字：同意確認、開關、自動抓取都保留", s == 200 and r["consentConfirmedAt"] == first_at and r["enabled"] is True and r["autoFetch"] is True and r["keywords"] == "設計")
s, r = upd(agg["id"], listUrl=SRC + "/atom.xml?v=2")
ok("改了列表網址：先前的同意確認作廢，來源與自動抓取一起關掉", s == 200 and r["consentConfirmedAt"] is None and r["enabled"] is False and r["autoFetch"] is False and r["canEnable"] is False)
call("POST", f"/admin/crawl/sources/{agg['id']}/consent", {}, admin, 200); enable(agg["id"]); call("PUT", f"/admin/crawl/sources/{agg['id']}/auto", {"on": True}, admin, 200)
s, r = enable(agg["id"], False); ok("關掉來源：自動抓取一起關，開啟的紀錄清空（稽核紀錄還在）", s == 200 and r["enabled"] is False and r["autoFetch"] is False and r["autoFetchAt"] is None and r["autoFetchBy"] is None)
ok("內建來源只測開關：教育部可以啟用再關掉，逢甲不行；內建的不能刪", enable(gov["id"])[0] == 200 and enable(gov["id"], False)[0] == 200 and enable(fcu["id"])[0] == 409
   and call("DELETE", f"/admin/crawl/sources/{gov['id']}", None, admin)[1]["code"] == "BUILTIN")
acts = [(l["entity"], l["action"]) for l in logs()]
ok("每個動作都有稽核紀錄", all(("crawl_source", a) in acts for a in ("SOURCE_CREATED", "SOURCE_UPDATED", "SOURCE_UPDATED_RESET", "SOURCE_ENABLED", "SOURCE_DISABLED", "CONSENT_CONFIRMED", "AUTO_FETCH_ON", "AUTO_FETCH_OFF")))
ok("到這裡還是沒有任何對外請求", src_requests() == [])

step(4, "打開總開關：立即抓取 → 候選清單")
o = call("PUT", "/admin/crawl/switch", {"on": True}, admin, 200)[1]
ok("總開關開啟並留下紀錄", o["enabled"] is True and ("crawl", "CRAWL_SWITCH_ON") in [(l["entity"], l["action"]) for l in logs()])
s, r = fetch(agg["id"]); ok("來源關著：不能抓", s == 409 and r["code"] == "SOURCE_DISABLED")
t0 = time.time(); s, r = fetch(rss["id"])
ok("RSS：讀到 8 則、標題含關鍵字 6 則、新增候選 5 則（一則重複）", s == 200 and (r["seen"], r["matched"], r["added"]) == (8, 6, 5) and r["source"]["lastStatus"] == "OK", r.get("message"))
c = cands()
titles = {x["title"]: x for x in c}
ok("候選只有標題、連結、公告日與來源", len(c) == 5 and set(c[0].keys()) == {"id", "title", "url", "publishedOn", "status", "competitionId", "fetchedAt", "sourceId", "sourceName", "category"}, str(sorted(c[0].keys())))
ok("標題去掉標籤、Email 遮掉、相對網址補成完整網址、日期換成台北時間", "全國學生黑客松 報名至 1 月底" in titles and titles["全國學生黑客松 報名至 1 月底"]["publishedOn"] == "2026-12-08"
   and "洽詢 [Email] 的創意競賽" in titles and titles["青年創業比賽說明會"]["url"] == SRC + "/news/6" and not any("someone@" in t for t in titles), str(list(titles)))
ok("照來源上的順序排列，不含關鍵字以外的公告", [x["title"] for x in c][0].startswith("115 年全國大專校院智慧創新競賽") and not any("學雜費" in t or "論壇" in t for t in titles))
reqs = src_requests()
ok("先讀 robots.txt 再讀 RSS，總共只有這兩個請求：內頁一頁都還沒讀", [x["path"] for x in reqs] == ["/robots.txt", "/rss.xml"], str([x["path"] for x in reqs]))
ok("User-Agent 寫明系統名稱與聯絡方式；不帶 Cookie、不帶登入資訊", all(x["ua"].startswith("CampusMatchBot/3.1") and "crawl-test@campus.test" in x["ua"] and x["cookie"] is None and x["auth"] is None for x in reqs), reqs[0]["ua"])
ok("同一個網站兩次請求之間有間隔", reqs[1]["t"] - reqs[0]["t"] >= 0.295, f"{reqs[1]['t'] - reqs[0]['t']:.2f} 秒")
s, r = fetch(rss["id"]); ok("再抓一次：沒有重複的候選", s == 200 and r["added"] == 0 and len(cands()) == 5)
ok("robots.txt 有快取：第二次只多一個請求", [x["path"] for x in src_requests()] == ["/robots.txt", "/rss.xml", "/rss.xml"])
s, r = fetch(school["id"])
ok("列表頁：只收同一個網站、網址符合條件、標題含關鍵字的連結", s == 200 and (r["seen"], r["matched"], r["added"]) == (5, 3, 3), r.get("message"))
st = [x for x in cands() if x["sourceId"] == school["id"]]
ok("列表頁的候選：演講與課程不收，選單、外站、mailto、腳本裡的假連結都不收", sorted(x["title"][:4] for x in st) == ["【徵件】", "【競賽】", "【競賽】"] and all("/events-list/?id=" in x["url"] for x in st)
   and any("[Email]" in x["title"] for x in st), str([x["title"] for x in st]))
ok("總覽的待處理筆數", overview()["newCandidates"] == 8 and source(rss["id"])["newCandidates"] == 5)

step(5, "候選 → 轉成草稿（AI 開啟）→ 核准才上架")
http("POST", MOCK + "/__reset", {})
n_src = len(src_requests())
cid = titles["115 年全國大專校院智慧創新競賽 開始徵件"]["id"]
s, r = call("POST", f"/admin/crawl/candidates/{cid}/draft", {}, admin)
comp = r.get("competition") or {}
ok("轉成草稿：這時才讀那一頁，AI 整理成還沒上架的草稿", s == 200 and r["mode"] == "DRAFT" and comp["approved"] is False and comp["source"] == "LLM" and src_paths()[n_src:] == ["/news/1"], str(src_paths()[n_src:]))
ok("草稿的欄位來自那一頁：名稱、截止日、人數、指導老師、技能", comp["name"].startswith("115 年全國大專校院智慧創新競賽") and comp["applyDeadline"] == "2027-01-15" and (comp["teamMin"], comp["teamMax"]) == (2, 4)
   and comp["advisorRequired"] is True and {"Python", "簡報設計", "資料分析"} <= {x["name"] for x in comp["skills"]}, str([x["name"] for x in comp["skills"]]))
ok("官方連結與資料來源標示都帶上；標示裡的 {年份} 換成這一則公告的年份", comp["url"] == SRC + "/news/1" and comp["sourceUrl"] == SRC + "/news/1" and comp["attribution"] == ATTR and "{" not in comp["attribution"])
body = json.dumps(llm_requests()[-1]["body"], ensure_ascii=False)
ok("送給 AI 的文字沒有 Email、電話、聯絡人姓名，也沒有選單、註解、腳本", len(llm_requests()) == 1 and "智慧創新競賽" in body
   and not any(x in body for x in ("someone@unit.example.org", "2451", "0912", "王小明", "secret-comment", "tracker", "關於我們")) and "[Email]" in body and "[電話]" in body)
ok("管理員對照用的節錄一樣遮過，而且不超過 1,500 字", "[Email]" in r["excerpt"] and "someone@" not in r["excerpt"] and "王小明" not in r["excerpt"] and len(r["excerpt"]) <= 1500)
d = [x for x in cands("DRAFTED") if x["id"] == cid]
ok("候選標成已轉草稿並連到那筆比賽", len(d) == 1 and d[0]["competitionId"] == comp["id"] and cid not in [x["id"] for x in cands()])
s, r2 = call("POST", f"/admin/crawl/candidates/{cid}/draft", {}, admin); ok("同一筆不能再轉一次", s == 409 and r2["code"] == "INVALID_STATE")
ok("草稿還沒上架：學生在清單與網址都看不到", comp["id"] not in [x["id"] for x in call("GET", "/competitions", None, student, 200)[1]] and call("GET", f"/competitions/{comp['id']}", None, student)[0] == 404)
call("PUT", f"/admin/competitions/{comp['id']}/approval", {"approved": True}, admin, 200)
seen = call("GET", f"/competitions/{comp['id']}", None, student, 200)[1]
ok("管理員核准之後學生才看得到，比賽頁帶著資料來源標示", seen["attribution"] == ATTR and seen["url"] == SRC + "/news/1")

step(6, "AI 整理不出來、AI 關閉：標題與連結帶進人工表單")
n_llm = len(llm_requests())
c3 = titles["全國學生黑客松 報名至 1 月底"]["id"]
s, r = call("POST", f"/admin/crawl/candidates/{c3}/draft", {}, admin)
ok("AI 對不到技能：不存半成品，改成帶進表單（標題、連結、公告日）並說明原因", s == 200 and r["mode"] == "PREFILL" and "AI 沒有從這一頁對到任何技能" in r["reason"] and r["candidateId"] == c3 and r["publishedOn"] == "2026-12-08"
   and r["prefill"] == {"name": "全國學生黑客松 報名至 1 月底", "url": SRC + "/news/3", "sourceUrl": SRC + "/news/3", "attribution": ATTR}, json.dumps(r["prefill"], ensure_ascii=False))
ok("這筆候選還在待處理", c3 in [x["id"] for x in cands()])
c4 = titles["校園永續提案徵選活動起跑"]["id"]
s, r = call("POST", f"/admin/crawl/candidates/{c4}/draft", {}, admin)
ok("頁面幾乎沒有文字（內容在附件裡）：不送 AI，帶進表單", s == 200 and r["mode"] == "PREFILL" and "讀不到足夠的文字" in r["reason"] and len(llm_requests()) == n_llm + 1)
call("PUT", "/admin/ai", {"on": False}, admin, 200)
ok("AI 總開關關掉後，總覽跟著顯示", overview()["aiEnabled"] is False)
c6 = titles["青年創業比賽說明會"]["id"]
s, r = call("POST", f"/admin/crawl/candidates/{c6}/draft", {}, admin)
ok("AI 關閉：轉成草稿改成帶進人工表單，沒有任何請求送到模型", s == 200 and r["mode"] == "PREFILL" and "AI 功能沒有開" in r["reason"] and r["prefill"]["name"] == "青年創業比賽說明會"
   and "財務規劃" in r["excerpt"] and len(llm_requests()) == n_llm + 1, r["reason"])
SK = {x["name"]: x["id"] for x in call("GET", "/meta", None, admin, 200)[1]["skills"]}
manual = call("POST", "/admin/competitions", {**r["prefill"], "category": "商管", "level": "NATIONAL", "applyDeadline": "2027-02-20", "teamMin": 3, "teamMax": 5, "approved": False,
              "skills": [{"skillId": SK["簡報設計"], "minLevel": 2, "importance": "CORE"}, {"skillId": SK["商業企劃"], "minLevel": 1, "importance": "SUPPORT"}]}, admin, 200)[1]
ok("人工表單存檔：是還沒上架的草稿，帶著來源標示", manual["approved"] is False and manual["source"] == "MANUAL" and manual["attribution"] == ATTR and manual["sourceUrl"] == SRC + "/news/6")
s, r = call("PUT", f"/admin/crawl/candidates/{c6}", {"status": "DRAFTED"}, admin); ok("標成已轉草稿要指出是哪一筆比賽", s == 400)
s, r = call("PUT", f"/admin/crawl/candidates/{c6}", {"status": "DRAFTED", "competitionId": manual["id"]}, admin)
ok("表單存檔後，候選標成已轉草稿", s == 200 and r["status"] == "DRAFTED" and r["competitionId"] == manual["id"])
s, r = call("PUT", f"/admin/crawl/candidates/{c4}", {"status": "SKIPPED"}, admin)
ok("略過：移到已略過，可以再放回來", s == 200 and c4 in [x["id"] for x in cands("SKIPPED")] and c4 not in [x["id"] for x in cands()]
   and call("PUT", f"/admin/crawl/candidates/{c4}", {"status": "NEW"}, admin, 200)[1]["status"] == "NEW" and c4 in [x["id"] for x in cands()])
ok("狀態只接受三種", call("PUT", f"/admin/crawl/candidates/{c4}", {"status": "DONE"}, admin)[0] == 400 and call("GET", "/admin/crawl/candidates?status=XX", None, admin)[0] == 400)
call("PUT", "/admin/ai", {"on": True}, admin, 200)
c7 = titles["洽詢 [Email] 的創意競賽"]["id"]
s, r = call("POST", f"/admin/crawl/candidates/{c7}/draft", {}, admin)
ok("內頁已經不存在：照實回報，候選留著", s == 502 and r["code"] == "HTTP_404" and c7 in [x["id"] for x in cands()], r["message"])
s, r = fetch(rss["id"]); ok("再抓一次：已經轉成比賽、已經在候選裡的都不會再出現", s == 200 and r["added"] == 0)

step(7, "貼網址：只讀這一頁")
n_src = len(src_requests())
ev = SRC + "/events-list/?id=4A1B2C3D4E5F60718293A4B5C6D7E8F9"
s, pasted = paste(ev + "#top")
ok("貼網址：讀一頁、整理成草稿（# 之後不送）", s == 200 and pasted["mode"] == "DRAFT" and pasted["competition"]["approved"] is False and pasted["competition"]["name"] == "【競賽】全國大專程式設計競賽校內初選"
   and pasted["competition"]["attribution"] is None and src_paths()[n_src:] == ["/events-list/?id=4A1B2C3D4E5F60718293A4B5C6D7E8F9"], str(src_paths()[n_src:]))
s, r = paste(ev); ok("同一個網址已經在競賽資料庫：不重複建立", s == 409 and r["code"] == "DUPLICATE")
s, r = paste(SRC + "/news/1/"); ok("去重以網址為準：結尾多一個斜線也算同一筆", s == 409 and r["code"] == "DUPLICATE")
d = [x for x in cands("DRAFTED") if x["url"] == ev]
ok("這一頁原本也在候選清單：一起標成已轉草稿，連到同一筆比賽", ev not in [x["url"] for x in cands()] and len(d) == 1 and d[0]["competitionId"] == pasted["competition"]["id"] and pasted["candidateId"] == d[0]["id"])
s, r = fetch(school["id"]); ok("之後再抓列表，也不會再變成候選", s == 200 and r["added"] == 0 and ev not in [x["url"] for x in cands()])
s, r = paste(SRC + "/redir-ok")
ok("跟著轉址讀到最後一頁（每一跳都重新檢查）；同名的比賽不重複建立", s == 409 and r["code"] == "DUPLICATE" and "同名" in r["message"] and src_paths()[-2:] == ["/redir-ok", "/news/6?via=redirect"], str(src_paths()[-2:]))
s, r = paste(SRC + "/big5")
ok("網頁不是 UTF-8 也讀得懂（大五碼）", s == 200 and r["mode"] == "PREFILL" and r["prefill"]["name"] == "大五碼競賽公告" and "這一頁用大五碼編碼" in r["excerpt"], r.get("reason"))
ok("貼網址的稽核紀錄只記網域與結果", any(l["action"] == "PASTE_URL" and '"host": "localhost"' in l["payload"] for l in logs()))

step(8, "自我約束：不該讀的都不讀")
def refused(url, code, status=502, note=""):
    n = len(src_requests()); s, r = paste(url)
    if not (s == status and r.get("code") == code): ok(f"{url} 應該回 {code}", False, f"{s} {r}")
    return src_paths()[n:], r["message"]
p, m = refused(SRC + "/private/secret", "ROBOTS"); ok("robots.txt 排除的路徑：不讀，一個請求都沒送", p == [], m)
p, m = refused(SRC + "/blocked", "BLOCKED"); ok("403：立即放棄，只試一次", p == ["/blocked"], m)
p, m = refused(SRC + "/login-wall", "BLOCKED"); ok("401（要登入）：立即放棄，不登入", p == ["/login-wall"], m)
p, m = refused(SRC + "/rate", "BLOCKED"); ok("429：立即放棄，不重試", p == ["/rate"], m)
p, m = refused(SRC + "/gone", "HTTP_404"); ok("404：照實回報", p == ["/gone"], m)
p, m = refused(SRC + "/boom", "HTTP_500"); ok("500：不重試", p == ["/boom"], m)
p, m = refused(SRC + "/pdf", "TYPE"); ok("PDF 不讀（第一版不解析 PDF）", "PDF" in m, m)
p, m = refused(SRC + "/big", "TOO_LARGE"); ok("超過大小上限：中止下載", "大小上限" in m, m)
t0 = time.time(); p, m = refused(SRC + "/slow", "TIMEOUT"); ok("對方太慢：逾時就停", time.time() - t0 < 8, f"{time.time() - t0:.1f} 秒")
p, m = refused(SRC + "/redir-loop", "REDIRECTS"); ok("轉址最多 3 次", len(p) == 4, str(len(p)))
p, m = refused(SRC + "/redir-internal", "INTERNAL_ADDRESS"); ok("轉址到內部位址：不跟", p == ["/redir-internal"], m)
p, m = refused(SRC + "/redir-metadata", "INTERNAL_ADDRESS"); ok("轉址到雲端的中繼資料位址：不跟", p == ["/redir-metadata"], m)
for url, code, status in [("http://127.0.0.1/admin", "INTERNAL_ADDRESS", 502), ("http://localhost/", "INTERNAL_ADDRESS", 502), ("http://169.254.169.254/latest/meta-data/", "INTERNAL_ADDRESS", 502),
                          ("http://[::1]/", "INTERNAL_ADDRESS", 502), ("http://10.0.0.8/", "INTERNAL_ADDRESS", 502), ("http://192.168.1.1/", "INTERNAL_ADDRESS", 502),
                          ("http://localhost:8087/api/v1/meta", "BAD_REQUEST", 400), ("http://127.0.0.1:5432/", "BAD_REQUEST", 400), ("file:///etc/passwd", "BAD_REQUEST", 400),
                          ("ftp://example.org/x", "BAD_REQUEST", 400), ("http://user:pw@localhost:8090/news/1", "BAD_REQUEST", 400), ("javascript:alert(1)", "BAD_REQUEST", 400), ("", "BAD_REQUEST", 400)]:
    refused(url, code, status)
ok("內部位址、本機其他的埠、file／ftp／javascript、夾帶帳號密碼的網址：一律不讀", True)
p, m = refused(SRC2 + "/news/1", "ROBOTS"); ok("robots.txt 指名不准我們（其他程式可以）：不讀", [x for x in src_requests() if x["port"] == 8091 and x["path"] != "/robots.txt"] == [], m)
p, m = refused(SRC3 + "/news/1", "ROBOTS"); ok("robots.txt 讀不到（站方 503）：照標準當成全部不准", [x for x in src_requests() if x["port"] == 8092 and x["path"] != "/robots.txt"] == [], m)
n = len(src_requests()); p, m = refused(SRC4 + "/news/1", "ROBOTS")
ok("robots.txt 轉址到別的網站：跟過去讀，規則套用在原本的網站", [(x["port"], x["path"]) for x in src_requests()[n:]] == [(8093, "/robots.txt"), (8091, "/robots.txt")], str([(x["port"], x["path"]) for x in src_requests()[n:]]))
ts = sorted(x["t"] for x in src_requests())
gaps = [b - a for a, b in zip(ts, ts[1:])]
ok("整段測試裡，任何兩個對外請求都隔了設定的間隔（0.3 秒）", min(gaps) >= 0.295, f"最短 {min(gaps):.2f} 秒，共 {len(ts)} 個請求")
ok("所有請求都帶著同一個 User-Agent，沒有 Cookie", len({x["ua"] for x in src_requests()}) == 1 and all(x["cookie"] is None for x in src_requests()))

step(9, "來源出問題：自動停用並通知管理員")
n_note = len(notices("CRAWL_SOURCE"))
gone = add_source("測試：列表不見了", "/gone"); enable(gone["id"])
s, r = fetch(gone["id"]); g = source(gone["id"])
ok("第一次失敗：記下來，來源還開著", s == 502 and r["code"] == "FETCH_FAILED" and g["failCount"] == 1 and g["enabled"] is True and g["lastStatus"] == "HTTP_404", g["lastMessage"])
call("PUT", f"/admin/crawl/sources/{gone['id']}/auto", {"on": True}, admin, 200)          # 剛抓過，排程這一天內不會再碰它
fetch(gone["id"]); s, r = fetch(gone["id"]); g = source(gone["id"])
ok("連續第三次失敗：自動停用，自動抓取一起關", s == 502 and g["enabled"] is False and g["autoFetch"] is False and g["failCount"] == 3 and "已自動停用" in g["lastMessage"], g["lastMessage"])
ns = notices("CRAWL_SOURCE")
ok("管理員收到通知，稽核有紀錄", len(ns) == n_note + 1 and "測試：列表不見了" in ns[0]["body"] and ("crawl_source", "SOURCE_AUTO_DISABLED") in [(l["entity"], l["action"]) for l in logs()], ns[0]["body"])
ok("重新啟用後失敗次數歸零", enable(gone["id"])[0] == 200 and source(gone["id"])["failCount"] == 0)
blk = add_source("測試：對方拒絕", "/blocked"); enable(blk["id"])
s, r = fetch(blk["id"]); b = source(blk["id"])
ok("對方明確拒絕（403）：第一次就停用，不再去敲門", s == 502 and b["enabled"] is False and b["lastStatus"] == "BLOCKED" and "不允許讀取" in b["lastMessage"] and len(notices("CRAWL_SOURCE")) == n_note + 2, b["lastMessage"])
rb = add_source("測試：robots 不准", SRC2 + "/rss.xml"); enable(rb["id"])
s, r = fetch(rb["id"]); ok("robots.txt 不准：也是第一次就停用", s == 502 and source(rb["id"])["enabled"] is False and source(rb["id"])["lastStatus"] == "ROBOTS")
off = add_source("測試：轉到別的網站", "/redir-offsite"); enable(off["id"])
s, r = fetch(off["id"]); ok("來源的列表頁轉到別的網站：停下來，不跟過去", s == 502 and source(off["id"])["lastStatus"] == "OFF_SITE" and "offsite.example.org" in r["message"], r["message"])
js = add_source("測試：動態載入的列表", "/js-list", kind="HTML_LIST"); enable(js["id"])
s, r = fetch(js["id"]); ok("列表是程式動態載入的：讀不到連結，說明原因，不算失敗", s == 200 and r["seen"] == 0 and "動態載入" in r["message"] and source(js["id"])["failCount"] == 0, r["message"])
brk = add_source("測試：壞掉的 RSS", "/broken.xml"); enable(brk["id"])
s, r = fetch(brk["id"]); ok("RSS 格式壞掉：算一次失敗", s == 502 and source(brk["id"])["lastStatus"] == "FEED_FORMAT")
xxe = add_source("測試：夾帶外部實體的 RSS", "/xxe.xml"); enable(xxe["id"])
s, r = fetch(xxe["id"]); ok("RSS 夾帶 DOCTYPE／外部實體：整份拒收，不會去讀伺服器上的檔案", s == 502 and source(xxe["id"])["lastStatus"] == "FEED_FORMAT" and not any("root:" in x["title"] for x in cands("ALL")))
emp = add_source("測試：空的 RSS", "/empty.xml"); enable(emp["id"])
s, r = fetch(emp["id"]); ok("RSS 沒有任何項目：不算失敗", s == 200 and r["seen"] == 0 and "沒有任何項目" in r["message"])
htm = add_source("測試：把網頁當成 RSS", "/news/1"); enable(htm["id"])
s, r = fetch(htm["id"]); ok("網址不是 RSS：照實回報", s == 502 and source(htm["id"])["lastStatus"] == "FEED_FORMAT")

step(10, "每次抓取的上限、自動抓取")
call("PUT", "/admin/params", {"params": {"crawl_max_candidates": 2}}, admin, 200)
http("POST", SRC + "/__feed", {"extra": 4})
s, r = fetch(rss["id"]); ok("每次最多收 2 筆候選（參數可調）", s == 200 and r["matched"] == 10 and r["added"] == 2, r["message"])
call("PUT", "/admin/params", {"params": {"crawl_max_candidates": 50}}, admin, 200)
upd(agg["id"], keywords="")
ok("彙整平台：同意確認還在，重新啟用就能抓", source(agg["id"])["consentConfirmedAt"] is not None and enable(agg["id"])[0] == 200)
s, r = fetch(agg["id"]); ok("Atom 也能讀；關鍵字留空表示全部都收", s == 200 and (r["seen"], r["added"]) == (2, 2) and {x["publishedOn"] for x in cands() if x["sourceId"] == agg["id"]} == {"2026-12-01", "2026-12-02"}, r.get("message"))
n_note = len(notices("CRAWL_SOURCE")); n0 = len(cands())
call("PUT", f"/admin/crawl/sources/{rss['id']}/auto", {"on": True}, admin, 200)
jobs = call("POST", "/admin/clock", {"hours": 1}, admin, 200)[1]
ok("自動抓取：剛抓過的來源還不到間隔，不會再抓", jobs["crawl"] == 0, str(jobs["crawl"]))
n_req = len(src_requests())
jobs = call("POST", "/admin/clock", {"hours": 24}, admin, 200)[1]
ok("過了 24 小時：只抓開了自動抓取的那一個來源", jobs["crawl"] == 1 and src_paths()[n_req:] == ["/rss.xml"] and len(cands()) == n0 + 2, f"{jobs['crawl']} {src_paths()[n_req:]}")
ns = notices("CRAWL_SOURCE")
ok("有新的候選：通知管理員來看", len(ns) == n_note + 1 and "測試 RSS" in ns[0]["body"] and "2 筆" in ns[0]["body"], ns[0]["body"])
jobs = call("POST", "/admin/clock", {"hours": 0}, admin, 200)[1]; ok("同一輪不會抓第二次", jobs["crawl"] == 0)
call("PUT", "/admin/crawl/switch", {"on": False}, admin, 200)
n_req = len(src_requests())
jobs = call("POST", "/admin/clock", {"hours": 25}, admin, 200)[1]
s1, r1 = fetch(rss["id"]); s2, r2 = paste(SRC + "/news/3"); s3, r3 = call("POST", f"/admin/crawl/candidates/{c3}/draft", {}, admin)
ok("關掉總開關：自動抓取、立即抓取、貼網址、轉成草稿馬上全部停止", jobs["crawl"] == 0 and (s1, s2, s3) == (409, 409, 409) and len(src_requests()) == n_req and ("crawl", "CRAWL_SWITCH_OFF") in [(l["entity"], l["action"]) for l in logs()])
ok("關掉之後，候選清單與已經建立的比賽都還在", len(cands("ALL")) >= 10 and call("GET", f"/competitions/{comp['id']}", None, student)[0] == 200)

step(11, "刪除來源、刪除草稿")
n_all = len(cands("ALL")); n_agg = len([x for x in cands("ALL") if x["sourceId"] == agg["id"]])
call("DELETE", f"/admin/crawl/sources/{agg['id']}", None, admin, 200)
ok("刪除來源：它的候選一起刪掉，別的來源不受影響", n_agg == 2 and len(cands("ALL")) == n_all - 2 and agg["id"] not in [s["id"] for s in overview()["sources"]]
   and ("crawl_source", "SOURCE_DELETED") in [(l["entity"], l["action"]) for l in logs()])
call("DELETE", f"/admin/competitions/{manual['id']}", None, admin, 200)
d = [x for x in cands("DRAFTED") if x["id"] == c6]
ok("刪掉草稿：候選留著紀錄，但不再連到比賽", len(d) == 1 and d[0]["competitionId"] is None)
call("PUT", "/admin/crawl/switch", {"on": True}, admin, 200)
ok("找不到的來源、候選回 404", call("POST", "/admin/crawl/sources/999999/fetch", {}, admin)[0] == 404 and call("POST", "/admin/crawl/candidates/999999/draft", {}, admin)[0] == 404
   and call("PUT", "/admin/crawl/sources/999999/enabled", {"on": True}, admin)[0] == 404 and call("DELETE", "/admin/crawl/sources/999999", None, admin)[0] == 404)

# 收尾：回到預設狀態（總開關關、AI 開、時鐘歸零）
call("PUT", "/admin/crawl/switch", {"on": False}, admin, 200); call("PUT", "/admin/ai", {"on": True}, admin, 200); call("POST", "/admin/clock/reset", {}, admin)
ok("測試結束：總開關關閉；內建的兩個真實來源從頭到尾沒有被讀過", overview()["enabled"] is False and source(gov["id"])["lastFetchAt"] is None and source(fcu["id"])["lastFetchAt"] is None)

print(f"\n全部通過（{len(PASSED)} 項）：總開關 → 來源與授權依據 → 兩顆按鈕 → 立即抓取 → 候選清單 → 轉成草稿 → 核准上架；自我約束與自動抓取 ✓")
