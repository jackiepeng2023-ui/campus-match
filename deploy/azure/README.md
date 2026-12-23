# 部署 Fomo鬆 示範主機到 Azure

這台放的是**示範資料**：50 位虛構學生，每次重新啟動都回到初始狀態，給老師、評審、TestFlight 測試的人試用。不要拿來收真實同學的資料（正式上線見 [`docs/3.1/上線前清單.md`](../../docs/3.1/上線前清單.md)）。

## 更新已經在跑的示範主機（最常用）

`campus-match-9800-4d2c19` 這台已經建好了，只要換程式時用 [`redeploy.sh`](redeploy.sh)。它不動網站設定、金鑰與資料庫，也不會問密碼，大約 5～10 分鐘。

打開 https://shell.azure.com ，用學校帳號登入，選 **Bash**，貼上：

```bash
curl -fsSL https://raw.githubusercontent.com/jackiepeng2023-ui/campus-match/ui-five-tabs/deploy/azure/redeploy.sh -o redeploy.sh
bash redeploy.sh
```

已經有編譯好的程式檔（例如 Claude 給的 `fomo-app-20261223.jar`）時，把它和 `redeploy.sh` 用工具列「管理檔案」→「上傳」放上去，改執行下面這行，就不會再抓原始碼和編譯：

```bash
bash redeploy.sh fomo-app-20261223.jar
```

最後看到「完成」就是換好了。只想先檢查、不上傳：`DRY_RUN=1 bash redeploy.sh`。要退回 2026-12-13 的版本：`REF=e569a86 bash redeploy.sh`。

如果 `APP_RESET_ON_START` 不是 `false`，腳本會先停下來，因為重新啟動會把註冊過的帳號清掉。

下面的方法 A、B 是**第一次建立主機**用的，會建另一組資源（`fomo-demo-rg`），不要拿來更新這台。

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

## 開啟推播與寄信

照順序做。腳本 `enable-push-mail.sh` 只寫網站的設定，不會建立 Apple 或 Azure 的帳號資源；金鑰與密碼由你在自己的畫面輸入，不要貼給任何人（包括 Claude）。

### 1. 先把網站上的後端更新到 2026-12-13 之後的版本

照上面「更新已經在跑的示範主機」再部署一次。舊版只會從檔案路徑（`APNS_KEY_PATH`）讀推播金鑰，App Service 上沒地方放這個檔案；新版也可以從設定值 `APNS_KEY` 讀金鑰內容。

### 2. Apple 推播金鑰

1. 打開 https://developer.apple.com/account →「Certificates, Identifiers & Profiles」→「Keys」→「＋」。
2. 取一個名字，勾「Apple Push Notifications service (APNs)」，依畫面完成（有環境選項時選同時包含 Sandbox 與 Production 的那一個）。
3. 下載 `AuthKey_XXXXXXXXXX.p8`。**只能下載一次**，自己保存好，不要放進 git。檔名中間的 10 碼就是 Key ID。
4. Team ID 在開發者帳號的「Membership details」。

App 這邊不用改：Xcode 自動簽章時會幫 App ID 加上推播功能。推播收不到時，到「Identifiers」確認 `io.github.jackiepeng2023-ui.fomo` 的 Push Notifications 有勾。

### 3. 寄信：Azure Communication Services Email

Outlook.com 個人信箱從 2024-09-16 起不能再用帳號密碼（基本驗證）從其他程式連線寄信（Microsoft 支援文章〈Modern Authentication Methods now needed to continue syncing Outlook Email in non-Microsoft email apps〉），所以改用 Azure 自己的寄信服務。

**用指令一次做完（建議）**：在 Cloud Shell（Bash）執行 [`setup-acs-mail.sh`](setup-acs-mail.sh)。它建立 Email 通訊服務（Azure 受控網域）與通訊服務並連結起來，把通訊服務的**連線字串**寫進網站設定 `APP_MAIL_ACS_CONNECTION_STRING`（連同寄件人 `APP_MAIL_FROM` 與 `APP_BASE_URL`）、重新啟動、確認寄信開啟；連線字串不會顯示。後端用連線字串直接呼叫 Azure 的寄信 API（HMAC 簽章），**不需要 Entra 應用程式**——逢甲的租用戶不讓學生註冊應用程式（2026-12-13 實測），下面手動做法的第 3 步做不到。用了它就不用做第 4 節的寄信部分。

```bash
curl -fsSL https://raw.githubusercontent.com/jackiepeng2023-ui/campus-match/ui-five-tabs/deploy/azure/setup-acs-mail.sh -o setup-acs-mail.sh
bash setup-acs-mail.sh
```

連線字串含金鑰；外流時到通訊服務「金鑰」重新產生主要金鑰，再執行一次腳本。

**或用 SMTP（租用戶允許註冊應用程式時）**，在入口網站手動建立（https://portal.azure.com ），和網站放在同一個資源群組：

1. 建立「Email Communication Services」（電子郵件通訊服務）→ 進去之後「佈建網域」→ 加一個「Azure 受控網域」。會得到 `xxxx.azurecomm.net` 與寄件地址 `DoNotReply@xxxx.azurecomm.net`。
2. 建立「Communication Services」（通訊服務）→「電子郵件」→「網域」→ 連結上一步的網域。
3. 「Microsoft Entra ID」→「應用程式註冊」→ 新增一個（例如 `fomo-smtp`）→「憑證及祕密」→ 新增用戶端密碼，複製「值」（只顯示一次，這就是寄信密碼）。
4. 回到通訊服務 →「存取控制 (IAM)」→ 給上一步的應用程式寄信需要的角色（需要哪些權限見 Microsoft 文件 https://learn.microsoft.com/en-us/azure/communication-services/quickstarts/email/send-email-smtp/smtp-authentication ）。
5. 通訊服務 →「SMTP 使用者名稱」→ 新增：選上一步的應用程式，取一個使用者名稱；等狀態變成可以使用。

寄信設定就是：主機 `smtp.azurecomm.net`、埠 `587`（STARTTLS）、帳號是 SMTP 使用者名稱、密碼是用戶端密碼、寄件人 `DoNotReply@xxxx.azurecomm.net`。Azure 受控網域能寄的量有限制，示範夠用；量大要改用自己驗證過的網域。

入口網站上的中文名稱可能和這裡寫的不完全一樣，以畫面為準。

### 4. 執行腳本

Cloud Shell：上傳 `enable-push-mail.sh` 與 `AuthKey_XXXXXXXXXX.p8` 到同一個資料夾，然後：

```
bash enable-push-mail.sh
```

依序回答推播（.p8 路徑會自動帶入、Key ID 從檔名帶入、Team ID、Bundle ID 直接按 Enter、`APNS_SANDBOX` 直接按 Enter 用 `false`）與寄信的設定。密碼輸入時不顯示。最後兩行應該是「推播：開啟」「寄信：開啟」。做完把 Cloud Shell 裡的 `.p8` 刪掉：`rm AuthKey_*.p8`。

`APNS_SANDBOX=false` 是給 TestFlight 與 App Store 的版本用的；從 Xcode 直接裝到手機的開發版要用 `true`，兩種不能同時用同一台伺服器測。

### 5. 測試

- 推播：手機裝 TestFlight 版，登入、允許通知；用另一個帳號傳訊息給他，應該收到「你有新訊息」（不含訊息內容）。
- 寄信：示範帳號都是 `@example.edu`，信寄不到；用真的 Email 註冊一個帳號來測。

## 要注意

- **示範帳號的密碼也是管理員（admin@example.edu）的密碼**：知道密碼的人可以重置資料、快轉時間。只給信任的人。
- 費用會從 Azure for Students 的額度扣；可以在 Azure 入口網站的「成本管理」看。不用的時候可以暫停網站：`az webapp stop -g fomo-demo-rg -n <網站名稱>`（資料庫另外計費）。
- 全部刪掉（不能復原）：`az group delete --name fomo-demo-rg`。
- 沒有設定 Claude API 金鑰：AI 助理走固定流程。要接上見 [`docs/3.1/接入AI-API.md`](../../docs/3.1/接入AI-API.md) 第 2.2 節「Azure 示範主機」（在入口網站的「環境變數」加，不經過這支腳本）。寄信與推播見上面「開啟推播與寄信」。
- 跑完把印出來的「區域」告訴 Claude：隱私權政策要寫伺服器在哪裡。
