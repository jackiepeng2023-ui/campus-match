# ios/Checks：資料層、型別、文字與畫面的檢查

這個資料夾不屬於 App（`ios/project.yml` 裡 App 的 sources 只有 `CampusMatch/`）。每一支驗證什麼、不能驗證什麼，見 [`ios/README.md`](../README.md#檢查)。

| 檔案 | 用途 |
|---|---|
| `contract.sh`、`contract/main.swift` | 契約測試：App 的資料層（`Models*.swift`、`Terms.swift`、`I18n.swift`、`APIClient.swift`、`Realtime.swift`）編成命令列程式，對執行中的後端跑 31 項 |
| `typecheck.sh`、`stubs/SwiftUI.swift`、`stubs/UIKit.swift`、`stubs/XCTest.swift` | 型別檢查：以介面樁（只有簽章）檢查 `CampusMatchApp.swift` 以外的 30 個原始檔，以及主線 UI 測試（`ios/CampusMatchUITests/`）的 2 個檔案 |
| `terms_sync.py` | 註冊頁的同意內容：從網頁的 `Login.vue` 產生 `Terms.swift`；`--check` 比對兩邊是否逐字相同 |
| `i18n_sync.py`、`i18n_extra.json`、`i18n_skip.txt` | 英文字典：從 App 的原始碼抓出每一句中文，網頁字典有的直接沿用，只有 App 才有的寫在 `i18n_extra.json`，產生 `CampusMatch/en.json`；`--check` 檢查有沒有漏翻、參數有沒有對上 |
| `i18n.sh`、`i18n/` | 英文規則的對照測試：同一批文字各用網頁的規則（`web/src/i18n.js`）和 App 的規則（`I18n.swift`）換成英文，逐筆比對結果是否相同 |
| `table.sh` | 表格分欄寬的算術、行內文字怎麼切段：把 `Theme.swift` 裡那兩個函式抽出來單獨編譯，用網頁在手機寬度量到的欄寬來對（專業技能、修課成績、科目清單、證照與作品集四張表） |
| `shots/` | 畫面快照與網頁對照：不接後端，把 App 的每個畫面在模擬器上跑一遍存成圖，再和網頁版在手機寬度的截圖逐頁比（見下面） |
| `shots/live/` | 主線 UI 測試（`ios/CampusMatchUITests/`，在 Xcode 按 Product → Test）每一步的截圖與 `RESULT.json`，每跑一次一個資料夾。不進版本控制；做法見 [`ios/README.md`](../README.md#主線-ui-測試campusmatchuitests) |

`stubs/` 裡的檔案**不是** SwiftUI，也不能用來執行 App；簽章依 iOS 17 SDK 的公開介面手寫（少數幾個是 iOS 26 才有的），只為了讓 Swift 編譯器能檢查 App 自己的程式。通過這幾支檢查不等於 Xcode 編譯通過。
`RootTabView.swift` 最後那一段（從螢幕左緣右滑回上一頁）靠 Objective-C 的方法覆寫，Linux 上檢查不到，用 `#if !FOMO_TYPECHECK` 跳過，只有 Xcode 會編到。

## 畫面快照（`shots/`）

用途：改了畫面之後，一次把所有畫面拍下來，和網頁版逐頁對照。只在**開發版＋模擬器**有作用，正式版不會編進這段程式（`CampusMatch/DevShots.swift`）。

```bash
touch ios/Checks/shots/RUN        # 只想拍幾個畫面：echo "20,22" > ios/Checks/shots/RUN（步驟名稱的開頭，用逗號隔開）
# 然後在 Xcode 選一台模擬器按 Run；跑完 App 會自己刪掉 RUN，下次執行就是一般的 App
```

| 檔案 | 內容 |
|---|---|
| `shots/tour.json` | 要拍的每一步：用哪一位示範同學的資料（`persona`）、到哪一頁（`link`，和網頁相同的路徑）、哪一種語言（`lang`）、先打開什麼（`flags`）、要不要往下捲著拍到底（`pages` 大於 1） |
| `shots/fixtures/<角色>/` | 示範資料：那位同學在那個時間點看到的 API 回應（`index.json` 是「請求 → 檔名」的對照與當時的伺服器時間） |
| `shots/capture.py` | 重新產生上面兩樣：對一台 Demo 模式的後端把主線走一遍再存檔（會重置示範資料）。`APP_DEMO_PASSWORD=… python3 ios/Checks/shots/capture.py http://localhost:8080 [--web <資料夾>]` |
| `shots/web.py` | `capture.py --web <資料夾>` 時用：同一份資料、同一步，把**網頁版**在手機寬度（402 × 778，iPhone 扣掉上下安全區）也拍一張，另外寫一份 `web.json` 記彈窗捲到哪裡。需要 Python 的 playwright 與 Chromium |
| `shots/compare.py` | 把 App 的快照和網頁的截圖逐頁對照（用法見下面）。需要 Pillow 與 numpy |
| `shots/out/` | App 拍出來的 PNG 與 `DONE.json`（拍了哪些、每一張捲到哪裡、哪些請求在示範資料裡找不到、每一步花了多久 `timing`、蘋方與 Arial 帶哪些 OpenType 功能 `fontFeatures`）。不進版本控制 |

`flags` 裡由快照工具自己處理的兩種（其餘的由各個畫面讀，用來先打開彈窗、帶入範例文字）：

| 寫法 | 作用 |
|---|---|
| `list`、`card` | 這一步用表列式或框框式（找比賽、找隊友、找同學、找老師）。沒寫就是預設：找老師表列式，其餘框框式。**跑快照會清掉模擬器上記住的顯示方式** |
| `metrics=1`…`6` | 不顯示登入頁，改顯示量字的畫面（`DevShots.swift` 的 `MetricsView`）；網頁不拍。1–3 量每一行多高，4 量全形標點的間距（同一句排三次：原本的、打開字體的 chws、打開 halt，看蘋方有沒有這個功能），5 量帶小數的字級（14.5、15.5、12.5、13.5）有沒有被進位成整數，6 看最後一行只剩一兩個字時系統怎麼斷行（同一句排七次：原樣、後面加空白或零寬字元的五種寫法、最後一格是一個字一個字自己排） |

- 快照模式下 App 不連後端、不連即時通道、不問推播權限；送出資料的動作一律不會成功（示範資料是唯讀的）。
- 示範資料裡的老師換成了代稱（「示範老師甲」），不另外留一份真實的老師資料；學生是系統內建的示範帳號。網頁那一邊拍的時候，老師列表與 AI 助理對話這兩種請求也回存下來的這一份（`web.py` 的 `guard`），所以兩邊顯示的是同一份文字，網頁的對照圖上也是代稱。有哪一筆沒對到存下來的檔案，`capture.py` 最後會列在「沒拍到的」裡面——**那一張就可能有老師的本名，不要放進版本控制，也不要外傳。**
- 網頁那一邊關掉了「相鄰的全形標點擠成半形」（CSS 的 `text-spacing-trim`，在開的分頁裡加一條 `html { text-spacing-trim: space-all }`，網頁的程式沒有動）。Chromium 預設會擠，但只有字體帶 `halt` 或 `chws` 這兩個 OpenType 功能時才做：Linux 上的 Noto Sans CJK 有，iPhone、Mac 上的蘋方沒有（看 `DONE.json` 的 `fontFeatures`；`00-metrics-4` 也量過，打開之後寬度沒變），Safari 也還沒有這個屬性。不關的話，有連續標點的長句子在對照圖上會比 App 少一兩行，那是 Linux 的字體造成的，不是 App 和網頁的差別。
- 網頁在拍的時候只讀不寫：網頁送出的寫入（標成已讀、把語言存進帳號）都被擋下來，示範資料才不會因為多拍了網頁而不一樣。AI 成長建議那幾步（組提問、送出前確認、回答）回的是 `capture.py` 存下來的那一份回應，和 App 重播的是同一份，不會再向語言模型問一次，「今天還可以問幾次」兩邊才會一樣。
- App 和網頁拍 AI 助理的對話時，第一則回覆的「步驟」都是打開的（才看得到那一塊）；其餘的回覆是收起來的，和平常一樣。
- 後端的回應格式改了，或 App 多了新畫面，要重跑 `capture.py`（新畫面記得在裡面補上那一頁會要的請求與 `tour` 的步驟）。
- 要拍「請 AI 回答」那幾步，後端要接語言模型；沒有金鑰時可以用本機的測試替身 `backend/tools/mock_anthropic.py`（固定的回覆，不連外面），見《[接入 AI API](../../docs/3.1/接入AI-API.md)》。

## 和網頁對照（`shots/compare.py`）

App 的畫面要和網頁長得一樣。對照分兩步，兩邊的圖都縮到 402 寬（1 點 = 網頁的 1px）：

```bash
# 1. App 往下捲著拍的幾張接成一整頁（照 DONE.json 記的位置；網頁的彈窗照 web.json），並列出每一步的數字
python3 ios/Checks/shots/compare.py pages ios/Checks/shots/out <網頁截圖資料夾> <輸出資料夾> [步驟名稱開頭…]
# 2. 挑幾步把「網頁｜App」左右並排成一張圖，用眼睛看
python3 ios/Checks/shots/compare.py sheet <輸出資料夾> <圖檔.jpg> <每段高度> <步驟…>
```

App 的快照和網頁的截圖不在同一台電腦時，先在有快照的那一台接圖（`compare.py stitch ios/Checks/shots/out <資料夾>`，只需要 Pillow），把接好的 `<步驟>.app.png` 搬過去，第 1 步的第一個參數改給那個資料夾。

第 1 步印出來的每一列：

| 欄 | 意思 |
|---|---|
| 網頁高、App 高、差 | 整頁的高度（點）。差太多代表少了或多了東西，或行高、留白不一樣 |
| 橫線（網頁／App／對上） | 卡片的框、表格的線、頁首頁尾的線各找到幾條，照順序對上幾條 |
| 位移從哪裡開始變 | `y:位移`：網頁的這條線在 y，App 的同一條線比它低（正）或高（負）幾點。位移慢慢變大通常是行高，某個位置突然跳一截通常是那裡的留白或元件高度不一樣 |

限制：只比得出「上下的位置」。左右的排列、字體、顏色、圖示還是要看第 2 步的並排圖。網頁那一邊是在 Linux 的 Chromium 上拍的，字體是 Liberation Sans（寬度和 Arial 相同）加 Noto Sans CJK，和 iPhone 上的 Arial 加蘋方不是同一套字，粗體看起來比較粗、偶爾會在不同的地方換行。

## 行高怎麼量（`metrics`）

CSS 的每一行固定是「字級 × 行高倍數」那麼高，字放在這一行的正中間。SwiftUI 的一行有多高，要量過才知道；`Theme.swift` 的 `css()`（`CSSText`）就是照量到的結果寫的：

```bash
echo "00-metrics" > ios/Checks/shots/RUN     # 在 Xcode 按 Run，拍六張
python3 ios/Checks/shots/compare.py metrics ios/Checks/shots/out
```

每一段字排兩格：上面是字體原本的高度，下面是 `css()` 排出來的。印出每一格多高、字畫在格子裡的哪裡（上緣到下緣，單位是點），多行的另外列出每一行的字頂。

2026-12-10 在 iPhone 18 Pro 模擬器量到的【一手：實跑】：

| 量到的事 | 數字 | 所以 |
|---|---|---|
| 一行原本多高，只看排在第一個的字體（Arial） | 15px 是 17.0 點，全中文、全英數、中英夾雜都一樣（Arial 的上緣到下緣是字級的 1.117 倍，進位到整數像素） | 不用管這一行有沒有中文 |
| 多行時行和行的距離 | 16.75 點（沒有另外的行距） | 行和行之間補「網頁的行高 − 1.117 × 字級」 |
| 系統在 iOS 26 起提供的固定行高（`lineHeight(.exact)`） | 每一行的高度對，但字在這一行裡的位置和 CSS 不一樣（15px、行高 1.6 時高了約 2 點，28px、行高 1.2 時低了約 2 點） | 不用它 |

下面那一格應該量到：單行是「字級 × 行高倍數」（15px、1.6 倍是 24 點；28px、1.2 倍是 33.6 點），三行是三倍（72 點），每一行的字頂相隔 24 點。

網頁那一邊是 Linux 的 Chromium 拍的，字體的上下緣算法和 iPhone 的 Safari 不同：同樣 15px、行高 24，Chromium 的基線在這一行往下 16px，Safari 與 App 大約在 17 到 17.5。所以並排看時 App 的字會比對照圖低 1 點左右，這是對照圖的誤差，不是 App 和網頁的差別。
