# Fomo鬆 iOS App（SwiftUI，iOS 17 以上）

學生端的 App，和網頁共用同一套 REST API 與即時通道（WebSocket）。管理後台只有網頁版。

**畫面和網頁版在手機寬度的樣子相同**（2026-12-10 確認，規格書 D118）：頁首、底部五格選單、卡片、按鈕、表單、彈窗、圖示、字體與字級、行高、留白，都照 `web/src/style.css` 和各頁的 `.vue` 排。網頁改了樣式，App 要跟著改；怎麼對照見[和網頁對照](#和網頁對照)。

> **目前做到哪裡**見《[實作紀錄：iOS](../docs/3.1/實作紀錄-iOS.md)》：做了哪些畫面、怎麼驗證、和網頁還有哪些地方不一樣、哪些還沒做。

## 建立 Xcode 專案

```bash
brew install xcodegen          # 只要裝一次
cd ios && xcodegen generate    # 加了或刪了 Swift 檔之後要再跑一次
open CampusMatch.xcodeproj
```

`CampusMatch.xcodeproj`、`CampusMatch/Info.plist`、`CampusMatch/CampusMatch.entitlements` 都是 XcodeGen 依 `project.yml` 產生的；Info.plist 與 entitlements 不進版本控制。

Xcode Cloud：`ci_scripts/ci_post_clone.sh` 在雲端 clone 完先跑 `xcodegen generate`；`CampusMatch.xcodeproj` 也放進版本控制（讓 Xcode Cloud 找得到專案），Info.plist 與 entitlements 仍由 XcodeGen 產生、不進版本控制。

隱私清單 `Support/PrivacyInfo.xcprivacy` 進版本控制，`project.yml` 把它放進 Copy Bundle Resources；加了檔案或改了 `project.yml` 之後要重新執行 `xcodegen generate`。

專案裡有兩個 target：`CampusMatch`（App）和 `CampusMatchUITests`（主線 UI 測試，見最下面的「主線 UI 測試」）。

## 執行

1. 先啟動後端（見根目錄 README 第 12 節），確認 `http://localhost:8080/api/v1/health` 回 `{"status":"ok","ready":true}`。
2. 在 Xcode 選一台模擬器按 Run。登入頁最下面的「API 伺服器設定」預設：Xcode 按 Run（開發版）是 `http://localhost:8080`，Archive 出來送 TestFlight 的正式版是 Azure 示範主機 `https://campus-match-9800-4d2c19.azurewebsites.net`（`APIClient.defaultBase`）；實機要改成 Mac 的區網 IP（例如 `http://192.168.1.20:8080`）或部署的網址。只有本機與區網位址（localhost、`*.local`、IP）可以用 http，部署的網址要用 https（`NSAllowsLocalNetworking`）。送 TestFlight 前的事見 [`docs/3.1/上線前清單.md`](../docs/3.1/上線前清單.md)。
3. 示範模式的登入頁會列出示範帳號，點一下帶入帳號；密碼是部署時設定的示範密碼（`APP_DEMO_PASSWORD`，App 不內建）。
4. 登入憑證存在鑰匙圈（裝置第一次解鎖後才讀得到，不會備份到別的裝置）。

## 語言（繁體中文／英文）

- 規則和網頁相同（規格書 D112–D114）：還沒登入時看裝置的偏好語言，裡面有中文就用繁體中文，其餘用英文；登入頁和「帳號設定」各有一個切換鈕。登入後，本人剛在這台裝置選過、或帳號還沒存過語言，就把畫面上這一種存進帳號；帳號已經存過而且不一樣，照帳號的。
- App 裡寫的是中文，英文時用中文原文當鍵查字典。字典 `CampusMatch/en.json` 由 `Checks/i18n_sync.py` 產生：網頁字典（`web/src/locales/en.json`）有的句子直接沿用，只有 App 才有的寫在 `Checks/i18n_extra.json`。**在 App 裡加了新的中文字，要重跑一次 `python3 ios/Checks/i18n_sync.py`。**
- 伺服器回來的文字（技能、比賽類別、錯誤訊息、通知）用伺服器的字典換，規則和網頁的 `web/src/i18n.js` 相同，兩邊用同一批案例比對（`Checks/i18n.sh`）。
- `Text(變數)` 會先查一次字典再顯示，和網頁範本的 `{{ 變數 }}` 一樣（值剛好是固定選項或系統訊息時換成英文）。同學自己打的字（聊天訊息）要原樣顯示，用 `Text(verbatim:)`。
- 比賽簡章、科目名稱、老師資料、聊天訊息維持原文。

## APNs 推播（D44）

- 需要 Apple Developer 帳號；在 Apple Developer → Keys 建立 APNs Auth Key（.p8），記下 Key ID、Team ID，並把 Team ID 填進 `project.yml` 的 `DEVELOPMENT_TEAM`。
- 後端以環境變數啟動：`APNS_KEY_PATH=/path/AuthKey_XXXX.p8 APNS_KEY_ID=XXXX APNS_TEAM_ID=YYYY APNS_BUNDLE_ID=io.github.jackiepeng2023-ui.fomo APNS_SANDBOX=true`。
- 推播只能在實機測試；模擬器仍會收到站內通知（右上角的鈴鐺）。未設定金鑰時後端只記錄 log，其餘功能不受影響。
- 新訊息的推播只寫「你有新訊息」，不放訊息內容（D93）。
- 點推播會開到那一則通知對應的頁面（推播帶的 `link` 和站內通知是同一個路徑）；App 還沒啟動完就先記著，主畫面出來再開。**實機還沒有測過。**

## 和網頁對照

`Theme.swift` 是網頁 `style.css` 在手機寬度（760px 以下）的翻版，網頁的 1px 在 App 裡是 1 點。每個元件上面的註解寫著它對應的 CSS 類別，照名稱就找得到：

| 網頁 | App（`Theme.swift`） |
|---|---|
| `.card`、`.card.soft`、`.panel`、`.hub-main`、`.acard`、`.listrow` | `.card()`、`.softCard()`、`.panel()`、`.hubMain()`、`.acard()`、`.listRow()` |
| `.btn`（`.white`／`.secondary`、`.ghost`、`.danger`、`.sm`、`.tiny`、`.block`） | `.buttonStyle(.fomo(…))`、`.fomoTiny(…)` |
| `.tag`／`.pill`、`.chip`、`.fpill`、`.subtabs`、`.segment`、`.vt`、分頁 | `Tag`、`Chip`、`FilterPill`、`SubTabs`、`Segment`、`ViewToggle`、`Pager` |
| `input`、`select`、`textarea`、日期、數字、勾選、開關 | `InputField(…).fieldBox()`（提示字自己畫，太長時和網頁一樣直接截掉）、`SelectBox`（箭頭照瀏覽器的畫法，`SelectArrow`）、`TextArea`、`DateField`、`NumberField`、`CheckMark`、`FomoSwitch` |
| `.row`、`.tags`（會換行的橫排）、`.stack`、`.page` | `FlowLayout`、`Stack`、`PageScroll` |
| `table`、`.tablewrap` | `TableWrap`、`CSSTable`（欄寬照 CSS 表格的算法分）、`Th`、`.td()`、`TableRule` |
| 一段字裡夾著不同字級、標籤、連結、按鈕（行內的排法） | `InlineText`、`InlineLink`、`ChipText`；表列式的一格是 `ListCell` |
| 彈窗（`Modal.vue`）、提示訊息（`.toast`）、`.crumb`、`.hub-side` | `.fomoModal(…)`、`ToastView`、`Crumb`、`HubSide` |
| 一段字（`p`、`div`、`span` 裡的文字）、字級與行高 | `Para(字, 字級, 粗細, lh: 行高倍數, color:)`，以及 `H1`…`H4`、`Sub`、`SubSmall`、`Hint`、`Lead`；不會換行的標籤、要接其他 Text 的用 `Text(…).css(字級, 粗細, lh:)` |
| 圖示（`Ico.vue`） | `Ico(name:)`，圖在 `Assets.xcassets/ico-*.imageset`（同一組線條圖轉成 SVG） |
| 字體（Arial、蘋方） | `WebFont`、`Font.px()`；網頁在 iPhone 上英數是 Arial、中文是蘋方，App 用同一組。等寬字（`pre`、Prompt）是 Menlo 加蘋方 |

各頁的畫面檔和網頁的 `.vue` 一對一（見下面的檔案表），區塊的順序、文字、條件都照著排。

改了畫面之後的檢查方式：用畫面快照把 App 每一頁拍下來，和網頁在手機寬度的截圖接成整頁逐頁比（`Checks/shots/`，說明在 [`Checks/README.md`](Checks/README.md)）。

排版時最容易錯的幾件事（都是對照時量出來的，細節在《實作紀錄：iOS》）：

- 上下相鄰的兩個 margin，網頁取大的那一個，不是相加；包在可以捲的框、flex 或 grid 裡的不合併。
- 同一個元素有兩條規則時，看哪一條比較優先（例如 `class="card soft empty"` 的留白是 `.card.soft` 的 18，不是 `.empty` 的 30／12）。
- `<label>` 都有 `margin-bottom: 5px`、字級 13px，拿來當按鈕或勾選列時也帶著。
- 核取方塊有瀏覽器預設的外距（上 3、右 3、下 3、左 4），含核取方塊的那一列會高 3 到 4 點。
- `textarea` 下面瀏覽器會多留 6.5 點。
- 帶小數的字級（14.5、15.5）不能經過 `UIFontMetrics.scaledFont`，會被進位成整數。
- 會換行的一段字用 `Para(…)`，不要用 `Text(…).css(…)`：SwiftUI 的 Text 在最後一行只剩一兩個字時，會把前一行最後一個詞也帶下來（系統避免孤字，沒有公開的開關），網頁不會。`Para` 一行放得下時就是一個 Text；要換行的中文段落改成一個字一個字排。英文、有換行符號、超過 240 字的仍然是 Text。
- 放進表格的按鈕用 `BtnText(字)` 當 label：英文介面按鈕上的字可以換行，表格分欄寬要知道「最長的那個詞多寬」，Text 自己回報的最窄只有一個字母。
- 多行輸入框的「最多幾行」（`lineLimit`）算高度時不含行距：行距加大的輸入框，行數要換算過再給（`TextArea` 裡有算式）。
- 變淡（`opacity`）、加陰影（`shadow`）之前先 `.compositingGroup()`：CSS 是整顆一起算，SwiftUI 預設一層一層各自算。變淡時白底會透出後面的陰影；陰影則是每一層各有一份、疊起來比網頁深。
- 圖示和文字上下排在一起置中時，文字要算一整行的高度（`.css(字級, 粗細)`），不要只給字體（`.font(.px(…))`）：只算字體原本的高度，上面的圖示會被往下推（底部選單量到低 3 點）。
- 有框的圖（頭像 `AvatarView`、松鼠 `Squirrel`）：圖鋪滿的是框裡面那一塊，邊長比整顆少 4；絕對位置的小東西（`.round .badge` 的 `right`、`top`）是從框的裡面算起，換成從外緣算要扣掉框的寬度。
- flex 沒寫 `align-items` 時，同一列的項目會拉成一樣高。按鈕平分一列的地方用 `FlowLayout(stretch: true, fill: true)`，外面加 `.environment(\.stretchY, true)` 讓按鈕肯長高（中文介面看不出差別，英文介面按鈕的字換成好幾行時才會）。
- 同一行裡兩個行內元素（標籤、連結）中間如果只隔著範本裡的空白，寬度是一個空格（字級的 0.278 倍），不是固定的 8 或 10。
- 要把超出的內容截掉時，`frame(maxWidth: .infinity)` 要一起寫 `minWidth: 0`，不然框會跟著內容變寬、截不到。

**刻意和網頁不一樣的地方**（清單與理由在《實作紀錄：iOS》）：登入頁多一個「API 伺服器設定」（放在卡片下面原有的留白裡，不佔高度）、保留從螢幕左緣右滑回上一頁、下拉選單與日期點開後是 iOS 的選單、多行輸入框會跟著字數長高、沒有管理後台。

## 檔案

| 檔案 | 對應的網頁 | 內容 |
|---|---|---|
| `Models.swift` | `store.js` | 帳號、個人檔案、參考資料；標籤、日期與倒數（用伺服器時間算）、介面文字函式 `L()`／`F()`／`S()` |
| `ModelsTeam.swift` | — | 比賽、隊伍牆、隊伍頁、申請與邀請、找同學、找老師、履歷、互評、投稿；各畫面的顯示文字 |
| `ModelsChat.swift` | — | 對話、訊息、即時事件、通知、通知連結 → 畫面（`AppLink`）、訊息清單的去重與排序（`ChatLog`） |
| `ModelsProfile.swift` | — | 編輯履歷、成長方向、AI 成長建議、帳號設定、投稿表單 |
| `ModelsAssistant.swift` | — | AI 助理的回覆、步驟、卡片、開隊草稿（不含分數） |
| `Terms.swift` | `Login.vue` | 註冊頁的同意內容（由 `Checks/terms_sync.py` 產生，不要直接改） |
| `I18n.swift`、`en.json` | `i18n.js`、`locales/en.json` | 語言切換與英文字典（`en.json` 由 `Checks/i18n_sync.py` 產生，不要直接改） |
| `APIClient.swift` | `api.js` | URLSession async/await 客戶端、錯誤處理、伺服器時間、登入憑證（鑰匙圈） |
| `Realtime.swift` | `realtime.js` | WebSocket：驗證、每 25 秒 ping、斷線重連（1、2、4…最長 30 秒）、重連期間輪詢 |
| `AppState.swift` | `store.js`、`boot.js`（路由） | 登入者、參考資料、未讀數、對話列表、即時事件的分送、換頁與通知連結 |
| `CampusMatchApp.swift` | `main.js`、`boot.js` | App 進入點、APNs、回到前景時重連 |
| `Theme.swift` | `style.css` | 樣式與共用元件（見上面的對照表） |
| `RootTabView.swift` | `App.vue` | 頁首、底部五格選單、每一格自己的一疊頁面 |
| `LoginView.swift` | `Login.vue` | 登入、註冊（含兩段同意內容）、API 伺服器設定（只有 App 有） |
| `CompetitionsView.swift` | `Competitions.vue`、`CompetitionDetail.vue` | 找比賽（框框式／表列式）、比賽頁、申請加入 |
| `SubmitCompetitionForm.swift` | `SubmitCompetition.vue` | 投稿比賽 |
| `TeamsView.swift` | `Teams.vue` | 找隊友 › 找隊伍（框框式／表列式） |
| `PeopleView.swift` | `PeopleTab.vue` | 找隊友 › 找同學、邀請 |
| `TeamSheets.swift` | `OpenTeamModal.vue`、`OpenTeamForm.vue`、`TeamPeek.vue` | 開隊、隊伍彈窗（直接申請）、邀請 |
| `TeamView.swift` | `Team.vue`、`RegistrationTrack.vue`、`ConfirmButton.vue` | 隊伍頁、報名追蹤 |
| `TeachersView.swift` | `Teachers.vue` | 找老師（表列式／框框式） |
| `MessagesView.swift` | `Messages.vue` | 訊息中心、洽談與隊伍群組 |
| `NotificationsView.swift` | `Notifications.vue` | 通知中心 |
| `ProfileView.swift` | `Profile.vue`、`ResumeSheet.vue`、`PublicProfile.vue` | 個人頁（履歷總覽）、看別人的履歷 |
| `ProfileEditView.swift` | `Profile.vue`、`SkillPicker.vue` | 編輯履歷七段 |
| `CoursePickerView.swift` | `CoursePicker.vue` | 從科目清單填成績 |
| `GrowthView.swift` | `Profile.vue`、`GrowthPrompt.vue` | 成長方向、AI 成長建議 |
| `AccountView.swift` | `Account.vue` | 個人管理中心、帳號設定 |
| `ReviewView.swift` | `Review.vue` | 互評 |
| `AssistantView.swift` | `Assistant.vue`、`CompetitionCard.vue`、`TeammatesCard.vue`、`TeachersCard.vue`、`ActionCard.vue` | AI 助理 |
| `DevShots.swift` | — | 畫面快照工具（只在開發版＋模擬器編進去） |
| `Assets.xcassets` | `web/src/assets/` | App 圖示、強調色、松鼠圖與橫幅、線條圖示 |

`CampusMatchUITests/`（另一個 target，不屬於 App）：`MainLineUITests.swift` 是主線 UI 測試，`Backend.swift` 是測試用來扮演另一位同學、核對結果的小型 API 客戶端。

## 檢查

`Checks/` 不屬於 App（`project.yml` 裡 App 的 sources 只有 `CampusMatch/`）。除了畫面快照與主線 UI 測試，其餘都不需要 Mac：Linux 與 macOS 都能跑，需要 Swift 5.9 以上的工具鏈。

| 檢查 | 指令 | 驗證什麼 | 不能驗證什麼 |
|---|---|---|---|
| 契約測試 | `ios/Checks/contract.sh [baseURL] [示範密碼]` | 把 App 原封不動的資料層編成命令列程式，對執行中的後端跑 31 項：登入後載入的資料、找比賽、隊伍牆、隊伍頁、找同學、找老師、主線（開隊 → 申請 → 洽談 → 成隊 → 報名追蹤）、通知、互評、編輯履歷、成長方向、AI 助理、投稿、註冊與刪除帳號、通知連結、即時訊框 | 畫面；WebSocket 連線本身（Linux 沒有） |
| 型別檢查 | `ios/Checks/typecheck.sh` | 用 `Checks/stubs/` 的 SwiftUI／UIKit 介面樁（只有簽章、沒有實作）檢查 30 個原始檔；再用 XCTest 的介面樁檢查主線 UI 測試的 2 個檔案 | 介面樁是手寫的，不保證和 Apple 的 SwiftUI 完全一致；`CampusMatchApp.swift` 與左緣右滑那一段不在範圍內。**通過不等於 Xcode 編譯通過** |
| 同意內容 | `python3 ios/Checks/terms_sync.py --check` | `Terms.swift` 和網頁 `Login.vue` 的兩段同意內容逐字相同 | — |
| 英文字典 | `python3 ios/Checks/i18n_sync.py --check` | App 裡每一句中文都有英文、`en.json` 是最新的、參數有對上 | 英文讀起來自不自然 |
| 英文規則 | `ios/Checks/i18n.sh` | 同一批文字，App 的規則和網頁的規則換出來的英文逐筆相同 | 同上 |
| 表格與行內文字 | `ios/Checks/table.sh` | `CSSTable` 分出來的欄寬和在網頁上量到的相同（4 張表）；`InlineText` 斷成小段的位置（中文一字一段、標點黏前後、英文一詞一段） | 只測算術，不測畫面 |
| 畫面快照與網頁對照 | 見 [`Checks/README.md`](Checks/README.md) | App 每一頁在模擬器上的樣子；和網頁同一步的截圖比上下的位置，再並排用眼睛看 | 要 Mac 與 Xcode；示範資料是存下來的回應，送出資料的動作不會成功；即時通道與推播不在範圍內 |
| 主線 UI 測試 | Xcode：Product → Test（⌘U），見下面 | 在模擬器上實際點、打字、捲動，App 接真的後端把主線走一遍（15 步）；對方的動作有沒有即時出現在畫面上；每一步之後後端的資料對不對 | 要 Mac、Xcode 與在本機執行的示範後端；只走主線的一條路，不看排版；推播、實機不在範圍內 |

契約測試一開始會用管理員帳號重置示範資料，過程中會寫入資料，只能對示範環境（`APP_SEED_MODE=demo`）執行。

### 主線 UI 測試（`CampusMatchUITests/`）

讓 Xcode 自己操作模擬器上的 App：選比賽 → 開隊 → 推薦與邀請 → 申請 → 洽談 → 成隊 → 報名追蹤，最後換成申請人的角色再走一小段（找隊 → 申請 → 對方接受）。
App 上登入的是示範帳號張俊傑（隊長）；另一位同學江筱涵的動作由測試直接呼叫後端的 API，所以「對方做了事，畫面不用重新整理就更新」也一起驗。

1. 在這台 Mac 啟動示範後端：專案根目錄執行 `docker compose --profile app up -d --build`（`http://localhost:8080`）。
2. Xcode 選一台模擬器，Product → Test（⌘U）。整趟大約 9 到 12 分鐘（2026-12-11 在 iPhone 18 Pro 模擬器上整趟跑完兩次，686 秒與 535 秒），另外每次要等 2 到 3 分鐘讓 Xcode 編譯、啟動測試程式。慢在 XCUITest 每問一次畫面都要把整頁的無障礙樹走一遍。
3. 結果在 `ios/Checks/shots/live/<開始的時間>/`（不進版本控制；每跑一次一個資料夾，舊的不會刪，`live/latest.txt` 記最新的是哪一個）：`RESULT.json` 是每一步過了沒有、花了幾秒、畫面跳出過哪些訊息、點了哪裡（正在跑的那一步也會寫進去）；每一步一張截圖；沒過的那一步另外存一份當時畫面上有哪些東西（`.txt`）。Xcode 的測試報告裡也有同樣的截圖。

另一支 `testLegalPages` 只看畫面、**不重置資料**（約 4 分鐘）：登入張俊傑 → 個人管理中心 → 帳號設定的「關於」→ 隱私權政策、服務條款、開源授權各開一次（開源授權捲到授權全文）→ 登出，在註冊頁點「服務條款」；最後停在登入頁。後端要有 `GET /meta/legal`（舊版就在第一步停下來）。只跑這一支：在 Xcode 點 `func testLegalPages()` 左邊的菱形。2026-12-11 跑過，7 步全過（262 秒）。

- **一開始會重置示範資料**（`POST /admin/reset`），過程中會寫入資料。後端不是示範模式（`APP_SEED_MODE=demo`）時第一步就停下來，不會動資料。
- 這一次執行固定用繁體中文、連 `http://localhost:8080`，不改 App 存起來的設定；App 已經登入張俊傑就沿用，否則用示範帳號登入。
- 示範密碼讀環境變數 `APP_DEMO_PASSWORD`；沒有設定就讀 `backend/src/main/resources/application.yml` 裡的預設值。後端的位址可以用 `FOMO_API` 換掉。兩個都設在 Scheme 的 Test › Arguments › Environment Variables。
- `ios/Checks/shots/RUN` 還在的時候（畫面快照模式）不會跑：那時 App 用的是存下來的資料，不連後端。
- 重置示範資料有時要等很久（2026-12-11 有兩次等超過 30 秒，其中一次 Mac 的螢幕鎖著），測試對後端的每個請求最多等 2 分鐘。
- 捲動是用拖的：起點在左邊的留白（頁面 x=24、彈窗 x=22；螢幕右邊那一條是捲軸的範圍，不當起點），瞄準看得到的範圍裡面，拖完重新量位置，不在範圍裡就再拖。手指拖多遠和畫面動多遠對不上是常態（《[實作紀錄：iOS](../docs/3.1/實作紀錄-iOS.md)》第 4.3 節第 5 點），所以不能靠「拖一次就到」。
- 模擬器有時不會跳出螢幕鍵盤（2026-12-11 第 9 次就是：鍵盤的位置一直在螢幕外面），兩種情況測試都能跑。鍵盤開著的時候，被蓋住的範圍要連鍵盤上面那一列選字一起算。
- 測試靠畫面上的字和幾個識別名稱（`accessibilityIdentifier`）找東西：底部選單 `tab-<名稱>`、跳出來的訊息 `toast`、搜尋框 `competitions-search`／`teams-search`、開隊表單 `open-team-title`／`open-team-intro`、`invite-note`、`apply-note`、`chat-input`、`login-password`。改了這些畫面的文字，測試要跟著改。
