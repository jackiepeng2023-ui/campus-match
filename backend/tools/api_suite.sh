#!/bin/bash
# 整套系統測試：啟動後端（掛 JaCoCo），依序跑 API 端到端測試、Cucumber 情境、k6 短版負載測試，最後合併單元測試的涵蓋率並檢查門檻。
# 本機和 GitHub Actions 跑的是同一支，結果可以互相對照。
#
#   cd backend && ./mvnw verify && bash tools/api_suite.sh
#
# 需要：PostgreSQL（SPRING_DATASOURCE_URL／USERNAME／PASSWORD；資料會被清掉重建，只能用可以丟棄的資料庫）、Java 17 以上、python3。
# 選用：k6（沒裝就略過負載測試）；UI=1 時另外跑網頁測試（要先裝好 playwright 與 chromium）。
# 示範帳號的密碼沒設定時隨機產生，不會印出來。各階段的輸出在 target/api-suite/。
set -u
cd "$(dirname "$0")/.."
OUT=$PWD/target/api-suite; rm -rf "$OUT"; mkdir -p "$OUT"
export PORT=${PORT:-8087} JACOCO=${JACOCO_VERSION:-0.8.12}
BASE=http://localhost:$PORT
rnd() { python3 -c "import secrets; print(secrets.token_urlsafe($1))"; }
export APP_DEMO_PASSWORD=${APP_DEMO_PASSWORD:-$(rnd 18)} APP_JWT_SECRET=${APP_JWT_SECRET:-$(rnd 48)}
export APP_SEED_MODE=demo APP_RESET_ON_START=true APP_DEMO_CLOCK=true APP_SYLLABUS_FETCH=${APP_SYLLABUS_FETCH:-false} NO_PROXY='*' no_proxy='*'
unset APP_ANTHROPIC_API_KEY APP_DEMO_TODAY
FAILED=0; SERVER=; HELPERS=()

./mvnw -q -B dependency:copy -Dartifact=org.jacoco:org.jacoco.agent:"$JACOCO":jar:runtime -DoutputDirectory="$OUT/lib" >/dev/null 2>&1
./mvnw -q -B dependency:copy -Dartifact=org.jacoco:org.jacoco.cli:"$JACOCO":jar:nodeps -DoutputDirectory="$OUT/lib" >/dev/null 2>&1
AGENT=$(ls "$OUT"/lib/org.jacoco.agent-*.jar) && CLI=$(ls "$OUT"/lib/org.jacoco.cli-*.jar) || { echo "拿不到 JaCoCo"; exit 1; }
cp target/campus-match-1.0.0.jar "$OUT/app.jar" || { echo "請先執行 ./mvnw package"; exit 1; }      # 用複本執行，測試途中重新打包也不會影響

start() {   # start <名稱> [環境變數=值 …]
  local name=$1; shift
  env "$@" java -javaagent:"$AGENT"=destfile="$OUT/system.exec",append=true,includes=tw.edu.fcu.campus.* -jar "$OUT/app.jar" > "$OUT/server-$name.log" 2>&1 &
  SERVER=$!
  for _ in $(seq 1 90); do curl -s "$BASE/api/v1/health" | grep -q '"ready":true' && return 0; kill -0 $SERVER 2>/dev/null || break; sleep 1; done
  echo "後端沒有起來（$name）："; tail -15 "$OUT/server-$name.log"; exit 1
}
helper() { "$@" > "$OUT/helper-$(basename "$2" .py).log" 2>&1 & HELPERS+=($!); }
stop() {
  [ -n "$SERVER" ] && kill "$SERVER" 2>/dev/null && wait "$SERVER" 2>/dev/null; SERVER=
  for p in "${HELPERS[@]:-}"; do [ -n "$p" ] && kill "$p" 2>/dev/null; done; HELPERS=(); sleep 1
}
trap stop EXIT
run() {   # run <名稱> <指令…>
  local name=$1; shift; local t0=$SECONDS
  if "$@" > "$OUT/$name.txt" 2>&1; then echo "✓ $name　$(grep -a '通過' "$OUT/$name.txt" | tail -1 | cut -c1-60)　$((SECONDS - t0)) 秒"
  else FAILED=1; echo "✗ $name　$((SECONDS - t0)) 秒"; tail -25 "$OUT/$name.txt"; fi
}

ui() { [ "${UI:-0}" = 1 ] || return 0; local name=$1; shift; run "$name" node "../web/tools/$name.cjs" "$@"; }      # 網頁測試

# 1 主線、Cucumber、負載：沒有金鑰、沒有寄信主機
start main
run fomo_e2e python3 tools/fomo_e2e.py "$BASE"
run validation_e2e python3 tools/validation_e2e.py "$BASE"
run ai_inputs_rule python3 tools/ai_inputs_e2e.py "$BASE" rule
run cucumber env SQA_BASE_URL="$BASE" ./mvnw -q -B test -Dtest=SystemFeaturesIT -Djacoco.skip=true
if command -v k6 >/dev/null; then
  run k6 k6 run --quiet --summary-export="$OUT/k6.json" -e BASE_URL="$BASE" -e DEMO_PASSWORD="$APP_DEMO_PASSWORD" -e PROFILE="${K6_PROFILE:-smoke}" ../perf/load_test.js
else echo "－ k6　沒有安裝，略過"; fi
ui fomo_ui "$BASE" "$OUT/screenshots"
ui i18n_ui "$BASE" "$OUT/screenshots"
stop

# 2 AI 助理與比賽抓取：接本機的 Claude API 替身與假的比賽來源站，不會連到任何真的網站
helper python3 tools/mock_anthropic.py 8089
helper python3 tools/mock_sources.py 8090 8091 8092 8093
start ai APP_ANTHROPIC_BASE_URL=http://localhost:8089 APP_ANTHROPIC_API_KEY=local-stand-in APP_CRAWL_CONTACT=crawl-test@campus.test \
  APP_CRAWL_ALLOW_HOSTS=localhost:8090,localhost:8091,localhost:8092,localhost:8093 APP_CRAWL_GAP_MS=300 APP_CRAWL_TIMEOUT=3 APP_CRAWL_MAX_BYTES=262144
run ai_inputs_llm python3 tools/ai_inputs_e2e.py "$BASE" llm
run napai_e2e python3 tools/napai_e2e.py "$BASE" http://localhost:8089
run crawl_e2e python3 tools/crawl_e2e.py "$BASE" http://localhost:8090 http://localhost:8089
ui advice_ui "$BASE" http://localhost:8089 "$OUT/screenshots"
ui crawl_ui "$BASE" http://localhost:8090 http://localhost:8089 "$OUT/screenshots"
stop

# 3 通知信、信箱驗證、檢舉與封鎖：接本機的收信替身
helper python3 tools/mail_sink.py 8025 8026
start mail APP_MAIL_HOST=localhost APP_MAIL_PORT=8025 APP_MAIL_STARTTLS=false APP_BASE_URL="$BASE"
run notify_e2e python3 tools/notify_e2e.py "$BASE" http://localhost:8026
run safety_e2e python3 tools/safety_e2e.py "$BASE" http://localhost:8026
ui safety_ui "$BASE" "$OUT/screenshots" http://localhost:8026
stop

# 4 正式模式
ADMIN_PW=$(rnd 18)Aa1
start reference APP_SEED_MODE=reference APP_DEMO_CLOCK=false APP_ALLOW_DESTRUCTIVE_RESET=true APP_ADMIN_EMAIL=admin@campus.test APP_ADMIN_PASSWORD="$ADMIN_PW"
run reference_smoke python3 tools/reference_smoke.py --base "$BASE" --password="$ADMIN_PW"
stop

# 5 涵蓋率：系統測試單獨一份，和單元測試合併一份
java -jar "$CLI" report "$OUT/system.exec" --classfiles target/classes --csv "$OUT/system.csv" >/dev/null 2>&1
java -jar "$CLI" report "$OUT/system.exec" target/jacoco.exec --classfiles target/classes --sourcefiles src/main/java --csv "$OUT/merged.csv" --html "$OUT/coverage" --name "Fomo鬆 單元＋系統測試" >/dev/null 2>&1
python3 tools/coverage_gate.py "$OUT/merged.csv" --branch "${GATE_MERGED_BRANCH:-80}" || FAILED=1
[ $FAILED = 0 ] && echo "全部通過" || echo "有項目沒過，見上面"
exit $FAILED
