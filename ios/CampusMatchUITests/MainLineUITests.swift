import XCTest

/// 主線 UI 測試（XCUITest）：在模擬器上實際點、打字、捲動，App 接真的後端（示範模式），把主線走一遍：
/// 選比賽 → 開隊 → 推薦／邀請 → 申請 → 洽談 → 成隊 → 報名追蹤；最後換成申請人的角色再走一小段（找隊 → 申請 → 對方接受）。
///
/// 模擬器上的 App 是隊長（張俊傑）。另一位同學（江筱涵）由這支測試直接呼叫後端的 API（Backend.swift），
/// 所以「對方做了事，App 不用重新整理就看得到」（即時更新、即時訊息）也在這裡驗。
///
/// 前提：後端在這台 Mac 上以示範模式執行（專案根目錄：docker compose --profile app up -d --build），http://localhost:8080。
/// 注意：一開始會把示範資料重置成剛啟動的樣子（POST /admin/reset），只能對示範用的資料庫跑；不是示範模式會直接停下來。
/// 結果：每一步的截圖和 RESULT.json 寫在 ios/Checks/shots/live/<開始的時間>/（不進版本庫）。做法與環境變數見 ios/README.md。
final class MainLineUITests: XCTestCase {

    // MARK: 設定

    private enum Config {
        static let env = ProcessInfo.processInfo.environment
        static let api = env["FOMO_API"] ?? "http://localhost:8080"
        /// 專案的根目錄（由這個原始檔的位置往回推：模擬器裡的測試程式讀得到、也寫得到這台 Mac 上的檔案）
        static let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        static let captainAccount = "student038@example.edu", captainName = "張俊傑", captainPill = "外文四・張俊傑（隊長）"
        static let applicantAccount = "student001@example.edu", applicantName = "江筱涵"
        static let competition = "FITI", competition2 = "Coding101"
        static let teamName = "二手書循環隊", intro = "想做校園二手教科書平台，缺會做簡報和企劃的隊友。"
        static let skills = ["簡報設計", "商業企劃"]
        static let inviteNote = "想邀請你一起做提案。"
        static let applyNote = "我可以負責企劃書和財務試算。"
        static let reply = "可以，你週末有空討論嗎？", answer = "週六下午可以。"
        static let team2 = "校園小工具隊", intro2 = "想做一個校園用的小工具。", skill2 = "簡報設計", applyNote2 = "我英文簡報可以幫忙。"

        /// 示範帳號的密碼：環境變數 APP_DEMO_PASSWORD；沒給就讀後端設定檔裡的預設值（這裡不另外寫一份）
        static func demoPassword() throws -> String {
            if let given = env["APP_DEMO_PASSWORD"], !given.isEmpty { return given }
            let file = repo.appendingPathComponent("backend/src/main/resources/application.yml")
            guard let text = try? String(contentsOf: file, encoding: .utf8), let start = text.range(of: "${APP_DEMO_PASSWORD:"),
                  let end = text.range(of: "}", range: start.upperBound..<text.endIndex) else {
                throw Fail("不知道示範帳號的密碼：讀不到 \(file.path)。用環境變數 APP_DEMO_PASSWORD 帶進來")
            }
            return String(text[start.upperBound..<end.lowerBound])
        }
    }

    private var app: XCUIApplication!
    private var record: Recorder!
    private let admin = Backend(Config.api), captain = Backend(Config.api), applicant = Backend(Config.api)
    private var password = ""
    /// 前面有一步沒過、後面接不下去時，剩下的步驟記成「沒跑」
    private var stopped = false
    /// 這一步裡畫面跳出過的訊息、做過的動作（寫進結果，沒過的時候查原因用）
    private var said: [String] = []
    private var log: [String] = []
    private var stepName = ""
    private var stepStarted = Date()
    /// 螢幕多大；會捲動的那一塊的上下邊界（頁首下緣、底部選單上緣，登入之後量一次）
    private var screen = CGRect(x: 0, y: 0, width: 402, height: 874)
    private var pageTop: CGFloat = 130, pageBottom: CGFloat = 770
    /// 現在是不是開著彈窗；螢幕鍵盤的上緣在哪裡（沒開是 nil）。看得到的範圍跟著變
    private var modal = false
    private var keyboardTop: CGFloat?                                                          // 鍵盤（連同它上面那一列選字）蓋到哪裡；沒開是 nil
    private var barHeight: CGFloat?                                                            // 鍵盤上面那一列選字的高度（看過一次就記著）
    private var keyboardUp: Bool { keyboardTop != nil }
    private var lastKeyboards = ""
    /// 跳出來的訊息到什麼時候才會消失（它畫在頁面上面，可能蓋住要按的東西）
    private var toastUntil = Date.distantPast

    override func setUpWithError() throws { continueAfterFailure = true }

    // MARK: 主線

    @MainActor
    func testMainLine() throws {
        record = Recorder(api: Config.api)
        var teamId = 0, roleId = 0, engagementId = 0, conversationId = 0, team2Id = 0

        step("00 後端：連得上、是示範模式；重置示範資料") {
            let meta = try admin.call("GET", "/meta")
            guard meta.status == 200, flag(obj(meta.json)["demo"]) else { throw Fail("後端 \(Config.api) 不是示範模式，或連不上（HTTP \(meta.status)）。這支測試會重置資料，只能對示範用的資料庫跑") }
            if FileManager.default.fileExists(atPath: Config.repo.appendingPathComponent("ios/Checks/shots/RUN").path) {
                throw Fail("畫面快照模式開著（ios/Checks/shots/RUN 還在）：App 會用存好的資料、不連後端。先把那個檔案拿掉")
            }
            password = try Config.demoPassword()
            try admin.login("admin@example.edu", password)
            _ = try admin.ok("POST", "/admin/reset", nil, "重置示範資料")
            try captain.login(Config.captainAccount, password)
            try applicant.login(Config.applicantAccount, password)
            return "示範資料的基準日 \(str(obj(meta.json)["demoDate"]))，條款 \(str(obj(meta.json)["termsVersion"]))，技能 \(arr(obj(meta.json)["skills"]).count) 項；連線：\(admin.probes.joined(separator: "、"))"
        }

        app = XCUIApplication()
        // 這一次執行用繁體中文、連這台 Mac 上的後端（只蓋過這一次，不改 App 存起來的設定）
        app.launchArguments += ["-fomo.lang", "zh-TW", "-apiBase", Config.api]
        if !stopped { app.launch() }

        step("01 App 啟動：登入的是隊長（張俊傑）") { try signInIfNeeded() }

        step("02 選比賽：在「找比賽」搜尋 FITI，進比賽頁") {
            try tap(byId(app.buttons, "tab-competitions"), "底部選單的「找比賽」", fixed: true)
            let search = try field("competitions-search", 20)
            try type(search, Config.competition + "\n", "找比賽的搜尋框")                 // 列表在手機上直接篩選；換行是把鍵盤收起來
            let title = label(Config.competition)
            try waitFor(title, 15, "搜尋結果裡的 FITI")
            let enter = try nearest(buttons("看這場比賽"), to: title, below: true, "FITI 那一筆的「看這場比賽」")
            try tap(enter, "「看這場比賽」")
            try waitFor(button("＋ 我要開隊"), 15, "比賽頁的「＋ 我要開隊」")
            return "比賽頁有「＋ 我要開隊」"
        }

        step("03 開隊：填隊名、人數確認、選技能、寫介紹，送出") {
            try tap(button("＋ 我要開隊"), "「＋ 我要開隊」")
            modal = true
            let name = try field("open-team-title", 20)
            try type(name, Config.teamName + "\n", "隊名")
            try expectValue(name, Config.teamName, "隊名")
            try tap(button("人數確認"), "「人數確認」")
            try waitFor(button("✓ 人數已確認"), 6, "按下去之後的「✓ 人數已確認」")
            for s in Config.skills { try tap(button(s), "技能「\(s)」") }
            let intro = try field("open-team-intro")
            try type(intro, Config.intro, "一句話介紹")
            try expectValue(intro, Config.intro, "一句話介紹")
            shot("03a 開隊表單（送出前）")
            hideKeyboard()
            try tap(button("開隊"), "「開隊」")
            modal = false
            let toast = waitToast(8)
            try waitFor(button("進入隊伍群組"), 20, "開隊後的隊伍頁")
            try waitFor(label(Config.teamName), 5, "隊伍頁上的隊名")
            let mine = arr(try captain.ok("GET", "/cases/wall?mine=true", nil, "查我的隊伍"))
            guard let card = mine.first(where: { str($0["title"]) == Config.teamName }), let id = int(card["id"]) else { throw Fail("後端查不到剛開的隊伍") }
            teamId = id
            let team = obj(try captain.ok("GET", "/cases/\(id)", nil, "查隊伍"))
            roleId = int(arr(team["roles"]).first?["id"]) ?? 0
            guard roleId > 0, str(team["status"]) == "OPEN" else { throw Fail("後端的隊伍狀態不對：\(str(team["status"]))") }
            return "隊伍 #\(id)：招募中、還缺 \(int(team["need"]) ?? -1) 人、每週 \(int(team["hoursPerWeek"]) ?? 0) 小時" + heard(toast)
        }

        step("04 推薦與邀請：隊伍頁列出推薦的隊友，邀請其中一位") {
            try waitFor(label("推薦的隊友"), 15, "「推薦的隊友」")
            // 名單和畫面用的是同一支 API。邀請第一位「不是江筱涵」的同學：江筱涵等一下要自己來申請
            let list = arr(obj(try captain.ok("GET", "/roles/\(roleId)/recommendations", nil, "查推薦名單"))["recommended"])
            guard let pick = list.prefix(6).first(where: { int($0["userId"]) != applicant.userId }) else { throw Fail("推薦名單是空的") }
            let who = str(pick["name"])
            let person = button(who)                                                          // 每一列的名字是一顆按鈕（點了看履歷）
            try waitFor(person, 20, "推薦名單裡的\(who)")
            let invite = try nearest(buttons("邀請"), to: person, below: false, "\(who) 那一列的「邀請」")
            try tap(invite, "\(who) 那一列的「邀請」")
            let note = try field("invite-note")
            try type(note, Config.inviteNote, "想跟對方說的話")
            hideKeyboard()
            try tap(button("送出邀請"), "「送出邀請」")
            let toast = waitToast(8)
            try waitFor(label("邀請中，等對方回覆（1）"), 15, "「邀請中，等對方回覆（1）」")
            let engagements = arr(obj(try captain.ok("GET", "/cases/\(teamId)", nil, "查隊伍"))["engagements"])
            guard engagements.contains(where: { str($0["direction"]) == "INVITE" && str($0["status"]) == "PENDING" && str($0["name"]) == who }) else { throw Fail("後端沒有給\(who)的這筆邀請") }
            return "推薦 \(list.count) 位，邀請了\(who)（排第 \((list.firstIndex { str($0["name"]) == who } ?? 0) + 1)）" + heard(toast)
        }

        step("05 申請（即時更新）：江筱涵從後端申請，隊伍頁不用重新整理就出現「等你回覆的申請（1）」", critical: false) {
            let apply: [String: Any] = ["direction": "APPLY", "message": Config.applyNote]
            let sent = obj(try applicant.ok("POST", "/roles/\(roleId)/engagements", apply, "江筱涵申請"))
            guard let id = int(sent["id"]) else { throw Fail("江筱涵申請之後，後端沒有回申請的編號") }
            engagementId = id
            let heading = label("等你回覆的申請（1）")
            let started = Date()
            if heading.waitForExistence(timeout: 15) { return "\(tenths(Date().timeIntervalSince(started))) 秒內出現，沒有碰畫面" + offline() }
            pullToRefresh()
            try waitFor(heading, 10, "下拉重新整理之後的「等你回覆的申請（1）」")
            throw Fail("申請有收到，但 15 秒內沒有自己出現，要下拉重新整理才看得到（即時更新沒有作用）" + offline())
        }

        step("06 洽談：從申請那一列進對話，看到對方附的話，回一則訊息") {
            let heading = label("等你回覆的申請（1）")
            try waitFor(heading, 10, "「等你回覆的申請（1）」")
            let talk = try nearest(buttons("聊聊"), to: heading, below: true, "申請那一列的「聊聊」")       // 邀請那一列也有一顆「聊聊」，在更下面
            try tap(talk, "申請那一列的「聊聊」")
            let box = try field("chat-input", 20)
            try waitFor(label(Config.applyNote), 15, "對話裡對方申請時附的話")
            try type(box, Config.reply, "輸入訊息的欄位", fixed: true)             // 輸入列固定在鍵盤上面，不在會捲的那一塊裡
            try tap(button("傳送"), "「傳送」", fixed: true)
            try waitFor(label(Config.reply), 10, "對話裡自己送出的訊息")
            let talks = arr(try applicant.ok("GET", "/conversations", nil, "查江筱涵的對話"))
            guard let found = talks.first(where: { int(obj($0["engagement"])["id"]) == engagementId }), let id = int(found["id"]) else { throw Fail("後端查不到這個洽談對話") }
            conversationId = id
            let got = try applicant.until(10, "/conversations/\(id)/messages?limit=30") { list in arr(list).contains { str($0["body"]) == Config.reply } }
            guard got != nil else { throw Fail("App 上看得到自己送出的訊息，但後端 10 秒內沒有收到") }
            return "對話 #\(id)；江筱涵那一邊收得到這則訊息"
        }

        step("07 即時訊息：江筱涵從後端回話，對話裡不用重新整理就出現", critical: false) {
            let message: [String: Any] = ["body": Config.answer, "clientId": "ui-test-\(Int(Date().timeIntervalSince1970))"]
            _ = try applicant.ok("POST", "/conversations/\(conversationId)/messages", message, "江筱涵傳訊息")
            let started = Date()
            guard label(Config.answer).waitForExistence(timeout: 15) else { throw Fail("15 秒內沒有出現對方的訊息（即時訊息沒有作用）" + offline()) }
            return "\(tenths(Date().timeIntervalSince(started))) 秒內出現，沒有碰畫面" + offline()
        }

        step("08 接受申請：在對話上方按「接受」") {
            try tap(button("接受"), "「接受」", fixed: true)                             // 對話上方那一列是固定的
            let toast = waitToast(8)
            let joined = try captain.until(10, "/cases/\(teamId)") { team in arr(obj(team)["members"]).contains { str($0["name"]) == Config.applicantName } }
            guard let team = joined else { throw Fail("按了「接受」，後端的成員名單 10 秒內沒有江筱涵" + heard(toast)) }
            let names = arr(obj(team)["members"]).map { str($0["name"]) }
            return "成員：\(names.joined(separator: "、"))，還缺 \(int(obj(team)["need"]) ?? -1) 人" + heard(toast)
        }

        step("09 成隊：回隊伍頁，按「人夠了，提前成隊」再確認") {
            hideKeyboard()
            try tap(button("看隊伍"), "對話上方的「看隊伍」", fixed: true)
            let early = button("人夠了，提前成隊")
            try waitFor(early, 20, "隊伍頁的「人夠了，提前成隊」")
            try tap(early, "「人夠了，提前成隊」")
            try tap(button("確認成隊"), "「確認成隊」")
            let toast = waitToast(8)
            let formed = try captain.until(10, "/cases/\(teamId)") { team in str(obj(team)["status"]) == "FORMED" }
            guard formed != nil else { throw Fail("後端的隊伍 10 秒內沒有變成已成隊" + heard(toast)) }
            return "後端：已成隊" + heard(toast)
        }

        step("10 報名追蹤：勾「已找到指導老師」，標記已報名") {
            var notes: [String] = []
            let advisor = app.buttons.matching(having("label", "CONTAINS", "已找到指導老師")).firstMatch
            if advisor.waitForExistence(timeout: 8) {
                try tap(advisor, "「已找到指導老師」")
                notes.append("勾了指導老師" + heard(waitToast(8)))
            } else { notes.append("這場比賽沒有「已找到指導老師」可以勾") }
            try tap(button("標記已報名"), "「標記已報名」")
            try waitFor(label("已經在官方網站報好了"), 8, "確認用的問句")
            try tap(button("標記已報名"), "確認的那一顆「標記已報名」")
            notes.append("標記已報名" + heard(waitToast(8)))
            try waitFor(button("按錯了，取消標記"), 15, "標記之後的「按錯了，取消標記」")
            return notes.joined(separator: "；")
        }

        step("11 後端核對：已報名、名單鎖定；沒回覆的邀請自動結束") {
            let team = obj(try captain.ok("GET", "/cases/\(teamId)", nil, "查隊伍"))
            let engagements = arr(team["engagements"]).map { "\(str($0["direction"])) \(str($0["status"]))" }.sorted()
            guard str(team["status"]) == "IN_PROGRESS", flag(team["rosterLocked"]), !str(team["registeredAt"]).isEmpty else { throw Fail("隊伍狀態不對：\(str(team["status"]))，名單鎖定 \(flag(team["rosterLocked"]))") }
            guard engagements == ["APPLY ACCEPTED", "INVITE TEAM_CLOSED"] else { throw Fail("申請與邀請的狀態不對：\(engagements)") }
            return "狀態 IN_PROGRESS、名單鎖定、指導老師\(team["advisorFoundAt"] is String ? "已勾" : "沒勾")；申請 ACCEPTED、邀請 TEAM_CLOSED"
        }

        // ---- 換成申請人的角色：江筱涵（後端）開一隊，張俊傑在 App 上找到、申請

        step("12 找隊：江筱涵從後端開一隊，張俊傑在「找隊友」搜尋到，打開「看看這隊」") {
            let meta = obj(try applicant.ok("GET", "/meta", nil, "查技能表"))
            guard let skillId = int(arr(meta["skills"]).first(where: { str($0["name"]) == Config.skill2 })?["id"]) else { throw Fail("後端的技能表裡沒有「\(Config.skill2)」") }
            let open = arr(try applicant.ok("GET", "/competitions?status=open", nil, "查報名中的比賽"))
            guard let comp = open.first(where: { str($0["name"]).contains(Config.competition2) }), let compId = int(comp["id"]) else { throw Fail("報名中的比賽裡沒有 \(Config.competition2)") }
            let wanted: [[String: Any]] = [["skillId": skillId, "required": false, "minLevel": 1]]
            let draft: [String: Any] = ["competitionId": compId, "title": Config.team2, "need": 1, "skills": wanted, "intro": Config.intro2, "hoursPerWeek": 4, "sizeConfirmed": true]
            guard let id = int(obj(try applicant.ok("POST", "/cases", draft, "江筱涵開隊"))["id"]) else { throw Fail("江筱涵開隊之後，後端沒有回隊伍的編號") }
            team2Id = id
            hideKeyboard()
            try tap(byId(app.buttons, "tab-teams"), "底部選單的「找隊友」", fixed: true)
            let search = try field("teams-search", 20)
            try type(search, Config.team2 + "\n", "找隊友的搜尋框")                         // 換行：送出搜尋
            let card = label(Config.team2)
            try waitFor(card, 15, "搜尋結果裡的「\(Config.team2)」")
            usleep(1_500_000)                                                               // 等搜尋結果換上來（這一隊本來就在列表裡，名字先出現不代表搜尋回來了）
            let look = try nearest(buttons("看看這隊"), to: card, below: true, "這一隊的「看看這隊」")
            try tap(look, "「看看這隊」")
            modal = true
            try waitFor(button("申請加入"), 15, "彈窗裡的「申請加入」")
            return "隊伍 #\(id)（\(str(comp["shortName"]))），彈窗裡可以直接申請"
        }

        step("13 申請加入：寫一句話、送出，自動開一個和隊長的對話") {
            let note = try field("apply-note")
            try type(note, Config.applyNote2, "想跟隊長說的話")
            hideKeyboard()
            try tap(button("申請加入"), "「申請加入」")
            modal = false
            let toast = waitToast(8)
            _ = try field("chat-input", 20)
            try waitFor(label(Config.applyNote2), 10, "對話裡自己附的話")
            let pending = arr(obj(try applicant.ok("GET", "/cases/\(team2Id)", nil, "查隊伍"))["engagements"]).first { str($0["direction"]) == "APPLY" && str($0["status"]) == "PENDING" }
            guard let id = int(pending?["id"]) else { throw Fail("後端沒有這筆申請" + heard(toast)) }
            engagementId = id
            return "申請 #\(id)，等隊長回覆" + heard(toast)
        }

        step("14 對方接受（即時更新）：江筱涵從後端接受，對話不用重新整理就出現結果", critical: false) {
            let accepted = obj(try applicant.ok("POST", "/engagements/\(engagementId)/accept", [:], "江筱涵接受"))
            let talks = arr(try applicant.ok("GET", "/conversations", nil, "查江筱涵的對話"))
            guard let id = int(talks.first(where: { int(obj($0["engagement"])["id"]) == engagementId })?["id"]) else { throw Fail("後端查不到這個洽談對話") }
            let last = arr(try applicant.ok("GET", "/conversations/\(id)/messages?limit=30", nil, "查訊息")).last
            let body = str(last?["body"])
            guard str(last?["kind"]) == "SYSTEM", !body.isEmpty else { throw Fail("接受之後，對話裡最後一則不是系統訊息：\(body)") }
            let started = Date()
            guard label(String(body.prefix(12))).waitForExistence(timeout: 15) else { throw Fail("15 秒內沒有出現系統訊息「\(body)」（即時更新沒有作用）" + offline()) }
            return "\(tenths(Date().timeIntervalSince(started))) 秒內出現「\(body)」；後端：隊伍 \(str(accepted["status"]))" + offline()
        }

        record.finish()
        XCTAssertTrue(record.failed.isEmpty, "沒過的步驟：\(record.failed.joined(separator: "、"))")
    }

    // MARK: 隱私權政策、服務條款、開源授權

    /// 不重置資料，只看畫面：登入隊長 → 個人管理中心 → 帳號設定的「關於」→ 三份文件各開一次；登出後在註冊頁點「服務條款」。
    /// 文件內容是 App 向後端拿的（GET /meta/legal），後端是舊版就在第一步停下來。截圖同樣存在 ios/Checks/shots/live/<開始的時間>/
    @MainActor
    func testLegalPages() throws {
        record = Recorder(api: Config.api)

        step("L0 後端：連得上、有條款的 API（GET /meta/legal）") {
            if FileManager.default.fileExists(atPath: Config.repo.appendingPathComponent("ios/Checks/shots/RUN").path) {
                throw Fail("畫面快照模式開著（ios/Checks/shots/RUN 還在）：App 會用存好的資料、不連後端。先把那個檔案拿掉")
            }
            let legal = try admin.call("GET", "/meta/legal")
            guard legal.status == 200 else { throw Fail("GET /meta/legal 回 HTTP \(legal.status)：後端還是舊版，先重建（docker compose --profile app up -d --build）") }
            password = try Config.demoPassword()
            let l = obj(legal.json)
            return "版本 \(str(l["version"]))，文件：\(obj(l["docs"]).keys.sorted().joined(separator: "、"))"
        }

        app = XCUIApplication()
        app.launchArguments += ["-fomo.lang", "zh-TW", "-apiBase", Config.api]
        if !stopped { app.launch() }

        step("L1 App 啟動：登入的是隊長（張俊傑）") { try signInIfNeeded() }

        step("L2 個人管理中心 → 帳號設定，捲到「關於」") {
            try tap(button("個人管理中心（\(Config.captainName)）"), "右上角的頭像", fixed: true)
            try tap(button("帳號設定"), "「帳號設定」")
            try reveal(button("開源授權與素材來源"), "「關於」的三顆按鈕")
            try waitFor(label("Fomo鬆 由 Jack Peng 個人營運"), 10, "「關於」的營運者")
            try waitFor(label("jackiepeng2023@outlook.com"), 5, "「關於」的聯絡 Email")
            return "看得到營運者、聯絡 Email 與三顆按鈕"
        }

        // 每一份都用只有那一份才有的字確認開的是對的（「1. 營運者」三份都有）。文件很長，一次查畫面要二十幾秒，
        // 所以只有開源授權那一份捲到最後（MIT／ISC 全文裡的 THE SOFTWARE IS PROVIDED），另外兩份拍開頭
        for (name, mark, last) in [("隱私權政策", "9. 存在你裝置上的資料", nil as String?),
                                   ("服務條款", "「已驗證」是什麼意思", nil),
                                   ("開源授權與素材來源", "Lucide", "THE SOFTWARE IS PROVIDED")] {   // 授權全文裡的字（「授權全文」開頭那句話就有，不能用來確認捲到最後）
            step("L3 打開「\(name)」") {
                try tap(button(name), "「關於」的「\(name)」")
                modal = true
                try waitFor(label(mark), 15, "\(name)裡的「\(mark)」")
                shot("L3 \(name)（開頭）")
                if let last {
                    try reveal(label(last), "\(name)的「\(last)」")
                    shot("L3 \(name)（後段）")
                }
                try closeModal(label(mark))
                return "內容從後端讀到：有「\(mark)」" + (last.map { "，捲得到「\($0)」" } ?? "") + "；關掉之後回到帳號設定"
            }
        }

        step("L4 登出，在註冊頁點「服務條款」") {
            try tap(button("登出這台裝置"), "「登出這台裝置」")
            try tap(button("註冊"), "登入頁的「註冊」", wait: 20)
            try tap(button("服務條款"), "註冊表單的「服務條款」")
            modal = true
            try waitFor(label("「已驗證」是什麼意思"), 15, "服務條款裡的「「已驗證」是什麼意思」")
            shot("L4 註冊頁打開的服務條款")
            try closeModal(label("「已驗證」是什麼意思"))
            try waitFor(button("建立帳號"), 10, "關掉之後回到註冊表單")
            return "註冊頁的連結打得開服務條款，關掉之後回到註冊表單"
        }

        record.finish()
        XCTAssertTrue(record.failed.isEmpty, "沒過的步驟：\(record.failed.joined(separator: "、"))")
    }

    /// 捲到看得到它為止，不點（要先拍一張再點的時候用）
    @MainActor private func reveal(_ e: XCUIElement, _ what: String) throws {
        var s = try look(e, 10, what)
        for _ in 0..<14 {
            let b = band
            if s.frame.minY >= b.top && s.frame.maxY <= b.bottom { return }
            let below = s.frame.maxY > b.bottom
            drag(below ? -min(b.bottom - b.top - 60, max(200, s.frame.maxY - b.bottom + 120)) : min(b.bottom - b.top - 60, max(200, b.top - s.frame.minY + 120)))
            s = try look(e, 3, what)
        }
        throw Fail("\(what)捲不到看得到的地方（它在 y=\(Int(s.frame.midY))）")
    }

    /// 關掉彈窗：點彈窗上面那一條半透明的背景（彈窗最高佔畫面 88%，貼著底部，所以最上面 12% 一定是背景）。
    /// 右上角的「×」會跟著內容捲走，捲到後面就點不到；點完確認彈窗裡的字真的不見了
    @MainActor private func closeModal(_ inside: XCUIElement) throws {
        let y = screen.minY + screen.height * 0.10
        trace("點彈窗上方的背景（\(Int(screen.midX)), \(Int(y))）關掉彈窗")
        point(screen.midX, y).tap()
        let deadline = Date().addingTimeInterval(6)
        while inside.exists && Date() < deadline { usleep(500_000) }
        guard !inside.exists else { throw Fail("點了背景，彈窗沒有關掉") }
        modal = false
    }

    // MARK: 登入

    /// 已經是張俊傑就沿用；是別人就先登出；在登入頁就用示範帳號登入。登入之後量一次頁首與底部選單的位置
    @MainActor
    private func signInIfNeeded() throws -> String {
        screen = app.frame
        let account = app.buttons.matching(having("label", "BEGINSWITH", "個人管理中心")).firstMatch
        let pill = button(Config.captainPill)
        let deadline = Date().addingTimeInterval(40)
        while !account.exists && !pill.exists && Date() < deadline { usleep(400_000) }
        var how = "沿用模擬器上已經登入的狀態"
        if let who = see(account), !who.label.contains(Config.captainName) {
            try tap(account, "右上角的頭像", fixed: true)
            try tap(button("登出"), "「登出」")
        }
        if see(account) == nil {
            try tap(pill, "示範帳號「\(Config.captainPill)」", wait: 20)
            let secret = try field("login-password")
            try type(secret, password + "\n", "密碼欄位")                                    // 換行：送出登入
            try waitFor(button("個人管理中心（\(Config.captainName)）"), 20, "登入後右上角的頭像")
            how = "用示範帳號登入"
        }
        let home = try look(button("Fomo鬆 首頁"), 10, "頁首左邊的松鼠")
        let tabs = try look(byId(app.buttons, "tab-competitions"), 10, "底部選單")
        pageTop = home.frame.maxY + 12
        pageBottom = tabs.frame.minY - 8
        return how + "；螢幕 \(Int(screen.width))×\(Int(screen.height))，頁面在 \(Int(pageTop))–\(Int(pageBottom)) 之間捲動"
    }

    // MARK: 一步一步：記錄、截圖

    /// 跑一步。過了就截圖、記下來；沒過記原因，另外存一份當時畫面上有哪些東西。critical 的那一步沒過，後面就不跑了
    @MainActor
    private func step(_ name: String, critical: Bool = true, _ body: @MainActor () throws -> String) {
        if stopped { record.add(name, state: "沒跑", note: "前面有一步沒過", seconds: 0, shot: nil, said: [], trace: []); return }
        stepStarted = Date()
        stepName = name
        said = []; log = []
        record.running(name, [])
        do {
            let note = try body()
            record.add(name, state: "通過", note: note, seconds: Date().timeIntervalSince(stepStarted), shot: shot(name), said: said, trace: log)
        } catch {
            let why = (error as? Fail)?.description ?? String(describing: error)
            let seconds = Date().timeIntervalSince(stepStarted)
            var picture: String?
            if app != nil {
                picture = shot(name + "（沒過）")
                if let toast = see(byId(app.descendants(matching: .any), "toast")) { hear(toast.label) }
                record.dump(app.debugDescription, name)
            }
            record.add(name, state: "沒過", note: why, seconds: seconds, shot: picture, said: said, trace: log)
            XCTFail("\(name)：\(why)")
            if critical { stopped = true; record.finish() }
        }
    }

    /// 記一筆動作（前面是這一步開始之後的秒數）
    private func trace(_ what: String) {
        log.append("\(tenths(Date().timeIntervalSince(stepStarted))) 秒　\(what)")
        record.running(stepName, log)                                                           // 馬上寫進檔案：測試中途被 XCTest 中斷時，做到哪裡還查得到
    }

    /// 拍一張整個螢幕，存到這一次的結果資料夾，也附在 Xcode 的測試報告裡
    @MainActor @discardableResult
    private func shot(_ name: String) -> String? {
        guard app != nil else { return nil }
        let image = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: image)
        attachment.name = name; attachment.lifetime = .keepAlways
        add(attachment)
        return record.save(image.pngRepresentation, name)
    }

    // MARK: 找東西
    // 每問一次畫面（exists、frame、label…）XCUITest 都要把整個畫面的無障礙樹重新走一遍，這個 App 一頁有幾千個節點，一次要一秒多。
    // 所以盡量少問：一個東西的位置、文字、能不能按用 see() 一次拿齊；點的時候直接點量到的座標。

    @MainActor private func byId(_ query: XCUIElementQuery, _ id: String) -> XCUIElement { query.matching(having("identifier", "==", id)).firstMatch }
    /// 文字剛好是這幾個字的按鈕（全部）
    @MainActor private func buttons(_ title: String) -> XCUIElementQuery { app.buttons.matching(having("label", "==", title)) }
    /// 其中的第一顆
    @MainActor private func button(_ title: String) -> XCUIElement { buttons(title).firstMatch }
    /// 畫面上文字裡有這一段的東西（標題、段落、訊息都算）
    @MainActor private func label(_ part: String) -> XCUIElement { app.descendants(matching: .any).matching(having("label", "CONTAINS", part)).firstMatch }

    /// 畫面上的一個東西現在的樣子
    private struct Seen { let frame: CGRect; let label: String; let value: String; let enabled: Bool }

    /// 現在在不在；在的話一次拿齊位置、文字、能不能按
    @MainActor private func see(_ e: XCUIElement) -> Seen? {
        guard e.exists, let s = try? e.snapshot() else { return nil }
        return Seen(frame: s.frame, label: s.label, value: (s.value as? String) ?? "", enabled: s.isEnabled)
    }

    /// 等它出現（最多幾秒），回傳它的樣子
    @MainActor private func look(_ e: XCUIElement, _ seconds: TimeInterval, _ what: String) throws -> Seen {
        let deadline = Date().addingTimeInterval(seconds)
        while true {
            if e.waitForExistence(timeout: max(0.5, deadline.timeIntervalSinceNow)), let s = try? e.snapshot() {
                return Seen(frame: s.frame, label: s.label, value: (s.value as? String) ?? "", enabled: s.isEnabled)
            }
            if Date() >= deadline { throw Fail("等了 \(Int(seconds)) 秒，沒有出現\(what)") }
        }
    }

    @MainActor private func waitFor(_ e: XCUIElement, _ seconds: TimeInterval, _ what: String) throws {
        if !e.waitForExistence(timeout: seconds) { throw Fail("等了 \(Int(seconds)) 秒，沒有出現\(what)") }
    }

    /// 輸入欄位：用識別名稱找（單行是 textField，多行是 textView，密碼是 secureTextField）
    @MainActor private func field(_ id: String, _ seconds: TimeInterval = 10) throws -> XCUIElement {
        let deadline = Date().addingTimeInterval(seconds)
        repeat {
            for query in [app.textFields, app.textViews, app.secureTextFields] {
                let e = byId(query, id)
                if e.exists { return e }
            }
            usleep(300_000)
        } while Date() < deadline
        throw Fail("等了 \(Int(seconds)) 秒，沒有出現輸入欄位「\(id)」")
    }

    /// 一組同名的按鈕裡，上下位置離 anchor 最近的那一顆（below：只看 anchor 下面的）
    @MainActor private func nearest(_ query: XCUIElementQuery, to anchor: XCUIElement, below: Bool, _ what: String) throws -> XCUIElement {
        let at = try look(anchor, 5, "\(what)旁邊的那一行字").frame
        var best: (element: XCUIElement, away: CGFloat)?
        for e in query.allElementsBoundByIndex {
            guard let s = see(e), !below || s.frame.midY >= at.minY else { continue }
            let away = abs(s.frame.midY - at.midY)
            if best == nil || away < best!.away { best = (e, away) }
        }
        guard let hit = best else { throw Fail("找不到\(what)") }
        return hit.element
    }

    // MARK: 跳出來的訊息

    private func hear(_ text: String) { if !text.isEmpty, said.last != text { said.append(text) } }
    private func heard(_ toast: String) -> String { toast.isEmpty ? "；沒看到跳出來的訊息" : "；跳出「\(toast)」" }

    /// 等畫面跳出一行訊息（最多幾秒），回傳上面的字；沒有跳就是空字串。看不看得到不影響流程，只記下來
    @MainActor private func waitToast(_ seconds: TimeInterval) -> String {
        let toast = byId(app.descendants(matching: .any), "toast")
        guard toast.waitForExistence(timeout: seconds), let seen = see(toast) else { trace("沒有跳出訊息"); return "" }
        toastUntil = Date().addingTimeInterval(3.8)                                            // 三秒半之後自己消失；這段時間它可能蓋住要按的東西
        hear(seen.label)
        trace("跳出「\(seen.label)」")
        return seen.label
    }

    /// 頁首下面有沒有「即時連線中斷」那一行（有的話，畫面是靠每 10 秒問一次更新的）
    @MainActor private func offline() -> String { label("即時連線中斷").exists ? "（頁首顯示「即時連線中斷」：這時是每 10 秒問一次，不是即時）" : "" }

    // MARK: 點、打字、捲

    /// 內容會捲動、可以放心點的範圍（上下）。彈窗開著時是彈窗裡面；鍵盤開著時下緣到鍵盤（連同上面那一列選字）上面。
    /// 彈窗的框在鍵盤上面留 10，所以彈窗裡多退一點
    private var band: (top: CGFloat, bottom: CGFloat) {
        if modal { return (screen.minY + screen.height * 0.20, keyboardTop.map { $0 - 24 } ?? screen.maxY - 70) }
        return (pageTop, keyboardTop.map { $0 - 8 } ?? pageBottom)
    }
    /// 捲動時手指走的直線，依序試。第一條靠左、落在留白裡（頁面的卡片從 14 開始、裡面的內容從 34 開始；彈窗的框從 10 開始、內容從 31 開始），
    /// 第二條在內容裡面偏右，第一條拖不動才用。實際跑出來有兩種位置不能當起點：
    /// (1) 會捲的那一塊最右邊 30 點寬是捲軸的範圍（頁面 369–399、彈窗 359–389）：從那裡開始拖，有時整段不動，有時少捲一百多點，往下拖也收不了鍵盤；
    /// (2) 多行輸入框：從輸入框開始拖，外面那一層不一定跟著捲
    private var dragLines: [CGFloat] { modal ? [screen.minX + 22, screen.maxX - 57] : [screen.minX + 24, screen.maxX - 44] }

    @MainActor private func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0)).withOffset(CGVector(dx: x - screen.minX, dy: y - screen.minY))
    }

    /// 點一下：等它出現、等跳出來的訊息消失、捲到看得到的範圍裡，再點它正中間。
    /// fixed：它不在會捲的那一塊裡（頁首、底部選單、對話上方那一列、輸入列），不用捲，直接點
    @MainActor private func tap(_ e: XCUIElement, _ what: String, wait seconds: TimeInterval = 10, fixed: Bool = false) throws {
        let rest = toastUntil.timeIntervalSinceNow
        if rest > 0 { usleep(UInt32(rest * 1_000_000)) }                                       // 先等跳出來的訊息消失，再量位置
        var s = try look(e, seconds, what)
        if !fixed {
            var stuck = 0
            for _ in 0..<14 {
                let b = band, y = s.frame.midY
                if y >= b.top && y <= b.bottom { break }
                // 瞄準範圍裡面、離邊 200 的地方（範圍不夠高就瞄正中間）：手指拖多遠和畫面實際動多遠對不上（量到少 10～130 點），
                // 留這段距離，差這些都還落在範圍裡。至少拖 200：太短的拖曳可能整段不動
                let inset = min(200, (b.bottom - b.top) / 2), most = b.bottom - b.top - 60, below = y > b.bottom
                let finger = min(most, max(200, (below ? y - (b.bottom - inset) : (b.top + inset) - y) + 60))
                drag(below ? -finger : finger, x: dragLines[min(stuck, dragLines.count - 1)])
                let after = try look(e, 3, what)
                let moved = after.frame.midY - y
                trace("　畫面動了 \(Int(moved))，\(what)在 y=\(Int(after.frame.midY))")
                s = after
                stuck = abs(moved) >= 1 ? 0 : stuck + 1
                if stuck >= dragLines.count { break }                                           // 每一條線都拖不動：捲到底了
            }
            let b = band, y = s.frame.midY
            guard y >= b.top - 2 && y <= b.bottom + 2 else {
                throw Fail("\(what)捲不到看得到的地方（它在 y=\(Int(y))，看得到的範圍是 \(Int(b.top))–\(Int(b.bottom))\(keyboardUp ? "，鍵盤開著" : "")\(modal ? "，彈窗裡" : "")）")
            }
        }
        let deadline = Date().addingTimeInterval(5)                                            // 送出中的按鈕會暫時不能按
        while !s.enabled && Date() < deadline { usleep(400_000); s = try look(e, 3, what) }
        guard s.enabled else { throw Fail("\(what)現在不能按（灰色的）") }
        trace("點\(what)（\(Int(s.frame.midX)), \(Int(s.frame.midY))）")
        point(s.frame.midX, s.frame.midY).tap()
    }

    /// 在一個欄位打字：點進去、確定游標在裡面，再打。最後是換行的話（單行欄位）鍵盤會收起來。
    /// 游標不在裡面就硬打的話，XCTest 會直接中斷整個測試，所以先確認
    @MainActor private func type(_ e: XCUIElement, _ text: String, _ what: String, fixed: Bool = false) throws {
        try tap(e, what, fixed: fixed)
        var inside = focused(e, 4)
        if !inside, let s = see(e) {
            trace("游標沒有進去，再點一次\(what)")
            point(s.frame.midX, s.frame.midY).tap()
            inside = focused(e, 4)
        }
        guard inside else { throw Fail("\(what)點了兩次，游標都沒有進去") }
        syncKeyboard()
        e.typeText(text)
        usleep(700_000)
        syncKeyboard()
        trace("在\(what)打字" + (keyboardTop.map { "（鍵盤開著，蓋到 y=\(Int($0))）" } ?? "（鍵盤收起來了）"))
    }

    /// 游標是不是在這個欄位裡（最多等幾秒）
    @MainActor private func focused(_ e: XCUIElement, _ seconds: TimeInterval) -> Bool {
        #if canImport(ObjectiveC)
        guard e.responds(to: NSSelectorFromString("hasKeyboardFocus")) else { usleep(1_500_000); return true }      // 這一版的 XCTest 問不到：等一下，當作有
        let deadline = Date().addingTimeInterval(seconds)
        repeat {
            if e.exists, (e.value(forKey: "hasKeyboardFocus") as? Bool) == true { return true }
            usleep(300_000)
        } while Date() < deadline
        return false
        #else
        return true
        #endif
    }

    /// 螢幕鍵盤現在開著沒有、蓋到哪裡。鍵盤收起來之後，它在畫面的樹裡還在（位置跑到螢幕下面），所以要看位置，不能只看在不在。
    /// 鍵盤上面還有一列選字（注音鍵盤的候選字、英文的預測字），不算在鍵盤那個元件的範圍裡，但一樣蓋住畫面，要一起算
    @MainActor private func syncKeyboard() {
        keyboardTop = nil
        var found: [String] = []
        for k in app.keyboards.allElementsBoundByIndex {
            guard let s = see(k) else { continue }
            found.append("y=\(Int(s.frame.minY)) 高 \(Int(s.frame.height))")
            if keyboardTop == nil, s.frame.height > 100, s.frame.minY < screen.maxY - 60 { keyboardTop = s.frame.minY }
        }
        if let top = keyboardTop {
            if barHeight == nil, let bar = see(byId(app.otherElements, "SystemInputAssistantView")), bar.frame.height > 1, bar.frame.height < 120, abs(bar.frame.maxY - top) < 2 {
                barHeight = bar.frame.height
            }
            if let bar = barHeight { keyboardTop = top - bar; found.append("上面一列選字高 \(Int(bar))") }
        }
        if found.joined() != lastKeyboards { lastKeyboards = found.joined(); trace("鍵盤：" + (found.isEmpty ? "沒有" : found.joined(separator: "、"))) }
    }

    /// 打完字之後欄位裡的內容對不對（輸入法或自動修正有時會改掉打的字）
    @MainActor private func expectValue(_ e: XCUIElement, _ want: String, _ what: String) throws {
        let got = see(e)?.value ?? ""
        if got != want { throw Fail("\(what)打進去的字不對：想打「\(want)」，欄位裡是「\(got)」") }
    }

    /// 手指上下拖 distance（負的：往上推，內容往下捲）。拖完停一下再放開，放開之後畫面不會繼續滑
    @MainActor private func drag(_ distance: CGFloat, x: CGFloat? = nil) {
        let b = band, x = x ?? dragLines[0]
        let from = distance < 0 ? b.bottom - 16 : b.top + 16
        trace("拖 \(Int(distance))（從 \(Int(x)), \(Int(from))）")
        point(x, from).press(forDuration: 0.05, thenDragTo: point(x, from + distance), withVelocity: .default, thenHoldForDuration: 0.3)
        usleep(300_000)
    }

    /// 鍵盤開著就收起來：從鍵盤上面往下拖進鍵盤裡（每一頁都設了「跟著手指收鍵盤」）。鍵盤開著時底部選單是收起來的。
    /// 幾條線依序試：留白那一條不會壓到輸入框；對話頁的訊息區在卡片裡面，留白那一條在它外面，要用內容裡面的
    @MainActor private func hideKeyboard() {
        syncKeyboard()
        guard let top = keyboardTop else { return }
        for x in dragLines + [screen.midX] {
            point(x, top - 150).press(forDuration: 0.05, thenDragTo: point(x, min(top + 250, screen.maxY - 30)), withVelocity: .default, thenHoldForDuration: 0.2)
            let deadline = Date().addingTimeInterval(3)
            repeat { usleep(300_000); syncKeyboard() } while keyboardUp && Date() < deadline
            if !keyboardUp { trace("收鍵盤（原本蓋到 y=\(Int(top))；從 x=\(Int(x)) 往下拖）"); return }
            trace("從 x=\(Int(x)) 往下拖，鍵盤沒有收起來")
        }
    }

    /// 在頁面最上面往下拉：下拉重新整理（先拉回最上面）
    @MainActor private func pullToRefresh() {
        let b = band
        for _ in 0..<4 { drag(b.bottom - b.top - 60) }
        usleep(1_500_000)
    }
}

/// 找畫面上東西的條件：having("label", "CONTAINS", "隊友")。
/// Linux 上的 Foundation 不支援用字串寫的條件式，那邊只做型別檢查（ios/Checks/typecheck.sh），給一個永遠成立的
private func having(_ key: String, _ how: String, _ value: String) -> NSPredicate {
    #if canImport(ObjectiveC)
    return NSPredicate(format: "\(key) \(how) %@", value)
    #else
    return NSPredicate(value: true)
    #endif
}

// MARK: - 結果

/// 每一步的結果與截圖：寫到 ios/Checks/shots/live/<開始的時間>/（從這個原始檔的位置往上找；模擬器裡的測試程式可以直接寫這台 Mac 上的資料夾）
private final class Recorder {
    private let folder: URL
    private let api: String
    private var steps: [[String: Any]] = []
    private var current: [String: Any]?
    private var files = 0
    private let started = Date()
    var failed: [String] { steps.filter { $0["state"] as? String == "沒過" }.compactMap { $0["name"] as? String } }

    init(api: String, source: String = #filePath) {
        self.api = api
        // 每跑一次一個資料夾（名字是開始的時間），舊的不刪；latest.txt 記最新的是哪一個
        let base = URL(fileURLWithPath: source).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Checks/shots/live", isDirectory: true)
        let clock = DateFormatter()
        clock.locale = Locale(identifier: "en_US_POSIX")
        clock.dateFormat = "yyyyMMdd-HHmmss"
        let name = clock.string(from: Date())
        folder = base.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? Data(name.utf8).write(to: base.appendingPathComponent("latest.txt"))
        write(done: false)
    }

    /// 正在跑的那一步做到哪裡了
    func running(_ name: String, _ trace: [String]) {
        current = ["name": name, "trace": trace]
        write(done: false)
    }

    func add(_ name: String, state: String, note: String, seconds: Double, shot: String?, said: [String], trace: [String]) {
        current = nil
        var row: [String: Any] = ["name": name, "state": state, "note": note, "seconds": (seconds * 10).rounded() / 10, "said": said, "trace": trace]
        if let shot { row["shot"] = shot }
        steps.append(row)
        print("［主線］\(state)　\(name)　\(note)")
        write(done: false)
    }

    private func file(_ name: String, _ ext: String) -> String {
        files += 1
        let safe = String(name.replacingOccurrences(of: "/", with: "／").replacingOccurrences(of: ":", with: "：").prefix(60))
        return String(format: "%02d ", files) + safe + "." + ext
    }

    func save(_ png: Data, _ name: String) -> String? {
        let f = file(name, "png")
        do { try png.write(to: folder.appendingPathComponent(f)); return f } catch { return nil }
    }

    /// 沒過的那一步：當時畫面上有哪些東西（XCUITest 看到的整棵樹），查原因用
    func dump(_ tree: String, _ name: String) {
        try? Data(tree.utf8).write(to: folder.appendingPathComponent(file(name + "（畫面上的東西）", "txt")))
    }

    func finish() { write(done: true) }

    private func write(done: Bool) {
        let env = ProcessInfo.processInfo.environment
        var out: [String: Any] = [
            "done": done, "steps": steps, "api": api,
            "passed": steps.filter { $0["state"] as? String == "通過" }.count, "failed": failed.count,
            "skipped": steps.filter { $0["state"] as? String == "沒跑" }.count,
            "seconds": Int(Date().timeIntervalSince(started)),
            "device": env["SIMULATOR_DEVICE_NAME"] ?? "", "system": ProcessInfo.processInfo.operatingSystemVersionString,
            "startedAt": ISO8601DateFormatter().string(from: started),
        ]
        if let current { out["running"] = current }
        guard let data = try? JSONSerialization.data(withJSONObject: out, options: [.prettyPrinted, .sortedKeys]) else { return }
        try? data.write(to: folder.appendingPathComponent("RESULT.json"))
    }
}
