#!/usr/bin/env python3
"""
讀 JaCoCo 的 CSV，印出行與分支涵蓋率，低於門檻就以結束碼 1 結束。

  python3 tools/coverage_gate.py target/api-suite/merged.csv --branch 80 [--top 8]

門檻是課程要求的分支 80%。低於門檻時補測試或刪掉沒有在用的程式，不調低門檻。
"""
import argparse, collections, csv, sys

ap = argparse.ArgumentParser(); ap.add_argument("csv"); ap.add_argument("--branch", type=float, required=True); ap.add_argument("--top", type=int, default=6)
A = ap.parse_args()
rows = list(csv.DictReader(open(A.csv, encoding="utf-8")))


def total(rs, kind):
    covered = sum(int(r[kind + "_COVERED"]) for r in rs); return covered, covered + sum(int(r[kind + "_MISSED"]) for r in rs)


def pct(rs, kind): c, n = total(rs, kind); return 100 * c / n if n else 100.0


line, branch = pct(rows, "LINE"), pct(rows, "BRANCH")
print(f"涵蓋率（單元＋系統測試）：行 {line:.1f}%（{'/'.join(map(str, total(rows, 'LINE')))}）、分支 {branch:.1f}%（{'/'.join(map(str, total(rows, 'BRANCH')))}）、門檻 分支 {A.branch:g}%")
packages = collections.defaultdict(list)
for r in rows: packages[r["PACKAGE"].split(".")[-1]].append(r)
worst = sorted(packages.items(), key=lambda kv: total(kv[1], "BRANCH")[0] - total(kv[1], "BRANCH")[1])[:A.top]
print("還沒測到最多分支的模組：" + "、".join(f"{p} {pct(rs, 'BRANCH'):.0f}%（差 {total(rs, 'BRANCH')[1] - total(rs, 'BRANCH')[0]}）" for p, rs in worst))
if branch < A.branch: print(f"✗ 分支涵蓋率 {branch:.1f}% 低於門檻 {A.branch:g}%"); sys.exit(1)
