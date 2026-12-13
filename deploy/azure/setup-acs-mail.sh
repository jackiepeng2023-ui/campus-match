#!/bin/bash
# Fomo鬆 示範主機：用 Azure Communication Services Email 開啟寄信（全部用指令建立，不用到入口網站點）
#
# 用法：在 Azure Cloud Shell（Bash）執行
#   curl -fsSL https://raw.githubusercontent.com/jackiepeng2023-ui/campus-match/ui-five-tabs/deploy/azure/setup-acs-mail.sh -o setup-acs-mail.sh
#   bash setup-acs-mail.sh
# 前提：帳號能在這個訂閱建立資源；網站跑的是 12/13 之後的後端（才讀得到 APP_MAIL_ACS_CONNECTION_STRING）。
#
# 會建立（已經存在就沿用，可以重複執行）：
#   1. Email 通訊服務 fomo-email-<代號>，加一個「Azure 受控網域」（寄件地址 DoNotReply@xxxx.azurecomm.net）
#   2. 通訊服務 fomo-acs-<代號>，連結上面的網域
#   3. 寄件人顯示名稱改成 Fomo鬆（改不成不影響寄信）
# 然後把通訊服務的連線字串、寄件人、APP_BASE_URL 寫進網站設定 → 重新啟動 → 確認寄信開啟。
# 後端用連線字串直接呼叫 Azure 的寄信 API（HMAC 簽章），不需要 Entra 應用程式：
#   逢甲的租用戶不讓學生註冊應用程式（2026-12-13 實測 Insufficient privileges），SMTP 登入做不到。
# 連線字串含金鑰：只放在變數與只有自己讀得到的暫存檔交給 az；不顯示、不放在指令列，用完就刪。
#   金鑰外流時：通訊服務 → 金鑰 → 重新產生主要金鑰，再執行一次這支腳本。
# 資料位置預設 Japan（和網站同一區）；要改：DATA_LOCATION=… bash setup-acs-mail.sh
set -euo pipefail
HOST=${HOST:-campus-match-9800-4d2c19.azurewebsites.net}
DATA_LOCATION=${DATA_LOCATION:-Japan}
TAG=${TAG:-$(printf '%s' "$HOST" | md5sum | cut -c1-6)}
EMAIL_SVC=fomo-email-$TAG
ACS=fomo-acs-$TAG
die()  { echo "錯誤：$*" >&2; exit 1; }
step() { echo "== $*"; }

command -v az >/dev/null || die "找不到 az（請在 Azure Cloud Shell 執行）"
command -v python3 >/dev/null || die "找不到 python3"
az extension add --name communication --upgrade -y --only-show-errors >/dev/null 2>&1 || true

step "尋找網站 $HOST"
read -r APP RG < <(az webapp list --query "[?defaultHostName=='$HOST'].[name, resourceGroup]" -o tsv | head -1) || true
[ -n "${APP:-}" ] && [ -n "${RG:-}" ] || die "這個訂閱裡沒有網址是 $HOST 的網站（用 az account show 確認訂閱）"
echo "   網站 $APP，資源群組 $RG"

step "註冊 Microsoft.Communication（第一次要等一兩分鐘）"
az provider register --namespace Microsoft.Communication --wait -o none

step "1/5 Email 通訊服務 $EMAIL_SVC"
az communication email show --email-service-name "$EMAIL_SVC" -g "$RG" -o none 2>/dev/null ||
  az communication email create --email-service-name "$EMAIL_SVC" -g "$RG" --location global --data-location "$DATA_LOCATION" -o none

step "2/5 Azure 受控網域"
dom() { az communication email domain show --domain-name AzureManagedDomain --email-service-name "$EMAIL_SVC" -g "$RG" "$@"; }
dom -o none 2>/dev/null ||
  az communication email domain create --domain-name AzureManagedDomain --email-service-name "$EMAIL_SVC" -g "$RG" \
     --location global --domain-management AzureManaged -o none
DOMAIN_ID=$(dom --query id -o tsv)
FROM_DOMAIN=$(dom --query fromSenderDomain -o tsv)
[ -n "$FROM_DOMAIN" ] || die "網域還沒有寄件網域（fromSenderDomain）；過幾分鐘再執行一次"
echo "   寄件地址 DoNotReply@$FROM_DOMAIN"

step "3/5 通訊服務 $ACS（連結網域）"
if az communication show -n "$ACS" -g "$RG" -o none 2>/dev/null; then
  az communication update -n "$ACS" -g "$RG" --linked-domains "$DOMAIN_ID" -o none
else
  az communication create -n "$ACS" -g "$RG" --location global --data-location "$DATA_LOCATION" --linked-domains "$DOMAIN_ID" -o none
fi


step "4/5 寄件人的顯示名稱改成 Fomo鬆（改不成也能寄，只是顯示 DoNotReply）"
az communication email domain sender-username create --email-service-name "$EMAIL_SVC" -g "$RG" --domain-name AzureManagedDomain \
   --sender-username donotreply --username DoNotReply --display-name "Fomo鬆" -o none 2>/dev/null \
  && echo "   已改" || echo "   沒改成（不影響寄信）"

step "5/5 取得通訊服務的連線字串（不顯示）"
CONN=$(az communication list-key -n "$ACS" -g "$RG" --query primaryConnectionString -o tsv)
[[ "$CONN" == endpoint=* ]] || die "拿不到連線字串"

step "寫入網站設定（不顯示內容）"
TMP=$(mktemp); chmod 600 "$TMP"; trap 'rm -f "$TMP"' EXIT
CONN="$CONN" python3 - "$TMP" "DoNotReply@$FROM_DOMAIN" "https://$HOST" <<'PY'
import json, os, sys
path, sender, base = sys.argv[1:4]
values = {"APP_MAIL_ACS_CONNECTION_STRING": os.environ["CONN"], "APP_MAIL_FROM": sender, "APP_BASE_URL": base}
json.dump([{"name": k, "value": v, "slotSetting": False} for k, v in values.items()], open(path, "w"))
PY
unset CONN
az webapp config appsettings set -g "$RG" -n "$APP" --settings @"$TMP" -o none
rm -f "$TMP"

step "重新啟動網站"
az webapp restart -g "$RG" -n "$APP" -o none
echo "   等新設定生效（最多 5 分鐘；重新啟動的頭一兩分鐘，回應的可能還是舊的那一份）"
ON=""
for _ in $(seq 1 30); do
  sleep 10
  ON=$(curl -fsS -m 10 "https://$HOST/api/v1/meta" 2>/dev/null | python3 -c 'import json,sys; print("yes" if json.load(sys.stdin).get("mailEnabled") else "")' 2>/dev/null || true)
  [ -n "$ON" ] && break
done
[ -n "$ON" ] || die "5 分鐘後寄信還是沒有開啟：到 Azure 入口網站看網站的記錄（Log stream），找「Email 通知」那一行"
echo "   寄信：開啟"
echo "完成。用真的 Email 註冊一個帳號，應該會收到驗證信（Azure 受控網域的信可能進垃圾郵件）。"
