#!/usr/bin/env python3
"""註冊頁的同意內容：App 的文字要和網頁（web/src/views/Login.vue）逐字相同。
這支程式從 Login.vue 取出兩段同意內容，寫成 ios/CampusMatch/Terms.swift；加 --check 只比對、不寫檔（不一致時結束代碼 1）。
用法：python3 ios/Checks/terms_sync.py [--check]"""
import os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
VUE = os.path.join(ROOT, "web/src/views/Login.vue")
OUT = os.path.join(ROOT, "ios/CampusMatch/Terms.swift")


def swift(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def extract():
    src = open(VUE, encoding="utf-8").read()
    spans = re.findall(r'<span class="small"><strong>(必要|選填)</strong>｜(.*?)</span></label>', src, re.S)
    assert [k for k, _ in spans] == ["必要", "選填"], "Login.vue 的同意內容結構變了，請更新 terms_sync.py"
    required, optional = spans[0][1], spans[1][1]
    m = re.fullmatch(r'(.*?)<template v-if="meta\?\.mailEnabled">(.*?)</template>(.*?)\{\{ meta\?\.termsVersion \}\}(.*)', required, re.S)
    assert m, "必要同意的結構變了"
    head, mail, tail, close = m.groups()
    head, close = head.lstrip(), close.rstrip()                      # 只去掉整段最前面與最後面的空白；中間的空白（「條款 v2.1」的那一格）要留著
    u = re.fullmatch(r'(.*?)<u>(.*?)</u>(.*)', optional, re.S)
    assert u, "選填同意的結構變了"
    before, under, after = u.groups()
    before, after = before.lstrip(), after.rstrip()
    for part in (head, mail, tail, close, before, under, after):
        assert "<" not in part and "{{" not in part, "同意內容裡還有沒處理的標記：" + part[:40]
    hint = re.search(r'<p class="hint">(開放時，[^<]*)</p>', src)
    assert hint, "找不到開放被邀請的說明"
    return dict(head=head, mail=mail, tail=tail + "{0}" + close, before=before, under=under, after=after, open=hint.group(1).strip())


def render(t):
    return f'''import Foundation

// 註冊頁的同意內容。這個檔案由 ios/Checks/terms_sync.py 從網頁的 Login.vue 產生，文字和網頁逐字相同；
// 要改文字請改 Login.vue 再重新產生，不要直接改這裡（terms_sync.py --check 會比對）。
enum Terms {{
    /// 必要：蒐集目的、誰看得到什麼、保存期限（mail：伺服器有設定寄信時多一句；version：條款版本）
    static func required(mail: Bool, version: String) -> String {{
        L({swift(t["head"])})
            + (mail ? L({swift(t["mail"])}) : "")
            + F({swift(t["tail"])}, version)
    }}
    /// 選填：AI 助理的同意。中間那一段（不含哪些資料）畫面上要加底線
    static var aiBefore: String {{ L({swift(t["before"])}) }}
    static var aiUnderlined: String {{ L({swift(t["under"])}) }}
    static var aiAfter: String {{ L({swift(t["after"])}) }}
    /// 開放被邀請時，別人看得到什麼
    static var openToInvite: String {{ L({swift(t["open"])}) }}
}}
'''


if __name__ == "__main__":
    text = render(extract())
    if "--check" in sys.argv:
        same = os.path.exists(OUT) and open(OUT, encoding="utf-8").read() == text
        print("terms: ok（和 Login.vue 逐字相同）" if same else "terms: Terms.swift 和 Login.vue 不一致，請執行 python3 ios/Checks/terms_sync.py")
        sys.exit(0 if same else 1)
    open(OUT, "w", encoding="utf-8").write(text)
    print("wrote", os.path.relpath(OUT, ROOT))
