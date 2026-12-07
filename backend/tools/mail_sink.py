#!/usr/bin/env python3
"""
收信替身：測試 Email 通知用。只在本機（127.0.0.1）收信，信放在記憶體裡，不會轉寄到任何地方。

  python3 tools/mail_sink.py [SMTP 埠=8025] [HTTP 埠=8026]

  GET    http://localhost:8026/            收件匣（網頁，每 3 秒更新一次；展示 Email 通知時開著它）
  GET    http://localhost:8026/__mails     收到的信（JSON 陣列：from、to、subject、text、headers…）
  DELETE http://localhost:8026/__mails     清空
  POST   http://localhost:8026/__mode      {"reject": true} 之後每一封都回 554（模擬寄信主機故障）；{"reject": false} 恢復

後端啟動時指到這裡：
  APP_MAIL_HOST=localhost APP_MAIL_PORT=8025 APP_MAIL_STARTTLS=false APP_BASE_URL=http://localhost:8080 java -jar target/campus-match-1.0.0.jar

只用 Python 標準函式庫。smtpd 模組在 Python 3.12 移除了，所以這裡自己處理 SMTP 用到的幾個指令；不支援 STARTTLS 與登入。
"""
import email, email.policy, html, json, socketserver, sys, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

SMTP_PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8025
HTTP_PORT = int(sys.argv[2]) if len(sys.argv) > 2 else 8026
MAILS, LOCK, MODE = [], threading.Lock(), {"reject": False, "rejected": 0}


def address(arg):
    """MAIL FROM:<a@b> SIZE=… → a@b"""
    arg = arg.strip()
    return arg[arg.index("<") + 1:arg.index(">")] if "<" in arg and ">" in arg else arg.split(" ")[0]


def store(sender, recipients, raw):
    msg = email.message_from_bytes(raw, policy=email.policy.default)
    body = msg.get_body(preferencelist=("plain",))
    with LOCK:
        MAILS.append({"from": sender, "to": recipients, "subject": str(msg["subject"] or ""), "headerFrom": str(msg["from"] or ""), "headerTo": str(msg["to"] or ""),
                      "text": body.get_content() if body else "", "contentType": msg.get_content_type(), "charset": msg.get_content_charset(), "multipart": msg.is_multipart(),
                      "headers": {k.lower(): str(v) for k, v in msg.items()}, "bytes": len(raw), "at": time.time()})


class Smtp(socketserver.StreamRequestHandler):
    def reply(self, text):
        self.wfile.write((text + "\r\n").encode()); self.wfile.flush()

    def handle(self):
        self.reply("220 localhost Fomo mail sink")
        sender, recipients = None, []
        while True:
            line = self.rfile.readline()
            if not line: return
            cmd = line.decode("utf-8", "replace").rstrip("\r\n")
            up = cmd.upper()
            if up.startswith("EHLO"): self.reply("250-localhost\r\n250-8BITMIME\r\n250-SMTPUTF8\r\n250 SIZE 10485760")
            elif up.startswith("HELO"): self.reply("250 localhost")
            elif up.startswith("MAIL FROM:"): sender, recipients = address(cmd[10:]), []; self.reply("250 OK")
            elif up.startswith("RCPT TO:"): recipients.append(address(cmd[8:])); self.reply("250 OK")
            elif up == "DATA":
                if sender is None or not recipients: self.reply("503 MAIL FROM and RCPT TO first"); continue
                self.reply("354 End data with <CR><LF>.<CR><LF>")
                lines = []
                while True:
                    part = self.rfile.readline()
                    if not part: return
                    if part in (b".\r\n", b".\n"): break
                    lines.append(part[1:] if part.startswith(b".") else part)       # RFC 5321 第 4.5.2 節：行首多加的那個點要拿掉
                if MODE["reject"]:
                    MODE["rejected"] += 1; self.reply("554 Transaction failed: the sink is in reject mode")
                else:
                    store(sender, recipients, b"".join(lines)); self.reply("250 OK queued")
                sender, recipients = None, []
            elif up == "RSET": sender, recipients = None, []; self.reply("250 OK")
            elif up == "NOOP": self.reply("250 OK")
            elif up == "QUIT": self.reply("221 Bye"); return
            else: self.reply("502 Command not implemented")


class Http(BaseHTTPRequestHandler):
    def send(self, status, payload):
        data = json.dumps(payload, ensure_ascii=False).encode()
        self.send_response(status); self.send_header("Content-Type", "application/json; charset=utf-8"); self.send_header("Content-Length", str(len(data))); self.end_headers()
        self.wfile.write(data)

    def page(self):
        with LOCK: mails = list(reversed(MAILS))
        rows = "".join(f"<article><h2>{html.escape(m['subject'])}</h2><p class=meta>{time.strftime('%H:%M:%S', time.localtime(m['at']))}　寄給 {html.escape('、'.join(m['to']))}　"
                       f"寄件人 {html.escape(m['headerFrom'])}</p><pre>{html.escape(m['text'])}</pre></article>" for m in mails)
        body = ("<!doctype html><html lang=zh-Hant><meta charset=utf-8><meta http-equiv=refresh content=3><meta name=viewport content='width=device-width,initial-scale=1'>"
                "<title>收信替身</title><style>body{font:15px/1.6 system-ui,sans-serif;max-width:760px;margin:24px auto;padding:0 16px;color:#222;background:#faf7f2}"
                "article{background:#fff;border:1px solid #ddd;border-radius:10px;padding:14px 18px;margin:12px 0}h2{font-size:16px;margin:0 0 4px}"
                ".meta{color:#555;font-size:13px;margin:0 0 8px}pre{white-space:pre-wrap;word-break:break-word;font:14px/1.6 ui-monospace,monospace;margin:0}</style>"
                f"<h1>收信替身：{len(mails)} 封</h1><p class=meta>只在這台電腦收信，不會轉寄出去；新的在上面。</p>{rows or '<p>還沒有信。</p>'}</html>").encode()
        self.send_response(200); self.send_header("Content-Type", "text/html; charset=utf-8"); self.send_header("Content-Length", str(len(body))); self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path in ("/", "/index.html"): self.page()
        elif self.path == "/__mails":
            with LOCK: self.send(200, list(MAILS))
        elif self.path == "/__mode": self.send(200, MODE)
        else: self.send(404, {"error": "not found"})

    def do_DELETE(self):
        if self.path != "/__mails": return self.send(404, {"error": "not found"})
        with LOCK: n = len(MAILS); MAILS.clear()
        self.send(200, {"cleared": n})

    def do_POST(self):
        if self.path != "/__mode": return self.send(404, {"error": "not found"})
        try: body = json.loads(self.rfile.read(int(self.headers.get("Content-Length") or 0)) or b"{}")
        except ValueError: return self.send(400, {"error": "bad json"})
        MODE["reject"] = bool(body.get("reject"))
        self.send(200, MODE)

    def log_message(self, *args): pass


class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True


if __name__ == "__main__":
    smtp = Server(("127.0.0.1", SMTP_PORT), Smtp)
    threading.Thread(target=smtp.serve_forever, daemon=True).start()
    http = ThreadingHTTPServer(("127.0.0.1", HTTP_PORT), Http)
    print(f"mail sink：SMTP 127.0.0.1:{SMTP_PORT}，查看 http://127.0.0.1:{HTTP_PORT}/__mails", flush=True)
    try: http.serve_forever()
    except KeyboardInterrupt: pass
