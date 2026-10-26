"""build/castle_<seed>.json を真上から見た PNG にする（確認用）。
使い方: python scripts/render_topdown.py castle_42（build/castle_42.json → build/castle_42.png）
"""
import json
import math
import sys

from PIL import Image, ImageDraw

name = sys.argv[1] if len(sys.argv) > 1 else "castle_42"
parts = json.load(open(f"build/{name}.json", encoding="utf-8"))
SKIP = {"Ground", "FlagCloth"}
parts = [p for p in parts if p["name"] not in SKIP]
def half(p):
    return max(p["sx"], p["sz"]) / 2 if abs(math.sin(p["yaw"] * 2)) > 0.01 else None


min_x = min(p["x"] - (half(p) or p["sx"] / 2) for p in parts)
max_x = max(p["x"] + (half(p) or p["sx"] / 2) for p in parts)
min_z = min(p["z"] - (half(p) or p["sz"] / 2) for p in parts)
max_z = max(p["z"] + (half(p) or p["sz"] / 2) for p in parts)
scale = 3
W = int((max_x - min_x) * scale) + 20
H = int((max_z - min_z) * scale) + 20
img = Image.new("RGB", (W, H), (30, 30, 36))
draw = ImageDraw.Draw(img)


def to_px(x, z):
    return (10 + (x - min_x) * scale, 10 + (z - min_z) * scale)


# 低いものから描く（床 → 壁・柱）
for p in sorted(parts, key=lambda p: p["y"] + p["sy"] / 2):
    hx, hz = p["sx"] / 2, p["sz"] / 2
    c, s = math.cos(p["yaw"]), math.sin(p["yaw"])
    corners = []
    for dx, dz in ((-hx, -hz), (hx, -hz), (hx, hz), (-hx, hz)):
        rx = dx * c + dz * s
        rz = -dx * s + dz * c
        corners.append(to_px(p["x"] + rx, p["z"] + rz))
    color = (p["r"], p["g"], p["b"])
    if p["name"] == "Keepheart":
        color = (120, 220, 255)
    draw.polygon(corners, fill=color, outline=(0, 0, 0) if p["name"] not in ("StartFloor",) and not p["name"].startswith("Floor") else None)
img.save(f"build/{name}.png")
print(f"build/{name}.png", img.size)
