import math
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent / "near"))
sys.path.insert(0, str(HERE.parent / "scan"))
sys.path.insert(0, "/home/siduck/.cache/battle/pylib")

import numpy as np
from PIL import Image, ImageDraw, ImageFont

import build

T = build.Track()
W, H = 1280, 600
X0, X1, Z0, Z1 = -760.0, 860.0, -470.0, 470.0
scale = min(W / (X1 - X0), H / (Z1 - Z0))
cell = 4.0
xs = np.arange(X0, X1, cell)
zs = np.arange(Z0, Z1, cell)
gx, gz = np.meshgrid(xs, zs)
y = T.height(gx, gz)
dy, dx = np.gradient(y, cell)
shade = np.clip(0.62 + (-dx * 0.55 + -dy * 0.35) * 0.6, 0.25, 1.1)
base = np.array([96, 140, 70], float)
high = np.clip((y - 40) / 180, 0, 1)[..., None]
rock = np.array([150, 150, 148], float)
col = (base * (1 - high) + rock * high) * shade[..., None]
img = Image.fromarray(np.clip(col, 0, 255).astype(np.uint8)).resize((int((X1 - X0) * scale), int((Z1 - Z0) * scale)), Image.BILINEAR)
canvas = Image.new("RGB", (W, H), (40, 44, 52))
ox = (W - img.width) // 2
oz = (H - img.height) // 2
canvas.paste(img, (ox, oz))
d = ImageDraw.Draw(canvas, "RGBA")


def P(x, z):
    return (ox + (x - X0) * scale, oz + (z - Z0) * scale)


k = T.kind
pts = T.pts
for i in range(T.n):
    j = (i + 1) % T.n
    c = (236, 236, 236, 255) if k[i] == 0 else (255, 196, 64, 255)
    d.line([P(*pts[i]), P(*pts[j])], fill=c, width=max(int(18 * scale * 1.6), 4))

try:
    font = ImageFont.truetype("/usr/share/fonts/TTF/DejaVuSans-Bold.ttf", 15)
    small = ImageFont.truetype("/usr/share/fonts/TTF/DejaVuSans.ttf", 13)
except Exception:
    font = small = ImageFont.load_default()

fil = build.path.fillets(build.CORNERS)
for n, f in enumerate(fil):
    mid = f["a"] + (f["b"] - f["a"]) / 2
    cx = (f["a"] + f["b"]) / 2
    outward = (cx - T.pts.mean(0))
    outward = outward / np.linalg.norm(outward)
    p = P(*(cx + outward * 60))
    d.text(p, f"R {f['radius']:.0f} m", fill=(255, 255, 255, 255), font=font, anchor="mm", stroke_width=2, stroke_fill=(0, 0, 0, 255))

s = P(*pts[0])
d.rectangle([s[0] - 6, s[1] - 14, s[0] + 6, s[1] + 14], fill=(255, 255, 255, 255), outline=(0, 0, 0, 255))
d.text((s[0], s[1] + 28), "Start / finish", fill=(255, 255, 255, 255), font=font, anchor="mm", stroke_width=2, stroke_fill=(0, 0, 0, 255))
for dist, label in ((880, "jump"), (990, "barrels"), (1230, "barrels")):
    p = P(*pts[int(dist / T.spacing)])
    d.ellipse([p[0] - 5, p[1] - 5, p[0] + 5, p[1] + 5], fill=(255, 80, 60, 255), outline=(0, 0, 0, 255))

d.text((16, 14), f"Sunline Speedway   lap {T.length:.0f} m   min radius 150 m   road 18 m   straights white, curves amber", fill=(255, 255, 255, 255), font=font, stroke_width=2, stroke_fill=(0, 0, 0, 255))
canvas.save(sys.argv[1])
print("saved", sys.argv[1])
