import os
import struct
import sys

import numpy as np
from PIL import Image, ImageFilter

sys.path.insert(0, os.environ.get("PYLIB", os.path.expanduser("~/.cache/battle/pylib")))

import etcpak

W, H = 1024, 512
RANGE = 6.0
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "src", "client", "assets", "cars")


def directions():
    u = (np.arange(W) + 0.5) / W
    v = (np.arange(H) + 0.5) / H
    az = (u - 0.5) * 2 * np.pi
    el = (0.5 - v) * np.pi
    az, el = np.meshgrid(az, el)

    return np.cos(el) * np.cos(az), np.sin(el), np.cos(el) * np.sin(az), np.degrees(el), np.degrees(az)


def soft(x, edge, width):
    return np.clip((edge - x) / width + 0.5, 0, 1)


def studio():
    x, y, z, el, az = directions()
    img = np.zeros((H, W, 3))
    room = 0.035 + 0.05 * np.exp(-np.abs(el) / 12)
    img += room[..., None] * np.array([1.0, 1.0, 1.03])

    floor = el < 0
    img[floor] = (0.05 * np.exp(el[floor] / 25))[..., None] * np.array([1.0, 0.98, 0.95])

    horizon = soft(np.abs(el - 1.2), 1.2, 0.3) * 1.6
    img += horizon[..., None] * np.array([1.0, 0.98, 0.94])

    top = soft(np.abs(x) / np.maximum(y, 1e-3), 0.18, 0.14) * soft(np.abs(z) / np.maximum(y, 1e-3), 0.6, 0.2) * (y > 0)
    img += top[..., None] * 2.6 * np.array([1.0, 1.0, 1.0])

    for centre, tint in ((0.0, (1.0, 0.93, 0.84)), (180.0, (0.84, 0.92, 1.0))):
        d = np.abs((az - centre + 180) % 360 - 180)
        strip = soft(d, 6.0, 1.0) * soft(np.abs(el - 28), 24, 2.0)
        img += strip[..., None] * 4.0 * np.array(tint)

    for centre, elev, size, gain, tint in ((60.0, 32.0, 14.0, 3.0, (1.0, 0.9, 0.78)), (-115.0, 22.0, 18.0, 1.4, (0.78, 0.88, 1.0))):
        d = np.abs((az - centre + 180) % 360 - 180)
        box = soft(d, size, 1.5) * soft(np.abs(el - elev), size * 0.6, 1.5)
        img += box[..., None] * gain * np.array(tint)

    for a, e in ((20, 48), (-40, 62), (135, 40), (-160, 55), (95, 12)):
        d = np.hypot((az - a + 180) % 360 - 180, el - e)
        img += (soft(d, 1.6, 0.6) * 6.0)[..., None]

    return img


def encode(lin):
    return Image.fromarray((np.sqrt(np.clip(lin / RANGE, 0, 1)) * 255 + 0.5).astype(np.uint8), "RGB")


def chain(lin):
    levels = [encode(lin)]
    cur = lin

    while min(levels[-1].size) > 4:
        h, w = cur.shape[:2]
        cur = cur.reshape(h // 2, 2, w // 2, 2, 3).mean(axis=(1, 3))
        im = Image.fromarray(np.clip(cur / RANGE * 255, 0, 255).astype(np.uint8), "RGB").filter(ImageFilter.GaussianBlur(1.2))
        cur = np.asarray(im, dtype=np.float64) / 255 * RANGE
        levels.append(encode(cur))

    return levels


def main():
    lin = studio()
    levels = chain(lin)
    levels[0].save(os.path.join(OUT, "studio.png"))

    out = bytearray(b"DFE2")
    out += struct.pack("<HHBB", W, H, len(levels), 0)

    for level in levels:
        data = etcpak.compress_etc2_rgb(level.convert("RGBA").tobytes(), *level.size)
        out += struct.pack("<I", len(data)) + data

    open(os.path.join(OUT, "studio.etc"), "wb").write(out)

    print("studio", W, H, len(levels))


main()
