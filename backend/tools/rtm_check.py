#!/usr/bin/env python3
"""檢查需求追溯矩陣沒有過期：規格書的每一項需求都有一列、表裡寫到的檔案都存在、每一個測試類別都對得回需求。
   python3 backend/tools/rtm_check.py"""
import pathlib, re, sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
DOCS, JAVA, TESTS = ROOT / "docs/3.1", ROOT / "backend/src/main/java/tw/edu/fcu/campus", ROOT / "backend/src/test/java"
rtm = (DOCS / "測試/需求追溯矩陣.md").read_text(encoding="utf-8")
forward, backward = rtm.split("## 2 測試 → 需求")
backward = backward.split("## 3 ")[0]
bad = []

spec = set(re.findall(r"^\| (FR-\d\d) \|", (DOCS / "產品規格書-3.1.md").read_text(encoding="utf-8"), re.M))
rows = re.findall(r"^\| (N?FR-\d\d) \|(.+)\|$", forward, re.M)
ids = [r[0] for r in rows]
bad += [f"規格書有 {x}，矩陣沒有" for x in sorted(spec - set(ids))] + [f"矩陣有 {x}，規格書沒有" for x in sorted(set(ids) - spec) if x.startswith("FR")]
bad += [f"{x} 出現兩次" for x in sorted({x for x in ids if ids.count(x) > 1})]
bad += [f"{i} 的狀態不是「通過／部分／未做」" for i, cells in rows if not re.match(r"\s*(通過|部分|未做)", cells.split("|")[-1])]

for f in sorted(set(re.findall(r"`([\w./-]+\.(?:java|py|cjs|mjs|js|json|css|feature))`", rtm))):
    if not (ROOT / f).exists() and not (JAVA / f).exists(): bad.append(f"找不到檔案 {f}")

classes = {p.stem for p in TESTS.rglob("*.java") if re.search(r"(Test|IT)$", p.stem)}
traced = dict(re.findall(r"^\| `(\w+)` \| \d+ \| (.+) \|$", backward, re.M))
bad += [f"測試 {c} 沒有對應的需求" for c in sorted(classes - set(traced))] + [f"矩陣裡的測試 {c} 不存在" for c in sorted(set(traced) - classes)]
bad += [f"測試 {c} 對到不存在的需求 {x}" for c, t in traced.items() for x in re.findall(r"N?FR-\d\d", t) if x not in ids]
bad += [f"矩陣提到的測試 {c} 不存在" for c in sorted(set(re.findall(r"`(\w+Test)`", forward)) - classes)]

if bad: print("\n".join("✗ " + b for b in bad)); sys.exit(1)
print(f"追溯矩陣通過：{len(spec)} 項功能需求、{len(ids) - len(spec)} 項非功能需求、{len(classes)} 個測試類別都對得上")
