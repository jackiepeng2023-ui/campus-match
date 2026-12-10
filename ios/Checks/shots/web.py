"""把網頁版在手機寬度拍下來，和 App 的畫面快照逐頁對照（App 要和網頁長得一樣）。

capture.py 加上 --web <資料夾> 時，在每位示範同學的時間點呼叫這裡：同一份資料、同一步，網頁也拍一張。
畫面大小用 iPhone 16 Pro 扣掉上下安全區之後的範圍（402 × 778），螢幕密度和 iPhone 一樣是三倍；一般頁面拍整頁，開著彈窗的和訊息頁拍看得到的範圍（彈窗裡面往下捲著拍）。
密度要用瀏覽器的啟動參數給（--force-device-scale-factor）：只在分頁上模擬的話，瀏覽器排版時還是當成一倍，1.5px 的框線會被捨去成 1px，
每個有框的元件都比 iPhone 上小 0.67px，並排的東西會在不同的地方換行。
只有 App 才有的畫面（API 伺服器設定）不拍。需要 Python 的 playwright 與 Chromium。
"""
import json, os, re, urllib.parse

FIXTURES = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures")

WIDTH, HEIGHT, SCALE = 402, 778, 3

# 相鄰的全形標點（「）、」「」（」這種）Chromium 會擠成半形（CSS 的 text-spacing-trim，預設就開），但只有字體帶 halt 或 chws 這兩個 OpenType 功能時才做。
# 這台 Linux 上顯示中文的是 Noto Sans CJK（有），所以會擠；iPhone、Mac 上是蘋方，沒有這兩個功能（DevShots 把蘋方的功能表記在 DONE.json 的 fontFeatures；
# 00-metrics-4 也量過：打開之後每一句的寬度都沒變），Safari 也還沒有這個屬性——在 Apple 的裝置上用瀏覽器看網頁，標點不會擠。
# 所以拍參考圖時把它關掉，長句子換行的位置才接近在 Apple 裝置上看到的網頁；不關的話，每一段有連續標點的字，網頁都會比 App 少一兩行。
# 只影響這裡開的瀏覽器分頁，網頁的程式沒有動。
NO_PUNCT_TRIM = "document.addEventListener('DOMContentLoaded', () => { const s = document.createElement('style'); s.textContent = 'html { text-spacing-trim: space-all; }'; document.head.appendChild(s) })"


class Web:
    def __init__(self, origin, out):
        from playwright.sync_api import sync_playwright
        self.origin, self.out = origin, out
        os.makedirs(out, exist_ok=True)
        for f in os.listdir(out):
            if f.endswith(".png"): os.remove(os.path.join(out, f))
        self.pw = sync_playwright().start()
        self.browser = self.pw.chromium.launch(args=["--force-device-scale-factor=%d" % SCALE])
        self.done, self.problems, self.geometry = [], [], {}

    def close(self):
        with open(os.path.join(self.out, "web.json"), "w", encoding="utf-8") as f: json.dump(self.geometry, f, ensure_ascii=False, indent=1)      # 每一步拍了哪幾張、彈窗捲到哪裡（compare.py 接圖用）
        self.browser.close(); self.pw.stop()

    def shoot(self, step, token, info):
        """拍一步。info：這一步要用到、網頁上只能用文字找的東西（隊名、AI 助理的對話排在第幾個）"""
        name, flags = step["name"], step.get("flags", [])
        if name in self.done or any(f == "server" or f.startswith("metrics") for f in flags): return      # 只有 App 才有的畫面、量字高的那幾步，網頁不拍
        en = step.get("lang") == "en"
        ctx = self.browser.new_context(viewport={"width": WIDTH, "height": HEIGHT}, device_scale_factor=SCALE, locale="en-US" if en else "zh-TW",
                                       timezone_id="Asia/Taipei", is_mobile=True, has_touch=True)
        view = "list" if "list" in flags else "card" if "card" in flags else None          # 框框式／表列式：和 App 一樣記在 fomo.view.<頁>
        ctx.add_init_script("try { localStorage.setItem('fomo.lang', %r); sessionStorage.setItem('fomo.lang.chosen', '1'); %s; %s } catch (e) {}" % (
            "en" if en else "zh-TW", "localStorage.setItem('token', %r)" % token if token else "localStorage.removeItem('token')",
            "; ".join("localStorage.setItem('fomo.view.%s', %r)" % (page, view) for page in ("competitions", "teams", "people", "teachers")) if view else "0"))
        ctx.add_init_script(NO_PUNCT_TRIM)
        page = ctx.new_page()
        page.route("**/api/v1/**", lambda route: self.guard(route, step.get("persona"), info.get("fixtures") or {}, name))
        try:
            page.goto(self.origin + "/#" + (step.get("link") or "/login"))
            page.wait_for_load_state("networkidle")
            self.act(page, step, flags, info)
            page.wait_for_load_state("networkidle")
            page.wait_for_timeout(350)
            page.evaluate("document.fonts.ready")
            if page.locator(".modal").count():                      # 彈窗：從頭開始，一次往下捲八成，拍到底
                box = "(() => { const m = document.querySelector('.modal'), r = m.getBoundingClientRect(); return { x: r.left + m.clientLeft, y: r.top + m.clientTop, w: m.clientWidth, h: m.clientHeight, offset: m.scrollTop, content: m.scrollHeight } })()"
                page.evaluate("document.querySelector('.modal').scrollTop = 0")
                shots = []
                for i in range(40):
                    page.wait_for_timeout(120)
                    file = "%s-%d.png" % (name, i + 1)
                    page.screenshot(path=os.path.join(self.out, file))
                    shots.append(dict(page.evaluate(box), file=file))
                    moved = page.evaluate("() => { const m = document.querySelector('.modal'); const y = m.scrollTop; m.scrollTop = y + m.clientHeight * 0.8; return m.scrollTop > y + 1 }")
                    if not moved: break
                self.geometry[name] = {"kind": "modal", "shots": shots}
            elif page.locator(".msg-page").count():                 # 訊息頁的高度跟著畫面：拍看得到的範圍
                page.screenshot(path=os.path.join(self.out, name + ".png"))
                self.geometry[name] = {"kind": "view", "height": HEIGHT}
            else:                                                   # 其餘拍整頁：把畫面拉到和內容一樣高再拍，底部選單才會在最下面，不會蓋在中間
                page.evaluate("window.scrollTo(0, 0)")
                tall = page.evaluate("document.documentElement.scrollHeight")
                page.set_viewport_size({"width": WIDTH, "height": max(HEIGHT, tall)})
                page.wait_for_timeout(150)
                page.screenshot(path=os.path.join(self.out, name + ".png"))
                self.geometry[name] = {"kind": "page", "height": max(HEIGHT, tall)}
            self.done.append(name)
        except Exception as e:                                   # 一步拍不到不影響其他步；最後一起列出來
            lines = [x.strip() for x in str(e).splitlines() if x.strip()]                      # 第一行是哪個動作逾時，最後幾行是瀏覽器當時在等什麼（被什麼蓋住、按鈕不能按…）
            self.problems.append("%s：%s" % (name, " ｜ ".join(lines[:1] + lines[1:][-3:])[:420]))
        finally:
            ctx.close()

    def guard(self, route, persona, served, step):
        """只看不改：網頁送出的寫入（標成已讀、把語言存進帳號…）都不送到伺服器，示範資料才不會因為多拍了網頁而不一樣。
        AI 成長建議那幾步（組提問、送出前確認、回答）回 capture.py 存下來的那一份回應，和 App 重播的是同一份；不再向語言模型問一次，當天剩下的次數兩邊才會一樣。
        老師的資料（老師列表、AI 助理對話裡的老師卡片）也回存下來的那一份：裡面的姓名已經換成代稱。這樣兩邊顯示的是同一份文字（字數相同，換行的位置才比得起來），
        網頁的參考圖上也不會有真實的老師姓名。served 是這位角色存了哪幾筆（「GET 路徑?參數」→ 檔案）"""
        r = route.request
        url = urllib.parse.urlsplit(r.url)
        path = url.path.split("/api/v1", 1)[-1]
        if r.method == "GET":
            if path.startswith("/teachers/") or path.startswith("/assistant/sessions/"):
                want = sorted(urllib.parse.parse_qsl(url.query))
                for key, file in served.items():                     # 參數的順序不一定相同：比路徑和整組參數
                    kpath, _, kquery = key[4:].partition("?")
                    if kpath == path and sorted(urllib.parse.parse_qsl(kquery)) == want and os.path.isfile(file):
                        with open(file, "rb") as f: return route.fulfill(status=200, content_type="application/json", body=f.read())
                note = "%s：%s 沒有對到存下來的示範資料，畫面上是伺服器的原始資料（可能有真實的老師姓名）" % (step, path + ("?" + url.query if url.query else ""))
                if note not in self.problems: self.problems.append(note)
            return route.continue_()
        file = os.path.join(FIXTURES, persona or "-", "POST_" + re.sub(r"[^A-Za-z0-9=._-]+", "_", path).strip("_") + ".json")
        if r.method == "POST" and "/me/growth-" in path and os.path.isfile(file):
            with open(file, "rb") as f: return route.fulfill(status=200, content_type="application/json", body=f.read())
        route.fulfill(status=200, content_type="application/json", body="{}")

    def act(self, page, step, flags, info):
        """先打開什麼再拍：和 App 這一邊 DevShots 的 flags 同一組名稱"""
        link = step.get("link", "")
        value = {f.split("=")[0]: f.split("=")[1] for f in flags if "=" in f}
        if "register" in flags: page.locator(".card .segment button").nth(1).click()
        if "apply" in value:
            page.locator(".listrow:has(a[href$='/teams/%s']) button.btn.sm:not(.white)" % value["apply"]).first.click()
        if "open" in flags:
            page.locator("aside button.btn.block" if link.startswith("/competitions/") else ".title-row button.btn").first.click()
            page.wait_for_selector(".modal")
            if "filled" in flags:
                page.wait_for_selector("#tname")
                page.fill("#tname", info.get("team", "")); page.click("#size-confirm")
                picks = page.locator(".modal form .field").filter(has=page.locator(".pick")).first.locator(".pick input")
                for i in range(min(3, picks.count())): picks.nth(i).check()
                page.locator(".modal form .field").filter(has=page.locator(".pick")).nth(1).locator(".pick input").first.check()
                page.fill("#tintro", info.get("intro", ""))
        if "peek" in value:
            page.locator("article.tcard", has_text=info["titles"][int(value["peek"])]).first.locator("h3").click()
            page.wait_for_selector(".modal .avatar")
        if "invite" in flags:
            page.wait_for_selector("article.pcard")
            page.locator("article.pcard .foot button.btn.sm:not([disabled])").first.click()
            page.wait_for_selector(".modal")
        if "track" in flags:
            page.wait_for_selector(".track")
            if page.locator(".track.folded .toggle").count(): page.locator(".track.folded .toggle").click()
        if "evidence" in flags:
            page.wait_for_selector("button[aria-expanded]")
            page.locator("table button.btn.ghost.sm[aria-expanded]").first.click()
        if "courses" in flags:
            page.wait_for_selector(".panel")
            page.get_by_role("button", name=re.compile("從科目清單填分數")).click()
            page.wait_for_load_state("networkidle")
        if "advice" in flags or "answer" in flags or "prompt" in flags:
            page.wait_for_selector("#gp-goal")
            page.fill("#gp-goal", info.get("goal", "")); page.fill("#gp-q", info.get("question", ""))
            if "prompt" in flags:
                page.click("#gp-gen"); page.wait_for_selector("#gp-text")
            else:
                page.click("#ga-ask"); page.wait_for_selector("#ga-confirm")
                if "answer" in flags:
                    page.click("#ga-agree"); page.wait_for_selector("#ga-answer", timeout=60000)
        if "session" in value:
            page.wait_for_selector(".sess-row")
            row = page.locator(".sess-row button.sess").nth(info["sessions"].index(int(value["session"])))
            row.evaluate("el => el.click()")      # 英文介面上面那張卡比較高，這一列會落在固定在底部的選單下面，用滑鼠點會點到選單：直接對這顆按鈕送點擊（不捲動畫面）
            page.wait_for_selector(".chat .bubble")
            for b in page.locator("button.steps-toggle[aria-expanded='false']").all()[:1]: b.evaluate("el => el.click()")      # 第一則回覆的步驟打開，和 App 拍的一樣看得到步驟
        if "submit" in link: page.wait_for_selector(".modal")
