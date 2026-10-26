"""build/ui/<場面>_<端末>.json（scripts/ui_snapshot.luau の出力）を画像にする。

Roblox の UI レイアウトを簡単に真似して描く（Studio が無い環境での見た目の確認用）。
真似しているもの：UDim2 の位置と大きさ、AnchorPoint、UIListLayout、UIGridLayout、UIPadding、
UISizeConstraint、AutomaticSize（おおよそ）、ClipsDescendants、ZIndex（兄弟の間）、文字の折り返し。
真似していないもの：角丸・枠線の細部、TextScaled の正確な大きさ、ScrollingFrame のスクロール。

使い方: python scripts/render_ui.py battle_phone   （build/ui/battle_phone.png ができる）
        python scripts/render_ui.py all            （build/ui/*.json をすべて描く）
"""
import glob
import json
import os
import sys

from PIL import Image, ImageDraw, ImageFont

VIEWPORTS = {"pc": (1280, 720), "phone": (844, 390)}
TOPBAR = 36  # IgnoreGuiInset しない画面は上の帯の下から始まる
FONT_PATH = "C:/Windows/Fonts/meiryo.ttc"
FONT_BOLD = "C:/Windows/Fonts/meiryob.ttc"
_font_cache = {}


def font(size, bold=False):
    key = (int(size), bold)
    if key not in _font_cache:
        path = FONT_BOLD if bold and os.path.exists(FONT_BOLD) else FONT_PATH
        _font_cache[key] = ImageFont.truetype(path, max(6, int(size)))
    return _font_cache[key]


def udim2(u, pw, ph):
    return u[0] * pw + u[1], u[2] * ph + u[3]


def find(node, cls):
    for c in node["children"]:
        if c["class"] == cls:
            return c
    return None


def is_gui(node):
    return "size" in node


def text_lines(text, fnt, width, wrap=True):
    lines = []
    for para in str(text).split("\n"):
        if not wrap or width <= 0:
            lines.append(para)
            continue
        cur = ""
        for ch in para:
            if fnt.getlength(cur + ch) > width and cur:
                lines.append(cur)
                cur = ch
            else:
                cur += ch
        lines.append(cur)
    return lines


def text_size(node, width):
    """文字の大きさの見積もり（AutomaticSize 用）"""
    size = node.get("textSize", 14)
    fnt = font(size)
    lines = text_lines(node.get("text", ""), fnt, width if node.get("auto") in ("Y",) else 10_000, True)
    w = max((fnt.getlength(line) for line in lines), default=0)
    h = len(lines) * size * 1.25
    return w, h


class Box:
    def __init__(self, node, x, y, w, h, clip):
        self.node, self.x, self.y, self.w, self.h, self.clip = node, x, y, w, h, clip


def layout(node, px, py, pw, ph, clip, out, fixed_pos=None):
    """node を親の枠 (px,py,pw,ph) の中に置く。out に描く順で Box を積む。戻り値：(w, h)"""
    if not node.get("visible", True):
        return 0, 0
    w, h = udim2(node["size"], pw, ph)
    limit = find(node, "UISizeConstraint")
    if limit and limit.get("maxSize"):
        w = min(w, limit["maxSize"][0])
        h = min(h, limit["maxSize"][1])
    auto = node.get("auto", "None")
    if "text" in node and auto in ("XY", "X", "Y"):
        maxw = limit["maxSize"][0] if limit and limit.get("maxSize") else pw
        tw, th = text_size(node, w if auto == "Y" else maxw)
        if auto in ("XY", "X"):
            w = max(w, min(tw + 4, maxw))
        if auto in ("XY", "Y"):
            h = max(h, th)
    if fixed_pos is not None:
        x, y = fixed_pos
    else:
        ox, oy = udim2(node["position"], pw, ph)
        x = px + ox - node["anchor"][0] * w
        y = py + oy - node["anchor"][1] * h
    box = Box(node, x, y, w, h, clip)
    out.append(box)
    # 中身
    pad = find(node, "UIPadding")
    t, b, l, r = pad["pad"] if pad else (0, 0, 0, 0)
    cx, cy, cw, ch = x + l, y + t, max(0, w - l - r), max(0, h - t - b)
    child_clip = clip
    if node.get("clips"):
        child_clip = intersect(clip, (x, y, x + w, y + h))
    kids = [c for c in node["children"] if is_gui(c)]
    kids.sort(key=lambda c: c.get("z", 1))
    lst = find(node, "UIListLayout")
    grid = find(node, "UIGridLayout")
    extent_w, extent_h = 0, 0
    if lst:
        kids.sort(key=lambda c: c.get("order", 0))
        gap = lst["padding"][0] * (ch if lst["fill"] == "Vertical" else cw) + lst["padding"][1]
        # まず大きさを求める
        sizes = []
        for c in kids:
            if not c.get("visible", True):
                sizes.append((0, 0))
                continue
            tmp = []
            sizes.append(layout(c, 0, 0, cw, ch, child_clip, tmp, fixed_pos=(0, 0)))
        if lst["fill"] == "Vertical":
            total = sum(s[1] for s in sizes) + gap * max(0, len([s for s in sizes if s != (0, 0)]) - 1)
            yy = cy + (ch - total) / 2 if lst["valign"] == "Center" else cy
            for c, s in zip(kids, sizes):
                if s == (0, 0):
                    continue
                xx = cx + (cw - s[0]) / 2 if lst["halign"] == "Center" else (cx + cw - s[0] if lst["halign"] == "Right" else cx)
                layout(c, cx, cy, cw, ch, child_clip, out, fixed_pos=(xx, yy))
                yy += s[1] + gap
                extent_w = max(extent_w, s[0])
            extent_h = yy - cy - gap
        else:
            total = sum(s[0] for s in sizes) + gap * max(0, len([s for s in sizes if s != (0, 0)]) - 1)
            xx = cx + (cw - total) / 2 if lst["halign"] == "Center" else (cx + cw - total if lst["halign"] == "Right" else cx)
            for c, s in zip(kids, sizes):
                if s == (0, 0):
                    continue
                layout(c, cx, cy, cw, ch, child_clip, out, fixed_pos=(xx, cy))
                xx += s[0] + gap
                extent_h = max(extent_h, s[1])
            extent_w = total
    elif grid:
        cell_w, cell_h = udim2(grid["cellSize"], cw, ch)
        pad_w, pad_h = udim2(grid["cellPadding"], cw, ch)
        per_row = max(1, int((cw + pad_w) // (cell_w + pad_w))) if cell_w > 0 else 1
        kids.sort(key=lambda c: c.get("order", 0))
        visible = [c for c in kids if c.get("visible", True)]
        halign = grid.get("halign", "Left")
        i = 0
        for c in visible:
            row, col = divmod(i, per_row)
            # 行の中のセルの数に合わせて、中央・右寄せ（HorizontalAlignment）
            in_row = min(per_row, len(visible) - row * per_row)
            row_w = in_row * cell_w + max(0, in_row - 1) * pad_w
            start = cx + (cw - row_w) / 2 if halign == "Center" else (cx + cw - row_w if halign == "Right" else cx)
            c2 = dict(c)
            c2["size"] = [0, cell_w, 0, cell_h]
            layout(c2, cx, cy, cw, ch, child_clip, out, fixed_pos=(start + col * (cell_w + pad_w), cy + row * (cell_h + pad_h)))
            i += 1
        rows = (i + per_row - 1) // per_row
        extent_h = rows * cell_h + max(0, rows - 1) * pad_h
        extent_w = cw
    else:
        for c in kids:
            cw2, ch2 = layout(c, cx, cy, cw, ch, child_clip, out)
            extent_h = max(extent_h, ch2)
    # AutomaticSize（中身に合わせて伸ばす）
    if auto in ("Y", "XY") and "text" not in node:
        new_h = max(h, extent_h + t + b)
        if new_h != h:
            box.h = new_h
            h = new_h
    if auto in ("X", "XY") and "text" not in node:
        new_w = max(w, extent_w + l + r)
        if new_w != w:
            box.w = new_w
            w = new_w
    return w, h


def intersect(a, b):
    return (max(a[0], b[0]), max(a[1], b[1]), min(a[2], b[2]), min(a[3], b[3]))


def draw_box(img, box, warnings, vw, vh):
    n = box.node
    x0, y0, x1, y1 = box.x, box.y, box.x + box.w, box.y + box.h
    cx0, cy0, cx1, cy1 = box.clip
    dx0, dy0, dx1, dy1 = max(x0, cx0), max(y0, cy0), min(x1, cx1), min(y1, cy1)
    if dx1 <= dx0 or dy1 <= dy0:
        return
    if n.get("bgt", 0) < 1:
        alpha = int(255 * (1 - n["bgt"]))
        layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
        d = ImageDraw.Draw(layer)
        corner = find(n, "UICorner")
        radius = min(corner["radius"], box.w / 2, box.h / 2) if corner else 0
        d.rounded_rectangle([x0, y0, x1, y1], radius=max(0, radius), fill=tuple(n["bg"]) + (alpha,))
        stroke = find(n, "UIStroke")
        if stroke:
            d.rounded_rectangle([x0, y0, x1, y1], radius=max(0, radius), outline=tuple(stroke["color"]) + (255,), width=max(1, int(stroke["thickness"])))
        mask = Image.new("L", img.size, 0)
        ImageDraw.Draw(mask).rectangle([dx0, dy0, dx1, dy1], fill=255)
        img.paste(Image.alpha_composite(img, layer), (0, 0), mask)
    if n.get("text"):
        size = n.get("textSize", 14)
        if n.get("textScaled"):
            size = min(n.get("maxTextSize") or 100, box.h * 0.55)
        bold = n["class"] == "TextButton"
        fnt = font(size, bold)
        lines = text_lines(n["text"], fnt, box.w - 2)
        lh = size * 1.25
        total = lh * len(lines)
        if n.get("yalign") == "Top":
            ty = y0
        else:
            ty = y0 + (box.h - total) / 2
        layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
        d = ImageDraw.Draw(layer)
        for i, line in enumerate(lines):
            lw = fnt.getlength(line)
            if n.get("xalign") == "Left":
                tx = x0 + 1
            elif n.get("xalign") == "Right":
                tx = x1 - lw - 1
            else:
                tx = x0 + (box.w - lw) / 2
            d.text((tx + 1, ty + i * lh + 1), line, font=fnt, fill=(0, 0, 0, 160))
            d.text((tx, ty + i * lh), line, font=fnt, fill=tuple(n["textColor"]) + (255,))
        mask = Image.new("L", img.size, 0)
        ImageDraw.Draw(mask).rectangle([dx0, dy0, dx1, dy1], fill=255)
        img.paste(Image.alpha_composite(img, layer), (0, 0), mask)
        if total > box.h + 6 and not n.get("textScaled") and n.get("auto", "None") == "None":
            warnings.append(f"文字があふれている: 「{n['text'][:20]}」")
    # 画面の外にはみ出していないか（ボタンだけ）
    if n["class"] == "TextButton" and (x0 < -1 or y0 < TOPBAR - 1 or x1 > vw + 1 or y1 > vh + 1) and box.clip == (0, 0, vw, vh):
        warnings.append(f"ボタンが画面の外: 「{n.get('text', '')[:12]}」")


def render(name):
    data = json.load(open(f"build/ui/{name}.json", encoding="utf-8"))
    device = "phone" if "_phone" in name else "pc"  # 例：lobby_board_phone_en
    vw, vh = VIEWPORTS.get(device, VIEWPORTS["pc"])
    img = Image.new("RGBA", (vw, vh), (58, 74, 60, 255))
    d = ImageDraw.Draw(img)
    # 背景：3D の画面の代わり
    for gx in range(0, vw, 40):
        d.line([gx, 0, gx, vh], fill=(66, 84, 68, 255))
    for gy in range(0, vh, 40):
        d.line([0, gy, vw, gy], fill=(66, 84, 68, 255))
    d.rectangle([0, 0, vw, TOPBAR], fill=(20, 20, 24, 255))
    d.text((10, 8), "Roblox の上部の帯", font=font(12), fill=(150, 150, 150, 255))
    if device == "phone":
        # 既定の移動スティック（左下）
        d.ellipse([40, vh - 160, 160, vh - 40], outline=(230, 230, 230, 255), width=3)
        d.text((62, vh - 108), "移動スティック", font=font(11), fill=(230, 230, 230, 255))
    screens = sorted([g for g in data if g.get("enabled", True)], key=lambda g: g.get("displayOrder", 0))
    boxes = []
    warnings = []
    full = (0, TOPBAR, vw, vh)
    for g in screens:
        for c in sorted([c for c in g["children"] if is_gui(c)], key=lambda c: c.get("z", 1)):
            layout(c, 0, TOPBAR, vw, vh - TOPBAR, full, boxes)
    for box in boxes:
        draw_box(img, box, warnings, vw, vh)
    out = f"build/ui/{name}.png"
    img.convert("RGB").save(out)
    print(out, f"部品 {len(boxes)}", "／".join(sorted(set(warnings))) or "問題なし")


if __name__ == "__main__":
    arg = sys.argv[1] if len(sys.argv) > 1 else "all"
    names = [os.path.splitext(os.path.basename(p))[0] for p in glob.glob("build/ui/*.json")] if arg == "all" else [arg]
    for n in sorted(names):
        render(n)
