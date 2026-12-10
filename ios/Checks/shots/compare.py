#!/usr/bin/env python3
"""把 App 的畫面快照和網頁的截圖逐頁對照（App 要和網頁長得一樣）。

    python3 ios/Checks/shots/compare.py stitch  <App 快照資料夾> <輸出資料夾> [步驟名稱開頭…]
        App 這一邊每一步是往下捲著拍的好幾張，照 DONE.json 記的位置接成一整頁，存成 <步驟>.app.png（402 寬）。只需要 Pillow。
    python3 ios/Checks/shots/compare.py pages   <App 快照資料夾，或 stitch 的輸出資料夾> <網頁截圖資料夾> <輸出資料夾> [步驟名稱開頭…]
        （還沒接的話先接）網頁的彈窗也照 web.json 接成一整頁，存成 <步驟>.web.png，
        並列出每一步兩邊各多高、橫線對不對得上、從哪裡開始差多少。
    python3 ios/Checks/shots/compare.py sheet   <輸出資料夾> <圖檔> <每段高度> <步驟…>
        把幾步的「網頁｜App」左右並排成一張圖，用眼睛看。
    python3 ios/Checks/shots/compare.py metrics <App 快照資料夾>
        讀量字高的那幾張（00-metrics-*.png）：每一格多高、字畫在格子裡的哪裡；第 4 張是每一句多寬（全形標點的間距）。

App 快照資料夾是 ios/Checks/shots/out（DevShots 拍的），網頁截圖資料夾是 capture.py --web 指定的那一個。需要 Pillow 與 numpy。
"""
import io, json, os, sys
from PIL import Image, ImageCms, ImageDraw

W = 402                     # 兩邊都縮到這個寬度（點）
SRGB = ImageCms.createProfile("sRGB")


def load(path):
    """讀成 sRGB、402 寬。模擬器存的 PNG 是 Display P3，不轉的話顏色會偏"""
    im = Image.open(path)
    icc = im.info.get("icc_profile")
    im = im.convert("RGB")
    if icc:
        try: im = ImageCms.profileToProfile(im, ImageCms.ImageCmsProfile(io.BytesIO(icc)), SRGB, outputMode="RGB")
        except Exception: pass
    return im if im.width == W else im.resize((W, round(im.height * W / im.width)), Image.LANCZOS)


def stitch(dirpath, shots, trim=8, safe_top=0):
    """shots：[{file, x, y, w, h, offset, content}]，同一步由上到下。回傳接好的整頁（上下固定的部分各留一份）。
    safe_top：畫面上方安全區的高度（狀態列）。捲動的框從螢幕最上面開始時（登入、註冊頁），捲到狀態列底下的內容會被系統糊掉，那一段不貼"""
    first = load(os.path.join(dirpath, shots[0]["file"]))
    g = shots[0]
    if len(shots) == 1: return first                 # 只拍一張的（訊息頁、對話）就是那一張
    top, h, bottom = round(g["y"]), round(g["h"]), first.height - round(g["y"] + g["h"])
    content = round(max(max(s["offset"] for s in shots) + g["h"], g["h"]))
    out = Image.new("RGB", (W, top + content + bottom), (255, 0, 255))
    out.paste(first.crop((0, 0, W, top)), (0, 0))
    last, prev = first, None
    for i, s in enumerate(shots):
        im = first if i == 0 else load(os.path.join(dirpath, s["file"]))
        # 後面的每一張蓋在前一張上面：前一張的下緣常常有停在底下的東西（輸入框、按鈕列），讓後一張蓋掉。
        # 後一張最上面的幾點不貼（固定在框邊的線會留在那裡）；框的上緣在狀態列底下時，狀態列那一段加 12 點也不貼
        under = round(safe_top - g["y"]) + 12 if g["y"] < safe_top else 0
        a = 0 if i == 0 else min(max(trim, under), max(trim, round(prev["offset"] + g["h"] - s["offset"]) - trim))
        b = 0 if i == len(shots) - 1 else trim
        out.paste(im.crop((0, top + a, W, top + h - b)), (0, top + round(s["offset"]) + a))
        last, prev = im, s
    out.paste(last.crop((0, top + h, W, last.height)), (0, top + content))
    return out


def lines(im):
    """找橫線（卡片的框、表格的線、頁首頁尾的線）：一整列有六成以上的點和上一列明顯不同。回傳每一條線的 y"""
    import numpy as np
    a = np.asarray(im.convert("L"), dtype=np.int16)
    edge = (np.abs(a[1:] - a[:-1]) > 14).mean(axis=1)
    ys, out = np.where(edge > 0.6)[0] + 1, []
    for y in ys:
        if not out or y - out[-1] > 5: out.append(int(y))          # 一條 2px 的線上下各有一個邊，算同一條
    return out


def drift(web, app, tol=14):
    """兩邊的橫線照順序對起來：回傳（對上幾條、網頁多的、App 多的、位移怎麼變）。位移 = App 的 y − 網頁的 y"""
    d, j, matched, steps, extra_web = 0.0, 0, 0, [], []
    used = set()
    for y in web:
        best = None
        for k in range(j, len(app)):
            if app[k] > y + d + tol: break
            if abs(app[k] - (y + d)) <= tol and (best is None or abs(app[k] - (y + d)) < abs(app[best] - (y + d))): best = k
        if best is None: extra_web.append(y); continue
        nd = app[best] - y
        if abs(nd - d) >= 1.5: steps.append((y, round(nd)))
        d, j, matched = nd, best + 1, matched + 1
        used.add(best)
    return matched, extra_web, [y for k, y in enumerate(app) if k not in used], steps


def stitch_all(app_dir, out_dir, only):
    """App 的每一步接成一整頁，存成 <步驟>.app.png；回傳步驟名稱"""
    os.makedirs(out_dir, exist_ok=True)
    done = json.load(open(os.path.join(app_dir, "DONE.json"), encoding="utf-8"))
    safe_top, safe_bottom = round(done.get("safeTop", 62)), round(done.get("safeBottom", 34))
    geo = {g["file"]: g for g in done.get("geometry", [])}
    steps = {}
    for f in done["shots"]:
        name = f[:-4]
        base = name.rsplit("-", 1)[0] if name.rsplit("-", 1)[-1].isdigit() and name.rsplit("-", 1)[0] + ".png" in done["shots"] else name
        steps.setdefault(base, []).append(f)
    names = []
    for name, files in sorted(steps.items()):
        if only and not any(name.startswith(o) for o in only): continue
        shots = [geo.get(f) or {"file": f, "x": 0, "y": 0, "w": W, "h": 0, "offset": 0, "content": 0} for f in files]
        app = stitch(app_dir, shots, safe_top=safe_top) if all(f in geo for f in files) else load(os.path.join(app_dir, files[0]))
        app = app.crop((0, safe_top, W, app.height - safe_bottom))          # 狀態列和底下的橫條網頁沒有
        app.save(os.path.join(out_dir, name + ".app.png"))
        names.append(name)
    with open(os.path.join(out_dir, "app.json"), "w", encoding="utf-8") as f:
        json.dump({"steps": names, "screen": done.get("screen"), "system": done.get("system"), "finishedAt": done.get("finishedAt"), "errors": done.get("errors"),
                   "missing": done.get("missing"), "approx": done.get("approx")}, f, ensure_ascii=False, indent=1)
    return names


def pages(app_dir, web_dir, out_dir, only):
    os.makedirs(out_dir, exist_ok=True)
    if os.path.exists(os.path.join(app_dir, "DONE.json")): names = stitch_all(app_dir, out_dir, only)
    else:                                                 # 已經接好的（stitch 的輸出）
        names = sorted(f[:-8] for f in os.listdir(app_dir) if f.endswith(".app.png") and (not only or any(f.startswith(o) for o in only)))
        if os.path.abspath(app_dir) != os.path.abspath(out_dir):
            for n in names: Image.open(os.path.join(app_dir, n + ".app.png")).save(os.path.join(out_dir, n + ".app.png"))
    webgeo = json.load(open(os.path.join(web_dir, "web.json"), encoding="utf-8")) if os.path.exists(os.path.join(web_dir, "web.json")) else {}
    print(f"{'步驟':34} {'網頁高':>6} {'App 高':>6} {'差':>5}  橫線（網頁／App／對上）  位移從哪裡開始變（y:位移）")
    for name in names:
        app = Image.open(os.path.join(out_dir, name + ".app.png")).convert("RGB")
        ref = name
        g = webgeo.get(ref)
        if g and g["kind"] == "modal": web = stitch(web_dir, g["shots"])
        elif os.path.exists(os.path.join(web_dir, ref + ".png")): web = load(os.path.join(web_dir, ref + ".png"))
        elif os.path.exists(os.path.join(web_dir, ref + "-1.png")): web = load(os.path.join(web_dir, ref + "-1.png"))
        else: print(f"{name:36} {'—':>6} {app.height:>6}"); continue
        web.save(os.path.join(out_dir, name + ".web.png"))
        lw, la = lines(web), lines(app)
        matched, only_web, only_app, steps_ = drift(lw, la)
        trail = " ".join(f"{y}:{d:+d}" for y, d in steps_[:14]) + (" …" if len(steps_) > 14 else "")
        print(f"{name:36} {web.height:>6} {app.height:>6} {app.height - web.height:>+5}  {len(lw):>3}／{len(la):>3}／{matched:>3}  {trail}")


def sheet(out_dir, dest, seg, names):
    """每一步切成一段一段，每段左邊網頁、右邊 App"""
    tiles = []
    for n in names:
        a, b = (Image.open(os.path.join(out_dir, n + ext)).convert("RGB") if os.path.exists(os.path.join(out_dir, n + ext)) else None for ext in (".web.png", ".app.png"))
        tall = max(x.height for x in (a, b) if x)
        for y in range(0, tall, seg):
            t = Image.new("RGB", (W * 2 + 6, min(seg, tall - y) + 18), (90, 90, 90))
            ImageDraw.Draw(t).text((4, 3), f"{n}  y={y}   web | app", fill=(255, 255, 255))
            for k, im in enumerate((a, b)):
                if im and y < im.height: t.paste(im.crop((0, y, W, min(im.height, y + seg))), (k * (W + 6), 18))
            tiles.append(t)
    width = sum(t.width for t in tiles) + 14 * (len(tiles) - 1)
    canvas = Image.new("RGB", (width, max(t.height for t in tiles)), (40, 40, 40))
    x = 0
    for t in tiles: canvas.paste(t, (x, 0)); x += t.width + 14
    canvas.save(dest, quality=88)
    print(dest, canvas.size, len(tiles), "段")


def metrics(app_dir):
    """量字高的畫面：左邊藍色那一條是每一格的上下緣，右邊黃底裡深色的點是字。單位是點（圖是兩倍，所以除以 2）"""
    import numpy as np
    kinds = ["原本的高度", "照網頁的行高"]
    for f in sorted(x for x in os.listdir(app_dir) if x.startswith("00-metrics-") and x.endswith(".png")):
        im = Image.open(os.path.join(app_dir, f)).convert("RGB")
        a = np.asarray(im, dtype=np.int16)
        scale = im.width / W
        blue = (a[:, :, 2] > 180) & (a[:, :, 0] < 90) & (a[:, :, 1] < 90)
        col = np.where(blue.sum(axis=0) > 0)[0]
        if not len(col): print(f, "找不到藍色的標記"); continue
        x0, x1 = int(col.min()), int(col.max())
        rows = np.where(blue[:, (x0 + x1) // 2])[0]
        runs, start = [], None
        for y in range(im.height + 1):
            on = y < im.height and blue[y, (x0 + x1) // 2]
            if on and start is None: start = y
            if not on and start is not None: runs.append((start, y)); start = None
        print(f"{f}：{len(runs)} 格（每一組依序是 {('、'.join(kinds))}）")
        left = x1 + round(6 * scale) + 2
        for i, (t, b) in enumerate(runs):
            box = a[t:b, left:left + round(300 * scale)]
            dark = (box.sum(axis=2) < 200).any(axis=1)
            ink = np.where(dark)[0]
            where = f"字從 {ink.min() / scale:5.1f} 到 {(ink.max() + 1) / scale:5.1f}" if len(ink) else "沒有字"
            gaps = ""
            if len(ink):                              # 行與行之間空了幾段：有幾行、每一行的字從哪裡開始
                tops = [int(ink[0])] + [int(y) for p, y in zip(ink[:-1], ink[1:]) if y - p > 1]
                if len(tops) > 1: gaps = "；各行的字頂 " + " ".join(f"{y / scale:.1f}" for y in tops)
            yellow = (a[t:b, left:, 0] > 200) & (a[t:b, left:, 1] > 200) & (a[t:b, left:, 2] < 120)          # 黃底多寬（第 4 頁用寬度比全形標點的間距）
            cols = np.where(yellow.any(axis=0))[0]
            wide = f"　寬 {(cols.max() + 1 - cols.min()) / scale:6.1f}" if len(cols) else ""
            if f.startswith("00-metrics-4"): print(f"  {i // 3 + 1}-{['原本', 'chws', 'halt'][i % 3]:<5} 高 {(b - t) / scale:6.1f}{wide}")
            elif f.startswith("00-metrics-5") and i >= 10: print(f"  等寬字-{['App 用的字體', '系統的等寬字'][(i - 10) % 2]:<8} 高 {(b - t) / scale:6.1f}{wide}")
            else: print(f"  {i // 2 + 1}-{kinds[i % 2]:<8} 高 {(b - t) / scale:6.1f}　{where}{gaps}")


if __name__ == "__main__":
    cmd, args = (sys.argv[1] if len(sys.argv) > 1 else ""), sys.argv[2:]
    if cmd == "stitch" and len(args) >= 2: print("接好", len(stitch_all(args[0], args[1], args[2:])), "步")
    elif cmd == "pages" and len(args) >= 3: pages(args[0], args[1], args[2], args[3:])
    elif cmd == "sheet" and len(args) >= 4: sheet(args[0], args[1], int(args[2]), args[3:])
    elif cmd == "metrics" and len(args) == 1: metrics(args[0])
    else: sys.exit(__doc__)
