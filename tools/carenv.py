import json
import os
import struct
import sys

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "blender", "carlab"))
sys.path.insert(0, os.environ.get("PYLIB", os.path.expanduser("~/.cache/battle/pylib")))

import studioenv

W, H = 1024, 512
LEVELS = 8
OUT = os.path.join(HERE, "..", "src", "client", "assets", "cars")
PARAMS = os.path.join(HERE, "blender", "carlab", "studio.json")


def directions(w, h, sub=1):
    u = (np.arange(w * sub) + 0.5) / (w * sub)
    v = (np.arange(h * sub) + 0.5) / (h * sub)
    az = (u - 0.5) * 2 * np.pi
    el = (0.5 - v) * np.pi
    az, el = np.meshgrid(az, el)

    return np.cos(el) * np.cos(az), np.sin(el), np.cos(el) * np.sin(az), el


def radiance(params, w, h, sub=1):
    x, y, z, _ = directions(w, h, sub)
    img = studioenv.radiance(params, x, y, z)

    if sub > 1:
        img = img.reshape(h, sub, w, sub, 3).mean(axis=(1, 3))

    return img


def prefilter(params, w, h, rough):
    sw, sh = 256, 128
    src = radiance(params, sw, sh, 2).reshape(-1, 3)
    x, y, z, el = directions(sw, sh)
    sdir = np.stack([x, y, z], -1).reshape(-1, 3)
    solid = (np.cos(el) * (2 * np.pi / sw) * (np.pi / sh)).reshape(-1)
    ox, oy, oz, _ = directions(w, h)
    odir = np.stack([ox, oy, oz], -1).reshape(-1, 3)
    a2 = max(rough * rough, 1e-4) ** 2
    out = np.zeros((len(odir), 3))

    for i in range(0, len(odir), 256):
        c = np.clip(odir[i:i + 256] @ sdir.T, -1.0, 1.0)
        nh2 = (1 + c) / 2
        d = a2 / (np.pi * (nh2 * (a2 - 1) + 1) ** 2)
        wgt = d * np.maximum(c, 0.0) * solid
        out[i:i + 256] = (wgt @ src) / np.maximum(wgt.sum(1, keepdims=True), 1e-12)

    return out.reshape(h, w, 3)


def chain(params):
    levels = []

    for k in range(LEVELS):
        w, h = W >> k, H >> k
        rough = (k / (LEVELS - 1)) ** 2

        if k < 3:
            img = radiance(params, w, h, 4 if k == 0 else 2)
        else:
            img = prefilter(params, w, h, rough)

        levels.append(img)

    return levels


def irradiance_sh(params):
    w, h = 256, 128
    lin = radiance(params, w, h, 2)
    x, y, z, el = directions(w, h)
    solid = np.cos(el) * (2 * np.pi / w) * (np.pi / h)
    basis = [np.full_like(x, 0.282095), 0.488603 * y, 0.488603 * z, 0.488603 * x, 1.092548 * x * y, 1.092548 * y * z, 0.315392 * (3 * z * z - 1), 1.092548 * x * z, 0.546274 * (x * x - y * y)]
    norm = [0.282095, 0.488603, 0.488603, 0.488603, 1.092548, 1.092548, 0.315392, 1.092548, 0.546274]
    band = [np.pi] + [2 * np.pi / 3] * 3 + [np.pi / 4] * 5
    out = []

    for b, k, a in zip(basis, norm, band):
        coeff = (lin * (b * solid)[..., None]).sum(axis=(0, 1))
        out.append(coeff * a * k / np.pi)

    return out


def encode(lin, rng):
    return (np.sqrt(np.clip(lin / rng, 0, 1)) * 255 + 0.5).astype(np.uint8)


def main():
    params = json.load(open(PARAMS))
    levels = chain(params)
    rng = float(max(1.0, np.percentile(levels[0], 99.95) * 1.02))
    coeffs = irradiance_sh(params)
    enc = [encode(l, rng) for l in levels]
    Image.fromarray(enc[0], "RGB").save(os.path.join(OUT, "studio.png"))

    flat = np.concatenate([np.concatenate([e, np.full(e.shape[:2] + (1,), 255, np.uint8)], 2).reshape(-1) for e in enc])
    rows = -(-len(flat) // (W * 4))
    pad = np.zeros(rows * W * 4, np.uint8)
    pad[:len(flat)] = flat
    Image.fromarray(pad.reshape(rows, W, 4), "RGBA").save(os.path.join(OUT, "studio.mip.png"))

    try:
        import etcpak

        out = bytearray(b"DFE2")
        out += struct.pack("<HHBB", W, H, len(enc), 0)

        for e in enc:
            data = etcpak.compress_etc2_rgb(Image.fromarray(e, "RGB").convert("RGBA").tobytes(), e.shape[1], e.shape[0])
            out += struct.pack("<I", len(data)) + data

        open(os.path.join(OUT, "studio.etc"), "wb").write(out)
    except ImportError:
        print("etcpak missing, studio.etc not written")

    values = ", ".join(f"{v:.5f}" for c in coeffs for v in c)

    with open(os.path.join(HERE, "..", "src", "client", "carstudio.zig"), "w") as f:
        f.write(f"pub const sh = [27]f32{{ {values} }};\npub const range: f32 = {rng:.4f};\npub const levels: c_int = {LEVELS};\n")

    print("studio", W, H, len(enc), "range", round(rng, 3))


main()
