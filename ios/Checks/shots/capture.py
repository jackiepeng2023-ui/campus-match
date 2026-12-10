#!/usr/bin/env python3
"""畫面快照工具的示範資料。

對一台 Demo 模式的後端把主線走一遍（開隊、申請、邀請、洽談、成隊、報名追蹤、標記已報名），
在幾個時間點把幾位示範同學看到的 API 回應存成檔案，並產生要拍哪些畫面的清單。
個人頁（編輯履歷、成長方向）、個人管理中心、互評、AI 助理、投稿比賽的資料也在這裡存。
後端有接語言模型（或本機的測試替身 backend/tools/mock_anthropic.py）時，會多存「請 AI 回答」的確認視窗與回答兩個畫面；沒接就略過：

    fixtures/<角色>/index.json     「GET /cases/wall?mine=true」→ 檔名，另外記下當時的伺服器時間
    fixtures/<角色>/*.json         回應原文
    tour.json                      每一步：哪個角色、到哪一頁、先打開什麼、拍幾頁

用法（會先重置示範資料，只能對 Demo 模式的環境執行；密碼讀環境變數，不會印出來）：

    APP_DEMO_PASSWORD=… python3 ios/Checks/shots/capture.py [http://localhost:8080] [--web <資料夾>]

加上 --web <資料夾>：同一份資料、同一步，把網頁版在手機寬度也拍一張（見 web.py），拿來和 App 的畫面逐頁對照。

App 這一邊怎麼用這些檔案，見 ios/CampusMatch/DevShots.swift 與 ios/Checks/README.md。
"""
import json, os, re, shutil, sys, time, urllib.error, urllib.parse, urllib.request

ARGS = [a for a in sys.argv[1:] if not a.startswith("--")]
ORIGIN = (ARGS[0] if ARGS else "http://localhost:8080").rstrip("/")
BASE = ORIGIN + "/api/v1"
WEB_DIR = sys.argv[sys.argv.index("--web") + 1] if "--web" in sys.argv and sys.argv.index("--web") + 1 < len(sys.argv) else None
if WEB_DIR in ARGS: ARGS.remove(WEB_DIR); ORIGIN = (ARGS[0] if ARGS else "http://localhost:8080").rstrip("/"); BASE = ORIGIN + "/api/v1"
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "fixtures")
PW = os.environ.get("APP_DEMO_PASSWORD") or sys.exit("請先設定環境變數 APP_DEMO_PASSWORD（示範帳號的密碼）")
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))


def call(method, path, body=None, token=None, expect=None):
    """回傳（狀態碼, 解析後的內容, 回應原文, X-Server-Time）"""
    req = urllib.request.Request(BASE + path, method=method, data=None if body is None else json.dumps(body).encode())
    req.add_header("Content-Type", "application/json")
    if token: req.add_header("Authorization", "Bearer " + token)
    try:
        with opener.open(req, timeout=60) as r: status, raw, clock = r.status, r.read(), r.headers.get("X-Server-Time", "")
    except urllib.error.HTTPError as e: status, raw, clock = e.code, e.read(), e.headers.get("X-Server-Time", "")
    out = json.loads(raw) if raw else None
    if expect is not None and status != expect:
        sys.exit(f"{method} {path} → {status}（預期 {expect}）：{out.get('message') if isinstance(out, dict) else ''}")
    return status, out, raw, clock


def login(n):
    account = n if isinstance(n, str) else "student%03d@example.edu" % n
    return call("POST", "/auth/login", {"account": account, "password": PW}, expect=200)[1]["token"]


def key(method, path):
    """和 DevShots.swift 的 Fixtures.key 相同：查詢參數解碼後依「名稱=值」排序"""
    u = urllib.parse.urlsplit(path)
    items = sorted(k + "=" + v for k, v in urllib.parse.parse_qsl(u.query, keep_blank_values=True))
    return method + " " + u.path + ("?" + "&".join(items) if items else "")


class Persona:
    """一位示範同學在某個時間點看到的資料"""

    seen = {}          # （檔名, 內容）→ 第一次存下來的位置；內容相同的回應只存一份
    all = {}           # 角色名稱 → Persona（拍網頁時要查這個角色存了哪些回應）

    def __init__(self, name, token, note):
        self.name, self.token, self.note, self.routes, self.clock = name, token, note, {}, ""
        Persona.all[name] = self
        self.dir = os.path.join(OUT, name)
        os.makedirs(self.dir)
        self.meta = self.get("/meta")
        self.get("/meta/i18n/en")                 # 英文介面要的字典（固定選項與系統訊息）；每個角色都一樣，只會存一份
        self.me = self.get("/me")
        self.conversations = self.get("/conversations")
        self.get("/me/notifications")

    def get(self, path, bare=False, scrub=None):
        """存下一筆 GET 回應；bare=True 另外登記成不帶查詢參數也拿得到（畫面的參數會變的列表用）；scrub 是存檔前要先換掉內容的函式"""
        status, out, raw, clock = call("GET", path, None, self.token, expect=200)
        if scrub: scrub(out); raw = json.dumps(out, ensure_ascii=False, separators=(",", ":")).encode()
        k = key("GET", path)
        file = re.sub(r"[^A-Za-z0-9=._-]+", "_", k[4:]).strip("_") + ".json"
        same = (file, b"" if path == "/meta" else raw)       # /meta 每次只差一個時間欄位，全部共用第一份
        if same in Persona.seen: file = Persona.seen[same]
        else:
            with open(os.path.join(self.dir, file), "wb") as f: f.write(raw)
            Persona.seen[same] = "../" + self.name + "/" + file
        self.routes[k] = file
        if bare: self.routes[k.split("?")[0]] = file
        self.clock = clock or self.clock
        return out

    def post(self, path, body):
        """存下一筆 POST 回應。畫面快照模式不會真的送出資料，App 按下按鈕拿到的是這裡存的回應（只看路徑，不比對送出的內容）"""
        status, out, raw, clock = call("POST", path, body, self.token, expect=200)
        k = key("POST", path)
        file = "POST_" + re.sub(r"[^A-Za-z0-9=._-]+", "_", k[5:]).strip("_") + ".json"
        with open(os.path.join(self.dir, file), "wb") as f: f.write(raw)
        self.routes[k] = file
        return out

    def chat(self, conv):
        """對話頁：對話、訊息、隊伍群組的隊伍或洽談對象的履歷"""
        d = self.get(f"/conversations/{conv}")
        self.get(f"/conversations/{conv}/messages?limit=50", bare=True)
        if d["kind"] == "TEAM": self.get(f"/cases/{d['team']['id']}")
        elif d.get("peer"): self.get(f"/users/{d['peer']['id']}/resume")
        return d

    def close(self):
        with open(os.path.join(self.dir, "index.json"), "w", encoding="utf-8") as f:
            json.dump({"note": self.note, "serverTime": self.clock, "routes": dict(sorted(self.routes.items()))}, f, ensure_ascii=False, indent=1)


REAL = set()        # 存檔前換掉的老師姓名：最後再掃一次所有檔案，確認沒有漏掉的
ALIAS = "甲乙丙丁戊己庚辛壬癸子丑"


def teachers(out):
    """老師是真實的公開資料（姓名、官網連結、指導紀錄）。示範資料檔不另外留一份，存檔前換成代稱；職稱、系所、專長照舊，畫面才看得出排序的依據"""
    for i, t in enumerate(out.get("items", [])):
        REAL.add(t["name"])
        t["name"] = "示範老師" + ALIAS[i % 12]
        t["profileUrl"] = "https://example.edu/teachers/%d" % (i + 1)
        if t.get("coaching"): t["coaching"] = "指導學生競賽／獲獎紀錄（官網列 2 筆）：這是示範用的文字，不是真實紀錄。"


def assistant(out):
    """AI 助理的一個對話。老師卡片同樣是真實的公開資料：姓名換成代稱（回覆文字、步驟摘要裡提到的也一起換），連結換成示範網址"""
    names = {}
    for m in out.get("messages", []):
        for c in m.get("cards") or []:
            for t in c.get("teachers", []) if c.get("type") == "teachers" else []:
                if t["name"] not in names: names[t["name"]] = "示範老師" + ALIAS[len(names) % 12]
                n = list(names).index(t["name"]) + 1
                for k in ("profileUrl", "sourceUrl"):
                    if t.get(k): t[k] = "https://example.edu/teachers/%d" % n
                for k in ("coaching", "research"):
                    if t.get(k): t[k] = "這是示範用的文字，不是真實紀錄。"
    REAL.update(names)

    def walk(x):
        if isinstance(x, str):
            for real, fake in names.items(): x = x.replace(real, fake)
            return x
        if isinstance(x, list): return [walk(v) for v in x]
        if isinstance(x, dict): return {k: walk(v) for k, v in x.items()}
        return x
    new = walk(dict(out)); out.clear(); out.update(new)


def ask(token, text, session=None):
    """問 AI 助理一句，等它做完；回傳（對話編號, 那一則回覆）"""
    posted = call("POST", "/assistant/messages", {"sessionId": session, "text": text}, token, expect=200)[1]
    for _ in range(400):
        m = call("GET", f"/assistant/messages/{posted['assistantMessageId']}", None, token, expect=200)[1]
        if m["status"] != "RUNNING": return posted["sessionId"], m
        time.sleep(0.3)
    sys.exit("AI 助理超過兩分鐘沒有完成")


def tabs(p, competition=None):
    """五格主畫面與通知、個人頁會要的資料"""
    comps = p.get("/competitions")
    p.get("/competitions?status=open")
    wall = p.get("/cases/wall")
    mine = p.get("/cases/wall?mine=true")
    p.get("/cases?member=true")
    basis = competition or (mine[0]["competition"]["id"] if mine else None)
    for size in (12, 20):                                    # 框框式一頁 12 筆、表列式 20 筆（找老師預設是表列式）
        p.get(f"/teachers/ranking?page=1&size={size}" + (f"&competitionId={basis}" if basis else ""), bare=size == 20, scrub=teachers)
    p.get(f"/users/{p.me['id']}/resume")
    return comps, wall, mine


def competition_page(p, cid):
    p.get(f"/competitions/{cid}")
    return p.get(f"/cases/wall?competitionId={cid}")


SAMPLE = {"goal": "畢業後成為前端工程師", "question": "下學期該補什麼、該參加哪種比賽？", "team": "太陽能小隊", "intro": "想認真打進決賽，每週固定討論一次。"}      # 和 DevShots.swift 的 sample… 相同


def main():
    if os.path.isdir(OUT): shutil.rmtree(OUT)
    os.makedirs(OUT)
    admin = login("admin@example.edu")
    call("POST", "/admin/reset", {}, admin, expect=200)
    tour = [
        {"name": "00-metrics-1", "signedOut": True, "flags": ["metrics=1"]},      # 量字的高度（只有 App 拍；見 DevShots.swift 的 MetricsView）
        {"name": "00-metrics-2", "signedOut": True, "flags": ["metrics=2"]},
        {"name": "00-metrics-3", "signedOut": True, "flags": ["metrics=3"]},
        {"name": "00-metrics-4", "signedOut": True, "flags": ["metrics=4"]},      # 全形標點的間距：PingFang 有沒有 chws／halt（見 MetricsView）
        {"name": "00-metrics-5", "signedOut": True, "flags": ["metrics=5"]},      # 帶小數的字級（14.5、15.5…）：有沒有被進位成整數
        {"name": "00-metrics-6", "signedOut": True, "flags": ["metrics=6"]},      # 最後一行只剩一兩個字時系統怎麼斷行（見 MetricsView）
        {"name": "01-login", "signedOut": True},
        {"name": "02-register", "signedOut": True, "flags": ["register"], "pages": 3},
        {"name": "03-server", "signedOut": True, "flags": ["server"]},
        {"name": "90-en-login", "signedOut": True, "lang": "en"},
        {"name": "91-en-register", "signedOut": True, "lang": "en", "flags": ["register"], "pages": 4},
    ]
    web = None
    if WEB_DIR:
        sys.path.insert(0, HERE)
        from web import Web
        web = Web(ORIGIN, WEB_DIR)

    def web_shots(name, token):
        """這個角色的資料現在就是伺服器上的樣子：把還沒拍的那幾步在網頁上拍下來"""
        if not web: return
        info = dict(SAMPLE)
        if name in Persona.all:                   # 老師的資料網頁也用存下來的那一份（姓名已換成代稱），見 web.py 的 guard
            p = Persona.all[name]
            info["fixtures"] = {k: os.path.normpath(os.path.join(p.dir, f)) for k, f in p.routes.items() if k.startswith(("GET /teachers/", "GET /assistant/sessions/"))}
        if token:
            info["titles"] = {t["id"]: t["title"] for t in call("GET", "/cases/wall", None, token, expect=200)[1]}
            info["sessions"] = [x["id"] for x in call("GET", "/assistant/sessions", None, token, expect=200)[1]]
        for step in tour:
            if step.get("persona") == name or (name is None and step.get("signedOut")): web.shoot(step, token, info)
    web_shots(None, None)

    # ---- a：江筱涵剛登入（示範資料的起點：收到一筆邀請、有一支結束的隊伍等她給回饋）----
    A = login(1)
    # 先讓她有東西可以看：兩場想參加的比賽、一筆等審核和一筆被退回的投稿、問過 AI 助理兩次
    for c in [c for c in call("GET", "/competitions?status=open", None, A, expect=200)[1] if (c.get("daysLeft") or 0) > 5][:2]:
        call("PUT", f"/me/wanted-competitions/{c['id']}", {}, A, expect=200)
    for name, link in [("校園永續創意提案競賽", "https://example.edu/contest/green"), ("全國大專院校服務設計競賽", "https://example.edu/contest/service")]:
        call("POST", "/me/competition-submissions", {"name": name, "organizer": "示範主辦單位", "url": link, "applyDeadline": "2027-03-15", "teamMin": 2, "teamMax": 5,
                                                     "advisorRequired": None, "category": None, "description": "示範用的投稿。"}, A, expect=200)
    sent = call("GET", "/me/competition-submissions", None, A, expect=200)[1]["items"]
    call("PUT", f"/admin/competitions/{next(x['id'] for x in sent if x['name'].startswith('全國'))}/reject", {"note": "官方網址打不開，請確認網址後再投一次。"}, admin, expect=200)
    session, plan = ask(A, "我想參加比賽，幫我規劃")
    picked = next((c["recommended"][0] for c in plan.get("cards") or [] if c.get("type") == "competitions" and c.get("recommended")), None)
    if picked: ask(A, "「%s」適合我嗎？" % (picked.get("shortName") or picked["name"]), session)
    ask(A, "我的技能強弱項是什麼？")

    a = Persona("a", A, "student001 剛登入：收到一筆邀請、有一支已結束的隊伍等她給回饋")
    comps, wall, _ = tabs(a)
    open_comps = [c for c in comps if not c.get("isClosed") and c.get("status") != "CLOSED"]
    target = next((c for c in open_comps if "FITI" in c["name"]), None) or next(c for c in open_comps if (c.get("teamMax") or 0) >= 4 and (c.get("daysLeft") or 0) > 10)
    competition_page(a, target["id"])
    busy = max((c for c in open_comps if c["id"] != target["id"]), key=lambda c: sum(1 for t in wall if t["competition"]["id"] == c["id"]))
    busy_teams = competition_page(a, busy["id"])
    joinable = next((t for t in busy_teams if (t.get("fit") or {}).get("passed") and not t.get("my")), busy_teams[0] if busy_teams else None)
    other = next(c["id"] for c in a.conversations if c["kind"] == "TALK")
    talk = a.chat(other)
    group = next((c["id"] for c in a.conversations if c["kind"] == "TEAM"), None)
    if group: a.chat(group)
    someone = talk["peer"]["id"]
    if joinable: a.get(f"/cases/{joinable['id']}")
    a.get("/people?page=1&size=20")
    a.get("/people?page=1&size=12", bare=True)
    # 個人頁：編輯履歷（收到的互評、科目清單）、成長方向（想參加的比賽、系統推薦、AI 成長建議）
    a.get("/me/reviews")
    dep, deg = a.me["departmentId"], a.me["degree"]
    year = a.get(f"/courses/options?departmentId={dep}&degree={deg}").get("nearestYear")
    if year: a.get(f"/courses?departmentId={dep}&degree={deg}&entryYear={year}&requirement=REQUIRED")
    a.get("/me/wanted-competitions")
    a.get("/agents/competitions?limit=6")
    advice = a.get("/me/growth-advice/status")
    want = {"goal": "畢業後成為前端工程師", "question": "下學期該補什麼、該參加哪種比賽？"}
    a.post("/me/growth-prompt", want)
    if advice["available"]:
        preview = a.post("/me/growth-advice/preview", dict(want, sections=[x["key"] for x in advice["sections"]]))
        a.post("/me/growth-advice", dict(want, sections=[x["key"] for x in advice["sections"]], digest=preview["digest"]))
        a.get("/me/growth-advice/status")           # 問過一次之後再存一次：「今天還可以問幾次」和這時候的伺服器（網頁對照看到的）相同
    else: print("這台後端沒有接上語言模型（%s）：略過「請 AI 回答」的確認視窗與回答兩個畫面" % advice.get("reason"))
    # 個人管理中心、互評、投稿、AI 助理
    a.get("/me/engagements")
    ended = next((t for t in a.get("/cases?member=true") if t["status"] == "CLOSED" and (t.get("pendingReviews") or 0) > 0), None)
    if ended:
        a.get(f"/cases/{ended['id']}/reviews/pending")
        a.get(f"/cases/{ended['id']}")
    a.get("/me/competition-submissions")
    a.get("/assistant/status")
    a.get("/assistant/sessions")
    a.get(f"/assistant/sessions/{session}", scrub=assistant)
    tour += [
        {"name": "10-competitions", "persona": "a", "link": "/competitions", "pages": 3},
        {"name": "10-competitions-list", "persona": "a", "link": "/competitions", "flags": ["list"], "pages": 3},
        {"name": "11-competition", "persona": "a", "link": f"/competitions/{target['id']}", "pages": 3},
        {"name": "12-competition-teams", "persona": "a", "link": f"/competitions/{busy['id']}", "pages": 3},
        {"name": "20-teams", "persona": "a", "link": "/teams", "pages": 3},
        {"name": "20-teams-list", "persona": "a", "link": "/teams", "flags": ["list"], "pages": 3},
        {"name": "30-teachers", "persona": "a", "link": "/teachers", "pages": 2},
        {"name": "30-teachers-card", "persona": "a", "link": "/teachers", "flags": ["card"], "pages": 2},
        {"name": "40-messages", "persona": "a", "link": "/messages"},
        {"name": "41-chat-invited", "persona": "a", "link": f"/messages/{other}"},
        {"name": "50-notifications", "persona": "a", "link": "/notifications"},
        {"name": "60-profile", "persona": "a", "link": "/profile", "pages": 4},
        {"name": "61-resume", "persona": "a", "link": f"/users/{someone}", "pages": 3},
        {"name": "70-account", "persona": "a", "link": "/account", "pages": 3},
        {"name": "16-submit", "persona": "a", "link": "/competitions?submit=1", "pages": 3},
        {"name": "62-edit-basic", "persona": "a", "link": "/profile?tab=edit&sec=basic", "pages": 2},
        {"name": "63-edit-skills", "persona": "a", "link": "/profile?tab=edit&sec=skills", "flags": ["evidence"], "pages": 3},
        {"name": "64-edit-records", "persona": "a", "link": "/profile?tab=edit&sec=records", "pages": 2},
        {"name": "65-edit-awards", "persona": "a", "link": "/profile?tab=edit&sec=awards", "pages": 2},
        {"name": "66-edit-prefs", "persona": "a", "link": "/profile?tab=edit&sec=prefs", "pages": 3},
        {"name": "67-edit-grades", "persona": "a", "link": "/profile?tab=edit&sec=grades", "flags": ["courses"], "pages": 3},
        {"name": "68-edit-reviews", "persona": "a", "link": "/profile?tab=edit&sec=reviews", "pages": 2},
        {"name": "69-growth", "persona": "a", "link": "/profile?tab=growth", "pages": 5},
        {"name": "69-growth-prompt", "persona": "a", "link": "/profile?tab=growth", "flags": ["prompt"], "pages": 7},
        {"name": "71-account-settings", "persona": "a", "link": "/account?tab=settings", "pages": 3},
        {"name": "80-assistant", "persona": "a", "link": "/assistant"},
        {"name": "81-assistant-session", "persona": "a", "link": "/assistant", "flags": [f"session={session}"], "pages": 12},
    ]
    if ended: tour.append({"name": "73-review", "persona": "a", "link": f"/cases/{ended['id']}/review", "pages": 3})
    if advice["available"]:
        tour += [{"name": "69-growth-advice", "persona": "a", "link": "/profile?tab=growth", "flags": ["advice"], "pages": 3},
                 {"name": "69-growth-answer", "persona": "a", "link": "/profile?tab=growth", "flags": ["answer"], "pages": 7}]
    if joinable:
        tour += [{"name": "13-apply", "persona": "a", "link": f"/competitions/{busy['id']}", "flags": [f"apply={joinable['id']}"]},
                 {"name": "27-team-peek", "persona": "a", "link": "/teams", "flags": [f"peek={joinable['id']}"], "pages": 2}]
    tour += [
        {"name": "14-open-team", "persona": "a", "link": f"/competitions/{target['id']}", "flags": ["open", "filled"], "pages": 4},
        {"name": "15-open-team-pick", "persona": "a", "link": "/teams", "flags": ["open"]},
        {"name": "29-people-no-team", "persona": "a", "link": "/teams?tab=people", "pages": 2},
    ]
    if group: tour.append({"name": "42-chat-team-ended", "persona": "a", "link": f"/messages/{group}"})
    # 英文介面：挑幾頁用英文再拍一次
    tour += [
        {"name": "92-en-competitions", "persona": "a", "lang": "en", "link": "/competitions", "pages": 2},
        {"name": "95-en-profile", "persona": "a", "lang": "en", "link": "/profile", "pages": 3},
        {"name": "96-en-edit-skills", "persona": "a", "lang": "en", "link": "/profile?tab=edit&sec=skills", "flags": ["evidence"], "pages": 2},
        {"name": "97-en-growth", "persona": "a", "lang": "en", "link": "/profile?tab=growth", "pages": 3},
        {"name": "98-en-account-settings", "persona": "a", "lang": "en", "link": "/account?tab=settings", "pages": 3},
        {"name": "99-en-assistant", "persona": "a", "lang": "en", "link": "/assistant", "flags": [f"session={session}"], "pages": 5},
    ]
    web_shots("a", a.token)
    a.close()

    # ---- 主線：江筱涵開隊，一位同學申請、一位收到邀請、一位已經加入 ----
    skills = {s["name"]: s["id"] for s in a.meta["skills"]}
    team = call("POST", "/cases", {
        "competitionId": target["id"], "title": "二手教科書傳承隊", "need": 3,
        "skills": [{"skillId": skills["簡報設計"], "required": False, "minLevel": 1}, {"skillId": skills["UI/UX 設計"], "required": False, "minLevel": 1}],
        "intro": "想做校園二手教科書平台，缺會做簡報和介面的隊友。", "hoursPerWeek": 4, "sizeMin": None, "sizeMax": None, "sizeConfirmed": True,
    }, A, expect=200)[1]
    role = team["roles"][0]["id"]
    cast, blocked = [], None
    for n in range(10, 51):                                   # 找四位通過條件的同學：B（申請）、C（收到邀請）、D（已加入）、V（只是來看看）；另外一位不能申請的 X
        t = login(n)
        card = next((x for x in call("GET", f"/cases/wall?competitionId={target['id']}", None, t, expect=200)[1] if x["id"] == team["id"]), None)
        if not card: continue
        if not (card.get("fit") or {}).get("passed"):
            blocked = blocked or t
            continue
        if len(cast) < 4:
            me = call("PUT", "/me/profile", {"hoursPerWeek": 20}, t, expect=200)[1]
            cast.append((t, me))
        if len(cast) == 4 and blocked: break
    if len(cast) < 4 or not blocked: sys.exit("找不到足夠的測試角色（要 4 位通過條件、1 位不能申請）")
    (B, meB), (C, meC), (D, meD), (V, _) = cast

    applied = call("POST", f"/roles/{role}/engagements", {"direction": "APPLY", "userId": None, "message": "我做過兩次提案簡報，也會用 Figma，可以幫忙。"}, B, expect=200)[1]
    talkAB = next(c["id"] for c in call("GET", "/conversations", None, A, expect=200)[1] if c["kind"] == "TALK" and (c.get("engagement") or {}).get("id") == applied["id"])
    for i, (who, text) in enumerate([(A, "嗨，謝謝你來申請！你週末有空一起討論題目嗎？"), (B, "有，週六下午可以。我先把之前的簡報整理給你看。"), (A, "太好了，那週六下午兩點圖書館見。")]):
        call("POST", f"/conversations/{talkAB}/messages", {"body": text, "clientId": f"shots-{i}"}, who, expect=200)
    invitedC = call("POST", f"/roles/{role}/engagements", {"direction": "INVITE", "userId": meC["id"], "message": "看到你會做介面設計，想邀請你一起做提案。"}, A, expect=200)[1]
    invitedD = call("POST", f"/roles/{role}/engagements", {"direction": "INVITE", "userId": meD["id"], "message": None}, A, expect=200)[1]
    call("POST", f"/engagements/{invitedD['id']}/accept", {}, D, expect=200)
    groupA = call("GET", f"/cases/{team['id']}/conversation", None, A, expect=200)[1]["conversationId"]
    for i, (who, text) in enumerate([(D, "大家好，我是剛加入的，請多指教！"), (A, "歡迎！我們先約第一次討論，大家什麼時候方便？")]):
        call("POST", f"/conversations/{groupA}/messages", {"body": text, "clientId": f"shots-g{i}"}, who, expect=200)

    # ---- o：隊長（招募中：一位隊友、一筆申請等她回覆、一筆邀請等對方回覆）----
    o = Persona("o", A, "student001 當隊長：招募中，一位隊友、一筆申請等她回覆、一筆邀請等對方回覆")
    tabs(o, target["id"])
    competition_page(o, target["id"])
    o.get(f"/cases/{team['id']}")
    o.get(f"/cases/{team['id']}/conversation")
    o.get(f"/roles/{role}/recommendations")
    for size in (20, 12):
        o.get(f"/people?page=1&size={size}", bare=size == 12)
        o.get(f"/people?page=1&size={size}&caseId={team['id']}")
    o.get("/me/engagements")
    o.chat(talkAB)
    o.chat(groupA)
    tour += [
        {"name": "21-teams-mine", "persona": "o", "link": "/teams", "pages": 2},
        {"name": "28-people", "persona": "o", "link": "/teams?tab=people", "pages": 4},
        {"name": "28-people-list", "persona": "o", "link": "/teams?tab=people", "flags": ["list"], "pages": 3},
        {"name": "28-people-invite", "persona": "o", "link": "/teams?tab=people", "flags": ["invite"]},
        {"name": "22-team-owner", "persona": "o", "link": f"/teams/{team['id']}", "pages": 4},
        {"name": "43-messages-owner", "persona": "o", "link": "/messages"},
        {"name": "44-chat-applicant", "persona": "o", "link": f"/messages/{talkAB}"},
        {"name": "45-chat-team", "persona": "o", "link": f"/messages/{groupA}"},
        {"name": "51-notifications-owner", "persona": "o", "link": "/notifications"},
        {"name": "72-account-owner", "persona": "o", "link": "/account", "pages": 2},
    ]
    tour += [
        {"name": "93-en-team-owner", "persona": "o", "lang": "en", "link": f"/teams/{team['id']}", "pages": 3},
        {"name": "99-en-notifications", "persona": "o", "lang": "en", "link": "/notifications"},
    ]
    web_shots("o", o.token)
    o.close()

    # ---- b：申請的人（等隊長回覆）----
    b = Persona("b", B, "申請的人：等隊長回覆")
    tabs(b, target["id"])
    competition_page(b, target["id"])
    b.get(f"/cases/{team['id']}")
    b.get("/me/engagements")
    b.chat(next(c["id"] for c in b.conversations if (c.get("engagement") or {}).get("id") == applied["id"]))
    tour += [
        {"name": "23-team-applicant", "persona": "b", "link": f"/teams/{team['id']}", "pages": 3},
        {"name": "46-chat-applied", "persona": "b", "link": f"/messages?e={applied['id']}"},
    ]
    web_shots("b", b.token)
    b.close()

    # ---- c：收到邀請的人（等她回覆）----
    c = Persona("c", C, "收到邀請的人：等她回覆")
    tabs(c, target["id"])
    c.get(f"/cases/{team['id']}")
    c.get("/me/engagements")
    c.chat(next(x["id"] for x in c.conversations if (x.get("engagement") or {}).get("id") == invitedC["id"]))
    tour += [
        {"name": "24-team-invited", "persona": "c", "link": f"/teams/{team['id']}", "pages": 3},
        {"name": "47-chat-invited-new", "persona": "c", "link": f"/messages?e={invitedC['id']}"},
        {"name": "52-notifications-invited", "persona": "c", "link": "/notifications"},
    ]
    web_shots("c", c.token)
    c.close()

    # ---- v：通過條件、還沒申請的人看隊伍頁；x：不能申請的人看隊伍頁 ----
    for name, token, note in [("v", V, "通過條件、還沒申請的人"), ("x", blocked, "不能申請這一隊的人")]:
        q = Persona(name, token, note)
        q.get("/cases/wall")
        q.get(f"/cases/wall?competitionId={target['id']}")
        q.get(f"/cases/{team['id']}")
        tour.append({"name": f"24-team-{'visitor' if name == 'v' else 'blocked'}", "persona": name, "link": f"/teams/{team['id']}", "pages": 3})
        web_shots(name, token)
        q.close()

    # ---- 成隊：接受申請、人數確認、提前成隊；指導老師已找到、還沒標記報名 ----
    call("POST", f"/engagements/{applied['id']}/accept", {}, A, expect=200)
    call("POST", f"/cases/{team['id']}/form", {}, A, expect=200)
    call("PUT", f"/cases/{team['id']}/advisor", {"found": True}, A, expect=200)
    call("POST", f"/conversations/{groupA}/messages", {"body": "名單確定了，我今天晚上去官方網站報名。", "clientId": "shots-g9"}, A, expect=200)

    # ---- r：隊長（已成隊，報名追蹤進行中）----
    r = Persona("r", A, "student001 當隊長：已成隊，報名追蹤進行中")
    tabs(r, target["id"])
    r.get(f"/cases/{team['id']}")
    r.get(f"/cases/{team['id']}/conversation")
    r.get("/me/engagements")
    r.chat(groupA)
    tour += [
        {"name": "25-team-formed", "persona": "r", "link": f"/teams/{team['id']}", "pages": 4},
        {"name": "48-chat-team-track", "persona": "r", "link": f"/messages/{groupA}", "flags": ["track"]},
    ]
    tour += [{"name": "94-en-chat-team", "persona": "r", "lang": "en", "link": f"/messages/{groupA}", "flags": ["track"]}]
    web_shots("r", r.token)
    r.close()

    # ---- m：隊員（已成隊）----
    m = Persona("m", D, "隊員：已成隊")
    tabs(m, target["id"])
    m.get(f"/cases/{team['id']}")
    m.get(f"/cases/{team['id']}/conversation")
    m.get("/me/engagements")
    m.chat(next(x["id"] for x in m.conversations if x["kind"] == "TEAM" and x["team"]["id"] == team["id"]))
    tour += [{"name": "26-team-member", "persona": "m", "link": f"/teams/{team['id']}", "pages": 3}]
    web_shots("m", m.token)
    m.close()

    # ---- z：隊長標記已報名（名單鎖定）----
    call("POST", f"/cases/{team['id']}/registration", {}, A, expect=200)
    z = Persona("z", A, "student001 當隊長：已報名，名單鎖定")
    z.get("/cases/wall")
    z.get(f"/cases/{team['id']}")
    z.get(f"/cases/{team['id']}/conversation")
    z.chat(groupA)
    tour += [
        {"name": "25-team-registered", "persona": "z", "link": f"/teams/{team['id']}", "pages": 3},
        {"name": "49-chat-team-registered", "persona": "z", "link": f"/messages/{groupA}", "flags": ["track"]},
    ]
    web_shots("z", z.token)
    z.close()

    for step in tour:                                           # 一般的頁面都往下捲著拍到底（pages 大於 1）；訊息頁與對話是固定高度的畫面、API 伺服器設定只有一個畫面，各拍一張
        single = step.get("link", "").startswith("/messages") or any(f == "server" or f.startswith("metrics") for f in step.get("flags", []))
        if single: step.pop("pages", None)
        else: step["pages"] = max(2, step.get("pages", 1))
    tour.sort(key=lambda s: s["name"])
    with open(os.path.join(HERE, "tour.json"), "w", encoding="utf-8") as f:
        f.write("[\n" + ",\n".join(" " + json.dumps(s, ensure_ascii=False) for s in tour) + "\n]\n")
    call("POST", "/admin/reset", {}, admin, expect=200)
    # 換掉的老師姓名不能留在任何一個檔案裡
    leaked = sorted({os.path.relpath(os.path.join(d, f), OUT) for d, _, fs in os.walk(OUT) for f in fs
                     if any(n in open(os.path.join(d, f), encoding="utf-8").read() for n in REAL)})
    if leaked: sys.exit("這些檔案裡還有老師的真實姓名，沒有換成代稱：" + "、".join(leaked))
    files = sum(len(fs) for _, _, fs in os.walk(OUT))
    size = sum(os.path.getsize(os.path.join(d, f)) for d, _, fs in os.walk(OUT) for f in fs)
    print(f"示範資料：{len(os.listdir(OUT))} 個角色、{files} 個檔案、{size // 1024} KB；要拍的畫面 {len(tour)} 步")
    if web:
        web.close()
        print(f"網頁對照：拍了 {len(web.done)} 步，放在 {WEB_DIR}" + ("；沒拍到的：" + "；".join(web.problems) if web.problems else ""))


if __name__ == "__main__":
    main()
