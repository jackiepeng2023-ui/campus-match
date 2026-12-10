# ios/Checks：資料層、型別與畫面的檢查

這個資料夾不屬於 App（`ios/project.yml` 的 sources 只有 `CampusMatch/`）。說明見 [`ios/README.md`](../README.md#檢查)。

| 檔案 | 用途 |
|---|---|
| `contract.sh`、`contract/main.swift` | 契約測試：App 的資料層（`Models*.swift`、`Terms.swift`、`APIClient.swift`、`Realtime.swift`）對執行中的後端跑 30 項 |
| `typecheck.sh`、`stubs/SwiftUI.swift`、`stubs/UIKit.swift` | 型別檢查：以介面樁（只有簽章）檢查 `CampusMatchApp.swift` 以外的原始檔 |
| `terms_sync.py` | 註冊頁的同意內容：從網頁的 `Login.vue` 產生 `Terms.swift`；`--check` 比對兩邊是否逐字相同 |
| `shots/` | 畫面快照：不接後端，把 App 的每個畫面在模擬器上跑一遍、存成圖（見下面） |

`stubs/` 裡的檔案**不是** SwiftUI，也不能用來執行 App；簽章依 iOS 17 SDK 的公開介面手寫，只為了讓 Swift 編譯器能檢查 App 自己的程式。通過這幾支檢查不等於 Xcode 編譯通過。

## 畫面快照（`shots/`）

用途：改了畫面之後，一次把所有畫面拍下來逐張檢查（也可以拿來放簡報）。只在**開發版＋模擬器**有作用，正式版不會編進這段程式（`CampusMatch/DevShots.swift`）。

```bash
touch ios/Checks/shots/RUN        # 只想拍幾個畫面：echo "20,22" > ios/Checks/shots/RUN（步驟名稱的開頭，用逗號隔開）
# 然後在 Xcode 選一台模擬器按 Run；跑完 App 會自己刪掉 RUN，下次執行就是一般的 App
```

| 檔案 | 內容 |
|---|---|
| `shots/tour.json` | 要拍的每一步：用哪一位示範同學的資料（`persona`）、到哪一頁（`link`，和網頁相同的路徑）、先打開什麼（`flags`）、往下捲拍幾張（`pages`） |
| `shots/fixtures/<角色>/` | 示範資料：那位同學在那個時間點看到的 API 回應（`index.json` 是「請求 → 檔名」的對照與當時的伺服器時間） |
| `shots/capture.py` | 重新產生上面兩樣：對一台 Demo 模式的後端把主線走一遍再存檔（會重置示範資料）。`APP_DEMO_PASSWORD=… python3 ios/Checks/shots/capture.py http://localhost:8080` |
| `shots/out/` | 拍出來的 PNG 與 `DONE.json`（拍了哪些、哪些請求在示範資料裡找不到）。不進版本控制 |

- 快照模式下 App 不連後端、不連即時通道、不問推播權限；送出資料的動作一律不會成功（示範資料是唯讀的）。
- 示範資料裡的老師換成了代稱（「示範老師甲」），不另外留一份真實的老師資料；學生是系統內建的示範帳號。
- 後端的回應格式改了，或 App 多了新畫面，要重跑 `capture.py`（新畫面記得在裡面補上那一頁會要的請求與 `tour` 的步驟）。
