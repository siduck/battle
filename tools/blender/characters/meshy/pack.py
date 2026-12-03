import io
import os
import struct
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

import swat3_paint as base
import swat_paint as sp

Image.MAX_IMAGE_PIXELS = None
SRC, NORMAL, MODEL, OUT = sys.argv[1:5]
CAVITY = float(os.environ.get("CAVITY", "0.7"))
os.makedirs(OUT, exist_ok=True)


def colour():
    im = Image.open(SRC).convert("RGB").resize((4096, 4096), Image.LANCZOS)
    c = np.asarray(im, np.float32) / 255
    n = np.asarray(Image.open(NORMAL).convert("RGB").resize((4096, 4096), Image.LANCZOS), np.float32) / 255 * 2 - 1
    tilt = np.clip(1 - n[..., 2] / np.maximum(np.linalg.norm(n, axis=2), 1e-6), 0, 1)
    shade = 1 - np.clip(tilt * CAVITY, 0, 0.28)
    c = c * shade[..., None]

    return Image.fromarray((np.clip(c, 0, 1) * 255 + 0.5).astype(np.uint8), "RGB")


def regions(path, size):
    doc, blob = sp.read(path)
    prim = doc["meshes"][0]["primitives"][0]
    uv = sp.accessor(doc, blob, prim["attributes"]["TEXCOORD_0"])
    J = sp.accessor(doc, blob, prim["attributes"]["JOINTS_0"]).astype(np.int64)
    Wt = sp.accessor(doc, blob, prim["attributes"]["WEIGHTS_0"])
    P = sp.accessor(doc, blob, prim["attributes"]["POSITION"])
    tris = sp.accessor(doc, blob, prim["indices"]).reshape(-1, 3)
    joints = [doc["nodes"][j]["name"] for j in doc["skins"][0]["joints"]]
    top = np.array([joints[j] for j in J[np.arange(len(J)), Wt.argmax(1)]])
    kind = np.zeros(len(P), np.int64)
    kind[np.char.startswith(top, "DEF-head")] = 1
    ext = np.array([t.startswith(("DEF-hand", "DEF-f_", "DEF-thumb", "DEF-foot", "DEF-toe")) for t in top])
    ext |= np.char.startswith(top, "DEF-shin") & (P[:, 1] < 0.27)
    kind[ext] = 2
    im = Image.new("L", (size, size), 0)
    pen = ImageDraw.Draw(im)

    for t in tris:
        k = np.bincount(kind[t], minlength=3).argmax()
        pen.polygon([(uv[i, 0] * size, uv[i, 1] * size) for i in t], fill=int(k) + 1)

    return np.asarray(im)


def mask(img, path):
    size = 2048
    reg = regions(os.path.join(OUT, "swat.glb"), size)
    c = np.asarray(img.resize((size, size), Image.BOX), np.float32) / 255
    mx, mn = c.max(2), c.min(2)
    sat = (mx - mn) / np.maximum(mx, 1e-6)
    lum = c @ np.array((0.3, 0.59, 0.11), np.float32)
    blue = (c[..., 2] > c[..., 0] + 0.06) & (sat > 0.3)
    orange = (c[..., 0] > c[..., 2] + 0.15) & (sat > 0.35)
    white = (lum > 0.62) & (sat < 0.18)
    cyan = (c[..., 1] > c[..., 0] + 0.1) & (c[..., 2] > c[..., 0] + 0.1)
    keep = orange | white | cyan | (reg == 2) | (reg == 0)
    R = blue & ((reg == 1) | (reg == 3)) & ~(orange | white | cyan)
    G = ~blue & (reg == 1) & ~keep
    B = (reg == 3) & ~blue & ~orange & ~white
    layers = [Image.fromarray((m * 255).astype(np.uint8)).resize((512, 512), Image.BOX) for m in (R, G, B)]
    out = Image.merge("RGB", layers)
    out.save(path + ".png", optimize=True)
    sp.etc(out, path + ".etc", 512)
    L = np.asarray(img.convert("RGB").resize((512, 512), Image.BOX), np.float32) @ np.array((0.3, 0.59, 0.11), np.float32)
    means = []

    for m in layers:
        w = np.asarray(m, np.float32) / 255
        means.append(float((L * w).sum() / w.sum() / 255) if w.sum() > 0 else 0.5)

    print("MASK cover", [round(float((np.asarray(m) > 127).mean()), 3) for m in layers])

    return means


def main():
    img = colour()
    img.save(os.path.join(OUT, "swat_base.png"))
    buf = io.BytesIO()
    img.save(buf, "JPEG", quality=int(os.environ.get("JQ", "95")), optimize=True, subsampling=0)
    data = buf.getvalue()
    sp.replace_image(os.path.join(MODEL, "swat.glb"), os.path.join(OUT, "swat.glb"), data)

    for suffix in (".lod1.glb", ".lod2.glb"):
        base.strip_image(os.path.join(MODEL, "swat" + suffix), os.path.join(OUT, "swat" + suffix))

    decoded = Image.open(io.BytesIO(data))
    sp.etc(decoded, os.path.join(OUT, "swat.m1.etc"), 2048)
    means = mask(decoded, os.path.join(OUT, "swat.mask"))
    open(os.path.join(OUT, "swat.parts"), "wb").write(struct.pack("<3f", *means))
    print("BODY jpeg", len(data), "means", [round(m, 4) for m in means])


main()
