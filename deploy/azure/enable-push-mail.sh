#!/bin/bash
# Fomo鬆 示範主機：開啟推播（Apple APNs）與寄信（SMTP）
#
# 用法（擇一）：
#   A. Azure Cloud Shell：上傳這支腳本與 Apple 推播金鑰 AuthKey_XXXXXXXXXX.p8 到同一個資料夾，執行 bash enable-push-mail.sh
#   B. Mac 的 Terminal：先 az login，在專案根目錄執行 bash deploy/azure/enable-push-mail.sh
# 要先準備好的東西見 deploy/azure/README.md「開啟推播與寄信」。
#
# 會做的事：找到網址是 $HOST 的網站 → 問推播與寄信的設定值 → 寫進網站的設定 → 重新啟動 → 確認推播與寄信是否開啟。
# 密碼與金鑰：輸入時不顯示，不印出來，也不放在指令列；只寫進一個只有自己讀得到的暫存檔交給 az，用完就刪。
# 注意：示範主機設定了每次重新啟動都把示範資料重置（APP_RESET_ON_START=true），重新啟動後示範資料會回到初始狀態。
# 只想改其中一項：問「要設定推播嗎」或「要設定寄信嗎」時回答 n，原本的設定不會動。
set -euo pipefail
HOST=${HOST:-campus-match-9800-4d2c19.azurewebsites.net}
die() { echo "錯誤：$*" >&2; exit 1; }
command -v az >/dev/null || die "找不到 az（Azure CLI）。請在 Azure Cloud Shell 執行，或先在 Mac 安裝並 az login"
command -v python3 >/dev/null || die "找不到 python3"

echo "== 尋找網站 $HOST"
read -r APP RG < <(az webapp list --query "[?defaultHostName=='$HOST'].[name, resourceGroup]" -o tsv | head -1) || true
[ -n "${APP:-}" ] && [ -n "${RG:-}" ] || die "這個訂閱裡沒有網址是 $HOST 的網站（用 az account show 確認訂閱；或執行時設定 HOST=你的網址）"
echo "   網站 $APP，資源群組 $RG"

ask()  { local v; read -r -p "$1${2:+ [$2]}：" v; printf '%s' "${v:-${2:-}}"; }
askS() { local v; read -r -s -p "$1：" v; echo >&2; printf '%s' "$v"; }
yes_no() { local v; read -r -p "$1 (y/n) [y]：" v; [ "${v:-y}" = y ] || [ "${v:-y}" = Y ]; }

TMP=$(mktemp); chmod 600 "$TMP"; trap 'rm -f "$TMP"' EXIT
: > "$TMP"
put() { python3 - "$TMP" "$1" "$2" <<'PY'
import json, sys
path, name, value = sys.argv[1], sys.argv[2], sys.argv[3]
try:
    data = json.load(open(path))
except Exception:
    data = []
data = [x for x in data if x["name"] != name] + [{"name": name, "value": value, "slotSetting": False}]
json.dump(data, open(path, "w"))
PY
}

if yes_no "要設定推播（Apple APNs）嗎？"; then
  echo "   需要：推播金鑰 .p8 檔、Key ID、Team ID（Apple Developer 網站 → Membership details）"
  P8=$(ask "   .p8 檔的路徑" "$(ls AuthKey_*.p8 2>/dev/null | head -1)")
  [ -f "$P8" ] || die "找不到 $P8"
  grep -q "BEGIN PRIVATE KEY" "$P8" || die "$P8 看起來不是 Apple 的 .p8 金鑰"
  KID_GUESS=$(basename "$P8" | sed -n 's/^AuthKey_\([A-Z0-9]\{10\}\)\.p8$/\1/p')
  KID=$(ask "   Key ID（10 個英數字）" "$KID_GUESS"); [[ "$KID" =~ ^[A-Z0-9]{10}$ ]] || die "Key ID 應該是 10 個大寫英數字"
  TEAM=$(ask "   Team ID（10 個英數字）"); [[ "$TEAM" =~ ^[A-Z0-9]{10}$ ]] || die "Team ID 應該是 10 個大寫英數字"
  BUNDLE=$(ask "   App 的 Bundle ID" "io.github.jackiepeng2023-ui.fomo")
  echo "   TestFlight 與 App Store 的 App 用正式推播環境（APNS_SANDBOX=false）；從 Xcode 直接裝到手機的開發版要用 true"
  SANDBOX=$(ask "   APNS_SANDBOX" "false"); [ "$SANDBOX" = true ] || [ "$SANDBOX" = false ] || die "APNS_SANDBOX 只能是 true 或 false"
  put APNS_KEY "$(tr '\r\n' '  ' < "$P8")"      # 換行換成空白；後端讀的時候會去掉
  put APNS_KEY_ID "$KID"; put APNS_TEAM_ID "$TEAM"; put APNS_BUNDLE_ID "$BUNDLE"; put APNS_SANDBOX "$SANDBOX"
fi

if yes_no "要設定寄信（SMTP）嗎？"; then
  echo "   Outlook.com 個人信箱已經不能用帳號密碼從伺服器寄信；建議用 Azure Communication Services Email（見 README）"
  MHOST=$(ask "   寄信主機" "smtp.azurecomm.net")
  MPORT=$(ask "   埠" "587"); [[ "$MPORT" =~ ^[0-9]+$ ]] || die "埠要是數字"
  if [ "$MPORT" = 465 ]; then MSSL=true; MTLS=false; else MSSL=false; MTLS=true; fi
  MUSER=$(ask "   登入帳號（Azure Communication Services 的「SMTP 使用者名稱」）")
  MPASS=$(askS "   密碼（Azure：Entra 應用程式的用戶端密碼；輸入時不顯示）")
  [ -n "$MPASS" ] || [ -z "$MUSER" ] || die "有登入帳號就要有密碼"
  MFROM=$(ask "   寄件人（例如 Fomo鬆 <DoNotReply@xxxx.azurecomm.net>）")
  [[ "$MFROM" == *@* ]] || die "寄件人要有 Email"
  put APP_MAIL_HOST "$MHOST"; put APP_MAIL_PORT "$MPORT"; put APP_MAIL_USERNAME "$MUSER"; put APP_MAIL_PASSWORD "$MPASS"
  put APP_MAIL_FROM "$MFROM"; put APP_MAIL_STARTTLS "$MTLS"; put APP_MAIL_SSL "$MSSL"
  unset MPASS
fi

[ -s "$TMP" ] || { echo "沒有要改的設定，結束"; exit 0; }
echo "== 寫入網站設定（不顯示內容）"
az webapp config appsettings set -g "$RG" -n "$APP" --settings @"$TMP" -o none
echo "== 重新啟動網站（APP_RESET_ON_START=true 的話示範資料會重置）"
az webapp restart -g "$RG" -n "$APP" -o none
echo "== 等新設定生效（最多 5 分鐘；重新啟動的頭一兩分鐘，回應的可能還是舊的那一份）"
WANT_PUSH=$(grep -q '"APNS_KEY"' "$TMP" 2>/dev/null && echo 1 || true)
WANT_MAIL=$(grep -q '"APP_MAIL_HOST"' "$TMP" 2>/dev/null && echo 1 || true)
STATE=""
for _ in $(seq 1 30); do
  sleep 10
  STATE=$(curl -fsS -m 10 "https://$HOST/api/v1/meta" 2>/dev/null | python3 -c 'import json,sys; d=json.load(sys.stdin); print(int(bool(d.get("pushEnabled"))), int(bool(d.get("mailEnabled"))))' 2>/dev/null || true)
  [ -z "$STATE" ] && continue
  { [ -z "$WANT_PUSH" ] || [ "${STATE% *}" = 1 ]; } && { [ -z "$WANT_MAIL" ] || [ "${STATE#* }" = 1 ]; } && break
done
[ -n "$STATE" ] || die "網站沒有回應，請到 Azure 入口網站看網站的記錄（Log stream）"
echo "   推播：$([ "${STATE% *}" = 1 ] && echo 開啟 || echo 沒有開啟)"
echo "   寄信：$([ "${STATE#* }" = 1 ] && echo 開啟 || echo 沒有開啟)"
echo "完成。推播沒有開啟：確認後端是 12/13 之後的版本（才讀得到 APNS_KEY）；寄信沒有開啟：確認寄信主機與寄件人有填"
