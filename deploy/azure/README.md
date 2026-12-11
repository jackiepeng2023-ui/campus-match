# 部署 Fomo鬆 示範主機到 Azure

這台放的是**示範資料**：50 位虛構學生，每次重新啟動都回到初始狀態，給老師、評審、TestFlight 測試的人試用。不要拿來收真實同學的資料（正式上線見 [`docs/3.1/上線前清單.md`](../../docs/3.1/上線前清單.md)）。

## 方法 A：Azure Cloud Shell（不用在 Mac 裝任何東西）

需要兩個檔案放在同一個資料夾：`deploy-demo.sh`（這個資料夾裡的腳本）和 `app.jar`（編譯好的後端，網頁已經包在裡面；從原始碼編譯：專案根目錄執行 `docker compose --profile app build backend`，再從映像檔 `campus-match-backend` 的 `/app/app.jar` 複製出來）。

1. 瀏覽器打開 https://shell.azure.com ，用申請 Azure for Students 的學校帳號登入，選 **Bash**。第一次會問儲存體：選不需要儲存體的那個選項就可以（檔案只留在這次工作階段）。
2. 工具列的「管理檔案」→「上傳」，把 `deploy-demo.sh` 和 `app.jar` 都上傳（會放在家目錄）。
3. 執行：
   ```
   bash deploy-demo.sh
   ```
4. 它先印出訂閱名稱（要是 Azure for Students），再問「示範帳號的新密碼」：輸入一個給測試的人用的密碼（至少 8 個字，畫面不會顯示）。之後不用再輸入任何東西，大約 15～20 分鐘。
5. 最後印出**網址**與**區域**：把這兩行告訴 Claude。

中途斷線（Cloud Shell 閒置太久會斷）：重新打開、再上傳兩個檔案、再跑一次就好。資源名稱由訂閱決定，會接著用上次建好的資料庫與網站。

## 方法 B：Mac 的 Terminal（從原始碼編譯）

1. 裝 Azure CLI（`az version` 看得到版本就跳過）：`brew install azure-cli`
2. 登入：`az login`（瀏覽器會打開，用學校帳號登入；帳號密碼只在瀏覽器裡輸入）。有好幾個訂閱時選 Azure for Students。
3. 打開 Docker Desktop，然後：
   ```
   cd ~/Projects/campus-match && bash deploy/azure/deploy-demo.sh
   ```
4. 輸入示範帳號的新密碼；最後印出網址與區域。

## 腳本做了什麼

| 步驟 | 內容 |
|---|---|
| 資料庫 | PostgreSQL 16 彈性伺服器（Burstable B1ms、32 GB）；先試台北（Taiwan North），你的訂閱不能用就換東京（Japan East）；只允許 Azure 內部連線，連線加密 |
| 網站 | App Service（Linux B1、Java 17），開 Always On、WebSocket、只走 https |
| 設定 | 示範模式、每次啟動重建資料；資料庫密碼與 JWT 密鑰由腳本產生，直接存進網站設定，不會印出來 |
| 程式 | 用 Docker 編譯後端（網頁已經包在裡面），上傳到網站，等 `/api/v1/health` 回 `ready` |

資源名稱由訂閱決定（名稱裡的 6 碼是訂閱 ID 算出來的），另外記在 `deploy/azure/.state` 或 Cloud Shell 的 `fomo-azure.state`（不進版本控制）。再跑一次腳本會沿用同一組資源，只重新上傳程式、更新設定；問密碼時直接按 Enter 就沿用上一次的。

## 要注意

- **示範帳號的密碼也是管理員（admin@example.edu）的密碼**：知道密碼的人可以重置資料、快轉時間。只給信任的人。
- 費用會從 Azure for Students 的額度扣；可以在 Azure 入口網站的「成本管理」看。不用的時候可以暫停網站：`az webapp stop -g fomo-demo-rg -n <網站名稱>`（資料庫另外計費）。
- 全部刪掉（不能復原）：`az group delete --name fomo-demo-rg`。
- 沒有設定 Claude API 金鑰：AI 助理走固定流程。要接上見 [`docs/3.1/接入AI-API.md`](../../docs/3.1/接入AI-API.md) 第 2.2 節「Azure 示範主機」（在入口網站的「環境變數」加，不經過這支腳本）。沒有設定寄信與推播。
- 跑完把印出來的「區域」告訴 Claude：隱私權政策要寫伺服器在哪裡。
