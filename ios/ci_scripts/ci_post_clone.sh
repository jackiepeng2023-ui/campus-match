#!/bin/sh
# Xcode Cloud：clone 完先用 XcodeGen 依 ios/project.yml 重新產生 Xcode 專案，再交給 Xcode Cloud 建置。
# - Info.plist、CampusMatch.entitlements 不進版本控制，一定要在這裡產生。
# - CampusMatch.xcodeproj 有放進 git（讓 Xcode Cloud 找得到專案與分支），這裡會用 project.yml 覆蓋成最新的。
# Apple 的規定：這個資料夾要和 .xcodeproj 放在同一層（ios/ci_scripts/），檔案要可以執行。
set -eu
cd "${CI_PRIMARY_REPOSITORY_PATH:-$(cd "$(dirname "$0")/../.." && pwd)}/ios"
if ! command -v xcodegen >/dev/null 2>&1; then
  echo "安裝 XcodeGen"
  brew install xcodegen
fi
xcodegen --version
xcodegen generate
ls -la CampusMatch.xcodeproj CampusMatch/Info.plist CampusMatch/CampusMatch.entitlements
