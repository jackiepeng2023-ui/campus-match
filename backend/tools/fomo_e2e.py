#!/usr/bin/env python3
"""
Fomo鬆 3.1 主線端到端測試：選比賽 → 開隊 → 推薦／找隊 → 申請／邀請 → 洽談 → 成隊 → 報名追蹤，加上即時通訊。
五頁介面加的後端也在這裡驗：找同學與開放被邀請、別人看得到的履歷、互評標籤、找老師的完整排序、單則通知已讀。

  java -jar target/campus-match-1.0.0.jar          # Demo 模式（APP_SEED_MODE=demo，可快轉時鐘）
  python3 tools/fomo_e2e.py [http://localhost:8080]

測試開始與結束都會重置示範資料（POST /admin/reset），只能對 Demo 模式的環境執行。
只用 Python 標準函式庫；WebSocket 用戶端是下面那個小類別（RFC 6455 的文字訊框）。
"""
import base64, concurrent.futures, datetime, json, os, queue, re, socket, struct, sys, threading, time, urllib.error, urllib.parse, urllib.request

ROOT = sys.argv[1] if len(sys.argv) > 1 else "http://localhost:8080"
BASE = ROOT + "/api/v1"
PW = os.environ.get("APP_DEMO_PASSWORD", "demo1234")
PASSED = []
_opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))      # 本機測試不走代理


def call(method, path, body=None, token=None, expect=None):
    # 開隊要先按「人數確認」（待改進事項 題 5）。測試裡的開隊預設都當成隊長確認過了；要測沒確認的情況，自己帶 sizeConfirmed=False
    if method == "POST" and path == "/cases" and isinstance(body, dict) and "need" in body and "sizeConfirmed" not in body:
        body = dict(body, sizeConfirmed=True)
    req = urllib.request.Request(BASE + path, method=method, data=None if body is None else json.dumps(body).encode())
    req.add_header("Content-Type", "application/json")
    if token: req.add_header("Authorization", "Bearer " + token)
    try:
        with _opener.open(req, timeout=120) as r: status, data = r.status, r.read()
    except urllib.error.HTTPError as e: status, data = e.code, e.read()
    out = json.loads(data) if data else None
    if expect is not None and status != expect:
        print(f"FAIL {method} {path} → {status}（預期 {expect}）: {out}"); sys.exit(1)
    return status, out


def login(n): return call("POST", "/auth/login", {"account": n if isinstance(n, str) else "student%03d@example.edu" % n, "password": PW}, expect=200)[1]["token"]
def ok(name, cond, detail=""):
    if not cond: print(f"FAIL {name} {detail}"); sys.exit(1)
    PASSED.append(name); print(f"  ✓ {name}" + (f"　{detail}" if detail else ""))
def step(n, msg): print(f"\n=== {n}：{msg}")
def code(out): return out.get("code") if isinstance(out, dict) else None


class WS:
    """最小的 WebSocket 用戶端：連線、送文字訊框、背景執行緒把收到的 JSON 放進佇列"""
    def __init__(self, root):
        u = urllib.parse.urlparse(root)
        self.sock = socket.create_connection((u.hostname, u.port or 80), timeout=10)
        key = base64.b64encode(os.urandom(16)).decode()
        self.sock.sendall((f"GET /ws HTTP/1.1\r\nHost: {u.netloc}\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                           f"Sec-WebSocket-Key: {key}\r\nSec-WebSocket-Version: 13\r\nOrigin: {root}\r\n\r\n").encode())
        head = b""
        while b"\r\n\r\n" not in head: head += self.sock.recv(1)
        self.status = int(head.split(b" ")[1])
        self.frames, self.closed, self.sent_at = queue.Queue(), None, {}
        self.sock.settimeout(None)
        threading.Thread(target=self._read, daemon=True).start()

    def _exact(self, n):
        buf = b""
        while len(buf) < n:
            part = self.sock.recv(n - len(buf))
            if not part: raise ConnectionError
            buf += part
        return buf

    def _read(self):
        try:
            while True:
                b1, b2 = self._exact(2)
                n = b2 & 0x7F
                if n == 126: n = struct.unpack(">H", self._exact(2))[0]
                elif n == 127: n = struct.unpack(">Q", self._exact(8))[0]
                data = self._exact(n)
                op = b1 & 0x0F
                if op == 1: self.frames.put((time.time(), json.loads(data.decode())))
                elif op == 8:
                    self.closed = struct.unpack(">H", data[:2])[0] if len(data) >= 2 else 1005
                    return
        except Exception:
            if self.closed is None: self.closed = 1006

    def send(self, obj):
        data = json.dumps(obj).encode(); mask = os.urandom(4)
        head = bytes([0x81]) + (bytes([0x80 | len(data)]) if len(data) < 126 else bytes([0x80 | 126]) + struct.pack(">H", len(data)))
        self.sock.sendall(head + mask + bytes(b ^ mask[i % 4] for i, b in enumerate(data)))

    def take(self, seconds=2.0):
        """收集接下來 seconds 秒內的訊框"""
        out, end = [], time.time() + seconds
        while time.time() < end:
            try: out.append(self.frames.get(timeout=max(0.01, end - time.time())))
            except queue.Empty: break
        return out

    def wait(self, pred, seconds=3.0):
        end = time.time() + seconds
        while time.time() < end:
            try: at, f = self.frames.get(timeout=max(0.01, end - time.time()))
            except queue.Empty: break
            if pred(f): return at, f
        return None, None

    def close(self):
        try: self.sock.close()
        except Exception: pass


def ws_login(token):
    w = WS(ROOT)
    w.send({"type": "auth", "token": token})
    _, f = w.wait(lambda f: f.get("type") == "ready")
    if not f: print("FAIL WebSocket 驗證沒有回 ready"); sys.exit(1)
    return w


def conv_of(token, engagement_id):
    for c in call("GET", "/conversations", None, token, 200)[1]:
        if c["kind"] == "TALK" and c["engagement"]["id"] == engagement_id: return c
    return None


def messages(token, conv, q=""): return call("GET", f"/conversations/{conv}/messages{q}", None, token, 200)[1]
def notices(token, type_): return [n for n in call("GET", "/me/notifications", None, token, 200)[1]["items"] if n["type"] == type_]


# ---------------------------------------------------------------------------------------------------------------
admin = login("admin@example.edu")
call("POST", "/admin/reset", {}, admin, 200)
meta = call("GET", "/meta", None, None, 200)[1]
skills = {s["name"]: s["id"] for s in meta["skills"]}
MAIL_OFF = meta["mailEnabled"] is False                                         # 這支測試平常對沒有設定寄信主機的環境跑；Email 通知另有 tools/notify_e2e.py

step(0, "示範資料：隊伍牆、適合我、等待回覆的邀請")
A = login(1); meA = call("GET", "/me", None, A, 200)[1]
wall = call("GET", "/cases/wall", None, A, 200)[1]
ok("隊伍牆只列招募中的比賽隊伍", len(wall) >= 6 and all(x["competition"]["id"] and x["status"] == "OPEN" for x in wall), f"{len(wall)} 支")
fits = [x for x in wall if x["fit"] and x["fit"]["passed"]]
ok("示範帳號有適合的隊伍，附白話理由", len(fits) >= 2 and all(x["fit"]["tags"] for x in fits), "、".join(f"{x['title']}（{'／'.join(x['fit']['tags'])}）" for x in fits))
blocked = [x for x in wall if x["fit"] and not x["fit"]["passed"]]
ok("不適合的隊伍說明原因，不出現內部代號", blocked and all(x["fit"]["blocked"] and not any(b.startswith("G") for b in x["fit"]["blocked"]) for x in blocked), blocked[0]["fit"]["blocked"][0])
ok("隊伍牆不回傳分數", '"score"' not in json.dumps(wall))
only_fit = call("GET", "/cases/wall?fit=true", None, A, 200)[1]
ok("「適合我」只留通過的", {x["id"] for x in only_fit} == {x["id"] for x in fits})
mine = call("GET", "/conversations", None, A, 200)[1]
talks = [c for c in mine if c["kind"] == "TALK"]
ok("示範帳號有一筆等待回覆的邀請，洽談對話 2 則未讀", len(talks) == 1 and talks[0]["unread"] == 2
   and talks[0]["engagement"]["direction"] == "INVITE" and talks[0]["engagement"]["role"] == "RESPONDER" and talks[0]["engagement"]["status"] == "PENDING",
   f"對方：{talks[0]['peer']['name']}（{talks[0]['team']['title']}）")
seed_invite = talks[0]

step("0b", "示範資料：一支已經結束、等互評的隊伍（待改進事項 題 2）")
# Demo 互評不必快轉時鐘：示範帳號是這支隊伍的隊員，隊長已經先送出回饋，另一位隊友還沒送
resume_tags = lambda uid, tok: {t["code"]: t["count"] for t in call("GET", f"/users/{uid}/resume", None, tok, 200)[1]["tags"]}
my_cases = lambda: call("GET", "/cases?member=true", None, A, 200)[1]
done = [c for c in my_cases() if c["status"] == "CLOSED" and c["pendingReviews"]]
ok("示範帳號有一支已經結束的隊伍，兩位隊友都等她給回饋", len(done) == 1 and done[0]["pendingReviews"] == 2, done[0]["title"] if done else "")
RV = done[0]["id"]
grp = [c for c in mine if c["kind"] == "TEAM"]
ok("這支隊伍的群組是唯讀的，沒有未讀訊息", len(grp) == 1 and grp[0]["team"]["id"] == RV and grp[0]["readOnly"] and grp[0]["unread"] == 0)
note = notices(A, "REVIEW")
ok("有一則請她給隊友回饋的通知，連到互評頁", len(note) == 1 and note[0]["link"] == f"/cases/{RV}/review", note[0]["body"] if note else "")
ok("結束的隊伍不佔每週時數，也不擋她再參加同一場比賽", meA["committedHours"] == 0)
pend = call("GET", f"/cases/{RV}/reviews/pending", None, A, 200)[1]
sys_now = datetime.datetime.strptime(meta["now"][:19], "%Y-%m-%dT%H:%M:%S").replace(tzinfo=datetime.timezone.utc)
left = min((datetime.datetime.fromisoformat(i["dueAt"]) - sys_now).total_seconds() / 3600 for i in pend["items"])
ok("互評還在期限內（結束後 72 小時）", len(pend["items"]) == 2 and all(i["submittedAt"] is None and not i["missed"] for i in pend["items"]) and 60 < left <= 72, f"還有 {left:.0f} 小時")
cap = next(i for i in pend["items"] if i["isOwner"]); mate = next(i for i in pend["items"] if not i["isOwner"])
viewer = login(2)
ok("送出之前，別人看她的履歷還沒有合作標籤", resume_tags(meA["id"], viewer) == {})
call("POST", f"/cases/{RV}/reviews", [{"revieweeId": mate["revieweeId"], "tags": ["PROACTIVE", "PROBLEM_SOLVING"], "matchScore": 4}], A, 200)
ok("先評還沒送出回饋的那位隊友：對方還沒送，兩邊都不公開", resume_tags(meA["id"], viewer) == {} and resume_tags(mate["revieweeId"], viewer) == {})
call("POST", f"/cases/{RV}/reviews", [{"revieweeId": cap["revieweeId"], "tags": ["RELIABLE", "TEAMWORK"], "matchScore": 5, "comment": "分工排得很清楚。"}], A, 200)
got = resume_tags(meA["id"], viewer)
ok("隊長已經先送出：她一送出，這一對同時公開，履歷多出隊長給的三個標籤", got == {"HELPFUL": 1, "COMMUNICATIVE": 1, "RELIABLE": 1}, "、".join(f"{k}×{v}" for k, v in got.items()))
trust = {s["name"]: s["trust"] for s in call("GET", "/me", None, A, 200)[1]["skills"]}
before_trust = {s["name"]: s["trust"] for s in meA["skills"]}
ok("公開後，她在這支隊伍負責的技能多了已驗證的結案證據", trust["商業企劃"] == "VERIFIED" and trust["簡報設計"] == "VERIFIED" and before_trust["商業企劃"] != "VERIFIED",
   f"商業企劃：{before_trust['商業企劃']} → {trust['商業企劃']}")
ok("兩位都評完了，這支隊伍不再列為待處理", next(c for c in my_cases() if c["id"] == RV)["pendingReviews"] == 0)
got_back = call("GET", "/me/reviews", None, A, 200)[1]["cases"]
ok("隊長的留言只有她自己看得到", "簡報" in json.dumps(got_back, ensure_ascii=False) and "簡報把商業模式" not in json.dumps(call("GET", f"/users/{meA['id']}/resume", None, viewer, 200)[1], ensure_ascii=False))

step(1, "選比賽、開隊")
comps = call("GET", "/competitions?status=open", None, A, 200)[1]
comp = next(c for c in comps if "FITI" in c["name"])
ok("比賽清單有報名截止日與剩餘天數", comp["applyDeadline"] and comp["daysLeft"] > 10, f"{comp['name']}：剩 {comp['daysLeft']} 天，每隊 {comp['teamMin']}–{comp['teamMax']} 人")
s, out = call("POST", "/cases", {"title": "舊表單專題", "type": "PROJECT", "description": "", "teamSize": 3, "applyDeadline": comp["applyDeadline"],
                                 "startDate": comp["applyDeadline"], "endDate": comp["applyDeadline"],
                                 "roles": [{"roleName": "前端", "headcount": 2, "skills": [{"skillId": skills["簡報設計"], "minLevel": 1}]}]}, A)
ok("專題、短期支援、研究協作已停用", s == 400, out["message"])
team_in = {"competitionId": comp["id"], "title": "創業一號", "need": 3, "intro": "想做校園二手教科書平台，缺會做簡報和介面的隊友。",
           "skills": [{"skillId": skills["簡報設計"], "required": False, "minLevel": 1}, {"skillId": skills["UI/UX 設計"], "required": False, "minLevel": 1}]}
s, out = call("POST", "/cases", dict(team_in, title=""), A); ok("隊名必填", s == 400, out["message"])
s, out = call("POST", "/cases", dict(team_in, need=9), A); ok("還缺幾人不能超過比賽的每隊人數上限", s == 400, out["message"])
s, out = call("POST", "/cases", dict(team_in, skills=[]), A); ok("至少選 1 項想找的技能", s == 400, out["message"])
team = call("POST", "/cases", team_in, A, 200)[1]
T, ROLE = team["id"], team["roles"][0]["id"]
ok("開隊後直接是招募中，截止日由比賽帶入", team["status"] == "OPEN" and team["need"] == 3 and team["daysLeft"] == comp["daysLeft"] and team["competitionId"] == comp["id"])
s, out = call("POST", "/cases", dict(team_in, title="創業一號B"), A)
ok("同一場比賽不能再開第二隊", s == 409 and code(out) == "ALREADY_IN_COMPETITION", out["message"])
GA = call("GET", f"/cases/{T}/conversation", None, A, 200)[1]["conversationId"]
g = messages(A, GA)
ok("開隊的同一筆交易建立隊伍群組與第一則系統訊息", len(g) == 1 and g[0]["kind"] == "SYSTEM" and g[0]["senderId"] is None, g[0]["body"])
ok("自己開隊產生的系統訊息不算未讀", next(c for c in call("GET", "/conversations", None, A, 200)[1] if c["id"] == GA)["unread"] == 0)

step(2, "找隊：其他同學在隊伍牆看到這支隊伍")
people = {}
for n in range(10, 51):
    tok = login(n)
    card = next((x for x in call("GET", f"/cases/wall?competitionId={comp['id']}", None, tok, 200)[1] if x["id"] == T), None)
    if card and card["fit"] and card["fit"]["passed"]:
        people[n] = (tok, call("GET", "/me", None, tok, 200)[1])
    if len(people) == 7: break
ok("找到 7 位通過條件的同學當測試角色", len(people) == 7, "、".join(v[1]["name"] for v in people.values()))
(B, meB), (C, meC), (D, meD), (E, meE), (F, meF), (G, meG), (H, meH) = people.values()
# 加入或開隊會佔用每週時數（待改進事項 題 6-b）。這幾位測試角色後面會同時待在兩、三支隊伍，先把每週時數調到 20，
# 前面的流程才不會被時數上限打斷；時數上限本身在第 10b 步用剛好的數字另外測。
for tok in (B, C, D, E, F, G, H): call("PUT", "/me/profile", {"hoursPerWeek": 20}, tok, 200)
s, out = call("GET", f"/cases/{T}/conversation", None, B); ok("不是隊伍成員找不到隊伍群組", s == 404)

step("2b", "找同學與開放被邀請（FR-03、FR-08、FR-09）")
pp = call("GET", f"/people?caseId={T}&size=50", None, A, 200)[1]
blob = json.dumps(pp, ensure_ascii=False)
ok("找同學依我的隊伍排序；只回傳順序與獎牌，沒有分數", pp["basis"]["type"] == "TEAM" and pp["basis"]["roleId"] == ROLE and pp["pages"] == 1
   and not any(k in blob for k in ('"score"', '"breakdown"', '"stats"', '"studentNo"', '"email"')), f"{pp['total']} 位開放被邀請，其中 {pp['recommendedTotal']} 位現在可以邀請")
rec = [x for x in pp["items"] if x["recommended"]]
ok("推薦的排前面，前三名有獎牌", [x["recommended"] for x in pp["items"]] == sorted((x["recommended"] for x in pp["items"]), reverse=True)
   and len(rec) == pp["recommendedTotal"] >= 3 and [x["medal"] for x in rec] == [1, 2, 3] + [None] * (len(rec) - 3), "、".join(x["name"] for x in rec[:3]))
ok("不能邀請的人有白話的原因，沒有獎牌", all(x["blocked"] and x["medal"] is None and not any(b.startswith("G") for b in x["blocked"]) for x in pp["items"] if not x["recommended"]))
recs = call("GET", f"/roles/{ROLE}/recommendations", None, A, 200)[1]["recommended"]
ok("和隊伍頁的推薦名單是同一批人", {r["userId"] for r in recs} <= {x["userId"] for x in rec} and (len(recs) == 20 or len(recs) == len(rec)))
ok("找同學的卡片有技能階級、每週時數、系所遠近、合作標籤", all({"skills", "hoursPerWeek", "relation", "tags", "timeSlots", "reasons"} <= set(x) for x in pp["items"])
   and all(s["tier"] in ("初階", "中階", "進階") for x in pp["items"] for s in x["skills"]))
tx = next(x for x in reversed(rec) if x["userId"] not in {v[1]["id"] for v in people.values()})
X = login(tx["userId"])
px = call("GET", "/me", None, X, 200)[1]["profile"]
ok("個人檔案預設是開放被邀請", px["openToInvite"] is True)
ok("履歷上證照、作品、得獎的名稱預設公開；兩個通知開關預設開啟", px["showRecords"] is True and px["notifyTeam"] is True and px["notifyMessage"] is True)
call("PUT", "/me/profile", {"openToInvite": False}, X, 200)
pp2 = call("GET", f"/people?caseId={T}&size=50", None, A, 200)[1]
recs2 = call("GET", f"/roles/{ROLE}/recommendations", None, A, 200)[1]["recommended"]
ok("關掉「開放被邀請」之後，不出現在找同學與隊長的推薦名單", pp2["total"] == pp["total"] - 1 and all(x["userId"] != tx["userId"] for x in pp2["items"])
   and all(r["userId"] != tx["userId"] for r in recs2), tx["name"])
s, out = call("POST", f"/roles/{ROLE}/engagements", {"direction": "INVITE", "userId": tx["userId"]}, A)
ok("也不能被邀請", s == 422 and code(out) == "GATE_BLOCKED", f"{out['message']}：{out['reasons'][0]}")
res = call("GET", f"/users/{tx['userId']}/resume", None, A, 200)[1]
ok("履歷標示目前不接受邀請；沒有成績、分數、學號、Email", res["openToInvite"] is False and res["isMe"] is False
   and not any(k in json.dumps(res) for k in ('"score"', '"grades"', '"studentNo"', '"email"', '"matchScore"', '"stats"', '"proofUrl"')))
s, out = call("PUT", "/me/profile", {"timeSlots": ["7-1"]}, X); ok("可合作時段的格式不對不收", s == 400, out["message"])
s, out = call("PUT", "/me/profile", {"prefTeam": "ALWAYS"}, X); ok("合作偏好只收固定的選項", s == 400, out["message"])
me_x = call("PUT", "/me/profile", {"openToInvite": True, "intro": "想做資料分析的題目", "prefTeam": "TEAM", "timeSlots": ["5-0", "0-3", "0-3"], "hoursPerWeek": 9, "showRecords": True}, X, 200)[1]
ok("自我介紹、合作偏好、可合作時段、每週時數存得進去", me_x["profile"]["intro"] == "想做資料分析的題目" and me_x["profile"]["prefTeam"] == "TEAM"
   and me_x["profile"]["timeSlots"] == ["0-3", "5-0"] and me_x["availability"]["hoursPerWeek"] == 9)
res = call("GET", f"/users/{tx['userId']}/resume", None, A, 200)[1]
ok("別人的履歷看得到自我介紹與合作偏好", res["intro"] == "想做資料分析的題目" and res["prefTeam"] == "TEAM" and res["timeSlots"] == ["0-3", "5-0"] and res["openToInvite"] is True and res["showRecords"] is True)
call("PUT", "/me/profile", {"showRecords": False, "intro": "", "prefTeam": "", "timeSlots": [], "hoursPerWeek": tx["hoursPerWeek"]}, X, 200)
res, mine = call("GET", f"/users/{tx['userId']}/resume", None, A, 200)[1], call("GET", f"/users/{tx['userId']}/resume", None, X, 200)[1]
ok("本人關掉公開之後，別人看不到證照與得獎的名稱；清空的欄位回到未填", res["credentials"] == [] and res["awards"] == [] and res["showRecords"] is False and res["intro"] is None
   and res["prefTeam"] is None and res["timeSlots"] == [] and mine["isMe"] is True)
call("PUT", "/me/profile", {"showRecords": True}, X, 200)                      # 改回預設
ok("重新開放後回到名單", any(x["userId"] == tx["userId"] for x in call("GET", f"/people?caseId={T}&size=50", None, A, 200)[1]["items"]))
# 舊的個人資料 API（iOS 2.0 在用）：找一位有得獎、也有舊制互評的示範學生，從別人與本人兩邊各看一次
old = None
for n in range(2, 51):
    tok = login(n); mine = call("GET", "/me", None, tok, 200)[1]
    if mine["awards"] and mine["stats"]["avgMatch"] is not None: old = (tok, mine); break
ok("示範資料裡有同時有得獎與互評的學生", old is not None)
OT, om = old
theirs, own = call("GET", f"/users/{om['id']}", None, A, 200)[1], call("GET", f"/users/{om['id']}", None, OT, 200)[1]
ok("舊的個人資料 API：別人拿不到評價平均、相符度、互評分數；可信度係數固定回 1.0", theirs["stats"]["avgRating"] is None and theirs["stats"]["avgMatch"] is None
   and theirs["stats"]["peerScore"] is None and theirs["stats"]["credibility"] == 1.0 and theirs["stats"]["awardScore"] == 0, f"{om['name']}：本人的可信度係數 {own['stats']['credibility']}")
ok("預設公開：舊 API 列出別人的得獎名稱，但沒有分數與證明連結；欄位都還在（iOS 2.0 的模型需要）", len(theirs["awards"]) == len(om["awards"])
   and all(a["score"] == 0 and a["proofUrl"] is None and a["competition"] for a in theirs["awards"])
   and set(theirs["stats"]) >= {"avgRating", "avgMatch", "reviewCount", "awardScore", "responseRate", "responded", "missed", "credibility", "closedCases", "activeCases"}, theirs["awards"][0]["competition"])
ok("本人用同一支 API 看得到自己的數字與得獎", own["stats"]["avgMatch"] == om["stats"]["avgMatch"] and own["stats"]["credibility"] == om["stats"]["credibility"]
   and len(own["awards"]) == len(om["awards"]) and own["awards"][0]["score"] > 0)
call("PUT", "/me/profile", {"showRecords": False}, OT, 200)
theirs = call("GET", f"/users/{om['id']}", None, A, 200)[1]
ok("本人關掉公開之後，舊 API 不列別人的得獎；評價數字照樣拿不到", theirs["awards"] == [] and theirs["stats"]["avgMatch"] is None)
call("PUT", "/me/profile", {"showRecords": True}, OT, 200)                     # 改回預設
# 給學生看的說法（規格書第 11、12 節）：比賽頁的提醒不帶條件代碼；AI 助理的回覆、每一步的摘要與卡片沒有分數，也沒有系統內部用語
warn = None
for n in range(2, 21):
    tok = login(n)
    for c in call("GET", "/competitions?status=open", None, tok, 200)[1]:
        d = call("GET", f"/competitions/{c['id']}", None, tok, 200)[1]
        if d.get("eligible") is False: warn = d; break
    if warn: break
ok("比賽頁的提醒是白話：沒有條件代碼，也沒有系統內部的名詞", warn is not None and warn["blockedBy"] and not any(re.search(r"^[A-Z]\d：|Skill Profile|閘門", b) for b in warn["blockedBy"])
   and not any("可信度" in r for r in warn["reasons"]), f"{warn['shortName']}：{warn['blockedBy'][0]}" if warn else "示範資料裡沒有不能報名的比賽")
r = call("POST", "/assistant/messages", {"sessionId": None, "text": "我想參加比賽，幫我規劃"}, A, 200)[1]
for _ in range(300):
    time.sleep(0.2)
    ai = call("GET", f"/assistant/messages/{r['assistantMessageId']}", None, A, 200)[1]
    if ai["status"] != "RUNNING": break
def score_keys(v, path=""):
    """卡片裡的分數欄位：breakdown、trace 一律不該有；其餘名稱要值是數字才算（隊友卡片的 coverage 是「哪些技能有人會」的清單，不是分數）"""
    num = lambda y: isinstance(y, (int, float)) and not isinstance(y, bool)
    if isinstance(v, dict): return [f"{path}.{k}" for k, y in v.items() if k in ("breakdown", "trace") or (k in ("fit", "score", "coverage", "depth", "confidence", "activeCases", "platformTeams") and num(y))] \
        + [x for k, y in v.items() for x in score_keys(y, f"{path}.{k}")]
    if isinstance(v, list): return [x for i, y in enumerate(v) for x in score_keys(y, f"{path}[{i}]")]
    return []
ok("AI 助理一句話做完五步；卡片沒有分數、分項與計算過程", ai["status"] == "DONE" and [c["type"] for c in ai["cards"]] == ["profile", "competitions", "teammates", "teachers", "action"]
   and not score_keys(ai["cards"]) and ai["cards"][1]["recommended"][0]["rated"] is True, "、".join(score_keys(ai["cards"])[:4]) or "、".join(x["summary"].split("（")[0] for x in ai["steps"][:3]))
said = "\n".join([ai["content"], ai.get("notice") or ""] + [x["summary"] for x in ai["steps"]])
bad = re.search(r"\d\.\d|契合度|媒合分數|(?<![A-Za-z])Agent(?![A-Za-z])|Skill Profile|閘門|權重|規則模式|API", said)
ok("AI 助理的回覆與每一步的摘要用白話：沒有小數，也沒有系統內部用語", not bad and "【推薦的比賽】" in ai["content"] and len(ai["steps"]) == 5, bad.group() if bad else ai["steps"][1]["summary"])
ok("開隊只是草稿：要本人按確認才會做", ai["cards"][4]["status"] == "PENDING" and "按「確認」" in ai["content"])
s, out = call("GET", f"/people?caseId={T}", None, X); ok("不是隊長不能用別人的隊伍排序", s == 403, out["message"])
s, out = call("GET", "/people", None, admin); ok("管理員帳號不能用找同學", s == 403, out["message"])
nt = call("GET", "/people?size=50", None, X, 200)[1]
order = {"CROSS_COLLEGE": 0, "CROSS_DEPT": 1, "SAME_DEPT": 2}
ok("沒有隊伍時依系所遠近排序（跨學院在前），沒有獎牌", nt["basis"]["type"] == "DEPARTMENT" and all(x["medal"] is None and not x["recommended"] for x in nt["items"])
   and [order[x["relation"]] for x in nt["items"]] == sorted(order[x["relation"]] for x in nt["items"]) and all(x["userId"] != tx["userId"] for x in nt["items"]))
sk = skills["簡報設計"]
by_skill = call("GET", f"/people?skillId={sk}&size=50", None, X, 200)[1]
ok("以技能找同學：只列具備這項技能的人，階級高的在前", 0 < by_skill["filtered"] < nt["filtered"] and all(x["skills"][0]["skillId"] == sk for x in by_skill["items"])
   and [x["skills"][0]["tier"] for x in by_skill["items"]] == sorted((x["skills"][0]["tier"] for x in by_skill["items"]), key=["進階", "中階", "初階"].index), f"{by_skill['filtered']} 位會簡報設計")
by_q = call("GET", "/people?size=50&q=" + urllib.parse.quote(tx["department"]), None, A, 200)[1]
ok("可以用系所名稱搜尋", 0 < by_q["filtered"] <= nt["total"] and all(tx["department"] in x["department"] for x in by_q["items"]), f"{tx['department']} {by_q['filtered']} 位")

step(3, "申請、洽談、WebSocket 推送")
bad = WS(ROOT); bad.send({"type": "auth", "token": "not-a-token"})
_, f = bad.wait(lambda f: f.get("type") == "error"); time.sleep(0.5)
ok("WebSocket：憑證無效回錯誤並關閉連線", f and f["code"] == "UNAUTHORIZED" and bad.closed == 4401, f"關閉代碼 {bad.closed}")
silent = WS(ROOT); silent.send({"type": "ping"}); t0 = time.time()
ok("WebSocket：沒驗證前不回應 ping", silent.take(1.0) == [])
wsA, wsB = ws_login(A), ws_login(B)
wsA.send({"type": "ping"}); _, f = wsA.wait(lambda f: f.get("type") == "pong"); ok("WebSocket：驗證後 ping 會回 pong", f is not None)
note = "我做過兩次提案簡報，也會用 Figma，可以幫忙。"
t_post = time.time()
eng = call("POST", f"/roles/{ROLE}/engagements", {"direction": "APPLY", "message": note}, B, 200)[1]
got = wsA.take(2.0); types = [f["type"] for _, f in got]
ok("隊長即時收到：通知、兩則新訊息、申請狀態", types.count("message.new") == 2 and "notification.new" in types and "engagement.updated" in types, " → ".join(types))
first_text = next(f for _, f in got if f["type"] == "message.new" and f["message"]["kind"] == "TEXT")
ok("申請時附的那句話成為洽談對話的第一則訊息", first_text["message"]["body"] == note and first_text["message"]["senderName"] == meB["name"])
TALK = first_text["conversationId"]
ca, cb = conv_of(A, eng["id"]), conv_of(B, eng["id"])
ok("隊長看到 2 則未讀、可以回覆；申請人 0 則未讀、可以取消", ca["unread"] == 2 and ca["engagement"]["role"] == "RESPONDER" and cb["unread"] == 0 and cb["engagement"]["role"] == "INITIATOR"
   and ca["peer"]["name"] == meB["name"] and cb["peer"]["name"] == meA["name"])
for who, tok in (("其他同學", C), ("管理員", admin)):
    s1, _ = call("GET", f"/conversations/{TALK}/messages", None, tok); s2, _ = call("POST", f"/conversations/{TALK}/messages", {"body": "偷看"}, tok)
    ok(f"{who}讀不到也寫不進別人的洽談對話", s1 == 404 and s2 == 404)
t_send = time.time()
m1 = call("POST", f"/conversations/{TALK}/messages", {"body": "可以，你週末有空討論嗎？", "clientId": "e2e-1"}, A, 200)[1]
at, f = wsB.wait(lambda f: f.get("type") == "message.new" and f["message"]["id"] == m1["id"])
ok("對方 2 秒內收到新訊息", f is not None and at - t_send < 2.0, f"{(at - t_send) * 1000:.0f} 毫秒")
m1b = call("POST", f"/conversations/{TALK}/messages", {"body": "可以，你週末有空討論嗎？", "clientId": "e2e-1"}, A, 200)[1]
ok("同一則訊息重送不會變成兩則", m1b["id"] == m1["id"] and sum(1 for m in messages(A, TALK) if m["clientId"] == "e2e-1") == 1)
ok("申請人看到 1 則未讀", conv_of(B, eng["id"])["unread"] == 1)
r = call("POST", f"/conversations/{TALK}/read", {"messageId": m1["id"]}, B, 200)[1]
ok("標成已讀後未讀歸零", r["unreadTotal"] == 0 and conv_of(B, eng["id"])["unread"] == 0)
s, out = call("POST", f"/conversations/{TALK}/messages", {"body": "   "}, A); ok("空白訊息不收", s == 400, out["message"])
s, out = call("POST", f"/conversations/{TALK}/messages", {"body": "長" * 2001}, A); ok("超過 2,000 字不收", s == 400, out["message"])
wsB.close(); time.sleep(0.3)
sent = [call("POST", f"/conversations/{TALK}/messages", {"body": f"斷線期間的第 {i} 則"}, A, 200)[1]["id"] for i in (1, 2, 3)]
missed = messages(B, TALK, f"?after={m1['id']}")
ok("斷線重連後用最後一則的編號補漏，不漏不重複", [m["id"] for m in missed] == sent)
older = messages(B, TALK, f"?before={sent[0]}&limit=2")
ok("往上翻舊訊息：依編號由小到大", len(older) == 2 and older[-1]["id"] == m1["id"] and older[0]["id"] < older[1]["id"])
call("PUT", "/admin/params", {"params": {"message_rate_per_minute": 3}}, admin, 200)
s, out = call("POST", f"/conversations/{TALK}/messages", {"body": "太快了"}, A)
ok("超過每分鐘則數上限回 429", s == 429 and code(out) == "RATE_LIMITED", out["message"])
call("PUT", "/admin/params", {"params": {"message_rate_per_minute": 30}}, admin, 200)

step(4, "接受申請、隊伍群組")
call("POST", f"/conversations/{GA}/messages", {"body": "先記一下：這一隊缺會做簡報的人。"}, A, 200)
s, out = call("POST", f"/engagements/{eng['id']}/accept", {}, B); ok("申請只能由隊長接受", s == 403, out["message"])
wsA.take(0.3)
team = call("POST", f"/engagements/{eng['id']}/accept", {}, A, 200)[1]
ok("接受後成為隊友，名額減一", len(team["members"]) == 2 and team["need"] == 2 and team["status"] == "OPEN")
types = [f["type"] for _, f in wsA.take(1.5)]
ok("隊伍成員即時收到申請與隊伍的狀態更新", "engagement.updated" in types and "team.updated" in types, " → ".join(types))
GB = call("GET", f"/cases/{T}/conversation", None, B, 200)[1]["conversationId"]
gb, ga = messages(B, GB), messages(A, GA)
ok("新成員只看得到加入之後的訊息", GB == GA and len(ga) == 3 and len(gb) == 1 and meB["name"] in gb[0]["body"], f"隊長 {len(ga)} 則、新成員 {len(gb)} 則：{gb[0]['body']}")
ok("洽談對話留著、沒有變唯讀，多一則系統訊息", conv_of(A, eng["id"])["readOnly"] is False and messages(A, TALK)[-1]["kind"] == "SYSTEM")
s, out = call("POST", f"/roles/{ROLE}/engagements", {"direction": "APPLY"}, B)
ok("已經是隊友不能再申請，原因用白話", s == 422 and not any(x.startswith("G") for x in out["reasons"]), "；".join(out["reasons"]))

step(5, "邀請、婉拒、取消、可邀請名額")
s, out = call("POST", f"/roles/{ROLE}/engagements", {"direction": "INVITE", "userId": meC["id"]}, B); ok("只有隊長可以邀請", s == 403, out["message"])
inv = call("POST", f"/roles/{ROLE}/engagements", {"direction": "INVITE", "userId": meC["id"], "message": "想邀請你一起做提案。"}, A, 200)[1]
cc = conv_of(C, inv["id"])
ok("被邀請的人看到洽談對話與邀請時附的話", cc["unread"] == 2 and cc["engagement"]["role"] == "RESPONDER" and messages(C, cc["id"])[-1]["body"] == "想邀請你一起做提案。")
ok("被邀請的人收到站內通知，連到洽談對話", any(n["link"] == f"/messages?e={inv['id']}" for n in notices(C, "INVITE")))
call("POST", f"/engagements/{inv['id']}/decline", {}, C, 200)
cc = conv_of(C, inv["id"])
s, out = call("POST", f"/conversations/{cc['id']}/messages", {"body": "還是可以聊嗎"}, C)
ok("婉拒後洽談對話改唯讀", cc["readOnly"] and cc["engagement"]["status"] == "DECLINED" and s == 409 and code(out) == "READ_ONLY", out["message"])
inv2 = call("POST", f"/roles/{ROLE}/engagements", {"direction": "INVITE", "userId": meD["id"]}, A, 200)[1]
s, out = call("POST", f"/engagements/{inv2['id']}/withdraw", {}, D); ok("只有送出的人可以取消", s == 403, out["message"])
call("POST", f"/engagements/{inv2['id']}/withdraw", {}, A, 200)
ok("取消後對話唯讀，對方收到通知", conv_of(D, inv2["id"])["readOnly"] and len(notices(D, "WITHDRAWN")) == 1)
inv3 = call("POST", f"/roles/{ROLE}/engagements", {"direction": "INVITE", "userId": meD["id"]}, A, 200)[1]
team = call("POST", f"/engagements/{inv3['id']}/accept", {}, D, 200)[1]
ok("被邀請的人接受後加入隊伍", len(team["members"]) == 3 and team["need"] == 1)
joined = notices(B, "MEMBER_JOINED")
ok("隊伍動態：原本的隊友收到「有新隊友加入」，隊長與加入的人沒有這一則", len(joined) == 1 and joined[0]["body"] == f"{meD['name']} 加入了「創業一號」" and joined[0]["link"] == f"/cases/{T}"
   and notices(A, "MEMBER_JOINED") == [] and notices(D, "MEMBER_JOINED") == [], joined[0]["body"] if joined else "")
inv4 = call("POST", f"/roles/{ROLE}/engagements", {"direction": "INVITE", "userId": meE["id"]}, A, 200)[1]
# 一隊可以多邀（待改進事項 題 6-d）：等待回覆的邀請上限＝缺額的 3 倍、最多 10 位，兩個數字管理員可調。這時還缺 1 人，上限 3 位
role_now = call("GET", f"/cases/{T}", None, A, 200)[1]["roles"][0]
ok("缺 1 人時，等待回覆的邀請上限是 3 位，已經邀了 1 位、還能再邀 2 位", role_now["inviteLimit"] == 3 and role_now["invitable"] == 2, f"上限 {role_now['inviteLimit']} 位，還能邀 {role_now['invitable']} 位")
call("PUT", "/admin/params", {"params": {"invite_factor": 1}}, admin, 200)
s, out = call("POST", f"/roles/{ROLE}/engagements", {"direction": "INVITE", "userId": meF["id"]}, A)
ok("管理員把倍數調成 1：等待回覆的邀請到上限就不能再邀，訊息講出目前幾位、上限幾位", s == 409 and code(out) == "INVITE_LIMIT" and "上限 1 位" in out["message"], out["message"])
call("PUT", "/admin/params", {"params": {"invite_factor": 3}}, admin, 200)
app_f = call("POST", f"/roles/{ROLE}/engagements", {"direction": "APPLY", "message": "我也想加入。"}, F, 200)[1]

step(6, "同一場比賽一人一隊")
s, out = call("POST", "/cases", dict(team_in, title="B 的隊"), B); ok("已經在一隊的人不能在同一場比賽再開隊", s == 409 and code(out) == "ALREADY_IN_COMPETITION", out["message"])
team2 = call("POST", "/cases", dict(team_in, title="創業二號", need=2), C, 200)[1]
T2, ROLE2 = team2["id"], team2["roles"][0]["id"]
s, out = call("POST", f"/roles/{ROLE2}/engagements", {"direction": "APPLY"}, B)
ok("已經在一隊的人不能申請同一場比賽的另一隊", s == 422 and "只能參加一隊" in "".join(out["reasons"]), out["message"])
s, out = call("POST", f"/roles/{ROLE2}/engagements", {"direction": "INVITE", "userId": meD["id"]}, C)
ok("也不能被同一場比賽的另一隊邀請", s == 422, out["message"])

step(7, "提前成隊")
s, out = call("POST", f"/cases/{T}/form", {}, B); ok("只有隊長可以確認成隊", s == 403, out["message"])
team = call("POST", f"/cases/{T}/form", {}, A, 200)[1]
ce, cf = conv_of(E, inv4["id"]), conv_of(F, app_f["id"])
ok("提前成隊：狀態改成已成隊，還在等回覆的邀請與申請一併結束、對話唯讀", team["status"] == "FORMED" and ce["readOnly"] and cf["readOnly"]
   and ce["engagement"]["status"] == "TEAM_CLOSED" and cf["engagement"]["status"] == "TEAM_CLOSED", messages(F, cf["id"])[-1]["body"])
ok("隊伍群組有成隊的系統訊息，提醒下一步是報名", "報名" in messages(B, GB)[-1]["body"], messages(B, GB)[-1]["body"])
s, out = call("POST", f"/roles/{ROLE}/engagements", {"direction": "APPLY"}, G); ok("成隊後不再收申請", s == 409, out["message"])
ok("成隊後不再出現在隊伍牆", all(x["id"] != T for x in call("GET", "/cases/wall", None, G, 200)[1]))
ok("我的隊伍仍然列得出來", any(x["id"] == T for x in call("GET", "/cases/wall?mine=true", None, B, 200)[1]))

step(8, "退出與請離")
s, out = call("POST", f"/cases/{T}/leave", {}, A); ok("隊長不能退出，只能解散", s == 409 and code(out) == "OWNER_CANNOT_LEAVE", out["message"])
s, out = call("POST", f"/cases/{T}/leave", {}, G); ok("不是隊友不能退出", s == 404, out["message"])
call("POST", f"/cases/{T}/leave", {}, D, 200)
team = call("GET", f"/cases/{T}", None, A, 200)[1]
ok("隊友退出：名額釋出，隊伍回到招募中", team["status"] == "OPEN" and len(team["members"]) == 2 and team["need"] == 2, messages(A, GA)[-1]["body"])
s, _ = call("GET", f"/cases/{T}/conversation", None, D); s2, _ = call("GET", f"/conversations/{GA}/messages", None, D)
ok("退出的人看不到隊伍群組", s == 404 and s2 == 404 and all(c["id"] != GA for c in call("GET", "/conversations", None, D, 200)[1]))
ok("隊長與其他隊友收到有人退出的通知，退出的人沒有", len(notices(A, "MEMBER_LEFT")) == 1 and len(notices(B, "MEMBER_LEFT")) == 1 and notices(D, "MEMBER_LEFT") == [],
   notices(B, "MEMBER_LEFT")[0]["body"])
app_d = call("POST", f"/roles/{ROLE2}/engagements", {"direction": "APPLY"}, D, 200)[1]
ok("退出之後可以申請同一場比賽的另一隊", app_d["status"] == "PENDING")
app_f2 = call("POST", f"/roles/{ROLE}/engagements", {"direction": "APPLY"}, F, 200)[1]
call("POST", f"/engagements/{app_f2['id']}/accept", {}, A, 200)
s, out = call("DELETE", f"/cases/{T}/members/{meF['id']}", None, B); ok("只有隊長可以調整名單", s == 403, out["message"])
s, out = call("DELETE", f"/cases/{T}/members/{meA['id']}", None, A); ok("隊長不能把自己移出", s == 400, out["message"])
team = call("DELETE", f"/cases/{T}/members/{meF['id']}", None, A, 200)[1]
s, _ = call("GET", f"/conversations/{GA}/messages", None, F)
ok("請離：對方離開隊伍與群組，並收到通知", len(team["members"]) == 2 and s == 404 and len(notices(F, "MEMBER_REMOVED")) == 1, messages(A, GA)[-1]["body"])
ok("請離：其他隊友收到「有隊友離開隊伍」，隊長自己沒有", [n["title"] for n in notices(B, "MEMBER_LEFT")] == ["有隊友離開隊伍", "有隊友退出"] and len(notices(A, "MEMBER_LEFT")) == 1,
   notices(B, "MEMBER_LEFT")[0]["body"])

step(9, "報名追蹤")
solo = call("POST", "/cases", {"competitionId": next(c for c in comps if (c.get("teamMin") or 0) >= 3 and c["daysLeft"] > comp["daysLeft"])["id"], "title": "一人小隊", "need": 2,
                               "skills": [{"skillId": skills["簡報設計"], "required": False}], "intro": ""}, G, 200)[1]
T3 = solo["id"]
s, out = call("POST", f"/cases/{T3}/form", {}, G); ok("人數不到比賽的每隊下限不能成隊", s == 409 and code(out) == "TEAM_TOO_SMALL", out["message"])
s, out = call("POST", f"/cases/{T3}/registration", {}, G); ok("人數不到下限也不能標記已報名", s == 409 and code(out) == "TEAM_TOO_SMALL")
s, out = call("POST", f"/cases/{T}/registration", {}, B); ok("只有隊長可以標記已報名", s == 403, out["message"])
# 題 4：指導老師那一列由隊長自己勾「已找到」；只記有沒有找到，不記是哪位老師；標記報名後鎖定，沒勾也能報名
s, out = call("PUT", f"/cases/{T}/advisor", {"found": True}, B); ok("只有隊長可以勾「已找到指導老師」", s == 403, out["message"])
team = call("PUT", f"/cases/{T}/advisor", {"found": True}, A, 200)[1]
ok("隊長勾了之後記下時間，隊伍群組留一則說明", team["advisorFoundAt"] and team["competitionAdvisorRequired"] is True and "已找到指導老師" in messages(A, GA)[-1]["body"], messages(A, GA)[-1]["body"])
team = call("PUT", f"/cases/{T}/advisor", {"found": False}, A, 200)[1]
ok("可以取消勾選", team["advisorFoundAt"] is None and "取消" in messages(A, GA)[-1]["body"], messages(A, GA)[-1]["body"])
app_h = call("POST", f"/roles/{ROLE}/engagements", {"direction": "APPLY"}, H, 200)[1]
team = call("POST", f"/cases/{T}/registration", {}, A, 200)[1]
ok("標記已報名：名單鎖定，還在等回覆的申請一併結束", team["status"] == "IN_PROGRESS" and team["rosterLocked"] and team["registeredAt"] and conv_of(H, app_h["id"])["engagement"]["status"] == "TEAM_CLOSED",
   messages(A, GA)[-1]["body"])
ok("隊友收到已報名的通知", len(notices(B, "REGISTERED")) == 1)
ok("沒有勾指導老師也可以標記已報名", team["advisorFoundAt"] is None and team["registeredAt"])
s, out = call("PUT", f"/cases/{T}/advisor", {"found": True}, A)
ok("標記已報名後，指導老師這一列鎖定", s == 409 and code(out) == "ROSTER_LOCKED", out["message"])
s1, o1 = call("POST", f"/cases/{T}/leave", {}, B); s2, o2 = call("DELETE", f"/cases/{T}/members/{meB['id']}", None, A); s3, o3 = call("POST", f"/cases/{T}/cancel", {}, A)
ok("名單鎖定後不能退出、請離、解散", s1 == 409 and code(o1) == "ROSTER_LOCKED" and s2 == 409 and s3 == 409, o1["message"])
team = call("DELETE", f"/cases/{T}/registration", None, A, 200)[1]
ok("按錯可以取消標記，名單解鎖", team["status"] == "FORMED" and not team["rosterLocked"] and team["registeredAt"] is None)
call("PUT", f"/cases/{T}/advisor", {"found": True}, A, 200)
team = call("POST", f"/cases/{T}/registration", {}, A, 200)[1]
ok("再標記一次；先前勾的「已找到指導老師」留著", team["status"] == "IN_PROGRESS" and team["rosterLocked"] and team["advisorFoundAt"])

step(10, "兩個請求同時進來")
def together(*jobs):
    """同時送出，回傳每一個的 (狀態碼, 內容)"""
    out, gate = [None] * len(jobs), threading.Barrier(len(jobs))
    def run(i, job): gate.wait(); out[i] = job()
    ts = [threading.Thread(target=run, args=(i, j)) for i, j in enumerate(jobs)]
    [t.start() for t in ts]; [t.join() for t in ts]
    return out
one_skill = [{"skillId": skills["簡報設計"], "required": False}]
c1 = next(c for c in comps if "Coding101" in c["name"]); c2 = next(c for c in comps if "金矽" in c["name"])
last = call("POST", "/cases", {"competitionId": c1["id"], "title": "最後一席", "need": 1, "skills": one_skill, "intro": ""}, E, 200)[1]
e1 = call("POST", f"/roles/{last['roles'][0]['id']}/engagements", {"direction": "APPLY"}, G, 200)[1]
e2 = call("POST", f"/roles/{last['roles'][0]['id']}/engagements", {"direction": "APPLY"}, H, 200)[1]
res = together(lambda: call("POST", f"/engagements/{e1['id']}/accept", {}, E), lambda: call("POST", f"/engagements/{e2['id']}/accept", {}, E))
after = call("GET", f"/cases/{last['id']}", None, E, 200)[1]
ok("最後一個名額同時接受兩個人：只有一個成立，不會超收", sorted(r[0] for r in res) == [200, 409] and len(after["members"]) == 2 and after["status"] == "FORMED",
   next(r[1]["message"] for r in res if r[0] == 409))
ta = call("POST", "/cases", {"competitionId": c2["id"], "title": "金矽甲隊", "need": 2, "skills": one_skill, "intro": ""}, F, 200)[1]
tb = call("POST", "/cases", {"competitionId": c2["id"], "title": "金矽乙隊", "need": 2, "skills": one_skill, "intro": ""}, D, 200)[1]
i1 = call("POST", f"/roles/{ta['roles'][0]['id']}/engagements", {"direction": "INVITE", "userId": meB["id"]}, F, 200)[1]
i2 = call("POST", f"/roles/{tb['roles'][0]['id']}/engagements", {"direction": "INVITE", "userId": meB["id"]}, D, 200)[1]
res = together(lambda: call("POST", f"/engagements/{i1['id']}/accept", {}, B), lambda: call("POST", f"/engagements/{i2['id']}/accept", {}, B))
joined = [t for t in (ta, tb) if any(m["userId"] == meB["id"] for m in call("GET", f"/cases/{t['id']}", None, B, 200)[1]["members"])]
ok("同一個人同時接受同一場比賽的兩個邀請：只會加入一隊", sorted(r[0] for r in res) == [200, 409] and len(joined) == 1,
   next(r[1]["message"] for r in res if r[0] == 409))
wsA.take(0.5); before = {m["id"] for m in messages(A, GA, "?limit=200")}
res = together(*[(lambda i=i, tok=tok: call("POST", f"/conversations/{GA}/messages", {"body": f"同時送出的第 {i} 則", "clientId": f"burst-{i}"}, tok)) for i, tok in enumerate([A, B] * 8)])
new_ids = sorted(r[1]["id"] for r in res)
pushed = [f["message"]["id"] for _, f in wsA.take(2.0) if f["type"] == "message.new" and f["conversationId"] == GA]
listed = [m["id"] for m in messages(A, GA, "?limit=200") if m["id"] not in before]
ok("16 則訊息同時送出：全部存下來、依編號排序、全部推送到，沒有漏也沒有重複", all(r[0] == 200 for r in res) and listed == new_ids and sorted(pushed) == new_ids and len(set(new_ids)) == 16,
   f"推送順序與編號順序{'一致' if pushed == new_ids else '不完全一致（用戶端依編號排序）'}")

step("10b", "人數確認、調整招募、每週時數、自動結束（待改進事項 題 5、6）")
# 這一步用另外 8 位沒有參加任何隊伍的同學，自己開隊、自己收尾，不動到前面的測試角色
used = {m["id"] for m in (meA, meB, meC, meD, meE, meF, meG, meH)}
fresh = []
for n in range(2, 51):
    tok = login(n); m = call("GET", "/me", None, tok, 200)[1]
    if m["id"] in used or m["committedHours"] or not m["profile"]["openToInvite"] or m["availability"]["availableTo"] < "2027-01-01": continue
    call("PUT", "/me/profile", {"hoursPerWeek": 8}, tok, 200)
    fresh.append((tok, m))
    if len(fresh) == 8: break
ok("找到 8 位沒有參加任何隊伍的同學，每週時數都設成 8 小時", len(fresh) == 8, "、".join(m["name"] for _, m in fresh))
(P, meP), (R, meR), (Q, meQ), (W, meW), (S, meS), (U, meU), (V1, meV1), (V2, meV2) = fresh
hours_of = lambda tok: (lambda m: (m["availability"]["hoursPerWeek"], m["committedHours"]))(call("GET", "/me", None, tok, 200)[1])
resp_of = lambda tok: (lambda st: (st["responded"], st["missed"]))(call("GET", "/me", None, tok, 200)[1]["stats"])
eng_of = lambda tok, e: conv_of(tok, e["id"])["engagement"]["status"]
last_of = lambda tok, e: messages(tok, conv_of(tok, e["id"])["id"])[-1]["body"]
apply_to = lambda team, tok, expect=200: call("POST", f"/roles/{team['roles'][0]['id']}/engagements", {"direction": "APPLY"}, tok, expect)[1]
invite_to = lambda team, cap, who, expect=200: call("POST", f"/roles/{team['roles'][0]['id']}/engagements", {"direction": "INVITE", "userId": who["id"]}, cap, expect)[1]
accept = lambda e, tok, expect=200: call("POST", f"/engagements/{e['id']}/accept", {}, tok, expect)[1]
c_nodata = next(c for c in comps if c["teamMin"] is None and c["teamMax"] is None)       # 比賽資料沒有每隊人數
c_e = next(c for c in comps if c["teamMin"] == 3)                                         # 每隊至少 3 人
c_kw = next(c for c in comps if "瓩" in c["name"]); c_film = next(c for c in comps if "短片" in c["name"])
base = {"title": "X 隊", "need": 2, "skills": one_skill, "intro": ""}

# 題 5：人數規定以官方公告為準，隊長按過「人數確認」才能開隊
s, out = call("POST", "/cases", dict(base, competitionId=c_e["id"], sizeConfirmed=False), P)
ok("沒有按「人數確認」不能開隊", s == 400 and "人數確認" in out["message"], out["message"])
s, out = call("POST", "/cases", dict(base, competitionId=c_e["id"], need=1), P)
ok("還缺幾人有下限：每隊至少 3 人的比賽，含隊長至少還要找 2 人", s == 400 and "2 到 5" in out["message"], out["message"])
s, out = call("POST", "/cases", dict(base, competitionId=c_e["id"], hoursPerWeek=41), P); ok("每週需要的時數要在 1–40", s == 400, out["message"])
# 題 5-a：比賽資料沒有每隊人數，隊長依公告自己填再確認，系統通知管理員
s, out = call("POST", "/cases", dict(base, competitionId=c_nodata["id"]), P)
ok("比賽資料沒有每隊人數：要先依公告填上下限", s == 400 and "還沒有資料" in out["message"], out["message"])
before_admin = len(notices(admin, "COMP_SIZE"))
X = call("POST", "/cases", dict(base, competitionId=c_nodata["id"], need=4, sizeMin=2, sizeMax=5, hoursPerWeek=4), P, 200)[1]
ok("隊長填每隊 2–5 人並確認後開隊：隊伍記下人數規定、確認時間、每週時數", X["sizeMin"] == 2 and X["sizeMax"] == 5 and X["sizeByCaptain"] and X["sizeConfirmedAt"]
   and X["hoursPerWeek"] == 4 and X["need"] == 4)
size_note = notices(admin, "COMP_SIZE")
ok("人數是隊長自己填的：通知管理員核對比賽資料", len(size_note) == before_admin + 1 and "2–5 人" in size_note[0]["body"], size_note[0]["body"] if size_note else "")
ok("開隊就佔用隊長的每週時數", hours_of(P) == (8, 4), "每週 %d 小時，已佔用 %d 小時" % hours_of(P))
s, out = call("POST", f"/cases/{X['id']}/size-confirm", {"sizeMin": 2, "sizeMax": 4}, Q); ok("只有隊長可以確認人數", s == 403, out["message"])
GX = call("GET", f"/cases/{X['id']}/conversation", None, P, 200)[1]["conversationId"]
X = call("POST", f"/cases/{X['id']}/size-confirm", {"sizeMin": 2, "sizeMax": 4}, P, 200)[1]
ok("公告有變，隊長更正成每隊 2–4 人：超出上限的缺額跟著收掉，隊伍群組留一則說明", X["sizeMax"] == 4 and X["need"] == 3 and "每隊人數：2–4 人" in messages(P, GX)[-1]["body"],
   messages(P, GX)[-1]["body"])
seeded = next(x for x in call("GET", "/cases/wall", None, P, 200)[1] if call("GET", f"/cases/{x['id']}", None, P, 200)[1]["sizeConfirmedAt"] is None)
cap = login(seeded["owner"]["id"])
s, out = call("POST", f"/cases/{seeded['id']}/registration", {}, cap)
ok("沒有確認過人數的隊伍不能標記已報名", s == 409 and code(out) == "SIZE_UNCONFIRMED", f"{seeded['title']}：{out['message']}")
s, out = call("POST", f"/cases/{seeded['id']}/size-confirm", {}, cap)
ok("比賽資料只有上限、沒有下限：確認時要把上下限填齊", s == 400 and "上下限" in out["message"], out["message"])
sd = call("POST", f"/cases/{seeded['id']}/size-confirm", {"sizeMin": 2, "sizeMax": call("GET", f"/cases/{seeded['id']}", None, cap, 200)[1]["sizeMax"] or 4}, cap, 200)[1]
ok("事後補確認：隊伍頁可以補按人數確認", sd["sizeConfirmedAt"] and sd["sizeMin"] == 2 and sd["sizeByCaptain"])

# 題 5：報名前隊長可以調整還缺幾人；題 6-b：每週時數由隊長說明，隨時可以調低，還沒有隊友時才能調高
s, out = call("PUT", f"/cases/{X['id']}/recruit", {"need": 2}, Q); ok("只有隊長可以調整招募", s == 403, out["message"])
s, out = call("PUT", f"/cases/{X['id']}/recruit", {"need": 4}, P); ok("缺額不能讓隊伍超過每隊上限", s == 400 and "最多還能找 3 人" in out["message"], out["message"])
s, out = call("PUT", f"/cases/{X['id']}/recruit", {"need": 0}, P); ok("缺額不能讓隊伍低於每隊下限", s == 400 and "至少要填 1" in out["message"], out["message"])
X = call("PUT", f"/cases/{X['id']}/recruit", {"need": 2}, P, 200)[1]
ok("把缺額調成 2 人：隊伍群組留一則說明", X["need"] == 2 and X["teamSize"] == 3 and "還缺 2 人" in messages(P, GX)[-1]["body"], messages(P, GX)[-1]["body"])
X = call("PUT", f"/cases/{X['id']}/recruit", {"hoursPerWeek": 6}, P, 200)[1]
ok("還沒有隊友時可以調高每週時數，隊長自己的佔用跟著變", X["hoursPerWeek"] == 6 and hours_of(P) == (8, 6))
s, out = call("PUT", f"/cases/{X['id']}/recruit", {"hoursPerWeek": 10}, P)
ok("調高到超過隊長自己的每週時數會被擋下來", s == 422 and "每週時數不夠" in out["message"], out["reasons"][0])
X = call("PUT", f"/cases/{X['id']}/recruit", {"hoursPerWeek": 4}, P, 200)[1]

# 題 6-b：每週時數累計。Q 每週 6 小時，X 隊與 Y 隊各需要 4 小時 → 只能參加一隊；調到 8 小時才能參加兩隊
Y = call("POST", "/cases", dict(base, competitionId=c_kw["id"], title="Y 隊"), R, 200)[1]
call("PUT", "/me/profile", {"hoursPerWeek": 6}, Q, 200)
accept(apply_to(X, Q), P)
ok("Q 每週 6 小時，加入 X 隊（4 小時）之後還能投入 2 小時", hours_of(Q) == (6, 4))
s, out = call("POST", f"/roles/{Y['roles'][0]['id']}/engagements", {"direction": "APPLY"}, Q)
ok("剩 2 小時不能申請需要 4 小時的 Y 隊，原因講出還能投入幾小時、需要幾小時", s == 422 and "你還能投入 2 小時，這支隊伍需要 4 小時" in "".join(out["reasons"]), "；".join(out["reasons"]))
s, out = call("POST", f"/roles/{Y['roles'][0]['id']}/engagements", {"direction": "INVITE", "userId": meQ["id"]}, R)
ok("Y 隊隊長也不能邀請他，原因不透露對方的時數", s == 422 and "每週還能投入的時數不夠" in "".join(out["reasons"]) and "2 小時" not in "".join(out["reasons"]), "；".join(out["reasons"]))
card = next(x for x in call("GET", f"/cases/wall?competitionId={c_kw['id']}", None, Q, 200)[1] if x["id"] == Y["id"])
ok("隊伍牆上 Y 隊對他標成不適合，原因是每週時數", card["fit"]["passed"] is False and "每週時數不夠" in card["fit"]["blocked"][0] and card["hoursPerWeek"] == 4, card["fit"]["blocked"][0])
rec = call("GET", f"/roles/{Y['roles'][0]['id']}/recommendations", None, R, 200)[1]["recommended"]
ok("Y 隊的推薦隊友名單不列每週時數裝不下的人", all(p["userId"] != meQ["id"] for p in rec) and all(p["freeHours"] >= 4 for p in rec))
call("PUT", "/me/profile", {"hoursPerWeek": 8}, Q, 200)
accept(apply_to(Y, Q), R)
ok("每週時數調成 8 小時後可以參加兩隊，兩隊加起來佔用 8 小時", hours_of(Q) == (8, 8))
s, out = call("PUT", "/me/profile", {"hoursPerWeek": 7}, Q)
ok("每週時數不能調到低於已經答應隊伍的時數", s == 409 and code(out) == "HOURS_COMMITTED", out["message"])
s, out = call("POST", "/cases", dict(base, competitionId=c_film["id"], title="Q 的隊"), Q)
ok("時數排滿的人也不能再自己開隊", s == 422 and "每週時數不夠，不能開這支隊伍" in out["message"], out["reasons"][0])

# 題 6：裝不下的申請與邀請自動結束（每週時數）。W 每週 8 小時，同時有三筆在等：申請 X 隊、Y 隊邀請、申請 Z 隊
Z = call("POST", "/cases", dict(base, competitionId=c_e["id"], title="Z 隊"), S, 200)[1]
w_x, w_y, w_z = apply_to(X, W), invite_to(Y, R, meW), apply_to(Z, W)
before_s, before_w = resp_of(S), resp_of(W)
X = accept(w_x, P)
ok("加入 X 隊後還剩 4 小時：另外兩筆各需要 4 小時、都還裝得下，繼續等回覆", hours_of(W) == (8, 4) and eng_of(W, w_y) == "PENDING" and eng_of(W, w_z) == "PENDING")
ok("X 隊收滿，自動成隊", X["status"] == "FORMED" and len(X["members"]) == 3)
accept(w_y, W)
ok("再加入 Y 隊就排滿 8 小時：申請 Z 隊的那一筆自動結束，對話唯讀", hours_of(W) == (8, 8) and eng_of(W, w_z) == "HOURS_FULL" and conv_of(S, w_z["id"])["readOnly"], last_of(S, w_z))
ok("對話裡的系統訊息講的是事實：申請人的每週時數已排滿", "申請人的每週時數已排滿" in last_of(S, w_z))
n_w, n_s = notices(W, "HOURS_FULL"), notices(S, "HOURS_FULL")
ok("本人收到通知，提醒可以調高每週時數或退出其他隊伍", len(n_w) == 1 and n_w[0]["title"] == "每週時數已排滿，自動結束" and "調高每週時數" in n_w[0]["body"], n_w[0]["body"] if n_w else "")
ok("隊長看到的文字是「對方的每週時數已排滿，自動結束」，並說明不計入回應紀錄", len(n_s) == 1 and n_s[0]["title"] == "對方的每週時數已排滿，自動結束" and "不計入你的回應紀錄" in n_s[0]["body"],
   n_s[0]["body"] if n_s else "")
s, out = call("POST", f"/engagements/{w_z['id']}/accept", {}, S); ok("自動結束的申請不能再接受", s == 409 and code(out) == "INVALID_STATE", out["message"])

# 題 6：同一場比賽報兩隊，最先同意的隊伍成立，其他同時自動結束
Z1 = call("POST", "/cases", dict(base, competitionId=c_film["id"], title="短片甲隊"), V1, 200)[1]
Z2 = call("POST", "/cases", dict(base, competitionId=c_film["id"], title="短片乙隊", need=1), V2, 200)[1]
u1, u2 = apply_to(Z1, U), apply_to(Z2, U)
before_v2 = resp_of(V2)
accept(u1, V1)
ok("同一場比賽申請兩隊：甲隊先同意就加入甲隊，乙隊那一筆同時自動結束", eng_of(U, u2) == "JOINED_OTHER" and conv_of(V2, u2["id"])["readOnly"] and "申請人已加入其他隊伍" in last_of(V2, u2), last_of(V2, u2))
n_u, n_v = notices(U, "JOINED_OTHER"), notices(V2, "JOINED_OTHER")
ok("兩邊的通知各講各的事實", len(n_u) == 1 and n_u[0]["title"] == "已加入其他隊伍，自動結束" and len(n_v) == 1 and n_v[0]["title"] == "對方已加入其他隊伍，自動結束", n_v[0]["body"] if n_v else "")
s, out = call("POST", f"/engagements/{u2['id']}/accept", {}, V2); ok("乙隊隊長之後再按接受也不會成立", s == 409, out["message"])

# 題 6-d：一隊可以多邀，等待回覆的邀請上限是缺額的 3 倍；收滿後其餘的自動結束
i_p, i_r, i_s = invite_to(Z2, V2, meP), invite_to(Z2, V2, meR), invite_to(Z2, V2, meS)
s, out = call("POST", f"/roles/{Z2['roles'][0]['id']}/engagements", {"direction": "INVITE", "userId": meV1["id"]}, V2)
ok("缺 1 人最多同時邀 3 位，第 4 位要等有人回覆", s == 409 and code(out) == "INVITE_LIMIT" and "上限 3 位" in out["message"], out["message"])
Z2 = accept(i_p, P)
n_r = notices(R, "FULL")
ok("第一位同意就收滿成隊，另外兩筆邀請以「名額已滿，自動結束」結束", Z2["status"] == "FORMED" and eng_of(R, i_r) == "FULL" and eng_of(S, i_s) == "FULL"
   and len(n_r) == 1 and n_r[0]["title"] == "名額已滿，自動結束" and "名額已滿" in last_of(R, i_r), last_of(R, i_r))

# 排程收尾：隊長把每週時數調高之後，等回覆的申請裝不下了
v_z = apply_to(Z, V1)
call("PUT", f"/cases/{Z['id']}/recruit", {"hoursPerWeek": 6}, S, 200)
jobs = call("POST", "/admin/run-jobs", {}, admin, 200)[1]
ok("排程把裝不下的申請自動結束", jobs["unjoinable"] == 1 and eng_of(V1, v_z) == "HOURS_FULL", f"收尾 {jobs['unjoinable']} 筆")
ok("排程再跑一次不會重複處理", call("POST", "/admin/run-jobs", {}, admin, 200)[1]["unjoinable"] == 0)

# 已成隊的隊伍：有隊友之後每週時數只能調低；缺額調高回到招募中，調成 0 等於確認成隊
s, out = call("PUT", f"/cases/{X['id']}/recruit", {"hoursPerWeek": 5}, P); ok("已經有隊友加入，每週時數不能調高", s == 409 and code(out) == "HAS_MEMBERS", out["message"])
X = call("PUT", f"/cases/{X['id']}/recruit", {"hoursPerWeek": 3}, P, 200)[1]
ok("每週時數調低：隊友的佔用跟著變少", X["hoursPerWeek"] == 3 and hours_of(Q) == (8, 7) and hours_of(W) == (8, 7))
X = call("PUT", f"/cases/{X['id']}/recruit", {"need": 1}, P, 200)[1]
ok("已成隊的隊伍把缺額調成 1：回到招募中", X["status"] == "OPEN" and X["need"] == 1 and "回到招募中" in messages(P, GX)[-1]["body"], messages(P, GX)[-1]["body"])
call("PUT", f"/cases/{Z['id']}/recruit", {"hoursPerWeek": 3}, S, 200)
u_x = apply_to(X, U)
X = call("PUT", f"/cases/{X['id']}/recruit", {"need": 0}, P, 200)[1]
ok("缺額調成 0 等於確認成隊：還在等回覆的申請以「隊伍已停止招募」結束", X["status"] == "FORMED" and eng_of(U, u_x) == "TEAM_CLOSED" and "隊伍已經成隊" in last_of(U, u_x), last_of(U, u_x))

# 隊伍自己停止招募（解散）：不算誰拒絕，也不算誰沒回覆
u_z = apply_to(Z, U)
call("POST", f"/cases/{Z['id']}/cancel", {}, S, 200)
n_c = notices(U, "CASE_CANCELLED")
ok("隊長解散隊伍：等回覆的申請記成「隊伍已停止招募」，不是「已婉拒」", eng_of(U, u_z) == "TEAM_CLOSED" and n_c and n_c[0]["title"] == "隊伍已停止招募，自動結束", last_of(U, u_z))
ok("系統造成的自動結束都不算拒絕、也不算未回應：S 隊長（時數排滿 2 筆、名額已滿 1 筆、隊伍停止招募 1 筆）與乙隊隊長（對方加入別隊 1 筆）的回應紀錄沒有變",
   resp_of(S) == before_s and resp_of(V2) == before_v2, f"S 已回應 {before_s[0]}、未回應 {before_s[1]}；乙隊隊長已回應 {before_v2[0]}、未回應 {before_v2[1]}")
ok("自己按接受的那一筆照常算已回應", resp_of(W) == (before_w[0] + 1, before_w[1]))
# 題 4：比賽註明不需要指導老師的隊伍，沒有這一格可以勾
c_noadv = next(c for c in comps if c.get("advisorRequired") is False and c["id"] not in (c_film["id"], c_kw["id"], c_e["id"], c_nodata["id"]))
NA = call("POST", "/cases", dict(base, competitionId=c_noadv["id"], title="不需要老師的隊", sizeMin=c_noadv["teamMin"] or 2, sizeMax=c_noadv["teamMax"] or 5), S, 200)[1]
s, out = call("PUT", f"/cases/{NA['id']}/advisor", {"found": True}, S)
ok("比賽註明不需要指導老師：不能勾「已找到」", s == 400 and "不需要指導老師" in out["message"] and NA["competitionAdvisorRequired"] is False, out["message"])
call("POST", f"/cases/{NA['id']}/cancel", {}, S, 200)
# 公告更正後的上限剛好等於現有人數：沒有名額了，直接成隊
Z1 = call("POST", f"/cases/{Z1['id']}/size-confirm", {"sizeMin": 2, "sizeMax": 2}, V1, 200)[1]
ok("隊長把每隊人數更正成 2 人，隊上剛好 2 人：缺額收掉，隊伍直接成隊", Z1["status"] == "FORMED" and Z1["need"] == 0 and Z1["sizeMax"] == 2 and len(Z1["members"]) == 2)
# 收尾：把這一步開的隊伍解散，後面的排程測試只看前面那幾支
for team, capt in ((X, P), (Y, R), (Z1, V1), (Z2, V2)): call("POST", f"/cases/{team['id']}/cancel", {}, capt, 200)
ok("解散後每週時數全部釋出", all(hours_of(t)[1] == 0 for t in (P, R, Q, W, S, U, V1, V2)))

step("10c", "媒合成效的 5 個指標（FR-23）")
KPI = ("overview", "skill-gap", "funnel", "network", "recommendation-quality")
ok("5 個指標都只有管理員看得到", all(call("GET", f"/analytics/{k}", None, A)[0] == 403 for k in KPI))
ov, gap, fun, net, qual = (call("GET", f"/analytics/{k}", None, admin, 200)[1] for k in KPI)
fun = {x["stage"]: x["n"] for x in fun}
ok("總覽：50 位學生，隊伍依狀態加總等於漏斗的「發布」加草稿", ov["students"] == 50 and sum(x["n"] for x in ov["casesByStatus"] if x["status"] != "DRAFT") == fun["發布"], f"{fun['發布']} 支隊伍")
ok("技能缺口：每項技能一列，需求大的在前", len(gap) == len(skills) and [x["demand"] for x in gap] == sorted((x["demand"] for x in gap), reverse=True) and gap[0]["demand"] > 0, f"最缺 {gap[0]['skill']}：缺 {gap[0]['demand']} 位")
ok("漏斗：後一階段不會比前一階段多", fun["發布"] >= fun["有申請或邀請"] >= fun["有成立"] > 0 and fun["發布"] >= fun["成案"] >= fun["結案"] > 0, " → ".join(str(n) for n in fun.values()))
ok("跨系合作：每一組學院只出現一次，有跨學院的合作", len({(x["a"], x["b"]) for x in net}) == len(net) and any(x["a"] != x["b"] for x in net), f"{len(net)} 種組合")
ok("推薦品質：被接受的人對得上當時的名單", 0 < qual["inSnapshot"] <= qual["accepted"] and qual["top5"] <= qual["inSnapshot"] and float(qual["avgRank"]) >= 1, f"{qual['accepted']} 筆裡對得上 {qual['inSnapshot']} 筆、平均第 {qual['avgRank']} 名")

step(11, "排程：報名提醒、截止、比賽結束（快轉時鐘）")
call("POST", f"/engagements/{app_d['id']}/accept", {}, C, 200)
G2 = call("GET", f"/cases/{T2}/conversation", None, C, 200)[1]["conversationId"]
def clock(hours):
    jobs = call("POST", "/admin/clock", {"hours": hours}, admin, 200)[1]
    failed = {k: v for k, v in jobs.items() if isinstance(v, str) and v.startswith("error")}
    if failed: print(f"FAIL 排程工作失敗 {failed}"); sys.exit(1)
    return jobs
def advance_to(days_left):
    now = call("GET", f"/cases/{T2}", None, C, 200)[1]["daysLeft"]
    return clock((now - days_left) * 24)
def reminders(): return [m for m in messages(C, G2) if m["kind"] == "SYSTEM" and "報名截止還有" in m["body"]]
advance_to(8); ok("截止前 8 天還不提醒", len(reminders()) == 0)
jobs = advance_to(7); ok("截止前 7 天提醒還沒標記報名的隊伍", len(reminders()) == 1 and len(notices(C, "REG_REMINDER")) == 1, reminders()[-1]["body"])
call("POST", "/admin/run-jobs", {}, admin, 200); advance_to(5)
ok("同一個門檻只提醒一次", len(reminders()) == 1)
advance_to(3); advance_to(1)
ok("截止前 3 天、1 天各提醒一次", len(reminders()) == 3, reminders()[-1]["body"])
ok("已經標記報名的隊伍不提醒", not any("報名截止還有" in m["body"] for m in messages(A, GA)))
advance_to(-1)
t2 = call("GET", f"/cases/{T2}", None, C, 200)[1]
ok("報名截止時人數夠的隊伍，以目前名單成隊", t2["status"] == "FORMED" and len(t2["members"]) == 2, messages(C, G2)[-1]["body"])
end = datetime.date.fromisoformat(call("GET", f"/cases/{T3}", None, G, 200)[1]["competitionDeadline"])
today = datetime.date.fromisoformat(comp["applyDeadline"]) + datetime.timedelta(days=1)
clock(((end - today).days + 1) * 24)
t3 = call("GET", f"/cases/{T3}", None, G, 200)[1]
G3 = next(c for c in call("GET", "/conversations", None, G, 200)[1] if c["kind"] == "TEAM" and c["team"]["id"] == T3)
ok("截止時只有隊長一個人的隊伍結束，群組唯讀", t3["status"] == "EXPIRED" and G3["readOnly"], G3["lastMessage"]["body"])
t1 = call("GET", f"/cases/{T}", None, A, 200)[1]
last = datetime.date.fromisoformat(t1["endDate"])
now = end + datetime.timedelta(days=1)
clock(max(0, (last - now).days + 2) * 24)
t1, t2 = call("GET", f"/cases/{T}", None, A, 200)[1], call("GET", f"/cases/{T2}", None, C, 200)[1]
ok("比賽結束後隊伍自動結束：已報名的算完成，沒標記報名的算未完成", t1["status"] == "CLOSED" and t1["closeResult"] == "COMPLETED" and t2["status"] == "CLOSED" and t2["closeResult"] == "INCOMPLETE")
s, out = call("POST", f"/conversations/{GA}/messages", {"body": "辛苦了"}, A)
ok("隊伍結束後群組唯讀", s == 409 and code(out) == "READ_ONLY", messages(A, GA)[-1]["body"])
ok("結束後開始互評（D72 保留）", t1["pendingReviews"] == 1 and len(notices(B, "REVIEW")) == 1)

step(12, "管理員看得到流程紀錄，看不到對話內容")
actions = {l["action"] for l in call("GET", "/admin/event-logs?limit=5000", None, admin, 200)[1]}
ok("開隊、提前成隊、退出、請離、標記報名都有操作紀錄", {"OPEN_TEAM", "FORM_EARLY", "MEMBER_LEFT", "MEMBER_REMOVED", "REGISTERED"} <= actions, "、".join(sorted(actions & {"OPEN_TEAM", "FORM_EARLY", "MEMBER_LEFT", "MEMBER_REMOVED", "REGISTERED", "UNREGISTERED", "FORMED_AT_DEADLINE", "EXPIRE"})))
ok("管理員的對話列表是空的", call("GET", "/conversations", None, admin, 200)[1] == [])
if MAIL_OFF:
    st = call("GET", "/admin/mail", None, admin, 200)[1]
    ok("沒有設定寄信主機：前面的流程只產生站內通知，沒有寄出也沒有失敗的信", st["enabled"] is False and st["sent"] == 0 and st["failed"] == 0 and st["queued"] == 0
       and call("GET", "/me", None, A, 200)[1]["emailNotifications"] is False)
else: print("  （這個環境有設定寄信主機，略過「不寄信」的檢查）")

step(13, "互評標籤（FR-17）")
tags_of = lambda uid, tok: {t["code"]: t["count"] for t in call("GET", f"/users/{uid}/resume", None, tok, 200)[1]["tags"]}
before_a, before_b = tags_of(meA["id"], B), tags_of(meB["id"], A)
pend = call("GET", f"/cases/{T}/reviews/pending", None, A, 200)[1]
ok("互評有六個標籤選項，每位隊友最多選 3 個", len(pend["tagOptions"]) == 6 and pend["maxTags"] == 3 and [i["revieweeId"] for i in pend["items"]] == [meB["id"]],
   "、".join(t["label"] for t in pend["tagOptions"]))
ok("我的隊伍清單帶著還沒給的回饋數", next(c for c in call("GET", "/cases?member=true", None, A, 200)[1] if c["id"] == T)["pendingReviews"] == 1)
s, out = call("POST", f"/cases/{T}/reviews", [{"revieweeId": meB["id"], "tags": ["HELPFUL", "PROACTIVE", "RELIABLE", "TEAMWORK"], "matchScore": 4}], A); ok("超過 3 個標籤不收", s == 400, out["message"])
s, out = call("POST", f"/cases/{T}/reviews", [{"revieweeId": meB["id"], "tags": ["GENIUS"], "matchScore": 4}], A); ok("不在清單裡的標籤不收", s == 400, out["message"])
s, out = call("POST", f"/cases/{T}/reviews", [{"revieweeId": meB["id"], "tags": ["RELIABLE"]}], A); ok("相符度一定要回答", s == 400, out["message"])
call("POST", f"/cases/{T}/reviews", [{"revieweeId": meB["id"], "tags": ["RELIABLE", "COMMUNICATIVE"], "matchScore": 4, "comment": "簡報做得很清楚"}], A, 200)
ok("只有一方送出時，標籤還不會出現在對方的履歷上", tags_of(meB["id"], A) == before_b)
# 對方用 2.0 的四題格式送出（iOS 還在用）：照樣收，並用固定規則換算成標籤
call("POST", f"/cases/{T}/reviews", [{"revieweeId": meA["id"], "satisfaction": 4, "matchScore": 5, "onTime": 5, "communication": 3}], B, 200)
after_a, after_b = tags_of(meA["id"], B), tags_of(meB["id"], A)
ok("雙方都送出後，標籤累計到履歷上", after_b.get("RELIABLE", 0) == before_b.get("RELIABLE", 0) + 1 and after_b.get("COMMUNICATIVE", 0) == before_b.get("COMMUNICATIVE", 0) + 1
   and sum(after_b.values()) == sum(before_b.values()) + 2, "、".join(f"{k}×{v}" for k, v in after_b.items()))
ok("舊格式的四題評分換算成標籤（準時 ≥ 4、溝通 ≥ 4、滿意 ≥ 4）", after_a.get("RELIABLE", 0) == before_a.get("RELIABLE", 0) + 1 and after_a.get("TEAMWORK", 0) == before_a.get("TEAMWORK", 0) + 1
   and after_a.get("COMMUNICATIVE", 0) == before_a.get("COMMUNICATIVE", 0))
got = call("GET", "/me/reviews", None, B, 200)[1]
ok("本人看得到收到的標籤，看不到相符度與任何評分", got["overall"]["n"] >= 1 and any(t["code"] == "RELIABLE" for t in got["overall"]["tags"])
   and not any(k in json.dumps(got) for k in ('"matchScore"', '"satisfaction"', '"onTime"', '"communication"')))
ok("兩個人的隊伍不單獨列出這次的標籤與留言", next(c for c in got["cases"] if c["caseId"] == T)["hidden"] is True)
n_review = notices(B, "REVIEW")[0]
unread = call("GET", "/me/notifications", None, B, 200)[1]["unread"]
r1 = call("POST", f"/me/notifications/{n_review['id']}/read", {}, B, 200)[1]
r2 = call("POST", f"/me/notifications/{n_review['id']}/read", {}, C, 200)[1]
ok("通知可以單則標成已讀；別人的通知改不到", r1["unread"] == unread - 1 and call("GET", "/me/notifications", None, B, 200)[1]["unread"] == unread - 1
   and r2["unread"] == call("GET", "/me/notifications", None, C, 200)[1]["unread"])

step(14, "找老師：全部老師的完整優先順序")
all_t = call("GET", "/teachers", None, A, 200)[1]
def ranking(q):
    first = call("GET", f"/teachers/ranking?size=50{q}", None, A, 200)[1]; items = list(first["items"])
    for pg in range(2, first["pages"] + 1): items += call("GET", f"/teachers/ranking?size=50&page={pg}{q}", None, A, 200)[1]["items"]
    return first, items
first, items = ranking(f"&competitionId={comp['id']}")
ok("列出全部老師，分頁沒有漏也沒有重複", first["total"] == len(all_t) == len(items) and sorted(x["teacherId"] for x in items) == sorted(t["id"] for t in all_t), f"{len(items)} 位、{first['pages']} 頁")
n_hit = first["matchedTotal"]
ok("專長相符的排前面，其他老師接在後面，一位都不丟", 0 < n_hit < len(items) and [x["section"] for x in items] == ["MATCHED"] * n_hit + ["OTHER"] * (len(items) - n_hit)
   and all(x["matched"] for x in items[:n_hit]) and not any(x["matched"] for x in items[n_hit:]), f"相符 {n_hit} 位、其他 {len(items) - n_hit} 位")
allowed = {"teacherId", "name", "title", "departmentId", "department", "college", "expertise", "matched", "relation", "coachingHit", "coaching", "profileUrl", "section"}
ok("每一筆沒有分數、名次與聯絡方式", all(set(x) == allowed for x in items) and "@" not in json.dumps([{k: v for k, v in x.items() if k != "profileUrl"} for x in items]))
ok("同一個查詢再問一次，順序完全一樣", [x["teacherId"] for x in ranking(f"&competitionId={comp['id']}")[1]] == [x["teacherId"] for x in items])
d_first, d_items = ranking("")
near = {"SAME_DEPT": 0, "SAME_COLLEGE": 1, "OTHER": 2}
ok("不選比賽時：同系、同學院、其他學院；同一層有競賽指導經歷的在前", d_first["basis"]["type"] == "DEPARTMENT" and len(d_items) == len(all_t) and all(x["section"] == "ALL" for x in d_items)
   and [(near[x["relation"]], x["coaching"] is None) for x in d_items] == sorted((near[x["relation"]], x["coaching"] is None) for x in d_items), d_items[0]["department"])
dep = items[0]["departmentId"]
f_first, f_items = ranking(f"&competitionId={comp['id']}&departmentId={dep}")
ok("依系所篩選後順序不變", 0 < f_first["filtered"] == len(f_items) < len(items) and all(x["departmentId"] == dep for x in f_items)
   and [x["teacherId"] for x in f_items] == [x["teacherId"] for x in items if x["departmentId"] == dep])
q_first, q_items = ranking(f"&competitionId={comp['id']}&q=" + urllib.parse.quote(items[0]["name"]))
ok("可以用姓名搜尋", q_first["filtered"] >= 1 and q_items[0]["teacherId"] == items[0]["teacherId"])
s, out = call("GET", "/teachers/ranking?competitionId=999999", None, A); ok("不存在的比賽回 404", s == 404, out["message"])

step(15, "想參加的比賽、學生投稿比賽、管理員表單、AI 總開關（待改進事項 題 1、3、9）")
call("POST", "/admin/reset", {}, admin, 200)                                   # 前面快轉過時鐘：回到乾淨的示範資料再測
A, B = login(1), login(2)
nameA = call("GET", "/me", None, A, 200)[1]["name"]
# ---- 想參加的比賽 ----
w = call("GET", "/me/wanted-competitions", None, A, 200)[1]
ok("一開始沒有想參加的比賽", w["count"] == 0 and w["items"] == [] and w["limit"] == 20)
allc = call("GET", "/competitions?status=all", None, A, 200)[1]
ok("比賽清單每一筆都有「想參加」的標記，一開始都沒選", all(c["wanted"] is False for c in allc))
openc = sorted([c for c in allc if c["status"] == "OPEN"], key=lambda c: (c["daysLeft"], c["name"]))
near_c, far_c, closed_c = openc[0], openc[-1], next(c for c in allc if c["status"] == "CLOSED")
ok("示範資料有截止日不同的比賽可以測排序", near_c["daysLeft"] < far_c["daysLeft"])
for c in (far_c, closed_c, near_c): call("PUT", f"/me/wanted-competitions/{c['id']}", None, A, 200)
r = call("PUT", f"/me/wanted-competitions/{near_c['id']}", None, A, 200)[1]
ok("加入三場；同一場按兩次不會重複", r["count"] == 3 and r["wanted"] is True)
w = call("GET", "/me/wanted-competitions", None, A, 200)[1]
ok("自己選的照報名截止日排：近的在前，已截止的排最後", [i["id"] for i in w["items"]] == [near_c["id"], far_c["id"], closed_c["id"]],
   "、".join(f"{i['shortName']}（{i['applyDeadline']}）" for i in w["items"]))
ok("每一場都列出已具備、還不夠、還缺的技能", all({"strengths", "weaknesses", "gaps", "blockedBy", "wanted"} <= set(i) for i in w["items"])
   and any("截止" in "".join(i["blockedBy"]) for i in w["items"] if i["id"] == closed_c["id"]))
ok("比賽清單與比賽頁都標出自己選了哪些", {c["id"] for c in call("GET", "/competitions?status=all", None, A, 200)[1] if c["wanted"]} == {near_c["id"], far_c["id"], closed_c["id"]}
   and call("GET", f"/competitions/{near_c['id']}", None, A, 200)[1]["wanted"] is True)
rec = call("GET", "/agents/competitions?limit=50", None, A, 200)[1]["recommended"]
ok("系統推薦的比賽也標出哪些已經選了", all("wanted" in c for c in rec) and {c["id"] for c in rec if c["wanted"]} <= {near_c["id"], far_c["id"]})
ok("別人的清單不受影響", call("GET", "/me/wanted-competitions", None, B, 200)[1]["count"] == 0 and call("GET", f"/competitions/{near_c['id']}", None, B, 200)[1]["wanted"] is False)
s, out = call("PUT", "/me/wanted-competitions/999999", None, A); ok("不存在的比賽不能加", s == 404, out["message"])
call("PUT", "/admin/params", {"params": {"max_wanted_competitions": 3}}, admin, 200)
other_c = next(c for c in openc if c["id"] not in (near_c["id"], far_c["id"]))
s, out = call("PUT", f"/me/wanted-competitions/{other_c['id']}", None, A); ok("超過上限會擋下，並說明上限", s == 409 and code(out) == "WANTED_LIMIT", out["message"])
call("PUT", "/admin/params", {"params": {"max_wanted_competitions": 20}}, admin, 200)
r = call("DELETE", f"/me/wanted-competitions/{closed_c['id']}", None, A, 200)[1]
ok("可以移除；移除兩次也不會出錯", r["count"] == 2 and r["wanted"] is False and call("DELETE", f"/me/wanted-competitions/{closed_c['id']}", None, A, 200)[1]["count"] == 2)
s, out = call("GET", "/me/wanted-competitions", None, admin); ok("管理員沒有這個功能", s == 403, out["message"])
call("PUT", f"/admin/competitions/{far_c['id']}/approval", {"approved": False}, admin, 200)
ok("比賽被管理員停用後，不再出現在想參加的清單", [i["id"] for i in call("GET", "/me/wanted-competitions", None, A, 200)[1]["items"]] == [near_c["id"]])
call("PUT", f"/admin/competitions/{far_c['id']}/approval", {"approved": True}, admin, 200)
ok("重新上架後回到清單", [i["id"] for i in call("GET", "/me/wanted-competitions", None, A, 200)[1]["items"]] == [near_c["id"], far_c["id"]])

# ---- 學生投稿比賽：核准後才上架、才能開隊 ----
soon = (datetime.date.fromisoformat(meta["now"][:10]) + datetime.timedelta(days=60)).isoformat()
sub_in = {"name": "全國智慧校園創意競賽", "url": "https://contest.example.org/smart-campus/", "organizer": "智慧校園推動協會", "applyDeadline": soon,
          "teamMin": 2, "teamMax": 5, "advisorRequired": True, "description": "用資料與 AI 解決校園裡的問題。"}
for bad_in, why in (({"name": "", "url": "https://x.example.org/a"}, "比賽名稱必填"), ({"name": "某某比賽", "url": ""}, "官方網址必填"),
                 ({"name": "某某比賽", "url": "javascript:alert(1)"}, "不收 javascript: 開頭的網址"), ({"name": "某某比賽", "url": "ftp://x.example.org/a"}, "只收 http／https"),
                 ({"name": "某某比賽", "url": "https://user:pw@x.example.org/"}, "網址不能夾帶帳號密碼"),
                 ({"name": "某某比賽", "url": "https://x.example.org/a", "applyDeadline": "2020-01-01"}, "報名已經截止的不用投稿"),
                 ({"name": "某某比賽", "url": "https://x.example.org/a", "teamMin": 5, "teamMax": 2}, "人數下限不能比上限大")):
    s, out = call("POST", "/me/competition-submissions", bad_in, A); ok("投稿檢查：" + why, s == 400, out["message"])
s, out = call("POST", "/me/competition-submissions", dict(sub_in, name=near_c["name"]), A); ok("清單裡已經有的比賽不能再投", s == 409 and code(out) == "DUPLICATE", out["message"])
s, out = call("POST", "/me/competition-submissions", sub_in, admin); ok("投稿是學生的功能", s == 403)
sub = call("POST", "/me/competition-submissions", sub_in, A, 200)[1]
SID = sub["id"]
ok("投稿成功：狀態是等待審核", sub["status"] == "PENDING" and sub["name"] == sub_in["name"] and sub["note"] is None)
ok("還沒核准：學生的清單、比賽頁都看不到，投稿人自己也一樣", SID not in {c["id"] for c in call("GET", "/competitions?status=all", None, B, 200)[1]}
   and call("GET", f"/competitions/{SID}", None, B)[0] == 404 and call("GET", f"/competitions/{SID}", None, A)[0] == 404)
s, out = call("POST", "/cases", {"competitionId": SID, "title": "搶先開隊", "need": 1, "skills": [{"skillId": skills["簡報設計"], "required": False}], "intro": "", "hoursPerWeek": 2}, A)
ok("核准之前不能用它開隊", s == 400, out["message"])
ok("核准之前不能加入想參加，帶編號查隊友、查老師也查不到", call("PUT", f"/me/wanted-competitions/{SID}", None, A)[0] == 404
   and call("POST", "/agents/teammates", {"competitionId": SID}, B)[0] == 404 and call("POST", "/agents/teachers", {"competitionId": SID}, B)[0] == 404
   and call("GET", f"/teachers/ranking?competitionId={SID}", None, B)[0] == 404)
s, out = call("POST", "/me/competition-submissions", dict(sub_in, name=sub_in["name"] + " "), B); ok("別人再投同一場：告知已經有人投稿", s == 409 and code(out) == "DUPLICATE_PENDING", out["message"])
s, out = call("POST", "/me/competition-submissions", dict(sub_in, name="換個名字再投", url="https://CONTEST.example.org/smart-campus#top"), A)
ok("同一個官方網址也算重複（不分大小寫、結尾斜線與 # 之後）", s == 409 and code(out) == "DUPLICATE_PENDING", out["message"])
ad_note = notices(admin, "COMP_SUBMIT")
ok("管理員收到一則審核通知，連到管理頁", len(ad_note) == 1 and ad_note[0]["link"] == "/admin" and sub_in["name"] in ad_note[0]["body"])
row = next(c for c in call("GET", "/admin/competitions", None, admin, 200)[1] if c["id"] == SID)
ok("管理員的清單看得到這筆投稿、投稿人與狀態", row["approved"] is False and row["source"] == "STUDENT" and row["reviewStatus"] == "PENDING" and nameA in row["submittedBy"]
   and row["skills"] == [] and row["checkedAt"] is None, row["submittedBy"])
s, out = call("PUT", f"/admin/competitions/{SID}/approval", {"approved": True}, admin); ok("還沒補需要的技能就按核准會擋下", s == 409 and code(out) == "INCOMPLETE", out["message"])
s, out = call("PUT", f"/admin/competitions/{SID}/reject", {"note": " "}, admin); ok("退回要寫原因", s == 400, out["message"])
ok("學生不能審核", call("PUT", f"/admin/competitions/{SID}/reject", {"note": "x"}, A)[0] == 403 and call("PUT", f"/admin/competitions/{SID}/approval", {"approved": True}, A)[0] == 403)
rj = call("PUT", f"/admin/competitions/{SID}/reject", {"note": "官方網址打不開，請確認後再投"}, admin, 200)[1]
ok("退回：記下狀態與原因，仍然沒有上架", rj["reviewStatus"] == "REJECTED" and rj["reviewNote"].startswith("官方網址打不開") and rj["approved"] is False)
my_subs = call("GET", "/me/competition-submissions", None, A, 200)[1]
ok("投稿人看得到沒有通過與原因", my_subs["items"][0]["status"] == "REJECTED" and my_subs["items"][0]["note"] == "官方網址打不開，請確認後再投" and my_subs["pending"] == 0)
n = notices(A, "COMP_REVIEW")
ok("投稿人收到通知，寫明原因，連到投稿的畫面", len(n) == 1 and "官方網址打不開" in n[0]["body"] and n[0]["link"] == "/competitions?submit=1", n[0]["title"])
s, out = call("PUT", f"/admin/competitions/{SID}/reject", {"note": "再退一次"}, admin); ok("已經退回的不能再退一次", s == 409 and code(out) == "INVALID_STATE", out["message"])
again = call("POST", "/me/competition-submissions", dict(sub_in, url="https://contest.example.org/smart-campus-2027"), A, 200)[1]
ok("退回後可以改好再投：沿用同一筆，回到等待審核", again["id"] == SID and again["status"] == "PENDING" and again["note"] is None and again["url"].endswith("2027"))
call("PUT", "/admin/params", {"params": {"max_pending_submissions": 1}}, admin, 200)
s, out = call("POST", "/me/competition-submissions", {"name": "另一場新比賽", "url": "https://another.example.org/"}, A)
ok("等審核的投稿有上限", s == 409 and code(out) == "SUBMISSION_LIMIT", out["message"])
call("PUT", "/admin/params", {"params": {"max_pending_submissions": 3}}, admin, 200)
tmp = call("POST", "/me/competition-submissions", {"name": "另一場新比賽", "url": "https://another.example.org/"}, A, 200)[1]
ok("沒寫的欄位就是空的，不會亂補", tmp["applyDeadline"] is None and tmp["teamMin"] is None and tmp["organizer"] is None)
s, out = call("DELETE", f"/me/competition-submissions/{tmp['id']}", None, B); ok("別人不能收回我的投稿", s == 404, out["message"])
call("DELETE", f"/me/competition-submissions/{tmp['id']}", None, A, 200)
ok("自己可以收回還在等審核的投稿", [i["id"] for i in call("GET", "/me/competition-submissions", None, A, 200)[1]["items"]] == [SID]
   and tmp["id"] not in {c["id"] for c in call("GET", "/admin/competitions", None, admin, 200)[1]})
edit = {"name": sub_in["name"], "shortName": "智慧校園賽", "organizer": sub_in["organizer"], "category": near_c["category"], "level": "NATIONAL",
        "url": "https://contest.example.org/smart-campus-2027", "sourceUrl": "https://contest.example.org/smart-campus-2027", "description": sub_in["description"],
        "applyDeadline": soon, "teamMin": 2, "teamMax": 5, "advisorRequired": True, "eligibleDegrees": ["BACHELOR", "MASTER"],
        "skills": [{"skillId": skills["簡報設計"], "minLevel": 1, "importance": "CORE"}, {"skillId": skills["UI/UX 設計"], "minLevel": 2, "importance": "SUPPORT"}]}
keep = call("PUT", f"/admin/competitions/{SID}", dict(edit, approved=False), admin, 200)[1]
ok("管理員先存檔、不上架：仍然是等待審核，學生看不到，也沒有通知", keep["approved"] is False and keep["reviewStatus"] == "PENDING" and len(keep["skills"]) == 2
   and call("GET", f"/competitions/{SID}", None, B)[0] == 404 and len(notices(A, "COMP_REVIEW")) == 1)
done_ = call("PUT", f"/admin/competitions/{SID}", dict(edit, approved=True), admin, 200)[1]
ok("補上技能並上架：狀態改成已上架，記下查證日，來源仍標示學生投稿", done_["approved"] is True and done_["reviewStatus"] == "APPROVED" and done_["source"] == "STUDENT"
   and done_["checkedAt"] is not None and nameA in done_["submittedBy"], f"查證日 {done_['checkedAt']}")
n = notices(A, "COMP_REVIEW")
ok("投稿人收到上架通知，連到比賽頁", len(n) == 2 and any(x["link"] == f"/competitions/{SID}" and "通過審核" in x["body"] for x in n))
det = call("GET", f"/competitions/{SID}", None, B, 200)[1]
ok("上架後學生看得到，內容是管理員核對過的版本", det["shortName"] == "智慧校園賽" and det["teamMax"] == 5 and det["status"] == "OPEN" and det["wanted"] is False
   and SID in {c["id"] for c in call("GET", "/competitions", None, B, 200)[1]})
t_new = call("POST", "/cases", {"competitionId": SID, "title": "智慧校園一隊", "need": 2, "skills": [{"skillId": skills["簡報設計"], "required": False}], "intro": "", "hoursPerWeek": 2}, B, 200)[1]
ok("上架後可以用它開隊，也可以加入想參加", t_new["id"] > 0 and call("PUT", f"/me/wanted-competitions/{SID}", None, A, 200)[1]["wanted"] is True)
call("PUT", f"/admin/competitions/{SID}/approval", {"approved": False}, admin, 200)
ok("上架後又被停用：投稿人看到已下架；一般學生看不到比賽頁，已經在這場比賽開隊的人還看得到",
   call("GET", "/me/competition-submissions", None, A, 200)[1]["items"][0]["status"] == "OFF" and call("GET", f"/competitions/{SID}", None, A)[0] == 404
   and call("GET", f"/competitions/{SID}", None, B)[0] == 200)
call("PUT", f"/admin/competitions/{SID}/approval", {"approved": True}, admin, 200)
ok("重新上架不會再通知一次", len(notices(A, "COMP_REVIEW")) == 2 and call("GET", "/me/competition-submissions", None, A, 200)[1]["items"][0]["status"] == "APPROVED")
new_in = {"name": "校內程式設計週賽", "category": near_c["category"], "level": "CAMPUS", "url": "https://campus.example.edu/weekly", "applyDeadline": soon, "teamMin": 1, "teamMax": 3,
          "skills": [{"skillId": skills["簡報設計"], "minLevel": 1, "importance": "CORE"}]}
new_c = call("POST", "/admin/competitions", new_in, admin, 200)[1]
ok("管理員手動新增的比賽直接上架，來源標示人工", new_c["approved"] is True and new_c["source"] == "MANUAL" and new_c.get("reviewStatus") is None
   and new_c["id"] in {c["id"] for c in call("GET", "/competitions", None, A, 200)[1]})
s, out = call("POST", "/admin/competitions", new_in, admin); ok("同名的比賽不能重複新增", s == 409 and code(out) == "DUPLICATE", out["message"])
s, out = call("POST", "/admin/competitions", dict(new_in, name="沒有核心技能的比賽", skills=[{"skillId": skills["簡報設計"], "minLevel": 1, "importance": "SUPPORT"}]), admin)
ok("每場比賽至少要有一項核心技能", s == 400, out["message"])
acts = {l["action"] for l in call("GET", "/admin/event-logs?limit=5000", None, admin, 200)[1]}
want_acts = {"SUBMITTED", "RESUBMITTED", "SUBMISSION_REJECTED", "SUBMISSION_WITHDRAWN", "ADMIN_UPDATED", "ADMIN_CREATED", "APPROVED", "DISABLED"}
ok("投稿、收回、退回、編輯、上架、停用都有操作紀錄", want_acts <= acts, "、".join(sorted(want_acts & acts)))

# ---- AI 總開關：金鑰只放環境變數，後台一個開關決定要不要用 ----
ai = call("GET", "/admin/ai", None, admin, 200)[1]
KEY = ai["hasKey"]
ok("AI 總開關預設開著；回應裡只有狀態與模型名稱，沒有金鑰", ai["switchOn"] is True and ai["enabled"] == KEY and set(ai) == {"hasKey", "switchOn", "enabled", "model", "fastModel"},
   "這個環境" + ("有" if KEY else "沒有") + "設定金鑰")
ok("學生不能讀也不能改總開關", call("GET", "/admin/ai", None, A)[0] == 403 and call("PUT", "/admin/ai", {"on": False}, A)[0] == 403)
s, out = call("PUT", "/admin/ai", {}, admin); ok("要明確指定開或關", s == 400, out["message"])
off = call("PUT", "/admin/ai", {"on": False}, admin, 200)[1]
ok("關掉之後，不論有沒有金鑰都不會呼叫模型", off["switchOn"] is False and off["enabled"] is False and off["hasKey"] == KEY)
st = call("GET", "/me/growth-advice/status", None, A, 200)[1]
ok("成長建議的「請 AI 回答」跟著關，畫面拿得到原因", st["available"] is False and st["reason"] == ("SWITCH_OFF" if KEY else "NO_KEY") and st["dailyLimit"] == 5
   and [x["key"] for x in st["sections"]] == ["BASIC", "SKILLS", "AWARDS", "EXPERIENCE"])
s, out = call("POST", "/me/growth-advice/preview", {"goal": "成為產品經理", "question": "下學期該補什麼", "sections": ["BASIC"]}, A)
ok("關閉時不能預覽也不能送出", s == 409 and code(out) == "LLM_DISABLED"
   and call("POST", "/me/growth-advice", {"goal": "成為產品經理", "question": "下學期該補什麼", "sections": [], "digest": "x"}, A)[0] == 409, out["message"])
ast = call("GET", "/assistant/status", None, A, 200)[1]
ex_st = call("GET", "/admin/extract/status", None, admin, 200)[1]
ok("AI 助理改用固定流程，AI 擷取也停用", ast["llmEnabled"] is False and ast["mode"] == "RULE" and ast["notice"] and ex_st["llmEnabled"] is False and ex_st["switchOn"] is False and ex_st["hasKey"] == KEY,
   ast["notice"])
pr = call("POST", "/me/growth-prompt", {"goal": "成為產品經理", "question": "下學期該補什麼"}, A, 200)[1]
ok("自己複製去貼的方式不受開關影響", len(pr["prompt"]) > 200 and "【成長目標】" in pr["prompt"])
pkeys = {p["key"] for p in call("GET", "/admin/params", None, admin, 200)[1]["params"]}
ok("總開關不在一般參數表裡；新的三個上限在", "ai_enabled" not in pkeys and {"growth_advice_daily_limit", "max_pending_submissions", "max_wanted_competitions"} <= pkeys)
call("PUT", "/admin/params", {"params": {"ai_enabled": 1}}, admin, 200)
ok("從一般參數的 API 改總開關無效", call("GET", "/admin/ai", None, admin, 200)[1]["switchOn"] is False)
on = call("PUT", "/admin/ai", {"on": True}, admin, 200)[1]
ok("重新開啟後恢復原狀", on["switchOn"] is True and on["enabled"] == KEY and call("GET", "/me/growth-advice/status", None, A, 200)[1]["available"] == KEY)
acts = [l["action"] for l in call("GET", "/admin/event-logs?limit=200", None, admin, 200)[1]]
ok("開與關都有操作紀錄", "AI_SWITCH_OFF" in acts and "AI_SWITCH_ON" in acts)
ok("同意條款版本是 v2.1（選填的 AI 同意多了成長建議的告知）", call("GET", "/meta", None, None, 200)[1]["termsVersion"] == "v2.1")

for w in (wsA, bad, silent): w.close()

step(16, "互評逾期（FR-17）、本人刪除自己填的資料（FR-02）、畢業後去識別化與刪除（FR-25）")
call("POST", "/admin/reset", {}, admin, 200)
A, B, admin = login(1), login(2), login("admin@example.edu")
me0 = call("GET", "/me", None, A, 200)[1]
rv = next(c["id"] for c in call("GET", "/cases?member=true", None, A, 200)[1] if c["status"] == "CLOSED" and c["pendingReviews"])
items = lambda: call("GET", f"/cases/{rv}/reviews/pending", None, A, 200)[1]["items"]
due = min(datetime.datetime.fromisoformat(i["dueAt"]) for i in items())
hours_left = (due - datetime.datetime.strptime(call("GET", "/meta", None, None, 200)[1]["now"][:19], "%Y-%m-%dT%H:%M:%S").replace(tzinfo=datetime.timezone.utc)).total_seconds() / 3600
call("POST", "/admin/clock", {"hours": int(hours_left) - 1}, admin, 200)
ok("期限前 1 小時多：還可以給回饋，隊長先送的還沒公開", all(not i["missed"] for i in items()) and resume_tags(me0["id"], B) == {})
call("POST", "/admin/clock", {"hours": 3}, admin, 200)
s, out = call("POST", f"/cases/{rv}/reviews", [{"revieweeId": items()[0]["revieweeId"], "tags": ["RELIABLE"], "matchScore": 5}], A)
ok("過了 72 小時：不能再給；隊長已經送出的照樣公開", all(i["missed"] for i in items()) and s == 409 and sum(resume_tags(me0["id"], B).values()) == 3, out["message"])
sk = skills["簡報設計"]
aw = call("POST", "/me/awards", {"competition": "測試用競賽", "level": "CAMPUS", "rank": "TOP3", "awardDate": "2026-05-01", "skillIds": [sk]}, A, 200)[1]["awards"]
aid = next(x["id"] for x in aw if x["competition"] == "測試用競賽")
cr = call("POST", "/me/credentials", {"type": "PORTFOLIO", "title": "測試用作品", "tier": 2, "proofUrl": "https://example.edu/x", "skillIds": [sk]}, A, 200)[1]["credentials"]
cid = next(x["id"] for x in cr if x["title"] == "測試用作品")
call("DELETE", f"/me/awards/{aid}", None, B); call("DELETE", f"/me/credentials/{cid}", None, B)
mine = call("GET", "/me", None, A, 200)[1]
ok("別人刪不掉我的得獎與作品", any(x["id"] == aid for x in mine["awards"]) and any(x["id"] == cid for x in mine["credentials"]))
call("DELETE", f"/me/awards/{aid}", None, A, 200); call("DELETE", f"/me/credentials/{cid}", None, A, 200)
gid = me0["grades"][0]["id"]; call("DELETE", f"/me/grades/{gid}", None, A, 200)
mine = call("GET", "/me", None, A, 200)[1]
ok("本人可以刪除得獎、作品、修課成績", all(x["id"] != aid for x in mine["awards"]) and all(x["id"] != cid for x in mine["credentials"]) and all(x["id"] != gid for x in mine["grades"]))
students = lambda: call("GET", "/analytics/overview", None, login_admin(), 200)[1]["students"]
def login_admin(): return login("admin@example.edu")
seniors = [n for n in range(1, 51) if call("GET", "/me", None, login(n), 200)[1]["expectedGraduation"] <= "2027-07-31"]      # 大四、碩二等這個夏天畢業的
senior = call("GET", "/me", None, login(seniors[0]), 200)[1]
before = students()
call("POST", "/admin/clock", {"hours": 24 * 330}, login_admin(), 200)          # 2026-12-08 + 330 天 = 2027-11-03：6 月底畢業滿 3 個月、未滿 6 個月
gone = call("GET", f"/users/{senior['id']}", None, login_admin(), 200)[1]
s, _ = call("POST", "/auth/login", {"account": f"student{seniors[0]:03d}@example.edu", "password": PW})
ok("畢業滿 3 個月：姓名與信箱去識別化，不能再登入", gone["name"] == "已離開的成員" and s == 401 and students() == before - len(seniors), f"{before} → {students()} 位學生（{len(seniors)} 位今年夏天畢業）")
ok("還沒畢業的同學不受影響", call("GET", "/me", None, login(next(n for n in range(1, 51) if n not in seniors)), 200)[1]["name"] != "已離開的成員")
call("POST", "/admin/clock", {"hours": 24 * 60}, login_admin(), 200)           # 2028-01-02：滿 6 個月
ok("畢業滿 6 個月：技能等個人資料也刪除", call("GET", f"/users/{senior['id']}", None, login_admin(), 200)[1]["skills"] == [])
admin = login_admin()

step(17, "期限的接縫：邀請逾時才計入回應紀錄（FR-10）、報名截止當天與隔天（FR-04）")
call("POST", "/admin/reset", {}, admin, 200)
admin = login_admin(); B, C, D, E = (login(m["id"]) for m in (meB, meC, meD, meE))
team = call("POST", "/cases", team_in, B, 200)[1]
call("POST", f"/roles/{team['roles'][0]['id']}/engagements", {"direction": "INVITE", "userId": meC["id"]}, B, 200)
r0 = resp_of(C)
call("POST", "/admin/clock", {"hours": 71}, admin, 200); r71 = resp_of(C)
call("POST", "/admin/clock", {"hours": 2}, admin, 200); r73 = resp_of(C)
ok("邀請 71 小時沒回：還不算；73 小時：記一筆未回應", r71 == r0 and r73 == (r0[0], r0[1] + 1), f"（已回應, 未回應）{r0} → {r71} → {r73}")
days = lambda: call("GET", f"/competitions/{comp['id']}", None, D, 200)[1]["daysLeft"]
call("POST", "/admin/clock", {"hours": 24 * days()}, admin, 200)
s, out = call("POST", "/cases", team_in, D); ok("報名截止當天還可以開隊", days() == 0 and s == 200, out.get("message", ""))
call("POST", "/admin/clock", {"hours": 24}, admin, 200)
s, out = call("POST", "/cases", team_in, E); ok("隔天就不能開隊", days() == -1 and s == 409 and code(out) == "COMPETITION_CLOSED", out.get("message", ""))

step(18, "訊息保存期限：隊伍結束滿 90 天清空內容（FR-25；缺陷報告 DEF-004 的回歸測試）")
call("POST", "/admin/reset", {}, admin, 200)
admin = login_admin(); B, C, D = (login(m["id"]) for m in (meB, meC, meD))
team = call("POST", "/cases", team_in, B, 200)[1]; tid, role = team["id"], team["roles"][0]["id"]
eC = call("POST", f"/roles/{role}/engagements", {"direction": "APPLY", "message": "我會畫圖表"}, C, 200)[1]["id"]
eD = call("POST", f"/roles/{role}/engagements", {"direction": "APPLY", "message": "我想一起參加"}, D, 200)[1]["id"]
talk_of = lambda tok, e: next(c for c in call("GET", "/conversations", None, tok, 200)[1] if c["kind"] == "TALK" and c["engagement"]["id"] == e)
group_of = lambda tok: next(c for c in call("GET", "/conversations", None, tok, 200)[1] if c["kind"] == "TEAM" and c["team"]["id"] == tid)
tC, tD = talk_of(C, eC)["id"], talk_of(D, eD)["id"]
bad = call("POST", f"/conversations/{tD}/messages", {"body": "這一則會被檢舉"}, D, 200)[1]
call("POST", f"/messages/{bad['id']}/report", {"reason": "SPAM"}, B, 200)
call("POST", f"/engagements/{eC}/accept", {}, B, 200); call("POST", f"/engagements/{eD}/decline", {}, B, 200)
G = group_of(C)["id"]; call("POST", f"/conversations/{G}/messages", {"body": "群組裡的討論內容"}, B, 200)
call("POST", f"/cases/{tid}/cancel", {}, B, 200)
def relogin():
    global admin, B, C, D
    admin = login_admin(); B, C, D = (login(m["id"]) for m in (meB, meC, meD))
end = messages(C, G); unread0 = group_of(C)["unread"]
ok("隊伍結束時先預告幾天後清空", any(m["kind"] == "SYSTEM" and "90 天後清空" in m["body"] for m in end) and unread0 > 0, end[-1]["body"])
call("POST", "/admin/clock", {"hours": 24 * 90 - 1}, admin, 200); relogin()
ok("89 天又 23 小時：內容都還在", [m["body"] for m in messages(C, G)] == [m["body"] for m in end] and "我會畫圖表" in [m["body"] for m in messages(C, tC)] and not any(m["deleted"] for m in messages(D, tD)))
call("POST", "/admin/clock", {"hours": 2}, admin, 200); relogin()
now_g, now_c, now_d = messages(C, G), messages(C, tC), messages(D, tD)
ok("滿 90 天：群組與洽談的內容都清空，編號、時間、誰傳的留著",
   all(m["deleted"] for m in now_g + now_c) and [(m["id"], m["createdAt"], m["senderId"]) for m in now_g] == [(m["id"], m["createdAt"], m["senderId"]) for m in end]
   and all(m["body"] == ("" if m["kind"] == "TEXT" else "（這則訊息已過保存期限）") for m in now_g + now_c), f"群組 {len(now_g)} 則、洽談 {len(now_c)} 則")
g = group_of(C)
ok("對話列表也看不到內容，清空的訊息不再算未讀", g["lastMessage"]["deleted"] and g["lastMessage"]["body"] == "" and g["unread"] == 0)
ok("申請時附的那句話一起清空", all(e["message"] == "" for e in call("GET", f"/cases/{tid}", None, B, 200)[1]["engagements"]))
ok("被檢舉、還沒處理的那一則先不清", [m["body"] for m in now_d if not m["deleted"]] == ["這一則會被檢舉"])
s, out = call("POST", f"/messages/{now_c[-1]['id']}/report", {"reason": "SPAM"}, B)
s2, _ = call("POST", f"/messages/{next(m['id'] for m in now_g if m['kind'] == 'TEXT')}/report", {"reason": "SPAM"}, C)
ok("已經清空的訊息不能再檢舉", s in (400, 409) and s2 == 409)
rep = next(r for r in call("GET", "/admin/reports", None, admin, 200)[1] if r["messageBody"] == "這一則會被檢舉")
call("POST", f"/admin/reports/{rep['id']}/resolve", {"action": "DISMISS"}, admin, 200); n = call("POST", "/admin/run-jobs", {}, admin, 200)[1]["messageRetention"]
ok("檢舉處理完，下一次排程就清空", n == 1 and all(m["deleted"] for m in messages(D, tD)))
ok("其他隊伍（結束不到 90 天）的對話不受影響", any(not m["deleted"] for c in call("GET", "/conversations", None, login(1), 200)[1] for m in messages(login(1), c["id"])))
call("PUT", "/admin/params", {"params": {"message_retention_days": 0}}, admin, 200); call("POST", "/admin/clock", {"hours": 24 * 200}, admin, 200); relogin()
ok("保存天數設成 0：不清空（刪掉救不回來，設錯時寧可不刪）", call("POST", "/admin/run-jobs", {}, admin, 200)[1]["messageRetention"] == 0
   and any(not m["deleted"] for c in call("GET", "/conversations", None, login(1), 200)[1] for m in messages(login(1), c["id"])))

step("最後", "同時按兩次重置（缺陷報告 DEF-002 的回歸測試）")
with concurrent.futures.ThreadPoolExecutor(2) as ex: twice = list(ex.map(lambda _: call("POST", "/admin/reset", {}, admin), range(2)))
ok("一次成功、一次回 409 說明正在重置，不會鎖死也不會 500", sorted(s for s, _ in twice) == [200, 409] and any(code(o) == "RESET_IN_PROGRESS" for _, o in twice), str([s for s, _ in twice]))
ok("重置後資料完整，可以再重置一次", len(call("GET", "/competitions", None, login(1), 200)[1]) > 0 and call("POST", "/admin/reset", {}, admin)[0] == 200)
print(f"\n全部通過：{len(PASSED)} 項")
