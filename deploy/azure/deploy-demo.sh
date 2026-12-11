#!/bin/bash
# Fomo鬆 示範主機：部署到 Azure（App Service 跑後端與網頁，PostgreSQL 彈性伺服器放資料）
#
# 這台放的是「示範資料」：50 位虛構學生，每次重新啟動都回到初始狀態。不要拿來收真實同學的資料。
#
# 兩種用法：
#   A. Azure Cloud Shell（瀏覽器裡的終端機，已經登入）：把這支腳本和 app.jar 上傳到同一個資料夾，
#      執行 bash deploy-demo.sh
#   B. Mac 的 Terminal，專案根目錄 ~/Projects/campus-match：先 az login，
#      再執行 bash deploy/azure/deploy-demo.sh（用 Docker 從原始碼編譯 app.jar）
# 第一次大約 15～20 分鐘（建資料庫最久）。
# 再跑一次：資源名稱由訂閱決定（同一個訂閱每次都一樣），會找到同一組資源，只重新上傳程式、更新設定；
# 中途斷線（例如 Cloud Shell 閒置太久）也可以直接再跑一次。
#
# 會建立（都在資源群組 fomo-demo-rg 裡）：
#   - PostgreSQL 彈性伺服器：Burstable B1ms、PostgreSQL 16、32 GB；只允許 Azure 內部連線，連線要加密
#   - App Service 方案：Linux B1；網站：Java 17，開 Always On（排程才會跑）、WebSocket、只走 https
# 不會印出任何密碼：資料庫密碼與 JWT 密鑰由這支腳本產生，直接存進網站的設定。
# 全部刪掉（不能復原）：az group delete --name fomo-demo-rg
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
if [ -f "$HERE/../../backend/Dockerfile" ]; then        # 在專案裡：從原始碼編譯
  cd "$HERE/../.."; MODE=repo; STATE=deploy/azure/.state; JAR=deploy/azure/app.jar
else                                                    # 單獨上傳（Cloud Shell）：用旁邊的 app.jar
  cd "$HERE"; MODE=standalone; STATE=./fomo-azure.state; JAR=./app.jar
fi
RG=fomo-demo-rg
PLAN=fomo-demo-plan
REGIONS="taiwannorth japaneast"           # 先試台北；你的訂閱不能用就換東京
DBUSER=fomoadmin

say() { printf '\n== %s\n' "$*"; }
die() { printf '\n!! %s\n' "$*" >&2; exit 1; }
save_state() { printf 'SUFFIX=%s\nAPP=%s\nPG=%s\nREGION=%s\n' "$SUFFIX" "$APP" "$PG" "${REGION:-}" > "$STATE"; }

# ---------- 0. 檢查工具與登入 ----------
command -v az >/dev/null || die "找不到 az（Azure CLI）：先執行 brew install azure-cli"
if [ "$MODE" = repo ]; then
  command -v docker >/dev/null || die "找不到 docker"
  docker info >/dev/null 2>&1 || die "Docker 沒有在跑：先打開 Docker Desktop"
else
  [ -f "$JAR" ] || die "找不到 app.jar：把 app.jar 上傳到和這支腳本同一個資料夾（$HERE）"
fi
az account show -o none 2>/dev/null || die "還沒登入 Azure：先執行 az login"
say "Azure 訂閱：$(az account show --query name -o tsv)（不是 Azure for Students 的話，先按 Ctrl+C，用 az account set --subscription <名稱> 換）"

if [ -f "$STATE" ]; then . "$STATE"; fi
# 名稱裡的 6 碼由訂閱 ID 算出來：同一個訂閱每次都一樣，沒有記錄檔也找得到上次建的資源
SUFFIX=${SUFFIX:-$(az account show --query id -o tsv | openssl dgst -sha256 | awk '{print $NF}' | cut -c1-6)}
APP=${APP:-fomo-demo-$SUFFIX}
PG=${PG:-fomo-demo-db-$SUFFIX}
REGION=${REGION:-}
if [ -z "$REGION" ]; then                                # 上次已經建好資料庫：用它所在的區域
  REGION=$(az postgres flexible-server show -g "$RG" -n "$PG" --query location -o tsv 2>/dev/null | tr -d ' ' | tr '[:upper:]' '[:lower:]' || true)
fi
save_state

# 示範帳號的密碼：50 位虛構學生與管理員（admin@example.edu）共用。README 寫的預設密碼是公開的，所以這裡一定要換
printf '\n示範帳號的新密碼（給測試的人登入用；至少 8 個字；畫面不會顯示）\n直接按 Enter＝沿用上一次設定的：'
read -rs DEMOPW; echo
if [ -n "$DEMOPW" ] && [ ${#DEMOPW} -lt 8 ]; then die "密碼太短（至少 8 個字）"; fi

# 新的訂閱可能還沒開這兩種服務
say "確認訂閱可以用 App Service 與 PostgreSQL（第一次會等一下）"
az provider register --namespace Microsoft.Web --wait -o none
az provider register --namespace Microsoft.DBforPostgreSQL --wait -o none

# 資料庫密碼：每次執行都換一個新的（同時更新資料庫與網站設定）
DBPASS="Fm$(openssl rand -hex 16)Q9"

# ---------- 1. 資料庫（決定區域） ----------
if [ -n "$REGION" ] && az postgres flexible-server show -g "$RG" -n "$PG" -o none 2>/dev/null; then
  say "資料庫 $PG 已經在 $REGION：換一個新的密碼"
  az postgres flexible-server update -g "$RG" -n "$PG" --admin-password "$DBPASS" -o none
else
  for R in $REGIONS; do
    say "在 $R 建資料庫 $PG（大約 5～10 分鐘）"
    az group show -n "$RG" -o none 2>/dev/null || az group create -n "$RG" -l "$R" -o none || { echo "   $R 不能用，換下一個"; continue; }
    if az postgres flexible-server create -g "$RG" -n "$PG" -l "$R" \
         --tier Burstable --sku-name Standard_B1ms --storage-size 32 --version 16 \
         --admin-user "$DBUSER" --admin-password "$DBPASS" \
         --public-access 0.0.0.0 --yes -o none; then
      REGION=$R; save_state; break
    fi
    echo "   $R 建不起來（訊息在上面），換下一個"
  done
  [ -n "$REGION" ] || die "台北與東京都建不起來。把上面的錯誤訊息貼給 Claude"
fi
az postgres flexible-server db show -g "$RG" -s "$PG" -d campus -o none 2>/dev/null \
  || az postgres flexible-server db create -g "$RG" -s "$PG" -d campus -o none
PGHOST=$(az postgres flexible-server show -g "$RG" -n "$PG" --query fullyQualifiedDomainName -o tsv)

# ---------- 2. 網站 ----------
say "網站 $APP（$REGION，Linux B1，Java 17）"
az appservice plan show -g "$RG" -n "$PLAN" -o none 2>/dev/null \
  || az appservice plan create -g "$RG" -n "$PLAN" -l "$REGION" --is-linux --sku B1 -o none
az webapp show -g "$RG" -n "$APP" -o none 2>/dev/null \
  || az webapp create -g "$RG" -p "$PLAN" -n "$APP" --runtime "JAVA:17-java17" -o none
az webapp update -g "$RG" -n "$APP" --https-only true -o none
# App Service 把外面的請求送到 80 埠；程式預設聽 8080，所以啟動時指定 80
az webapp config set -g "$RG" -n "$APP" --always-on true --web-sockets-enabled true \
  --startup-file "java -jar /home/site/wwwroot/app.jar --server.port=80" -o none
az webapp log config -g "$RG" -n "$APP" --docker-container-logging filesystem -o none
HOST=$(az webapp show -g "$RG" -n "$APP" --query defaultHostName -o tsv)

say "網站設定（密碼與密鑰不會顯示）"
SETTINGS=(
  "SPRING_DATASOURCE_URL=jdbc:postgresql://$PGHOST:5432/campus?sslmode=require"
  "SPRING_DATASOURCE_USERNAME=$DBUSER"
  "SPRING_DATASOURCE_PASSWORD=$DBPASS"
  "APP_SEED_MODE=demo"
  "APP_RESET_ON_START=true"
  "APP_ALLOWED_ORIGINS=https://$HOST"
  "APP_BASE_URL=https://$HOST"
)
has() { [ "$(az webapp config appsettings list -g "$RG" -n "$APP" --query "length([?name=='$1'])" -o tsv)" != "0" ]; }
has APP_JWT_SECRET || SETTINGS+=("APP_JWT_SECRET=$(openssl rand -hex 32)")
if [ -n "$DEMOPW" ]; then SETTINGS+=("APP_DEMO_PASSWORD=$DEMOPW")
elif ! has APP_DEMO_PASSWORD; then die "第一次部署要設示範帳號的密碼：重新執行，在問密碼時輸入"; fi
az webapp config appsettings set -g "$RG" -n "$APP" --settings "${SETTINGS[@]}" -o none
unset DEMOPW DBPASS SETTINGS

# ---------- 3. 編譯並上傳程式 ----------
if [ "$MODE" = repo ]; then
  say "編譯後端（Docker，大約 1～2 分鐘；網頁已經包在裡面）"
  docker compose --profile app build backend
  cid=$(docker create campus-match-backend)
  docker cp "$cid:/app/app.jar" "$JAR"
  docker rm "$cid" >/dev/null
else
  say "用上傳的 app.jar（$(du -h "$JAR" | cut -f1)）"
fi
say "上傳程式並重新啟動"
az webapp deploy -g "$RG" -n "$APP" --src-path "$JAR" --type jar -o none \
  || echo "   （上傳這一步回報錯誤；有時只是等啟動等太久。下面會再檢查網站有沒有起來）"

# ---------- 4. 等網站起來 ----------
say "等網站起來（示範資料每次啟動都重建，第一次可能要幾分鐘）"
for i in $(seq 1 60); do
  body=$(curl -s --max-time 20 "https://$HOST/api/v1/health" || true)
  case "$body" in *'"ready":true'*) ok=1; break ;; esac
  printf '.'; sleep 10
done; echo
[ "${ok:-}" = 1 ] || die "10 分鐘內沒有起來。看紀錄：az webapp log tail -g $RG -n $APP"

cat <<EOF

完成。
  網址：https://$HOST
  區域：$REGION
  示範帳號：README 第 14 節的帳號；密碼是你剛才設定的
  看紀錄：az webapp log tail -g $RG -n $APP
  暫停（停止計費的是網站；資料庫另外算）：az webapp stop -g $RG -n $APP
  全部刪掉（不能復原）：az group delete --name $RG
資源名稱記在 $STATE。
EOF
