#!/usr/bin/env python3
"""把後端 Java 程式裡的中文字串抽出來，變成英文字典要對照的「句型」（3.1 第 5 批，D114）。

用法：
  python3 backend/tools/i18n_extract.py                # 列出句型（JSON），給翻譯用
  python3 backend/tools/i18n_extract.py --check        # 檢查：每一個要翻的句型在字典裡都有英文；有缺就以非 0 結束

句型怎麼來：
  "目前 " + a + "／" + b + " 人"                 →  目前 {0}／{1} 人
  "還有 %d 位隊友沒評".formatted(n)              →  還有 {0} 位隊友沒評
  String.format("%s 邀請你加入「%s」", a, b)      →  {0} 邀請你加入「{1}」

這支程式只「讀」原始碼，不改任何 Java 檔。抽得不準時的後果是字典少一句、那一句顯示中文，不會出錯。
不用翻的有三種：寫在 log.info(…) 這類呼叫裡的（記錄檔）自動略過；整個檔案都不用翻的列在
backend/src/main/resources/i18n/skip.txt；檔案裡只有幾段不用翻的（給 AI 模型的提示、比對用的關鍵字），
在原始碼的註解寫 i18n:off … i18n:on（一整段）或 i18n:skip（那一行）。
"""
import json, os, re, sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'src', 'main')
JAVA = os.path.join(ROOT, 'java')
RES = os.path.join(ROOT, 'resources', 'i18n')
HAN = re.compile(r'[㐀-鿿]')

def tokenize(src):
    """回傳 (kind, text, line)。kind：str（已解開跳脫的字串）、id、num、op"""
    out, i, n, line = [], 0, len(src), 1
    while i < n:
        c = src[i]
        if c == '\n': line += 1; i += 1; continue
        if c.isspace(): i += 1; continue
        if src.startswith('//', i):
            j = src.find('\n', i); i = n if j < 0 else j; continue
        if src.startswith('/*', i):
            j = src.find('*/', i + 2); j = n if j < 0 else j + 2
            line += src.count('\n', i, j); i = j; continue
        if src.startswith('"""', i):
            j = src.find('"""', i + 3)
            while j > 0 and src[j - 1] == '\\': j = src.find('"""', j + 3)
            raw = src[i + 3:j]
            out.append(('str', text_block(raw), line)); line += raw.count('\n'); i = j + 3; continue
        if c == '"':
            j, buf = i + 1, []
            while j < n and src[j] != '"':
                if src[j] == '\\': buf.append(src[j:j + 2]); j += 2
                else: buf.append(src[j]); j += 1
            out.append(('str', unescape(''.join(buf)), line)); i = j + 1; continue
        if c == "'":
            j = i + 1
            while j < n and src[j] != "'": j += 2 if src[j] == '\\' else 1
            out.append(('num', src[i:j + 1], line)); i = j + 1; continue
        if c.isalpha() or c in '_$':
            j = i + 1
            while j < n and (src[j].isalnum() or src[j] in '_$'): j += 1
            out.append(('id', src[i:j], line)); i = j; continue
        if c.isdigit():
            j = i + 1
            while j < n and (src[j].isalnum() or src[j] in '._'): j += 1
            out.append(('num', src[i:j], line)); i = j; continue
        for op in ('->', '::', '+=', '==', '!=', '<=', '>=', '&&', '||', '++', '--'):
            if src.startswith(op, i): out.append(('op', op, line)); i += len(op); break
        else:
            out.append(('op', c, line)); i += 1
    return out

def unescape(s):
    def rep(m):
        e = m.group(1)
        if e[0] == 'u': return chr(int(e[1:], 16))
        return {'n': '\n', 't': '\t', 'r': '', '"': '"', "'": "'", '\\': '\\', 's': ' ', '0': '', 'b': '', 'f': ''}.get(e, e)
    return re.sub(r'\\(u[0-9a-fA-F]{4}|.)', rep, s)

def text_block(raw):
    lines = raw.split('\n')
    if lines and not lines[0].strip(): lines = lines[1:]
    indent = min((len(l) - len(l.lstrip()) for l in lines if l.strip()), default=0)
    if lines and not lines[-1].strip(): indent = min(indent, len(lines[-1])) if lines[-1] else indent
    body = '\n'.join(l[indent:].rstrip() if l.strip() else '' for l in lines)
    body = re.sub(r'\\\n', '', body)
    return unescape(body)

OPEN, CLOSE = {'(': ')', '[': ']', '{': '}'}, {')', ']', '}'}
STOP_LEFT = {',', '=', ';', '?', ':', '->', 'return', '+=', '==', '!=', '&&', '||', 'throw', 'case', 'yield', '<', '>', '<=', '>='}

def fmt_to_slots(s, start=0):
    """%s、%d、%,d、%.1f → {n}；%% → %；%n → 換行。回傳（句型、用掉幾個參數）"""
    n = [start]
    def rep(m):
        if m.group(0) == '%%': return '%'
        if m.group(0) == '%n': return '\n'
        n[0] += 1; return '{%d}' % (n[0] - 1)
    return re.sub(r'%%|%n|%[-,+0 #]*\d*(?:\.\d+)?[sdfxXc]', rep, s), n[0] - start

def roots(tokens):
    """每一段用 + 接起來的字串（或單一字串）變成一個句型"""
    done, out, n = set(), [], len(tokens)
    for idx, (kind, text, line) in enumerate(tokens):
        if kind != 'str' or idx in done: continue
        if in_log_call(tokens, idx): done.add(idx); continue
        # 往左找這一串加法的起點
        a, depth = idx, 0
        while a > 0:
            k, t, _ = tokens[a - 1]
            if k == 'op' and t in CLOSE: depth += 1
            elif k == 'op' and t in OPEN:
                if depth == 0: break
                depth -= 1
            elif depth == 0 and ((k == 'op' and t in STOP_LEFT) or (k == 'id' and t in STOP_LEFT)): break
            a -= 1
        b, depth = idx, 0
        while b + 1 < n:
            k, t, _ = tokens[b + 1]
            if k == 'op' and t in OPEN: depth += 1
            elif k == 'op' and t in CLOSE:
                if depth == 0: break
                depth -= 1
            elif depth == 0 and k == 'op' and t in (',', ';', '?', ':', '==', '!=', '&&', '||', '->', '<', '>', '<=', '>='): break
            b += 1
        # 依最外層的 + 切開
        parts, cur, depth = [], [], 0
        for j in range(a, b + 1):
            k, t, _ = tokens[j]
            if k == 'op' and t in OPEN: depth += 1
            elif k == 'op' and t in CLOSE: depth -= 1
            if depth == 0 and k == 'op' and t == '+': parts.append(cur); cur = []
            else: cur.append(j)
        parts.append(cur)
        key, slot, has = [], 0, False
        for p in parts:
            if len(p) == 1 and tokens[p[0]][0] == 'str':
                key.append(tokens[p[0]][1].replace('{', '｛').replace('}', '｝') if False else tokens[p[0]][1]); done.add(p[0]); has = True
            elif p and tokens[p[0]][0] == 'str' and len(p) > 3 and tokens[p[1]][1] == '.' and tokens[p[2]][1] == 'formatted':
                s, used = fmt_to_slots(tokens[p[0]][1], slot); key.append(s); slot += used; done.add(p[0]); has = True
            elif len(p) > 5 and tokens[p[0]][1] == 'String' and tokens[p[2]][1] == 'format' and tokens[p[4]][0] == 'str':
                s, used = fmt_to_slots(tokens[p[4]][1], slot); key.append(s); slot += used; done.add(p[4]); has = True
            else:
                key.append('{%d}' % slot); slot += 1
        if has: out.append((''.join(key), slot, line))
    return out

SQL = re.compile(r'^\s*(SELECT|INSERT|UPDATE|DELETE|WITH|CASE)\b')

def marked_off(src):
    """原始碼註解裡的記號：「i18n:off」到「i18n:on」之間，以及寫了「i18n:skip」的那一行，都不是給使用者看的字"""
    off, on = set(), True
    for n, line in enumerate(src.split('\n'), 1):
        if 'i18n:off' in line: on = False
        if not on or 'i18n:skip' in line: off.add(n)
        if 'i18n:on' in line: on = True
    return off

def in_log_call(tokens, idx):
    """這個字串是不是寫在 log.info(…)、log.warn(…) 這類呼叫的括號裡（記錄檔，不給使用者看）"""
    depth, j = 0, idx - 1
    while j >= 0:
        k, t, _ = tokens[j]
        if k == 'op' and t in CLOSE: depth += 1
        elif k == 'op' and t in OPEN:
            if depth == 0:
                if t == '(' and j >= 3 and tokens[j - 1][1] in ('info', 'warn', 'error', 'debug', 'trace') and tokens[j - 2][1] == '.' and tokens[j - 3][1] == 'log': return True
                if t == '{': return False
            else: depth -= 1
        elif depth == 0 and k == 'op' and t == ';': return False
        j -= 1
    return False

def scan():
    found = {}
    for base, _, files in os.walk(JAVA):
        for f in sorted(files):
            if not f.endswith('.java'): continue
            path = os.path.join(base, f); rel = os.path.relpath(path, JAVA).replace('tw/edu/fcu/campus/', '')
            src = open(path, encoding='utf-8').read()
            off = marked_off(src)
            for key, slots, line in roots(tokenize(src)):
                k = key.strip()
                if not HAN.search(k) or line in off or '{}' in k or SQL.match(k): continue
                e = found.setdefault(k, {'key': k, 'params': slots, 'at': []})
                e['at'].append('%s:%d' % (rel, line))
    return sorted(found.values(), key=lambda e: e['at'][0])

def load_skip():
    """skip.txt：一行一個檔名（或以 / 結尾的資料夾），整個不用翻。檔案裡只有幾段不用翻的，在原始碼用 i18n:off／i18n:on 標。"""
    files = []
    p = os.path.join(RES, 'skip.txt')
    if os.path.exists(p):
        for l in open(p, encoding='utf-8'):
            l = l.split('#')[0].strip()
            if l: files.append(l)
    return files

def wanted(entries):
    files = load_skip()
    skipped = lambda f: any(f == x or (x.endswith('/') and f.startswith(x)) for x in files)
    out = []
    for e in entries:
        keep = [a for a in e['at'] if not skipped(a.split(':')[0])]
        if keep: out.append({**e, 'at': keep})
    return out

if __name__ == '__main__':
    entries = scan()
    if '--all' in sys.argv: print(json.dumps(entries, ensure_ascii=False, indent=1)); sys.exit(0)
    todo = wanted(entries)
    if '--check' in sys.argv:
        en = json.load(open(os.path.join(RES, 'messages_en.json'), encoding='utf-8'))
        missing = [e for e in todo if e['key'] not in en]
        bad = [k for k, v in en.items() if sorted(set(re.findall(r'\{(\d+)', k))) != sorted(set(re.findall(r'\{(\d+)', v))) and not k.startswith('#')]
        for e in missing: print('缺英文：%s  （%s）' % (e['key'][:70].replace('\n', '⏎'), e['at'][0]))
        for k in bad: print('參數對不上：%s' % k[:70].replace('\n', '⏎'))
        print('後端句型 %d 句，要翻的 %d 句，缺 %d 句，參數對不上 %d 句' % (len(entries), len(todo), len(missing), len(bad)))
        sys.exit(1 if missing or bad else 0)
    print(json.dumps(todo, ensure_ascii=False, indent=1))
