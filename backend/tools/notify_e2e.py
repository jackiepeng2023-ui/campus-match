#!/usr/bin/env python3
"""
通知開關與 Email 通知（D93）的端到端測試：兩個開關、隊伍動態的通知、新訊息的提醒信、寄信失敗時不影響操作。

需要收信替身（tools/mail_sink.py），後端的寄信主機指到它：

  python3 tools/mail_sink.py 8025 8026 &
  APP_MAIL_HOST=localhost APP_MAIL_PORT=8025 APP_MAIL_STARTTLS=false APP_BASE_URL=http://localhost:8080 java -jar target/campus-match-1.0.0.jar
  python3 tools/notify_e2e.py [http://localhost:8080] [http://localhost:8026]

APP_BASE_URL 要和第一個參數相同（信裡的連結用它）。測試開始與結束都會重置示範資料（POST /admin/reset），只能對 Demo 模式的環境執行。
只用 Python 標準函式庫。
"""
import base64, json, os, re, socket, sys, time, urllib.error, urllib.parse, urllib.request

ROOT = sys.argv[1] if len(sys.argv) > 1 else "http://localhost:8080"
SINK = sys.argv[2] if len(sys.argv) > 2 else "http://localhost:8026"
BASE = ROOT + "/api/v1"
PW = os.environ.get("APP_DEMO_PASSWORD", "demo1234")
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
    # 開隊要先按「人數確認」（待改進事項 題 5）：測試裡的開隊都當成隊長確認過了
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
def profile(token): return call("GET", "/me", None, token, 200)[1]["profile"]
def switch(token, **kv): return call("PUT", "/me/profile", kv, token, 200)[1]["profile"]
def say(token, conv, text): return call("POST", f"/conversations/{conv}/messages", {"body": text}, token, 200)[1]
def conv_of(token, engagement_id): return next(c for c in call("GET", "/conversations", None, token, 200)[1] if c["kind"] == "TALK" and c["engagement"]["id"] == engagement_id)


SEEN = 0
def take():
    """等後端把排隊的信都寄完，回傳上次呼叫之後收信替身新收到的信。寄信是背景的單一執行緒、依序寄出，所以不用靠等待時間猜。"""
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


def to(mails, me): return [m for m in mails if m["to"] == [me["email"]]]
def brief(mails): return "；".join(f"{m['to'][0].split('@')[0]}←{m['subject'][8:]}" for m in mails) or "沒有信"


class Online:
    """用 WebSocket 連上線（後端依此判斷在不在線上）；只做連線與驗證，不讀後續的訊框"""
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
        buf = b""
        while b'"ready"' not in buf:
            part = self.sock.recv(4096)
            if not part: print("FAIL WebSocket 驗證沒有回 ready"); sys.exit(1)
            buf += part

    def close(self):
        try: self.sock.close()
        except Exception: pass
        time.sleep(1.0)                                             # 讓後端處理完斷線


# ---------------------------------------------------------------------------------------------------------------
admin = login("admin@example.edu")
call("POST", "/admin/reset", {}, admin, 200)
ok("收信替身在執行", http(SINK + "/__mode", "POST", {"reject": False})[0] == 200 and http(SINK + "/__mails", "DELETE")[0] == 200)
meta = call("GET", "/meta", None, None, 200)[1]
skills = {s["name"]: s["id"] for s in meta["skills"]}
GAP = meta["mailMessageGapMinutes"]
before = call("GET", "/admin/mail", None, admin, 200)[1]

step(0, "寄信的設定與狀態")
ok("/meta 告訴網頁這台伺服器會寄信，以及新訊息提醒信的間隔", meta["mailEnabled"] is True and GAP > 0 and meta["pushEnabled"] is False, f"同一個對話 {GAP} 分鐘內一封；手機推播沒有設定")
ok("管理員看得到寄信狀態：只有封數，沒有收件人", before["enabled"] is True and before["linksInMail"] is True and before["queued"] == 0
   and set(before) == {"enabled", "transport", "sent", "failed", "dropped", "queued", "linksInMail", "messageGapMinutes", "demoAddresses"} and before["demoAddresses"] is True
   and before["transport"] in ("smtp", "azure"),
   json.dumps(before, ensure_ascii=False))
A = login(1); meA = call("GET", "/me", None, A, 200)[1]
ok("學生看不到寄信狀態", call("GET", "/admin/mail", None, A)[0] == 403)
ok("/me 告訴網頁通知信會寄到這個帳號（寄信主機是本機的收信替身，示範帳號也寄）", meA["emailNotifications"] is True)

step(1, "兩個通知開關：預設開啟，存得進去，只改送出的那一個")
p0 = profile(A)
ok("示範帳號兩個開關都預設開啟", p0["notifyTeam"] is True and p0["notifyMessage"] is True)
p1 = switch(A, notifyTeam=False)
ok("關掉「隊伍動態」：只動這一個欄位", p1 == dict(p0, notifyTeam=False))
p2 = switch(A, notifyMessage=False, notifyTeam=True)
ok("兩個開關可以一起送", p2 == dict(p0, notifyMessage=False))
ok("重新登入後還在", profile(login(1))["notifyMessage"] is False)
s, out = call("PUT", "/me/profile", {"notifyTeam": "abc"}, A); ok("不是布林值不收", s == 400, out["message"])
ok("改其他欄位不會動到通知開關", switch(A, intro="通知測試")["notifyMessage"] is False and switch(A, intro="", notifyMessage=True) == p0)
dept = meta["departments"][0]["id"]
reg = {"studentNo": "D9990001", "name": "通知測試生", "email": "Notify.E2E@mail.test", "password": "Notify-E2E-1", "degree": "BACHELOR", "year": 2, "departmentId": dept,
       "expectedGraduation": "2029-06-30", "hoursPerWeek": 8, "consent": True}
for bad in ("沒有小老鼠", "a@b", "a b@mail.test", "a@@mail.test", "a@mail..test"):
    s, out = call("POST", "/auth/register", dict(reg, email=bad)); ok(f"註冊：信箱「{bad}」格式不對不收", s == 400 and "Email" in out["message"], out["message"])
new = call("POST", "/auth/register", reg, None, 200)[1]
ok("新註冊的帳號兩個開關也預設開啟；信箱存成小寫", new["user"]["profile"]["notifyTeam"] is True and new["user"]["profile"]["notifyMessage"] is True
   and new["user"]["email"] == "notify.e2e@mail.test")
s, out = call("POST", "/auth/register", dict(reg, studentNo="D9990002", email=" NOTIFY.e2e@MAIL.test "))
ok("同一個信箱換大小寫、前後加空白再註冊：回「已註冊」", s == 409 and code(out) == "DUPLICATE", out["message"])
got = take()
ok("註冊只寄一封信：信箱驗證信（FR-01），不是通知信", len(got) == 1 and "請驗證你的信箱" in got[0]["subject"] and "/#/verify?token=" in got[0]["text"], brief(got))

step(2, "開隊、申請：固定會通知的事寄信，申請附的那句話不另外提醒")
comp = next(c for c in call("GET", "/competitions?status=open", None, A, 200)[1] if "FITI" in c["name"])
ok("測試用的比賽每隊可以到 5 人", comp["teamMax"] >= 5 and comp["teamMin"] <= 3, f"{comp['name']}：{comp['teamMin']}–{comp['teamMax']} 人")
WANTED = [{"skillId": skills["簡報設計"], "required": False, "minLevel": 1}, {"skillId": skills["UI/UX 設計"], "required": False, "minLevel": 1}]
team = call("POST", "/cases", {"competitionId": comp["id"], "title": "通知一號", "need": 4, "intro": "測試通知用的隊伍。", "skills": WANTED}, A, 200)[1]
T, ROLE = team["id"], team["roles"][0]["id"]
GROUP = call("GET", f"/cases/{T}/conversation", None, A, 200)[1]["conversationId"]
ok("開隊（含隊伍群組的第一則系統訊息）不寄信", take() == [])
people = []
for n in range(10, 61):
    tok = login(n)
    card = next((x for x in call("GET", f"/cases/wall?competitionId={comp['id']}", None, tok, 200)[1] if x["id"] == T), None)
    if card and card["fit"] and card["fit"]["passed"]: people.append((tok, call("GET", "/me", None, tok, 200)[1]))
    if len(people) == 6: break
ok("找到 6 位可以加入的同學當測試角色", len(people) == 6, "、".join(v[1]["name"] for v in people))
(B, meB), (C, meC), (D, meD), (E, meE), (F, meF), (G, meG) = people
NOTE = "E2E-NOTE-申請時附的那句話"
eng_b = call("POST", f"/roles/{ROLE}/engagements", {"direction": "APPLY", "message": NOTE}, B, 200)[1]
got = take()
ok("有人申請：隊長收到一封信，內容和站內通知相同", len(got) == 1 and got[0]["to"] == [meA["email"]] and got[0]["subject"] == "[Fomo鬆] 有人想加入你的隊伍"
   and notices(A, "APPLY")[0]["body"] in got[0]["text"] and got[0]["text"].startswith(meA["name"] + " 你好："), brief(got))
ok("信裡的連結回到站內的同一頁", f"到 Fomo鬆 查看：{ROOT}/#/messages?e={eng_b['id']}\n" in got[0]["text"] and notices(A, "APPLY")[0]["link"] == f"/messages?e={eng_b['id']}")
ok("申請附的那句話與洽談對話的系統訊息不另外寄「你有新訊息」，信裡也沒有那句話", NOTE not in got[0]["text"] and conv_of(A, eng_b["id"])["unread"] == 2)
h = got[0]["headers"]
if got[0].get("via") == "acs":      # 後端改用 Azure 寄信 API（APP_MAIL_ACS_CONNECTION_STRING）：信頭由 Azure 產生，這裡只看寄出的欄位
    ok("Azure 寄法：純文字、只有一位收件人、寄件人是設定的地址", got[0]["text"] and got[0]["to"] == [meA["email"]] and "@" in (got[0]["from"] or ""), got[0]["from"])
else:
    ok("信是純文字、UTF-8，標成系統自動寄出，只有一位收件人", got[0]["contentType"] == "text/plain" and got[0]["charset"].lower() == "utf-8" and not got[0]["multipart"]
       and h["auto-submitted"] == "auto-generated" and h["x-auto-response-suppress"] == "All" and "cc" not in h and "bcc" not in h and got[0]["headerTo"] == meA["email"]
       and "Fomo鬆" in got[0]["headerFrom"] and got[0]["from"] in got[0]["headerFrom"], got[0]["headerFrom"])
ok("信尾說明哪些通知可以關、哪些固定會通知", "「隊伍動態」與「新訊息」的通知可以在「個人管理中心 › 帳號設定」關掉；申請、邀請與報名截止提醒固定會通知。" in got[0]["text"]
   and "請不要直接回覆" in got[0]["text"])
call("POST", f"/engagements/{eng_b['id']}/accept", {}, A, 200)
got = take()
ok("接受申請：申請人收到「成為隊友了」；隊上還沒有其他人，沒有隊伍動態", len(got) == 1 and got[0]["to"] == [meB["email"]] and got[0]["subject"] == "[Fomo鬆] 成為隊友了"
   and f"{ROOT}/#/cases/{T}\n" in got[0]["text"] and notices(A, "MEMBER_JOINED") == [] and notices(B, "MEMBER_JOINED") == [], brief(got))

step(3, "隊伍動態：有人加入")
inv_c = call("POST", f"/roles/{ROLE}/engagements", {"direction": "INVITE", "userId": meC["id"], "message": "E2E-NOTE-邀請時附的話"}, A, 200)[1]
got = take()
ok("邀請：被邀請的人收到一封信", len(got) == 1 and got[0]["to"] == [meC["email"]] and got[0]["subject"] == "[Fomo鬆] 收到組隊邀請" and "E2E-NOTE" not in got[0]["text"], brief(got))
call("POST", f"/engagements/{inv_c['id']}/accept", {}, C, 200)
got = take()
joined = notices(B, "MEMBER_JOINED")
ok("被邀請的人接受：隊長收到「成為隊友了」，原本的隊友收到「有新隊友加入」", len(got) == 2 and to(got, meA)[0]["subject"] == "[Fomo鬆] 成為隊友了"
   and to(got, meB)[0]["subject"] == "[Fomo鬆] 有新隊友加入" and f"{meC['name']} 加入了「通知一號」" in to(got, meB)[0]["text"], brief(got))
ok("站內通知也有，連到隊伍頁；加入的人與隊長沒有這一則", len(joined) == 1 and joined[0]["title"] == "有新隊友加入" and joined[0]["body"] == f"{meC['name']} 加入了「通知一號」"
   and joined[0]["link"] == f"/cases/{T}" and notices(A, "MEMBER_JOINED") == [] and notices(C, "MEMBER_JOINED") == [])
ok("關掉「隊伍動態」", switch(B, notifyTeam=False)["notifyTeam"] is False)
eng_d = call("POST", f"/roles/{ROLE}/engagements", {"direction": "APPLY"}, D, 200)[1]
call("POST", f"/engagements/{eng_d['id']}/accept", {}, A, 200)
got = take()
ok("再有人加入：關掉的人沒有信也沒有站內通知，沒關的人照常", [m["subject"][8:] for m in to(got, meA)] == ["有人想加入你的隊伍"] and [m["subject"][8:] for m in to(got, meD)] == ["成為隊友了"]
   and [m["subject"][8:] for m in to(got, meC)] == ["有新隊友加入"] and to(got, meB) == [] and len(got) == 3 and len(notices(B, "MEMBER_JOINED")) == 1
   and len(notices(C, "MEMBER_JOINED")) == 1, brief(got))
ok("關掉的人在隊伍群組仍然看得到這件事（未讀的系統訊息）", any(c["id"] == GROUP and c["unread"] >= 1 for c in call("GET", "/conversations", None, B, 200)[1]))

step(4, "隊伍動態：有人退出、隊長請人離開")
call("POST", f"/cases/{T}/leave", {}, D, 200)
got = take()
ok("隊友退出：隊長與其他隊友收到「有隊友退出」；關掉的人、退出的人沒有", len(got) == 2 and all(m["subject"] == "[Fomo鬆] 有隊友退出" and f"{meD['name']} 退出了「通知一號」" in m["text"] for m in got)
   and len(to(got, meA)) == 1 and len(to(got, meC)) == 1 and len(notices(A, "MEMBER_LEFT")) == 1 and len(notices(C, "MEMBER_LEFT")) == 1
   and notices(B, "MEMBER_LEFT") == [] and notices(D, "MEMBER_LEFT") == [], brief(got))
ok("打開「隊伍動態」之後，之前的不會補發", switch(B, notifyTeam=True)["notifyTeam"] is True and take() == [] and notices(B, "MEMBER_LEFT") == [] and len(notices(B, "MEMBER_JOINED")) == 1)
call("DELETE", f"/cases/{T}/members/{meC['id']}", None, A, 200)
got = take()
left = notices(B, "MEMBER_LEFT")
ok("隊長請人離開：對方收到「你已離開隊伍」，其他隊友收到「有隊友離開隊伍」，隊長自己沒有", len(got) == 2 and to(got, meC)[0]["subject"] == "[Fomo鬆] 你已離開隊伍"
   and to(got, meB)[0]["subject"] == "[Fomo鬆] 有隊友離開隊伍" and len(left) == 1 and left[0]["body"] == f"隊長調整了「通知一號」的名單，{meC['name']} 已不在這支隊伍"
   and len(notices(A, "MEMBER_LEFT")) == 1 and len(notices(C, "MEMBER_REMOVED")) == 1, brief(got))
switch(B, notifyTeam=False, notifyMessage=False)
call("POST", f"/cases/{T}/form", {}, A, 200)
got = take()
ok("兩個開關都關掉，成隊這種固定會通知的事照樣寄", len(got) == 1 and got[0]["to"] == [meB["email"]] and got[0]["subject"] == "[Fomo鬆] 成隊了" and len(notices(B, "FORMED")) == 1, brief(got))
switch(B, notifyTeam=True, notifyMessage=True)

step(5, "新訊息的提醒：不在線上才寄、不放內容、同一個對話在間隔內只寄一封")
SECRET = "E2E-SECRET-這句話不可以出現在信裡"
m1 = say(A, GROUP, SECRET + " 1")
got = take()
ok("隊長在隊伍群組傳訊息：不在線上的隊友收到一封「你有新訊息」，傳的人自己沒有", len(got) == 1 and got[0]["to"] == [meB["email"]] and got[0]["subject"] == "[Fomo鬆] 你有新訊息", brief(got))
ok("信裡沒有訊息內容，也沒有是誰傳的；連結到那個對話", SECRET not in got[0]["text"] and meA["name"] not in got[0]["text"] and "信裡不放訊息內容" in got[0]["text"]
   and f"到 Fomo鬆 查看：{ROOT}/#/messages/{GROUP}\n" in got[0]["text"] and f"同一個對話 {GAP} 分鐘內只會寄一封提醒。" in got[0]["text"])
ok("新訊息不寫站內通知，未讀數在對話列表上", not any("訊息" in n["title"] for n in call("GET", "/me/notifications", None, B, 200)[1]["items"])
   and next(c for c in call("GET", "/conversations", None, B, 200)[1] if c["id"] == GROUP)["unread"] >= 1)
say(A, GROUP, SECRET + " 2"); say(A, GROUP, SECRET + " 3")
ok(f"{GAP} 分鐘內同一個對話再傳兩則：不再寄", take() == [])
say(B, GROUP, SECRET + " 4")
got = take()
ok("換隊友傳：隊長收到他在這個對話的第一封（間隔是每個人各算各的）", len(got) == 1 and got[0]["to"] == [meA["email"]] and got[0]["subject"] == "[Fomo鬆] 你有新訊息", brief(got))
team2 = call("POST", "/cases", {"competitionId": comp["id"], "title": "通知二號", "need": 2, "intro": "第二支測試隊伍。", "skills": WANTED}, C, 200)[1]
ROLE2 = team2["roles"][0]["id"]
eng_f = call("POST", f"/roles/{ROLE2}/engagements", {"direction": "APPLY"}, F, 200)[1]
TALK_F = conv_of(F, eng_f["id"])["id"]
ok("（準備）F 申請加入第二支隊伍", [m["subject"][8:] for m in take()] == ["有人想加入你的隊伍"])
ws = Online(F)
say(C, TALK_F, SECRET + " 5")
ok("對方在線上：不寄信", take() == [])
ws.close()
say(C, TALK_F, SECRET + " 6")
got = take()
ok("對方離線之後再傳：寄一封", len(got) == 1 and got[0]["to"] == [meF["email"]] and got[0]["subject"] == "[Fomo鬆] 你有新訊息" and f"/#/messages/{TALK_F}\n" in got[0]["text"], brief(got))
eng_g = call("POST", f"/roles/{ROLE2}/engagements", {"direction": "APPLY"}, G, 200)[1]
TALK_G = conv_of(G, eng_g["id"])["id"]
take()
pg = switch(G, notifyMessage=False)
ok("關掉「新訊息」，「隊伍動態」不受影響", pg["notifyMessage"] is False and pg["notifyTeam"] is True)
say(C, TALK_G, SECRET + " 7")
ok("關掉的人不在線上也不寄；訊息頁的未讀數照常", take() == [] and conv_of(G, eng_g["id"])["unread"] >= 1)
switch(G, notifyMessage=True)
say(C, TALK_G, SECRET + " 8")
got = take()
ok("重新打開之後的下一則就寄（之前沒寄過，不受間隔限制）", len(got) == 1 and got[0]["to"] == [meG["email"]], brief(got))
call("POST", f"/engagements/{eng_g['id']}/decline", {}, C, 200)
got = take()
ok("關掉「新訊息」不影響固定會通知的事：婉拒照樣寄", [m["subject"][8:] for m in got] == ["對方婉拒了"] and got[0]["to"] == [meG["email"]], brief(got))

step(6, "寄信主機故障：操作照常，站內通知照常，只記錄失敗")
st0 = call("GET", "/admin/mail", None, admin, 200)[1]
http(SINK + "/__mode", "POST", {"reject": True})
inv_e = call("POST", f"/roles/{ROLE2}/engagements", {"direction": "INVITE", "userId": meE["id"]}, C, 200)[1]
got = take()
st1 = call("GET", "/admin/mail", None, admin, 200)[1]
ok("邀請照樣成立、站內通知照樣有；沒有信，失敗數加一", inv_e["status"] == "PENDING" and len(notices(E, "INVITE")) == 1 and got == [] and st1["failed"] == st0["failed"] + 1 and st1["sent"] == st0["sent"],
   f"失敗 {st0['failed']} → {st1['failed']}")
http(SINK + "/__mode", "POST", {"reject": False})
call("POST", f"/engagements/{inv_e['id']}/withdraw", {}, C, 200)
got = take()
ok("寄信主機恢復後，新的通知照常寄；失敗的那一封不重寄", [m["subject"][8:] for m in got] == ["對方取消了"] and got[0]["to"] == [meE["email"]], brief(got))

step("6b", "帳號的語言是英文：通知信用英文寫；站內通知在資料庫裡仍然是中文（3.1 第 5 批）")
T = lambda m: m["text"].replace("\r\n", "\n")          # 信的換行是 CRLF（7bit 傳送時）；比對內容時統一成 LF
ok("帳號一開始沒有選過語言；只能存 zh-TW 或 en", call("GET", "/me", None, E, 200)[1]["locale"] is None and call("PUT", "/me/locale", {"locale": "ja"}, E)[0] == 400)
ok("把 E 的語言存成 en", call("PUT", "/me/locale", {"locale": "en"}, E, 200)[1] == {"locale": "en"} and call("GET", "/me", None, E, 200)[1]["locale"] == "en")
inv_en = call("POST", f"/roles/{ROLE2}/engagements", {"direction": "INVITE", "userId": meE["id"]}, C, 200)[1]
got = take()
ok("邀請 E：信的主旨與內文是英文，隊名照原文", len(got) == 1 and got[0]["to"] == [meE["email"]] and got[0]["subject"] == "[Fomo鬆] You received a team invitation"
   and T(got[0]).startswith(f"Hi {meE['name']},\n\nYou received a team invitation\n“{team2['title']}” invited you to join. You can chat first before deciding whether to accept\n\n"), repr(T(got[0])[:200]) if got else brief(got))
ok("連結、信尾也是英文；信裡沒有殘留的中文句子（只剩隊名與 Fomo鬆）", f"View it on Fomo鬆: {ROOT}/#/messages?e={inv_en['id']}\n" in T(got[0]) and "This email is a system notification from Fomo鬆" in T(got[0])
   and not re.search(r"[\u3400-\u9fff]", T(got[0]).replace(team2["title"], "").replace(meE["name"], "").replace("Fomo鬆", "")))
n_e = notices(E, "INVITE")[0]
ok("站內通知存的還是中文（英文是顯示的時候才換的）", n_e["title"] == "收到組隊邀請" and "邀請你加入" in n_e["body"])
call("POST", "/auth/login", {"account": meE["email"], "password": PW}, expect=200)
say(C, conv_of(C, inv_en["id"])["id"], "E2E-SECRET 英文信測試")
got = take()
ok("新訊息的提醒信也是英文，一樣不放訊息內容", len(got) == 1 and got[0]["to"] == [meE["email"]] and got[0]["subject"] == "[Fomo鬆] You have a new message" and "The email does not include the message text." in T(got[0])
   and "E2E-SECRET" not in T(got[0]) and f"At most one reminder is sent per conversation every {GAP} minutes." in T(got[0]), brief(got))
call("POST", f"/engagements/{inv_en['id']}/withdraw", {}, C, 200)
got = take()
ok("取消邀請：英文帳號收到英文的信；中文帳號的信不受影響", [m["subject"][8:] for m in got] == ["They canceled"] and "was canceled by the other side" in T(got[0]), brief(got))
ok("改回繁體中文之後，下一封信就是中文", call("PUT", "/me/locale", {"locale": "zh-TW"}, E, 200)[1] == {"locale": "zh-TW"})
inv_zh = call("POST", f"/roles/{ROLE2}/engagements", {"direction": "INVITE", "userId": meE["id"]}, C, 200)[1]
got = take()
ok("中文的信和以前一樣", len(got) == 1 and got[0]["subject"] == "[Fomo鬆] 收到組隊邀請" and T(got[0]).startswith(f"{meE['name']} 你好：\n\n收到組隊邀請\n"), brief(got))
call("POST", f"/engagements/{inv_zh['id']}/withdraw", {}, C, 200); take()

step(7, "全部的信一起檢查")
all_ = http(SINK + "/__mails")[1]
st = call("GET", "/admin/mail", None, admin, 200)[1]
emails = {m["email"] for m in (meA, meB, meC, meD, meE, meF, meG)} | {new["user"]["email"]}      # 加上註冊測試帳號：它收到一封信箱驗證信（FR-01）
ok("寄出的封數和收信替身收到的一致", st["sent"] - before["sent"] == len(all_) and st["dropped"] == before["dropped"], f"{len(all_)} 封")
ok("每一封都只寄給一位、而且是那位同學註冊的信箱", all(len(m["to"]) == 1 and m["to"][0] in emails for m in all_))
ok("沒有任何一封帶著聊天內容或申請、邀請時附的話", not any("E2E-SECRET" in m["text"] or "E2E-NOTE" in m["text"] or "E2E-" in m["subject"] for m in all_))
ok("每一封都有回到站內的連結，沒有其他網址", all(re.findall(r"https?://\S+", m["text"]) == [next(iter(re.findall(re.escape(ROOT) + r"/#/\S+", m["text"])), None)] for m in all_))
ok("每一封的主旨都以 [Fomo鬆] 開頭，沒有學號與信箱", all(m["subject"].startswith("[Fomo鬆] ") and "@" not in m["text"] and not re.search(r"D\d{7}", m["text"]) for m in all_))
kinds = sorted({m["subject"][8:] for m in all_})
ok("這次測試寄過的通知種類", len(kinds) >= 9, "、".join(kinds))

call("POST", "/admin/reset", {}, admin, 200)
print(f"\n全部通過：{len(PASSED)} 項")
