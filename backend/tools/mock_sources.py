#!/usr/bin/env python3
"""
比賽來源的本機測試替身（不是真的網站）。比賽抓取的測試都連到這裡，不會連到任何真實網站。

用法：python3 tools/mock_sources.py 8090 8091 8092 8093
  第一個埠：一般的網站。robots.txt 只排除 /private/。
  第二個埠：內容相同，但 robots.txt 指名不准 CampusMatchBot 讀任何頁面（其他程式可以）。
  第三個埠：內容相同，但 robots.txt 回 503（站方故障）；系統要當成不准讀。
  第四個埠：內容相同，但 robots.txt 轉址到第二個埠的那一份；系統要跟過去讀，並把規則套用在這個埠。

後端要用下面的設定啟動，才會願意連到本機（正式環境不要設 APP_CRAWL_ALLOW_HOSTS）：
  APP_CRAWL_CONTACT=crawl-test@campus.test APP_CRAWL_ALLOW_HOSTS=localhost:8090,localhost:8091,localhost:8092,localhost:8093

頁面：
  /rss.xml            仿教育部 RSS 的格式：開頭有 BOM、標題放在 CDATA、pubDate 是 RFC 822；其中一則沒有連結、一則是相對網址、一則重複
  /atom.xml           Atom
  /events-list/       仿學校單位網站的活動列表；單筆活動是 /events-list/?id=…
  /news/N             RSS 每一則的內頁
  /private/…          robots.txt 排除的路徑
  /blocked /login-wall /rate /gone /boom      403、401、429、404、500
  /pdf /big /slow /big5 /js-list /broken.xml /xxe.xml /empty.xml
  /redir-ok /redir-loop /redir-internal /redir-metadata /redir-offsite
測試用：
  GET  /__requests    收到過的請求（路徑、User-Agent、有沒有帶 Cookie、時間）
  POST /__reset       清空紀錄，RSS 回到原本的內容
  POST /__feed        {"extra": 2} 讓 RSS 多出幾則新的公告（測自動抓取）
"""
import json, sys, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlsplit, parse_qs

LOCK = threading.Lock()
REQUESTS = []
STATE = {"extra": 0}
PORTS = []

CONTACT = "聯絡人：王小明 (04)2451-7250 分機 1234，手機 0912-345-678，信箱 someone@unit.example.org"

NEWS = {
    1: ("115 年全國大專校院智慧創新競賽 開始徵件",
        "<p>主辦單位：教育部資訊及科技教育司。競賽鼓勵跨系組隊，以 Python 與資料分析解決真實場域的問題，決賽要做簡報設計與現場展示。</p>"
        "<p>報名至 2027-01-15 截止，每隊 2 至 4 人，須有一位指導老師。</p><p>首獎獎金 10 萬元。</p>"),
    2: ("教育部公布 115 學年度學雜費政策", "<p>這一則不是比賽。</p>"),
    3: ("全國學生黑客松 報名至 1 月底",
        "<p>兩天一夜的黑客松，題目現場公布。歡迎各系同學組隊參加，一起腦力激盪，不限科系，名額有限，請把握機會，及早完成線上報名手續，逾期不候。</p><p>報名至 2027-01-31 截止。</p>"),
    4: ("校園永續提案徵選活動起跑", "<p>詳見附件。</p>"),
    5: ("部長出席國際教育論壇", "<p>這一則不是比賽。</p>"),
    6: ("青年創業比賽說明會",
        "<p>主辦單位：青年發展署。比賽要寫營運計畫，需要市場調查、財務規劃與簡報設計的能力。</p><p>報名至 2027-02-20 截止，每隊 3 至 5 人。</p>"),
}
EVENTS = {
    "0A1B2C3D4E5F60718293A4B5C6D7E8F9": ("【競賽】逢甲創客松 2027 報名開跑　洽 maker@unit.example.org",
        "<p>48 小時的創客松，需要程式設計、Python 與簡報設計。</p><p>報名至 2027-03-01 截止，每隊 3 至 5 人。</p>"),
    "1A1B2C3D4E5F60718293A4B5C6D7E8F9": ("【演講】AI 與未來工作", "<p>這是演講，不是比賽。</p>"),
    "2A1B2C3D4E5F60718293A4B5C6D7E8F9": ("【徵件】校園微電影徵件比賽", "<p>需要影片剪輯與企劃能力，並以簡報設計說明作品。</p><p>收件至 2027-04-10。</p>"),
    "3A1B2C3D4E5F60718293A4B5C6D7E8F9": ("【課程】Excel 進階班", "<p>這是課程。</p>"),
    "4A1B2C3D4E5F60718293A4B5C6D7E8F9": ("【競賽】全國大專程式設計競賽校內初選", "<p>需要程式設計與演算法能力，使用 Python 或 C++。</p><p>報名至 2027-03-20。</p>"),
}


def page(title, body, head_title=None):
    return (f"<!DOCTYPE html><html lang=\"zh-Hant\"><head><meta charset=\"utf-8\"><title>{head_title or title}｜測試網站</title>"
            f"<style>body{{font-family:sans-serif}}</style><script>var tracker = '<a href=\"/evil\">假的連結 競賽</a>';</script></head>"
            f"<body><nav><a href=\"/about\">關於我們</a> <a href=\"https://example.org/outside\">外站的比賽連結</a></nav>"
            f"<h1>{title}</h1>{body}<div class=\"contact\">{CONTACT}</div><!-- 註解裡的 secret-comment -->"
            f"<footer>Copyright © 測試網站</footer></body></html>")


def rss(port):
    base = f"http://localhost:{port}"
    rows = [
        ("115 年全國大專校院智慧創新競賽 開始徵件", f"{base}/news/1", "Tue, 08 Dec 2026 05:56:00 GMT"),
        ("教育部公布 115 學年度學雜費政策", f"{base}/news/2", "Tue, 08 Dec 2026 03:00:00 GMT"),
        ("全國學生<b>黑客松</b> 報名至 1 月底", f"{base}/news/3", "Mon, 07 Dec 2026 17:30:00 GMT"),              # 標題夾著標籤；格林威治 17:30 是台北隔天
        ("校園永續提案徵選活動起跑", f"{base}/news/4", "Mon, 07 Dec 2026 02:00:00 GMT"),
        ("部長出席國際教育論壇", f"{base}/news/5", "Sun, 06 Dec 2026 02:00:00 GMT"),
        ("青年創業比賽說明會", "news/6", "Sat, 05 Dec 2026 02:00:00 GMT"),                                          # 相對網址
        ("115 年全國大專校院智慧創新競賽 開始徵件（重複）", f"{base}/news/1#top", "Tue, 08 Dec 2026 05:56:00 GMT"),   # 同一個網址：只收一次
        ("沒有連結的比賽公告", None, "Tue, 08 Dec 2026 05:56:00 GMT"),
        ("洽詢 someone@unit.example.org 的創意競賽", f"{base}/news/7", "Fri, 04 Dec 2026 02:00:00 GMT"),            # 標題裡的 Email 要遮掉
    ]
    with LOCK: extra = STATE["extra"]
    for i in range(extra):
        rows.insert(0, (f"新公告 {i + 1}：全國創新應用競賽 第 {i + 1} 梯次", f"{base}/news/{100 + i}", "Wed, 09 Dec 2026 02:00:00 GMT"))
    items = "".join(
        f"<item><title><![CDATA[{t}]]></title>" + (f"<link>{l.replace('&', '&amp;')}</link>" if l else "")
        + f"<description><![CDATA[<p>內文不會被讀取，secret-description</p>]]></description><pubDate>{d}</pubDate></item>" for t, l, d in rows)
    return ("﻿<?xml version=\"1.0\" encoding=\"utf-8\"?><rss version=\"2.0\" xmlns:d1p1=\"http://www.w3.org/2001/XMLSchema-instance\">"
            f"<channel><title>測試網站－即時新聞</title><link>{base}/</link><description>測試</description>{items}</channel></rss>")


def atom(port):
    base = f"http://localhost:{port}"
    return ("<?xml version=\"1.0\" encoding=\"utf-8\"?><feed xmlns=\"http://www.w3.org/2005/Atom\"><title>測試 Atom</title>"
            f"<entry><title>Atom 來源的設計競賽</title><link rel=\"alternate\" href=\"{base}/news/1?from=atom\"/><updated>2026-12-01T09:00:00+08:00</updated></entry>"
            f"<entry><title>Atom 來源的一般公告</title><link href=\"{base}/news/2?from=atom\"/><updated>2026-12-02T09:00:00+08:00</updated></entry></feed>")


def events_list():
    rows = "".join(f"<li class=\"item\"><a class=\"title\" href=\"?id={k}\">{t}</a><span>2026-12-0{i + 1}</span></li>" for i, (k, (t, _)) in enumerate(EVENTS.items()))
    return page("校園活動", f"<ul>{rows}</ul><p><a href=\"mailto:someone@unit.example.org\">寄信給我們 競賽</a> <a href=\"javascript:void(0)\">更多競賽</a> <a href=\"#top\">回到最上面 競賽</a>"
                            f" <a href=\"/events-list/?post_page=2\">下一頁 競賽</a></p>")


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *a): pass

    def out(self, status, body, ctype="text/html; charset=utf-8", headers=None):
        data = body if isinstance(body, bytes) else body.encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", ctype); self.send_header("Content-Length", str(len(data)))
        for k, v in (headers or {}).items(): self.send_header(k, v)
        self.end_headers()
        if self.command != "HEAD": self.wfile.write(data)

    def redirect(self, to): self.out(302, "", headers={"Location": to})

    def do_POST(self):
        raw = self.rfile.read(int(self.headers.get("content-length", 0) or 0)).decode("utf-8")
        if self.path == "/__reset":
            with LOCK: REQUESTS.clear(); STATE["extra"] = 0
            return self.out(200, json.dumps({"ok": True}), "application/json")
        if self.path == "/__feed":
            with LOCK: STATE["extra"] = int(json.loads(raw or "{}").get("extra", 0))
            return self.out(200, json.dumps({"ok": True}), "application/json")
        self.out(404, "not found", "text/plain")

    def do_GET(self):
        port = self.server.server_address[1]
        u = urlsplit(self.path); path = u.path; q = parse_qs(u.query)
        if path == "/__requests":
            with LOCK: return self.out(200, json.dumps(REQUESTS, ensure_ascii=False), "application/json")
        with LOCK:
            REQUESTS.append({"port": port, "path": self.path, "ua": self.headers.get("User-Agent", ""), "cookie": self.headers.get("Cookie"),
                             "auth": self.headers.get("Authorization"), "t": time.time()})
        if path == "/robots.txt":
            kind = PORTS.index(port) if port in PORTS else 0
            if kind == 1: return self.out(200, "User-agent: *\nDisallow:\n\nUser-agent: CampusMatchBot\nDisallow: /\n", "text/plain")
            if kind == 2: return self.out(503, "maintenance", "text/plain")
            if kind == 3: return self.redirect(f"http://localhost:{PORTS[1]}/robots.txt")
            return self.out(200, "# 測試網站\nUser-agent: *\nDisallow: /private/\nAllow: /\n", "text/plain; charset=utf-8")
        if path == "/rss.xml": return self.out(200, rss(port), "text/xml; charset=utf-8")
        if path == "/atom.xml": return self.out(200, atom(port), "application/atom+xml; charset=utf-8")
        if path == "/empty.xml": return self.out(200, "<rss version=\"2.0\"><channel><title>空的</title></channel></rss>", "application/rss+xml")
        if path == "/broken.xml": return self.out(200, "<rss><channel><item><title>沒有關好", "text/xml; charset=utf-8")
        if path == "/xxe.xml":
            return self.out(200, "<?xml version=\"1.0\"?><!DOCTYPE rss [<!ENTITY x SYSTEM \"file:///etc/passwd\">]><rss><channel><item><title>競賽 &x;</title>"
                                 f"<link>http://localhost:{port}/news/1?xxe</link></item></channel></rss>", "text/xml; charset=utf-8")
        if path == "/events-list/":
            if "id" in q:
                e = EVENTS.get(q["id"][0])
                return self.out(200, page(*e)) if e else self.out(404, "not found", "text/plain")
            return self.out(200, events_list())
        if path.startswith("/news/"):
            try: n = int(path.split("/")[2])
            except ValueError: return self.out(404, "not found", "text/plain")
            if n in NEWS: return self.out(200, page(*NEWS[n]))
            if n >= 100: return self.out(200, page(f"全國創新應用競賽 第 {n - 99} 梯次", "<p>需要 Python 與簡報設計。</p><p>報名至 2027-05-01。</p>" + "<p>歡迎各系同學報名參加。</p>" * 3))
            return self.out(404, "not found", "text/plain")
        if path.startswith("/private/"): return self.out(200, page("不公開的頁面", "<p>robots.txt 排除了這裡，secret-private。</p>" * 5))
        if path == "/blocked": return self.out(403, "forbidden", "text/plain")
        if path == "/login-wall": return self.out(401, "login required", "text/plain", {"WWW-Authenticate": "Basic realm=\"test\""})
        if path == "/rate": return self.out(429, "slow down", "text/plain", {"Retry-After": "1"})
        if path == "/gone": return self.out(404, "not found", "text/plain")
        if path == "/boom": return self.out(500, "error", "text/plain")
        if path == "/pdf": return self.out(200, b"%PDF-1.4 fake", "application/pdf")
        if path == "/big": return self.out(200, page("很大的頁面", "<p>" + "競賽" * 200000 + "</p>"))
        if path == "/slow":
            time.sleep(8)
            return self.out(200, page("很慢的頁面", "<p>慢</p>"))
        if path == "/big5":
            html = "<html><head><meta charset=\"big5\"><title>大五碼競賽公告</title></head><body><h1>大五碼競賽公告</h1><p>" + "這一頁用大五碼編碼，需要程式設計能力。" * 4 + "</p></body></html>"
            return self.out(200, html.encode("big5"), "text/html")
        if path == "/js-list": return self.out(200, "<html><head><title>動態載入</title></head><body><div id=\"app\"></div><script>render()</script></body></html>")
        if path == "/redir-ok": return self.redirect("/news/6?via=redirect")
        if path == "/redir-loop": return self.redirect("/redir-loop")
        if path == "/redir-internal": return self.redirect("http://127.0.0.1/admin")
        if path == "/redir-metadata": return self.redirect("http://169.254.169.254/latest/meta-data/")
        if path == "/redir-offsite": return self.redirect("http://offsite.example.org/list")
        if path == "/about": return self.out(200, page("關於我們", "<p>測試網站。</p>"))
        self.out(404, "not found", "text/plain")

    do_HEAD = do_GET


if __name__ == "__main__":
    PORTS.extend(int(a) for a in sys.argv[1:] or ["8090"])
    servers = [ThreadingHTTPServer(("127.0.0.1", p), Handler) for p in PORTS]
    print(f"mock competition sources on http://localhost:{PORTS}  （測試替身，不是真的網站）", flush=True)
    for s in servers[1:]: threading.Thread(target=s.serve_forever, daemon=True).start()
    servers[0].serve_forever()
