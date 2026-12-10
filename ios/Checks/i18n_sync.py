#!/usr/bin/env python3
"""iOS 的英文字典（ios/CampusMatch/en.json）。

App 裡寫的是中文，英文時用中文原文當鍵查字典（見 ios/CampusMatch/I18n.swift）。這支程式把字典組出來：

    1. 從 ios/CampusMatch/*.swift 抓出所有含中文字的字串（註解不算）。
    2. 網頁的字典（web/src/locales/en.json）裡有同一句的，直接沿用，兩邊的英文就會一樣。
       同意條款在網頁的鍵前面多一個「｜」（因為和「必要」「選填」寫在同一段），這裡會自動對上。
    3. 只有 App 才有的句子，英文寫在 ios/Checks/i18n_extra.json。
    4. 不用翻的（品牌名稱、兩種語言並列的字、只在中文介面用到的格式）列在 ios/Checks/i18n_skip.txt。

用法（在 repo 根目錄）：
    python3 ios/Checks/i18n_sync.py            重新產生 en.json
    python3 ios/Checks/i18n_sync.py --check    只檢查：有沒有漏翻的句子、en.json 是不是最新的、參數有沒有對上
"""
import json, os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SRC = os.path.join(ROOT, "ios/CampusMatch")
OUT = os.path.join(SRC, "en.json")
WEB = os.path.join(ROOT, "web/src/locales/en.json")
EXTRA = os.path.join(ROOT, "ios/Checks/i18n_extra.json")
SKIP = os.path.join(ROOT, "ios/Checks/i18n_skip.txt")
SKIP_FILES = {"DevShots.swift"}                  # 畫面快照工具：開發時才看得到的字
HAN = re.compile(r"[㐀-鿿]")


def literals(text):
    """回傳（行號, 字串內容）。註解不算；\\( ) 內插換成 {?}"""
    out, i, n, line = [], 0, len(text), 1
    while i < n:
        c = text[i]
        if c == "\n": line += 1; i += 1; continue
        if text.startswith("//", i):
            j = text.find("\n", i); i = n if j < 0 else j; continue
        if text.startswith("/*", i):
            j = text.find("*/", i); seg = text[i:(n if j < 0 else j + 2)]; line += seg.count("\n"); i += len(seg); continue
        if c == '"':
            j, buf = i + 1, []
            while j < n:
                d = text[j]
                if d == "\\" and j + 1 < n:
                    if text[j + 1] == "(":
                        k, depth = j + 2, 1
                        while k < n and depth:
                            depth += {"(": 1, ")": -1}.get(text[k], 0); k += 1
                        buf.append("{?}"); j = k; continue
                    buf.append({"n": "\n", "t": "\t"}.get(text[j + 1], text[j + 1])); j += 2; continue
                if d == '"': break
                buf.append(d); j += 1
            out.append((line, "".join(buf))); i = j + 1; continue
        i += 1
    return out


def main():
    check = "--check" in sys.argv
    web = json.load(open(WEB, encoding="utf-8"))
    extra = json.load(open(EXTRA, encoding="utf-8")) if os.path.exists(EXTRA) else {}
    skip = {l.rstrip("\n").replace("\\n", "\n") for l in open(SKIP, encoding="utf-8") if l.strip() and not l.startswith("#")} if os.path.exists(SKIP) else set()
    found = {}
    for f in sorted(os.listdir(SRC)):
        if not f.endswith(".swift") or f in SKIP_FILES: continue
        for line, s in literals(open(os.path.join(SRC, f), encoding="utf-8").read()):
            if HAN.search(s): found.setdefault(s.strip(), f"{f}:{line}")
    out, missing, problems = dict(extra), [], []
    for s, where in found.items():
        if s in skip: continue
        if s in extra: continue
        if s in web: out[s] = web[s]
        elif "｜" + s in web: out[s] = web["｜" + s].removeprefix(" | ")      # 同意條款：網頁的鍵前面多一個「｜」
        else: missing.append((where, s))
    for s in skip - set(found): problems.append(f"i18n_skip.txt 有一行已經沒有用到：{s!r}")
    for s in extra:
        if HAN.search(s) and s not in found: problems.append(f"i18n_extra.json 有一句已經沒有用到：{s!r}")
        if s in web and web[s] != extra[s] and HAN.search(s): problems.append(f"i18n_extra.json 的這一句網頁字典也有，英文卻不一樣（拿掉這一筆就會沿用網頁的）：{s!r}")
    for zh, en in out.items():                   # 英文用到的參數，中文那一句都要有
        a, b = set(re.findall(r"\{(\d+)", zh)), set(re.findall(r"\{(\d+)", en))
        if not b <= a: problems.append(f"參數對不上：{zh!r} → {en!r}")
        if zh in extra:                          # 自己寫的英文：中文的參數都要用到，也不能留中文字（沿用網頁的那些由網頁那邊檢查）
            if a != b: problems.append(f"參數沒有用到：{zh!r} → {en!r}")
            if HAN.search(en): problems.append(f"英文裡還有中文字：{zh!r} → {en!r}")
    text = "{\n" + ",\n".join(json.dumps(k, ensure_ascii=False) + ": " + json.dumps(out[k], ensure_ascii=False) for k in sorted(out)) + "\n}\n"
    if check:
        if not os.path.exists(OUT) or open(OUT, encoding="utf-8").read() != text: problems.append("ios/CampusMatch/en.json 不是最新的，請執行 python3 ios/Checks/i18n_sync.py")
    else:
        open(OUT, "w", encoding="utf-8").write(text)
    for where, s in missing: print(f"沒有英文：{where}  {s!r}")
    for p in problems: print(p)
    reused = sum(1 for s in found if (s in web or "｜" + s in web) and s not in extra and s not in skip)
    print(f"i18n: {len(found)} 句中文，沿用網頁字典 {reused} 句、App 自己的 {len(extra)} 句、不用翻 {len(skip & set(found))} 句；漏翻 {len(missing)} 句、其他問題 {len(problems)} 個")
    sys.exit(1 if missing or problems else 0)


if __name__ == "__main__":
    main()
