# Fomo鬆 iOS App（SwiftUI，iOS 17 以上）

學生端的 App，和網頁共用同一套 REST API 與即時通道（WebSocket）。主選單和網頁相同：找比賽、找隊友、找老師、訊息、個人頁；右上角是通知中心與個人管理中心。
配色、松鼠圖、卡片與按鈕的樣子沿用網頁的 Fomo鬆 視覺；底部分頁列、返回手勢、鍵盤等操作用 iOS 原生的（規格書第 11 節）。管理後台只有網頁版。

> **目前做到哪裡（2026-12-10，iOS 更新的階段 1）**
>
> | 項目 | 狀態 |
> |---|---|
> | Xcode 建置（模擬器 iPhone 18 Pro） | 成功，編譯錯誤與警告都是 0；登入頁在模擬器上的樣子看過【一手：實跑，2026-12-10】 |
> | 資料層換成 3.1（隊伍牆、隊伍、對話、同學、老師、履歷、通知、互評、AI 助理卡片） | 完成；契約測試 30 項全過【一手：實跑】 |
> | 即時連線（WebSocket，協定和網頁相同；斷線改每 10 秒輪詢、自動重連） | 程式完成；伺服器送的 10 種訊框都解得開【一手：實跑】。**連線本身還沒有實測**（開發環境的 Linux 沒有 WebSocket，要在模擬器接後端才測得到） |
> | 登入、註冊（同意內容由 `Checks/terms_sync.py` 從網頁的 `Login.vue` 產生，逐字相同） | 完成 |
> | 找比賽（搜尋、狀態、領域、想參加）、比賽頁（規則、需要的能力、正在找人的隊伍、申請加入） | 完成 |
> | 找隊友 › 找隊伍（搜尋、適合我、我的隊伍、領域） | 完成；卡片點進去的隊伍頁在階段 2 |
> | 找老師（排序依據、搜尋、系所、分頁） | 完成 |
> | 訊息（對話列表、洽談與隊伍群組、傳送與重送、補漏、已讀、接受／婉拒／取消） | 完成；隊伍群組裡的報名追蹤在階段 2 |
> | 個人頁（履歷總覽）、看別人的履歷 | 完成；編輯履歷與成長方向在階段 3 |
> | 通知中心（六個類別、待處理、單則與全部已讀） | 完成 |
> | 開隊、隊伍頁、找同學、報名追蹤 | 階段 2 |
> | 個人管理中心（目前只有基本資料與登出）、互評、AI 助理、成長建議、投稿比賽 | 階段 3 |
> | 英文切換、點推播跳到對話 | 階段 4 |
>
> 還沒做的畫面，App 會顯示「這一頁還在製作中」，先用網頁版操作那一步。

## 建立 Xcode 專案

```bash
brew install xcodegen          # 只要裝一次
cd ios && xcodegen generate    # 加了或刪了 Swift 檔之後要再跑一次
open CampusMatch.xcodeproj
```

`CampusMatch.xcodeproj`、`CampusMatch/Info.plist`、`CampusMatch/CampusMatch.entitlements` 都是 XcodeGen 依 `project.yml` 產生的，不進版本控制。

## 執行

1. 先啟動後端（見根目錄 README 第 12 節），確認 `http://localhost:8080/api/v1/health` 回 `{"status":"ok","ready":true}`。
2. 在 Xcode 選一台模擬器按 Run。登入頁最下面的「API 伺服器設定」預設是 `http://localhost:8080`；實機要改成 Mac 的區網 IP（例如 `http://192.168.1.20:8080`）或部署的網址。
3. 示範模式的登入頁會列出示範帳號，點一下帶入帳號；密碼是部署時設定的示範密碼（`APP_DEMO_PASSWORD`，App 不內建）。
4. 登入憑證存在鑰匙圈（裝置第一次解鎖後才讀得到，不會備份到別的裝置）。

## APNs 推播（D44）

- 需要 Apple Developer 帳號；在 Apple Developer → Keys 建立 APNs Auth Key（.p8），記下 Key ID、Team ID，並把 Team ID 填進 `project.yml` 的 `DEVELOPMENT_TEAM`。
- 後端以環境變數啟動：`APNS_KEY_PATH=/path/AuthKey_XXXX.p8 APNS_KEY_ID=XXXX APNS_TEAM_ID=YYYY APNS_BUNDLE_ID=tw.edu.fcu.campusmatch APNS_SANDBOX=true`。
- 推播只能在實機測試；模擬器仍會收到站內通知（右上角的鈴鐺）。未設定金鑰時後端只記錄 log，其餘功能不受影響。
- 新訊息的推播只寫「你有新訊息」，不放訊息內容（D93）。

## 檔案

| 檔案 | 內容 |
|---|---|
| `Models.swift` | 帳號、個人檔案、參考資料；標籤、日期與倒數（用伺服器時間算）、介面文字函式 `L()`／`F()`／`S()` |
| `ModelsTeam.swift` | 比賽、隊伍牆、隊伍頁、申請與邀請、找同學、找老師、履歷、互評、投稿；各畫面的顯示文字 |
| `ModelsChat.swift` | 對話、訊息、即時事件、通知、通知連結 → 畫面（`AppLink`）、訊息清單的去重與排序（`ChatLog`） |
| `ModelsAssistant.swift` | AI 助理的回覆、步驟、五種卡片、開隊草稿（不含分數） |
| `Terms.swift` | 註冊頁的同意內容（由 `Checks/terms_sync.py` 產生，不要直接改） |
| `APIClient.swift` | URLSession async/await 客戶端、錯誤處理、伺服器時間、登入憑證（鑰匙圈） |
| `Realtime.swift` | WebSocket：驗證、每 25 秒 ping、斷線重連（1、2、4…最長 30 秒）、重連期間輪詢 |
| `AppState.swift` | 登入者、參考資料、未讀數、對話列表、即時事件的分送、換頁與通知連結 |
| `CampusMatchApp.swift` | App 進入點、APNs、回到前景時重連 |
| `Theme.swift` | Fomo鬆 的配色與元件：卡片、按鈕、標籤、篩選鈕、分段、頭像、松鼠、提示條 |
| `RootTabView.swift` | 底部五格分頁、頁首（FOMO鬆、鈴鐺、頭像）、往下一層的畫面 |
| `LoginView.swift` | 登入、註冊（含兩段同意內容）、API 伺服器設定 |
| `CompetitionsView.swift` | 找比賽、比賽頁、申請加入 |
| `TeamsView.swift` | 找隊友 › 找隊伍 |
| `TeachersView.swift` | 找老師 |
| `MessagesView.swift` | 訊息中心、對話 |
| `ProfileView.swift` | 個人頁（履歷總覽）、看履歷 |
| `NotificationsView.swift` | 通知中心 |
| `AccountView.swift` | 個人管理中心（階段 3 補完） |
| `CoursePickerView.swift` | 科目清單填成績（階段 3 接到「編輯履歷」） |
| `Assets.xcassets` | App 圖示、強調色、松鼠圖與橫幅（圖檔由同學提供，和網頁用的是同一批） |

## 檢查

`Checks/` 不屬於 App（`project.yml` 的 sources 只有 `CampusMatch/`）。前兩支需要 Swift 5.9 以上的工具鏈，Linux 與 macOS 都能跑。

| 檢查 | 指令 | 驗證什麼 | 不能驗證什麼 |
|---|---|---|---|
| 契約測試 | `ios/Checks/contract.sh [baseURL] [示範密碼]` | 把 App 原封不動的資料層（`Models*.swift`、`Terms.swift`、`APIClient.swift`、`Realtime.swift`）編成命令列程式，對執行中的後端跑 30 項：50 位示範學生登入後載入的資料、找比賽、想參加、隊伍牆、隊伍頁、找同學、找老師、主線七步（開隊 → 申請 → 洽談 → 接受 → 邀請 → 調整招募 → 成隊 → 報名追蹤 → 退出、請離、解散）、互評、履歷、證據、投稿、AI 助理五張卡片、註冊、通知連結、訊息清單的去重、即時訊框。每個回應都要解得開，每段顯示文字都要組得出來 | SwiftUI 畫面、WebSocket 連線本身、鑰匙圈、推播 |
| 型別檢查 | `ios/Checks/typecheck.sh` | 用 `Checks/stubs/` 的 SwiftUI／UIKit 介面樁（只有簽章、沒有實作）檢查 19 個原始檔 | 介面樁是依 iOS 17 SDK 手寫的，不保證和 Apple 的 SwiftUI 完全一致；`CampusMatchApp.swift` 不在範圍內。**通過不等於 Xcode 編譯通過** |
| 同意內容 | `python3 ios/Checks/terms_sync.py --check` | `Terms.swift` 和網頁 `Login.vue` 的兩段同意內容逐字相同 | — |

契約測試一開始會用管理員帳號重置示範資料，過程中會寫入資料，只能對示範環境（`APP_SEED_MODE=demo`）執行。
