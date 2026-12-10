#!/usr/bin/env bash
# iOS 英文字典與翻譯規則的檢查（Linux／macOS 皆可；不用後端）。
#   1. ios/CampusMatch/en.json 是最新的、沒有漏翻的句子（i18n_sync.py --check）
#   2. App 的翻譯規則（I18n.swift）和網頁的（web/src/i18n.js）對同一批文字算出一樣的英文
# 需要：python3、node、swiftc 在 PATH 上。用法：ios/Checks/i18n.sh
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
TMP="$(mktemp -d)"
python3 "$HERE/i18n_sync.py" --check
node "$HERE/i18n/parity.mjs" "$TMP/cases.json"
swiftc -swift-version 5 "$ROOT"/ios/CampusMatch/Models*.swift "$ROOT/ios/CampusMatch/I18n.swift" "$ROOT/ios/CampusMatch/Terms.swift" "$ROOT/ios/CampusMatch/APIClient.swift" "$ROOT/ios/CampusMatch/Realtime.swift" "$HERE/i18n/main.swift" -o "$TMP/i18n"
"$TMP/i18n" "$TMP/cases.json" "$ROOT/ios/CampusMatch/en.json" "$ROOT/backend/src/main/resources/i18n/messages_en.json"
