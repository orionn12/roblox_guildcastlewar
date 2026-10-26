"""部品の JSON を真上から描く（配置の確認用）。python topdown.py parts.json out.png [range]"""
import json, sys
from PIL import Image, ImageDraw
parts = json.load(open(sys.argv[1], encoding="utf-8"))
R = float(sys.argv[3]) if len(sys.argv) > 3 else 180
W = 1000
S = W / (2 * R)
img = Image.new("RGB", (W, W), (40, 40, 40))
d = ImageDraw.Draw(img, "RGBA")
def mul(cf, v):
    x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22 = cf
    return (x + r00*v[0] + r01*v[1] + r02*v[2], y + r10*v[0] + r11*v[1] + r12*v[2], z + r20*v[0] + r21*v[1] + r22*v[2])
items = []
for p in parts:
    sx, sy, sz = [v/2 for v in p["s"]]
    if p["sh"] == "Cylinder":
        # 円柱は X 軸が長さ。上から見ると円か長方形
        pass
    top = max(mul(p["cf"], (cx, cy, cz))[1] for cx in (-sx, sx) for cy in (-sy, sy) for cz in (-sz, sz))
    items.append((top, p))
items.sort(key=lambda t: t[0])
for top, p in items:
    sx, sy, sz = [v/2 for v in p["s"]]
    col = tuple(int(c*255) for c in p["c"])
    if p["sh"] in ("Ball",) :
        cx, _, cz = p["cf"][0], 0, p["cf"][2]
        r = sx
        d.ellipse([(W/2+(cx-r)*S, W/2+(cz-r)*S), (W/2+(cx+r)*S, W/2+(cz+r)*S)], fill=col)
        continue
    if p["sh"] == "Cylinder":
        # 縦向き（X 軸が上下）なら円
        ax = (p["cf"][3], p["cf"][6], p["cf"][9])
        if abs(ax[1]) > 0.9:
            cx, cz, r = p["cf"][0], p["cf"][2], sy
            d.ellipse([(W/2+(cx-r)*S, W/2+(cz-r)*S), (W/2+(cx+r)*S, W/2+(cz+r)*S)], fill=col)
            continue
    pts = []
    for cx, cz in ((-sx, -sz), (sx, -sz), (sx, sz), (-sx, sz)):
        q = mul(p["cf"], (cx, 0, cz))
        pts.append((W/2 + q[0]*S, W/2 + q[2]*S))
    d.polygon(pts, fill=col, outline=(0, 0, 0, 60))
# グリッド
for g in range(-int(R), int(R)+1, 50):
    d.line([(W/2+g*S, 0), (W/2+g*S, W)], fill=(255, 255, 255, 40))
    d.line([(0, W/2+g*S), (W, W/2+g*S)], fill=(255, 255, 255, 40))
    d.text((W/2+g*S+2, 2), str(g), fill=(255, 255, 0))
    d.text((2, W/2+g*S+2), str(g), fill=(255, 255, 0))
img.save(sys.argv[2])
print("saved")
