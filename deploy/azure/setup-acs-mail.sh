#!/bin/bash
# Fomo鬆 示範主機：用 Azure Communication Services Email 開啟寄信（全部用指令建立，不用到入口網站點）
#
# 用法：在 Azure Cloud Shell（Bash）執行
#   curl -fsSL https://raw.githubusercontent.com/jackiepeng2023-ui/campus-match/ui-five-tabs/deploy/azure/setup-acs-mail.sh -o setup-acs-mail.sh
#   bash setup-acs-mail.sh
# 前提：帳號是這個訂閱的擁有者（要建立資源與角色指派），所屬的 Entra 租用戶允許使用者註冊應用程式。
#
# 會建立（已經存在就沿用，可以重複執行）：
#   1. Email 通訊服務 fomo-email-<代號>，加一個「Azure 受控網域」（寄件地址 DoNotReply@xxxx.azurecomm.net）
#   2. 通訊服務 fomo-acs-<代號>，連結上面的網域
#   3. Entra 應用程式 fomo-smtp-<代號>（與服務主體），在通訊服務上給「Communication and Email Service Owner」角色
#   4. 一組新的用戶端密碼（1 年到期）與 SMTP 使用者名稱 smtp@xxxx.azurecomm.net
# 然後把 APP_MAIL_* 與 APP_BASE_URL 寫進網站設定 → 重新啟動 → 確認寄信開啟。
# 用戶端密碼：只放在變數與只有自己讀得到的暫存檔交給 az；不顯示、不放在指令列，用完就刪。
# 每執行一次會多一組用戶端密碼（舊的留著，到期失效）；要清掉舊的：Entra ID → 應用程式註冊 → 憑證及祕密。
# 資料位置預設 Japan（和網站同一區）；要改：DATA_LOCATION=… bash setup-acs-mail.sh
set -euo pipefail
HOST=${HOST:-campus-match-9800-4d2c19.azurewebsites.net}
DATA_LOCATION=${DATA_LOCATION:-Japan}
TAG=${TAG:-$(printf '%s' "$HOST" | md5sum | cut -c1-6)}
EMAIL_SVC=fomo-email-$TAG
ACS=fomo-acs-$TAG
ENTRA_APP=fomo-smtp-$TAG
SMTP_RES=fomo-smtp
ROLE="Communication and Email Service Owner"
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
ACS_ID=$(az communication show -n "$ACS" -g "$RG" --query id -o tsv)

step "4/5 Entra 應用程式 $ENTRA_APP 與角色"
TENANT=$(az account show --query tenantId -o tsv)
APPID=$(az ad app list --display-name "$ENTRA_APP" --query "[0].appId" -o tsv)
[ -n "$APPID" ] || APPID=$(az ad app create --display-name "$ENTRA_APP" --sign-in-audience AzureADMyOrg --query appId -o tsv) \
  || die "建立 Entra 應用程式失敗（租用戶可能不允許一般使用者註冊應用程式）"
SPID=$(az ad sp list --filter "appId eq '$APPID'" --query "[0].id" -o tsv)
[ -n "$SPID" ] || SPID=$(az ad sp create --id "$APPID" --query id -o tsv)
if [ -z "$(az role assignment list --assignee "$SPID" --scope "$ACS_ID" --role "$ROLE" --query "[0].id" -o tsv 2>/dev/null)" ]; then
  for i in 1 2 3 4 5 6 7 8; do      # 剛建立的服務主體要等一下才查得到
    az role assignment create --assignee-object-id "$SPID" --assignee-principal-type ServicePrincipal \
       --role "$ROLE" --scope "$ACS_ID" -o none 2>/dev/null && break
    [ "$i" = 8 ] && die "角色指派失敗（帳號要是訂閱的擁有者或使用者存取管理員）"
    sleep 15
  done
fi
echo "   應用程式 $APPID，角色「$ROLE」"

step "5/5 用戶端密碼與 SMTP 使用者名稱"
SMTP_USER="smtp@$FROM_DOMAIN"
az communication smtp-username show --comm-service-name "$ACS" --name "$SMTP_RES" -g "$RG" -o none 2>/dev/null ||
  az communication smtp-username create --comm-service-name "$ACS" --name "$SMTP_RES" -g "$RG" \
     --username "$SMTP_USER" --entra-application-id "$APPID" --tenant-id "$TENANT" -o none
SMTP_USER=$(az communication smtp-username show --comm-service-name "$ACS" --name "$SMTP_RES" -g "$RG" --query username -o tsv)
echo "   SMTP 使用者名稱 $SMTP_USER"
MAIL_PASS=$(az ad app credential reset --id "$APPID" --append --display-name "fomo-smtp $(date +%F)" --years 1 --query password -o tsv 2>/dev/null) \
  || die "建立用戶端密碼失敗"
[ -n "$MAIL_PASS" ] || die "建立用戶端密碼失敗"
echo "   用戶端密碼已建立（不顯示）"

step "寫入網站設定（不顯示內容）"
TMP=$(mktemp); chmod 600 "$TMP"; trap 'rm -f "$TMP"' EXIT
MAIL_PASS="$MAIL_PASS" python3 - "$TMP" "$SMTP_USER" "Fomo鬆 <DoNotReply@$FROM_DOMAIN>" "https://$HOST" <<'PY'
import json, os, sys
path, user, sender, base = sys.argv[1:5]
values = {"APP_MAIL_HOST": "smtp.azurecomm.net", "APP_MAIL_PORT": "587", "APP_MAIL_STARTTLS": "true", "APP_MAIL_SSL": "false",
          "APP_MAIL_USERNAME": user, "APP_MAIL_PASSWORD": os.environ["MAIL_PASS"], "APP_MAIL_FROM": sender, "APP_BASE_URL": base}
json.dump([{"name": k, "value": v, "slotSetting": False} for k, v in values.items()], open(path, "w"))
PY
unset MAIL_PASS
az webapp config appsettings set -g "$RG" -n "$APP" --settings @"$TMP" -o none
rm -f "$TMP"

step "重新啟動網站"
az webapp restart -g "$RG" -n "$APP" -o none
for i in $(seq 1 60); do
  curl -fsS -m 10 "https://$HOST/api/v1/health" 2>/dev/null | grep -q '"ready":true' && break
  sleep 5
done
curl -fsS -m 20 "https://$HOST/api/v1/meta" | python3 -c '
import json, sys
d = json.load(sys.stdin)
print("   寄信：" + ("開啟" if d.get("mailEnabled") else "沒有開啟"))
' || die "網站沒有回應，請到 Azure 入口網站看網站的記錄（Log stream）"
echo "完成。用真的 Email 註冊一個帳號，應該會收到驗證信（Azure 受控網域的信可能進垃圾郵件）。"
