#!/bin/bash
# Fomo鬆 示範主機：把已經在跑的網站換成新版程式（只換程式，不動網站設定、金鑰與資料庫）
#
# 用法：在 Azure Cloud Shell（https://shell.azure.com ，選 Bash）貼上這兩行
#   curl -fsSL https://raw.githubusercontent.com/jackiepeng2023-ui/campus-match/ui-five-tabs/deploy/azure/redeploy.sh -o redeploy.sh
#   bash redeploy.sh
# 大約 5～10 分鐘：從 GitHub 抓原始碼、編譯、上傳、等網站換成新版。不會問任何密碼。
#
# 用編譯好的檔案（不從 GitHub 抓、不編譯）：把 .jar 和這支腳本上傳到同一個資料夾，執行
#   bash redeploy.sh 檔名.jar
#
# 換版：REF=<分支或提交> bash redeploy.sh（預設 ui-five-tabs）。要退回 2026-12-13 的版本：REF=e569a86 bash redeploy.sh
# 只檢查、不部署：DRY_RUN=1 bash redeploy.sh
# 第一次建立主機用 deploy-demo.sh；它會建另一組資源，不要拿來更新這個網站。
set -euo pipefail
HOST=${HOST:-campus-match-9800-4d2c19.azurewebsites.net}
REPO=${REPO:-https://github.com/jackiepeng2023-ui/campus-match}
REF=${REF:-ui-five-tabs}
WORK=${WORK:-$HOME/fomo-redeploy}
die()  { echo "錯誤：$*" >&2; exit 1; }
step() { echo; echo "== $*"; }
JAR=
if [ $# -gt 0 ]; then
  [ -s "$1" ] || die "找不到 $1：把它和這支腳本上傳到同一個資料夾，再執行一次"
  JAR=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
fi
for t in az python3 curl; do command -v $t >/dev/null || die "找不到 $t（請在 Azure Cloud Shell 執行）"; done
if [ -z "$JAR" ]; then
  for t in git java; do command -v $t >/dev/null || die "找不到 $t（請在 Azure Cloud Shell 執行）"; done
  JV=$(java -version 2>&1 | sed -n 's/.*version "\([0-9]*\).*/\1/p' | head -1)
  [ "${JV:-0}" -ge 17 ] || die "編譯需要 Java 17 以上，這裡是 ${JV:-不明}"
fi
# 程式檔裡的條款版本：用來確認網站真的換成這一份。檔案沒有傳完整時，這裡就會失敗
jar_version() { python3 -c 'import json, sys, zipfile; print(json.loads(zipfile.ZipFile(sys.argv[1]).read("BOOT-INF/classes/legal/legal.json"))["version"])' "$1" 2>/dev/null; }
az account show -o none 2>/dev/null || die "還沒登入 Azure"

step "尋找網站 $HOST"
read -r APP RG < <(az webapp list --query "[?defaultHostName=='$HOST'].[name, resourceGroup]" -o tsv | head -1) || true
[ -n "${APP:-}" ] && [ -n "${RG:-}" ] || die "這個訂閱裡沒有網址是 $HOST 的網站（用 az account show 確認訂閱）"
echo "   網站 $APP，資源群組 $RG"
echo "   執行環境 $(az webapp config show -g "$RG" -n "$APP" --query linuxFxVersion -o tsv)，啟動指令：$(az webapp config show -g "$RG" -n "$APP" --query appCommandLine -o tsv)"
# 重新啟動時會不會把資料庫清掉：只看這一個設定，其他設定不讀出來
RESET=$(az webapp config appsettings list -g "$RG" -n "$APP" --query "[?name=='APP_RESET_ON_START'].value | [0]" -o tsv)
if [ "$RESET" = false ]; then echo "   資料：保留（APP_RESET_ON_START=false）"
else
  echo "   注意：APP_RESET_ON_START 是「${RESET:-沒有設定}」，換版時會重建示範資料，註冊過的帳號會不見"
  [ "${ALLOW_RESET:-}" = 1 ] || die "先停在這裡。確定可以清掉資料的話：ALLOW_RESET=1 bash redeploy.sh${1:+ $1}"
fi

if [ -z "$JAR" ]; then
  step "抓原始碼（$REF）"
  rm -rf "$WORK"; git clone -q --filter=blob:none --no-checkout "$REPO" "$WORK"
  cd "$WORK"; COMMIT=$(git rev-parse -q --verify "origin/$REF" || git rev-parse -q --verify "$REF^{commit}") || die "找不到 $REF"
  git -c advice.detachedHead=false checkout -q "$COMMIT"
  echo "   $(git log -1 --format='%h %ad %s' --date=short)"

  step "編譯（網頁已經包在裡面）"
  (cd backend && ./mvnw -q -B -ntp -DskipTests package) || die "編譯失敗，網站沒有動到"
  JAR=$WORK/backend/target/campus-match-1.0.0.jar; WHAT="$REF"
else
  step "用上傳的程式檔"; WHAT=$(basename "$JAR")
fi
WANT=$(jar_version "$JAR") || die "$JAR 打不開或不是 Fomo鬆 的程式檔（可能沒有上傳完整），網站沒有動到"
echo "   $(basename "$JAR")　$(du -h "$JAR" | cut -f1)　條款版本 $WANT"
echo "   sha256 $(sha256sum "$JAR" | cut -c1-64)"
site_version() { curl -fsS -m 20 "https://$HOST/api/v1/meta/legal" 2>/dev/null | python3 -c 'import json,sys; print(json.load(sys.stdin).get("version",""))' 2>/dev/null || true; }
NOW=$(site_version); echo "   網站現在的條款版本：${NOW:-讀不到}"
[ "$NOW" != "$WANT" ] || echo "   注意：版本相同，最後的檢查分不出新舊，請另外到網站上看一眼"
if [ "${DRY_RUN:-}" = 1 ]; then echo; echo "只檢查，沒有上傳。"; exit 0; fi

step "上傳並重新啟動"
az webapp deploy -g "$RG" -n "$APP" --src-path "$JAR" --type jar --async true -o none \
  || echo "   （上傳這一步回報錯誤；有時只是等啟動等太久。下面再看網站有沒有換成新版）"

step "等網站換成新版（條款版本 $WANT；最多 10 分鐘）"
OK=
for _ in $(seq 1 60); do
  sleep 10
  GOT=$(site_version)
  READY=$(curl -fsS -m 10 "https://$HOST/api/v1/health" 2>/dev/null | grep -c '"ready":true' || true)
  if [ "$GOT" = "$WANT" ] && [ "$READY" = 1 ]; then OK=1; break; fi
  printf '.'
done; echo
[ -n "$OK" ] || die "10 分鐘內沒有換成新版。看紀錄：az webapp log tail -g $RG -n $APP"
curl -fsS -m 20 "https://$HOST/api/v1/meta" | python3 -c '
import json, sys
d = json.load(sys.stdin)
print("   推播：" + ("開啟" if d.get("pushEnabled") else "沒有開啟") + "　寄信：" + ("開啟" if d.get("mailEnabled") else "沒有開啟"))'
rm -rf "$WORK"
echo "完成。https://$HOST 已經換成 $WHAT。"
