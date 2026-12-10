#!/bin/bash
# 表格分欄寬的算術、行內文字怎麼切段：把 Theme.swift 裡那兩個函式抽出來，在 Linux 上單獨編譯，用網頁在手機寬度（外框 334）量到的欄寬來對。
# 用法：bash ios/Checks/table.sh        （需要 swiftc；差超過 1 就算不符，結束碼不是 0）
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="$HERE/../CampusMatch/Theme.swift"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
{
  cat <<'EOF'
import Foundation
typealias CGFloat = Double
enum TableColumn { case auto, fixed(CGFloat), atLeast(CGFloat) }
enum CSSTable {
EOF
  sed -n '/    static func widths(_ columns/,/^    }$/p' "$SRC"
  cat <<'EOF'
}
enum InlineText {
EOF
  sed -n '/    private static let noStart/,/^    private static func wide/p' "$SRC" | sed '$d'
  sed -n '/    private static func wide(_ ch: Character)/,/^    }$/p' "$SRC"
  sed -n '/    static func split(_ s: String)/,/^    }$/p' "$SRC"
  cat <<'EOF'
}
var bad = 0
func widths(_ name: String, _ got: [Double], _ want: [Double]) {
    let ok = got.count == want.count && zip(got, want).allSatisfy { abs($0 - $1) < 1.0 }
    if !ok { bad += 1 }
    print(ok ? "  ok  " : "  不符", name, got.map { String(format: "%.1f", $0) }.joined(separator: " "), "｜網頁", want.map { String(format: "%.1f", $0) }.joined(separator: " "))
}
func pieces(_ s: String, _ want: String) {
    let got = InlineText.split(s).map { $0.text + ($0.space ? "_" : "") }.joined(separator: "|")
    if got != want { bad += 1 }
    print(got == want ? "  ok  " : "  不符", s, "→", got, got == want ? "" : "（應該是 \(want)）")
}
// lo：每一欄最窄（最長的那個不能斷開的東西＋左右 padding 16）；hi：不換行的寬度。數字是從網頁量的（.work 裡的 dom.py）
widths("專業技能（階級 80、可信狀態 100 是寫死的）", CSSTable.widths([.auto, .fixed(80), .fixed(100), .auto, .auto], lo: [30, 62, 86, 119, 16], hi: [102, 62, 86, 160, 16], available: 334), [30, 73.8, 95.2, 119, 16])
widths("修課成績", CSSTable.widths([.auto, .auto, .auto, .auto, .auto], lo: [62, 44, 31.6, 42, 72], hi: [150, 44, 40, 146, 72], available: 334), [98.1, 44, 35, 84.8, 72])
widths("科目清單（比外框寬，可以左右捲）", CSSTable.widths([.fixed(84), .auto, .fixed(48), .atLeast(120), .fixed(96), .fixed(84)], lo: [76, 68, 28, 60, 92, 80], hi: [76, 160, 28, 180, 92, 80], available: 334), [76, 68, 28, 120, 92, 80])
widths("證照與作品集", CSSTable.widths([.auto, .auto, .auto, .auto], lo: [62, 74, 42, 72], hi: [213, 74, 42, 72], available: 334), [146, 74, 42, 72])
pieces("會計學(一)實習", "會|計|學|(一)|實|習")
pieces("英文溝通・ETS・2025-11-16", "英|文|溝|通・|ETS・|2025-|11-|16")          // 連字號後面可以斷（網頁上日期是這樣斷的）
pieces("IT領導力、CIO-CEO Relationship、UI/UX 設計 12/23", "IT|領|導|力、|CIO-|CEO_|Relationship、|UI/|UX_|設|計_|12/23")
pieces("TOEIC 多益 750 分以上", "TOEIC_|多|益_|750_|分|以|上")
pieces("佐證（只有你看得到明細）", "佐|證|（只|有|你|看|得|到|明|細）")
pieces("會計與財務、財務分析", "會|計|與|財|務、|財|務|分|析")
pieces("Business Planning", "Business_|Planning")
print(bad == 0 ? "table: ok" : "table: \(bad) 項不符")
exit(bad == 0 ? 0 : 1)
EOF
} > "$TMP/main.swift"
swiftc "$TMP/main.swift" -o "$TMP/run" 2>&1 | grep -v '^$' | head -20
"$TMP/run"
