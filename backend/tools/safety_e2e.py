#!/usr/bin/env python3
"""
信箱驗證（FR-01）、檢舉與封鎖（FR-19）、推薦快照（FR-23）、檢舉處理與停權（FR-24）、權重調整器（FR-26）的端到端測試。

需要收信替身（tools/mail_sink.py），後端的寄信主機指到它（有寄信設定、有網址，才會要求驗證信箱）：

  python3 tools/mail_sink.py 8025 8026 &
  APP_MAIL_HOST=localhost APP_MAIL_PORT=8025 APP_MAIL_STARTTLS=false APP_BASE_URL=http://localhost:8080 java -jar target/campus-match-1.0.0.jar
  python3 tools/safety_e2e.py [http://localhost:8080] [http://localhost:8026]

測試開始與結束都會重置示範資料（POST /admin/reset），只能對 Demo 模式的環境執行。只用 Python 標準函式庫。
"""
import base64, json, os, re, socket, sys, time, urllib.error, urllib.parse, urllib.request

ROOT = sys.argv[1] if len(sys.argv) > 1 else "http://localhost:8080"
SINK = sys.argv[2] if len(sys.argv) > 2 else "http://localhost:8026"
BASE = ROOT + "/api/v1"
PW = os.environ.get("APP_DEMO_PASSWORD", "")
if not PW: print("請先設定 APP_DEMO_PASSWORD（示範帳號的密碼）"); sys.exit(2)
PASSED = []
_opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))      # 本機測試不走代理


def http(url, method="GET", body=None, token=None):
    req = urllib.request.Request(url, method=method, data=None if body is None else json.dumps(body).encode())
    req.add_header("Content-Type", "application/json")
    if token: req.add_header("Authorization", "Bearer " + token)
    try:
        with _opener.open(req, timeout=120) as r: status, data = r.status, r.read()
    except urllib.error.HTTPError as e: status, data = e.code, e.read()
    return status, (json.loads(data) if data else None)


def call(method, path, body=None, token=None, expect=None):
    if method == "POST" and path == "/cases" and isinstance(body, dict) and "need" in body and "sizeConfirmed" not in body:
        body = dict(body, sizeConfirmed=True)
    status, out = http(BASE + path, method, body, token)
    if expect is not None and status != expect:
        print(f"FAIL {method} {path} → {status}（預期 {expect}）: {out}"); sys.exit(1)
    return status, out


def login(n): return call("POST", "/auth/login", {"account": n if isinstance(n, str) else "student%03d@example.edu" % n, "password": PW}, expect=200)[1]["token"]
def ok(name, cond, detail=""):
    if not cond: print(f"FAIL {name} {detail}"); sys.exit(1)
    PASSED.append(name); print(f"  ✓ {name}" + (f"　{detail}" if detail else ""))
def step(n, msg): print(f"\n=== {n}：{msg}")
def code(out): return out.get("code") if isinstance(out, dict) else None
def notices(token, type_): return [n for n in call("GET", "/me/notifications", None, token, 200)[1]["items"] if n["type"] == type_]
def say(token, conv, text): return call("POST", f"/conversations/{conv}/messages", {"body": text}, token)
def conv_of(token, engagement_id): return next(c for c in call("GET", "/conversations", None, token, 200)[1] if c["kind"] == "TALK" and c["engagement"]["id"] == engagement_id)
def messages(token, conv): return call("GET", f"/conversations/{conv}/messages", None, token, 200)[1]


SEEN = 0
def take():
    """等後端把排隊的信寄完，回傳上次呼叫之後收信替身新收到的信"""
    global SEEN
    end = time.time() + 20
    while True:
        st = call("GET", "/admin/mail", None, admin, 200)[1]
        if st["queued"] == 0: break
        if time.time() > end: print(f"FAIL 等了 20 秒信還沒寄完：{st}"); sys.exit(1)
        time.sleep(0.05)
    all_ = http(SINK + "/__mails")[1]
    new, SEEN = all_[SEEN:], len(all_)
    return new


class Socket:
    """最小的 WebSocket 用戶端：連線、送 auth，讀回第一則訊框（ready 或 error），之後可以等伺服器斷線"""
    def __init__(self, token):
        u = urllib.parse.urlparse(ROOT)
        self.sock = socket.create_connection((u.hostname, u.port or 80), timeout=10)
        key = base64.b64encode(os.urandom(16)).decode()
        self.sock.sendall((f"GET /ws HTTP/1.1\r\nHost: {u.netloc}\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                           f"Sec-WebSocket-Key: {key}\r\nSec-WebSocket-Version: 13\r\nOrigin: {ROOT}\r\n\r\n").encode())
        head = b""
        while b"\r\n\r\n" not in head: head += self.sock.recv(1)
        if b" 101 " not in head.split(b"\r\n")[0]: print("FAIL WebSocket 連不上"); sys.exit(1)
        data = json.dumps({"type": "auth", "token": token}).encode(); mask = os.urandom(4)
        head = bytes([0x81, 0x80 | len(data)]) if len(data) < 126 else bytes([0x81, 0x80 | 126]) + len(data).to_bytes(2, "big")
        self.sock.sendall(head + mask + bytes(b ^ mask[i % 4] for i, b in enumerate(data)))
        self.first = self.frame()

    def frame(self):
        """讀一則訊框；文字回傳 dict，關閉回傳 ("close", 代碼)，斷線回傳 None"""
        def read(n):
            b = b""
            while len(b) < n:
                part = self.sock.recv(n - len(b))
                if not part: return None
                b += part
            return b
        h = read(2)
        if h is None: return None
        op, n = h[0] & 0x0F, h[1] & 0x7F
        if n == 126: n = int.from_bytes(read(2), "big")
        elif n == 127: n = int.from_bytes(read(8), "big")
        body = read(n) or b""
        if op == 8: return ("close", int.from_bytes(body[:2], "big") if len(body) >= 2 else None)
        if op == 1: return json.loads(body)
        return self.frame()

    def until_closed(self, seconds=10):
        self.sock.settimeout(seconds)
        seen = []
        try:
            while True:
                f = self.frame()
                seen.append(f)
                if f is None or (isinstance(f, tuple) and f[0] == "close"): return seen
        except socket.timeout: return seen + ["timeout"]

    def close(self):
        try: self.sock.close()
        except Exception: pass


admin = login("admin@example.edu")
call("POST", "/admin/reset", {}, admin, 200)
mail = call("GET", "/admin/mail", None, admin, 200)[1]
if not (mail["enabled"] and mail["linksInMail"] and mail["demoAddresses"]):
    print("FAIL 後端要指到本機的收信替身，並設定 APP_BASE_URL（見檔案開頭的說明）", mail); sys.exit(1)
http(SINK + "/__mails", "DELETE")
meta = call("GET", "/meta", None, None, 200)[1]
skills = {s["name"]: s["id"] for s in meta["skills"]}

# ---------------------------------------------------------------------------------------------------------------
step(1, "FR-01 信箱驗證：有寄信設定時，新帳號要點信裡的連結；驗證前不能申請、邀請、傳訊息")
A = login(1)
meA = call("GET", "/me", None, A, 200)[1]
ok("示範帳號都是已驗證（這個版本之前的帳號視為已驗證）", meA["emailVerified"] is True)
dept = meta["departments"][0]["id"]
reg = {"studentNo": "D9990101", "name": "驗證測試生", "email": "Safety.E2E@mail.test", "password": "Safety-E2E-1", "degree": "BACHELOR", "year": 2, "departmentId": dept,
       "expectedGraduation": "2029-06-30", "hoursPerWeek": 8, "consent": True}
new = call("POST", "/auth/register", reg, None, 200)[1]
N = new["token"]
ok("新帳號：還沒驗證", new["user"]["emailVerified"] is False)
got = take()
ok("註冊後寄出一封驗證信，寄給註冊的信箱", len(got) == 1 and got[0]["to"] == ["safety.e2e@mail.test"] and "請驗證你的信箱" in got[0]["subject"], got[0]["subject"] if got else "沒有信")
link = re.search(r"http://\S+/#/verify\?token=([A-Za-z0-9_-]+)", got[0]["text"])
ok("信裡的連結指到網頁的驗證頁，代碼是 43 個字元", link is not None and len(link.group(1)) == 43)
token = link.group(1)
comp = next(c for c in call("GET", "/competitions?status=open", None, A, 200)[1] if "FITI" in c["name"])
WANTED = [{"skillId": skills["簡報設計"], "required": False, "minLevel": 1}, {"skillId": skills["UI/UX 設計"], "required": False, "minLevel": 1}]
team = call("POST", "/cases", {"competitionId": comp["id"], "title": "安全一號", "need": 4, "intro": "測試檢舉與封鎖用的隊伍。", "skills": WANTED}, A, 200)[1]
T, ROLE = team["id"], team["roles"][0]["id"]
s, out = call("POST", f"/roles/{ROLE}/engagements", {"direction": "APPLY", "message": "想加入"}, N)
ok("沒驗證：不能申請（403 EMAIL_NOT_VERIFIED）", s == 403 and code(out) == "EMAIL_NOT_VERIFIED", out["message"])
s, out = call("POST", "/me/verify-email", {}, N)
ok("剛寄過：一分鐘內不能再寄（429）", s == 429 and code(out) == "TOO_SOON", out["message"])
s, out = call("POST", "/auth/verify-email", {"token": "x" * 43})
ok("代碼不對：400 VERIFY_INVALID", s == 400 and code(out) == "VERIFY_INVALID", out["message"])
s, out = call("POST", "/auth/verify-email", {"token": "../../etc"})
ok("代碼格式不對：同一句話", s == 400 and code(out) == "VERIFY_INVALID")
s, out = call("POST", "/auth/verify-email", {"token": token})
ok("點連結（不用登入）：驗證成功", s == 200 and out["verified"] is True)
s, out = call("POST", "/auth/verify-email", {"token": token})
ok("同一封信點第二次：仍然顯示成功", s == 200 and out["verified"] is True)
ok("帳號變成已驗證", call("GET", "/me", None, N, 200)[1]["emailVerified"] is True)
s, out = call("POST", f"/roles/{ROLE}/engagements", {"direction": "APPLY", "message": "想加入"}, N)
ok("驗證之後：不再被信箱驗證擋（是否符合條件由排序引擎決定）", code(out) != "EMAIL_NOT_VERIFIED", f"{s} {code(out)}")
L3 = login(3)                                                                     # 另一支隊伍：一定要會簡報設計，至少中階
must = call("POST", "/cases", {"competitionId": comp["id"], "title": "自評也可以", "need": 2, "intro": "檢查只填技能自評能不能申請。",
                               "skills": [{"skillId": skills["簡報設計"], "required": True, "minLevel": 2}]}, L3, 200)[1]
apply = lambda: call("POST", f"/roles/{must['roles'][0]['id']}/engagements", {"direction": "APPLY", "message": "想加入"}, N)
s1, out1 = apply()
call("PUT", "/me/skills", [{"skillId": skills["簡報設計"], "level": 2, "note": "做過社團成果發表的簡報"}], N, 200)
s2, out2 = apply()
ok("只填技能自評（沒有成績、證照、得獎）就能申請要求中階的隊伍（FR-02）", s1 == 422 and s2 == 200, f"填之前 {s1}、填之後 {s2}")
page = call("GET", f"/people?skillId={skills['簡報設計']}&size=100", None, A, 200)[1]
ok("只填技能自評，以技能找人就找得到（FR-02）", any(p["name"] == "驗證測試生" for p in page["items"]))
call("POST", f"/cases/{must['id']}/cancel", {}, L3, 200)                          # 收掉這支隊伍，後面的步驟不受影響
s, out = call("POST", "/me/verify-email", {}, N)
ok("已驗證再按重新寄送：不寄", s == 200 and out["verified"] is True and out["sent"] is False)
take()

# ---------------------------------------------------------------------------------------------------------------
step(2, "FR-23 推薦快照：申請、邀請的當下各存一份，舊的不覆蓋；隊長重新整理、名單沒變就不多存")
people = []
for n in range(10, 61):
    tok = login(n)
    card = next((x for x in call("GET", f"/cases/wall?competitionId={comp['id']}", None, tok, 200)[1] if x["id"] == T), None)
    if card and card["fit"] and card["fit"]["passed"]: people.append((tok, call("GET", "/me", None, tok, 200)[1]))
    if len(people) == 4: break
ok("找到 4 位可以加入的同學當測試角色", len(people) == 4, "、".join(v[1]["name"] for v in people))
(B, meB), (C, meC), (D, meD), (E, meE) = people
snaps = lambda: call("GET", "/admin/weights", None, admin, 200)[1]["snapshots"]
before = len(snaps())
call("GET", f"/roles/{ROLE}/recommendations", None, A, 200)
call("GET", f"/roles/{ROLE}/recommendations", None, A, 200)
after_view = snaps()
ok("隊長看兩次推薦名單：只多一份 VIEW（第二次名單一樣，不重複存）", len(after_view) == before + 1 and after_view[0]["trigger"] == "VIEW", f"{before} → {len(after_view)}")
first = call("GET", f"/admin/snapshots/{after_view[0]['id']}", None, admin, 200)[1]
eng_b = call("POST", f"/roles/{ROLE}/engagements", {"direction": "APPLY", "message": "E2E 想加入"}, B, 200)[1]
s1 = snaps()[0]
ok("申請建立時存一份 APPLY 快照，連到那一筆申請", s1["trigger"] == "APPLY" and s1["engagementId"] == eng_b["id"], f"#{s1['id']}")
d1 = call("GET", f"/admin/snapshots/{s1['id']}", None, admin, 200)[1]
ok("APPLY 快照裡有申請的人，名次與五個分項都在", any(i["userId"] == meB["id"] and set(json.loads(i["breakdown"])) >= {"S", "T", "R", "P", "C"} for i in d1["items"]),
   f"{len(d1['items'])} 位，候選 {d1['candidates']} 位")
recs = call("GET", f"/roles/{ROLE}/recommendations", None, A, 200)[1]
cand = next((r for r in recs["recommended"] if r["userId"] not in (meB["id"],)), None)
ok("推薦名單上有人可以邀請", cand is not None)
eng_inv = call("POST", f"/roles/{ROLE}/engagements", {"direction": "INVITE", "userId": cand["userId"]}, A, 200)[1]
s2 = snaps()[0]
ok("邀請建立時存一份 INVITE 快照", s2["trigger"] == "INVITE" and s2["engagementId"] == eng_inv["id"])
again = call("GET", f"/admin/snapshots/{after_view[0]['id']}", None, admin, 200)[1]
ok("先前的快照沒有被覆蓋（同一份、內容一樣）", again["items"] == first["items"] and again["createdAt"] == first["createdAt"])

# ---------------------------------------------------------------------------------------------------------------
step(3, "FR-19 檢舉：只能檢舉別人傳的文字訊息；管理員收到通知但不含內容")
talk = conv_of(A, eng_b["id"])["id"]
s, m_b = say(B, talk, "E2E-REPORT-這是一則要被檢舉的訊息")
ok("申請人在洽談對話傳訊息", s == 200)
s, m_a = say(A, talk, "隊長的回覆")
sys_msg = next(m for m in messages(A, talk) if m["kind"] == "SYSTEM")
s, out = call("POST", f"/messages/{m_b['id']}/report", {"reason": "RUDE"}, A); ok("原因不在清單裡：400", s == 400, out["message"])
s, out = call("POST", f"/messages/{m_b['id']}/report", {"reason": "OTHER", "note": "字" * 301}, A); ok("補充說明超過 300 字：400", s == 400)
s, out = call("POST", f"/messages/{m_a['id']}/report", {"reason": "SPAM"}, A); ok("不能檢舉自己的訊息", s == 400, out["message"])
s, out = call("POST", f"/messages/{sys_msg['id']}/report", {"reason": "SPAM"}, A); ok("不能檢舉系統訊息", s == 400, out["message"])
s, out = call("POST", f"/messages/{m_b['id']}/report", {"reason": "SPAM"}, C); ok("不在這個對話的人：找不到訊息（404）", s == 404)
s, rep = call("POST", f"/messages/{m_b['id']}/report", {"reason": "HARASSMENT", "note": "E2E 補充說明"}, A); ok("檢舉成功", s == 200 and rep["status"] == "OPEN")
s, out = call("POST", f"/messages/{m_b['id']}/report", {"reason": "SPAM"}, A); ok("同一則再檢舉一次：409 ALREADY_REPORTED", s == 409 and code(out) == "ALREADY_REPORTED")
n_admin = notices(admin, "REPORT")
ok("管理員收到站內通知，內文不含訊息內容", n_admin and "E2E-REPORT" not in n_admin[0]["body"] + n_admin[0]["title"], n_admin[0]["body"] if n_admin else "")
got = take()
ok("通知管理員的信也不含訊息內容", all("E2E-REPORT" not in m["text"] for m in got), f"{len(got)} 封")

# ---------------------------------------------------------------------------------------------------------------
step(4, "FR-19 封鎖：兩人之間不能再申請、邀請、在洽談對話傳訊息；互相從名單裡消失；對方不會收到通知")
nb = len(call("GET", "/me/notifications", None, B, 200)[1]["items"])
s, out = call("POST", f"/users/{meA['id']}/block", {}, A); ok("不能封鎖自己", s == 400)
s, out = call("POST", f"/users/{meB['id']}/block", {}, A); ok("隊長封鎖申請人；兩人之間等回覆的申請一起取消", s == 200 and out["closedEngagements"] == 1, out)
ok("被封鎖的人沒有收到「被封鎖」的通知", len(call("GET", "/me/notifications", None, B, 200)[1]["items"]) == nb)
eng_state = next(e for e in call("GET", "/me/engagements", None, B, 200)[1] if e["id"] == eng_b["id"])
ok("那一筆申請變成「已取消」", eng_state["status"] == "WITHDRAWN")
cA, cB = call("GET", f"/conversations/{talk}", None, A, 200)[1], call("GET", f"/conversations/{talk}", None, B, 200)[1]
ok("對話：隊長看到「我封鎖了對方」，申請人只看到不能傳", cA["blockedByMe"] is True and cA["canMessage"] is False and cB["blockedByMe"] is False and cB["canMessage"] is False)
s, out = say(B, talk, "還在嗎"); ok("被封鎖的一方不能傳訊息（不說是被封鎖）", s in (403, 409) and "封鎖" not in out["message"], f"{s} {out['message']}")
s, out = call("POST", f"/roles/{ROLE}/engagements", {"direction": "APPLY", "message": "再申請"}, B)
ok("被封鎖的一方不能再申請這支隊伍（不說是被封鎖）", s == 403 and code(out) == "BLOCKED" and "封鎖" not in out["message"], out["message"])
ok("被封鎖的一方在隊伍牆上看不到這支隊伍", all(x["id"] != T for x in call("GET", "/cases/wall", None, B, 200)[1]))
ok("隊長自己的隊伍照常看得到（我的隊伍）", any(x["id"] == T for x in call("GET", "/cases/wall?mine=true", None, A, 200)[1]))
ok("隊長的推薦名單沒有被封鎖的人", all(r["userId"] != meB["id"] for r in call("GET", f"/roles/{ROLE}/recommendations", None, A, 200)[1]["recommended"]))
ok("找同學沒有被封鎖的人", all(p["userId"] != meB["id"] for p in call("GET", f"/people?caseId={T}&size=100", None, A, 200)[1]["items"]))
s, out = call("POST", f"/roles/{ROLE}/engagements", {"direction": "INVITE", "userId": meB["id"]}, A)
ok("隊長封鎖了對方：邀請時說要先解除封鎖", s == 403 and code(out) == "BLOCKED" and "解除封鎖" in out["message"], out["message"])
ok("封鎖名單：隊長的有他，對方的是空的", [b["userId"] for b in call("GET", "/me/blocks", None, A, 200)[1]] == [meB["id"]] and call("GET", "/me/blocks", None, B, 200)[1] == [])
call("DELETE", f"/users/{meB['id']}/block", None, A, 200)
s, out = call("POST", f"/roles/{ROLE}/engagements", {"direction": "APPLY", "message": "解除後再申請"}, B)
ok("解除封鎖之後可以再申請", s == 200, f"{s} {code(out)}")
eng_b2 = out["id"]

# ---------------------------------------------------------------------------------------------------------------
step(5, "FR-24 檢舉處理：管理員只看得到被檢舉的那一則；可以不成立、移除訊息、移除並停權")
s, out = call("GET", "/admin/reports", None, A); ok("學生不能看檢舉清單（403）", s == 403)
reports = call("GET", "/admin/reports", None, admin, 200)[1]
r = next(x for x in reports if x["id"] == rep["id"])
ok("檢舉清單：被檢舉的那一則、誰傳的、誰檢舉的、原因與補充說明", r["messageBody"].startswith("E2E-REPORT") and r["senderId"] == meB["id"] and r["reporterId"] == meA["id"]
   and r["reason"] == "HARASSMENT" and r["note"] == "E2E 補充說明" and r["status"] == "OPEN")
ok("沒有讓管理員瀏覽整段對話的 API", call("GET", f"/admin/conversations/{talk}", None, admin)[0] == 404 and call("GET", f"/conversations/{talk}/messages", None, admin)[0] == 404)
s, out = call("POST", f"/admin/reports/{rep['id']}/resolve", {"action": "BAN"}, admin); ok("處理方式不在清單裡：400", s == 400)
s, out = call("POST", f"/admin/reports/{rep['id']}/resolve", {"action": "SUSPEND"}, admin); ok("停權一定要寫原因", s == 400, out["message"])
ws = Socket(B)
ok("停權前：即時連線正常", ws.first == {"type": "ready", "userId": meB["id"]})
s, out = call("POST", f"/admin/reports/{rep['id']}/resolve", {"action": "SUSPEND", "note": "E2E 多次傳送騷擾訊息"}, admin)
ok("移除訊息並停權", s == 200 and out["closed"] == 1)
seen = ws.until_closed()
ok("停權後：他的即時連線立刻斷開", any(isinstance(f, dict) and f.get("code") == "ACCOUNT_SUSPENDED" for f in seen) and seen[-1] != "timeout", str(seen[-2:]))
ws.close()
s, out = call("GET", "/me", None, B)
ok("停權後：他手上的登入憑證下一個請求就被擋（403 ACCOUNT_SUSPENDED，附原因）", s == 403 and code(out) == "ACCOUNT_SUSPENDED" and "原因：E2E 多次傳送騷擾訊息" in out["reasons"], out["reasons"])
s, out = call("POST", "/auth/login", {"account": meB["email"], "password": PW})
ok("停權後：密碼正確也不能登入", s == 403 and code(out) == "ACCOUNT_SUSPENDED")
s, out = call("POST", "/auth/login", {"account": meB["email"], "password": "wrong-password"})
ok("密碼錯的人看不出帳號被停權", s == 401 and code(out) == "BAD_CREDENTIALS")
ws2 = Socket(B)
ok("停權後：重新連線也被拒絕", isinstance(ws2.first, dict) and ws2.first.get("code") == "ACCOUNT_SUSPENDED"); ws2.close()
ok("連公開的 API 不受影響（說明文字）", call("GET", "/meta/legal", None, B)[0] == 200)
got = take()
mail_b = [m for m in got if m["to"] == [meB["email"]]]
ok("停權通知寄到他的信箱，附原因與聯絡信箱", mail_b and "帳號已停權" in mail_b[0]["subject"] and "E2E 多次傳送騷擾訊息" in mail_b[0]["text"] and "@" in mail_b[0]["text"], mail_b[0]["subject"] if mail_b else "沒有信")
mlist = messages(A, talk)
gone = next(m for m in mlist if m["id"] == m_b["id"])
ok("被檢舉的訊息從對話裡移除（內容不再回給任何人）", gone["removed"] is True and gone["body"] == "")
ok("他還在等回覆的申請一起取消", next(e for e in call("GET", f"/cases/{T}/engagements", None, A, 200)[1] if e["id"] == eng_b2)["status"] == "WITHDRAWN")
ok("檢舉的人收到「已處理」的通知（不說處理結果）", notices(A, "REPORT_DONE") and "停權" not in notices(A, "REPORT_DONE")[0]["body"])
ok("停權的人不出現在推薦名單", all(x["userId"] != meB["id"] for x in call("GET", f"/roles/{ROLE}/recommendations", None, A, 200)[1]["recommended"]))
s, out = call("POST", f"/admin/reports/{rep['id']}/resolve", {"action": "DISMISS"}, admin); ok("同一筆不能處理兩次（409）", s == 409)
ok("停權名單裡有他，附原因與處理人", any(u["id"] == meB["id"] and u["suspendReason"] == "E2E 多次傳送騷擾訊息" and u["suspendedBy"] for u in call("GET", "/admin/users/suspended", None, admin, 200)[1]))
s, out = call("POST", f"/admin/users/{meB['id']}/suspend", {"reason": "再一次"}, admin); ok("已經停權的不能再停權一次（409）", s == 409)
me_admin = call("GET", "/me", None, admin, 200)[1]
s, out = call("POST", f"/admin/users/{me_admin['id']}/suspend", {"reason": "x"}, admin); ok("管理員不能停權自己", s == 400)
found = call("GET", "/admin/users?q=" + urllib.parse.quote(meC["name"]), None, admin, 200)[1]
ok("管理員可以搜尋使用者（姓名、學號、信箱）", any(u["id"] == meC["id"] for u in found))
s, out = call("POST", f"/admin/users/{meC['id']}/suspend", {"reason": ""}, admin); ok("直接停權也要寫原因", s == 400)
s, out = call("POST", f"/admin/users/{meB['id']}/unsuspend", {"reason": "E2E 申訴成立"}, admin); ok("解除停權", s == 200 and out["suspended"] is False)
B = login(meB["email"])
ok("解除之後可以登入、正常使用", call("GET", "/me", None, B)[0] == 200)
logs = call("GET", "/admin/event-logs?limit=200", None, admin, 200)[1]
acts = {(l["entity"], l["action"]) for l in logs}
ok("操作紀錄：檢舉、處理、停權、解除停權都在", {("message_report", "REPORT"), ("message_report", "RESOLVE_SUSPEND"), ("user", "SUSPEND"), ("user", "UNSUSPEND")} <= acts)
s, rep2 = call("POST", f"/messages/{m_a['id']}/report", {"reason": "SPAM"}, B)
ok("另一方向的檢舉", s == 200)
s, out = call("POST", f"/admin/reports/{rep2['id']}/resolve", {"action": "DISMISS", "note": "不成立"}, admin)
ok("檢舉不成立：訊息留著", s == 200 and next(m for m in messages(A, talk) if m["id"] == m_a["id"])["removed"] is False)

# ---------------------------------------------------------------------------------------------------------------
step(6, "FR-26 權重調整器：伺服器擋範圍、預覽名次變化與實際影響力、存檔要寫原因、有紀錄")
st = call("GET", "/admin/weights", None, admin, 200)[1]
ok("目前權重加起來 100%；五組預設組合", sum(w["percent"] for w in st["weights"]) == 100 and [p["key"] for p in st["presets"]] == ["CURRENT", "EQUAL", "SKILL_FIRST", "HALF_CROSS", "DEFAULT"])
ok("有招募中的職缺可以預覽", any(x["roleId"] == ROLE for x in st["roles"]))
s, out = call("GET", "/admin/weights", None, A); ok("學生不能用權重調整器（403）", s == 403)
bad = {"S": 40, "T": 20, "R": 20, "P": 10, "C": 11}
s, out = call("POST", "/admin/weights/preview", {"weights": bad}, admin); ok("預覽也擋總和不是 100", s == 400 and "101%" in out["message"])
s, out = call("POST", "/admin/weights/preview", {"weights": {"S": 40.5, "T": 19.5, "R": 20, "P": 10, "C": 10}}, admin); ok("不是整數：400", s == 400)
skill = {"S": 60, "T": 10, "R": 10, "P": 10, "C": 10}
pv = call("POST", "/admin/weights/preview", {"weights": skill, "roleId": ROLE}, admin, 200)[1]
role_pv = pv["roles"][0]
ok("預覽：第一名有沒有換人、前三名重疊、前十名變動人數、每個人的五個分項",
   {"top1Changed", "top3Overlap", "changedTop10", "people"} <= set(role_pv) and role_pv["people"] and set(role_pv["people"][0]["parts"]) == {"S", "T", "R", "P", "C"},
   f"候選 {role_pv['candidates']} 位，前三重疊 {role_pv['top3Overlap']}，前十變動 {role_pv['changedTop10']}")
shares = sum(v["share"] for v in pv["influence"]["next"].values())
ok("實際影響力的比例加起來是 1", abs(shares - 1) < 0.01 or shares == 0, f"{shares:.3f}")
ok("回放：用快照重算被核准者的名次", set(pv["replay"]) >= {"accepted", "currentAvgRank", "nextAvgRank"})
warn = call("POST", "/admin/weights/preview", {"weights": {"S": 20, "T": 65, "R": 5, "P": 5, "C": 5}}, admin, 200)[1]["warnings"]
ok("技能低於 30%、單一項超過 60%：兩個警告", len(warn) == 2, "／".join(warn))
s, out = call("PUT", "/admin/weights", {"weights": skill}, admin); ok("存檔沒寫原因：400", s == 400)
cur = {w["key"]: w["percent"] for w in st["weights"]}
s, out = call("PUT", "/admin/weights", {"weights": cur, "reason": "沒改"}, admin); ok("沒有變更：400", s == 400)
s, out = call("PUT", "/admin/params", {"weights": {"S": 0.6, "T": 0.1, "R": 0.1, "P": 0.1, "C": 0.1}}, admin); ok("舊的參數頁不能再直接改權重", s == 400)
saved = call("PUT", "/admin/weights", {"weights": skill, "reason": "E2E 期中測試：技能優先"}, admin, 200)[1]
ok("存檔：新權重生效，紀錄裡有舊值、新值、原因、誰", {w["key"]: w["percent"] for w in saved["weights"]} == skill
   and saved["history"][0]["reason"] == "E2E 期中測試：技能優先" and json.loads(saved["history"][0]["old"]) == cur and saved["history"][0]["admin"])
ok("推薦名單用新權重排", abs(call("GET", f"/roles/{ROLE}/recommendations", None, A, 200)[1]["weights"]["s"] - 0.6) < 1e-9)
call("PUT", "/admin/weights", {"weights": {"S": 40, "T": 20, "R": 20, "P": 10, "C": 10}, "reason": "E2E 還原預設"}, admin, 200)
logs = call("GET", "/admin/event-logs?limit=50", None, admin, 200)[1]
ok("權重變更也寫進操作紀錄", sum(1 for l in logs if l["entity"] == "ranking_weights" and l["action"] == "UPDATE") >= 2)
q = call("GET", "/analytics/recommendation-quality", None, admin, 200)[1]
ok("推薦品質改用快照（不再讀會被覆蓋的那張表）", "snapshots" in q and q["snapshots"] >= 4, str(q))

call("POST", "/admin/reset", {}, admin, 200)
print(f"\n全部通過：{len(PASSED)} 項")
