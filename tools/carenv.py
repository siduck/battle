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
    upper = 0.5 + 0.14 * np.clip(y, 0, 1)
    lower = 0.16 + 0.12 * np.exp(el / 12)
    base = np.where(el >= 0, upper, lower)
    base += 0.1 * np.exp(-np.abs(el) / 6)
    img += base[..., None] * np.array([1.0, 1.0, 1.02])

    top = np.exp(-((x / np.maximum(y, 0.05)) ** 2) / 0.35 - ((z / np.maximum(y, 0.05)) ** 2) / 1.0) * (y > 0)
    img += top[..., None] * 2.4

    for centre in (70.0, 250.0):
        d = np.abs((az - centre + 180) % 360 - 180)
        strip = soft(d, 5.0, 2.5) * soft(np.abs(el - 30), 38, 8.0)
        img += strip[..., None] * 2.2

    ring = np.exp(-((el - 32) ** 2) / (2 * 12**2))
    img += ring[..., None] * 0.6

    side = np.exp(-(((az - 150 + 180) % 360 - 180) ** 2) / (2 * 28**2) - ((el - 18) ** 2) / (2 * 16**2))
    img += side[..., None] * 2.2 * np.array([1.0, 0.99, 0.97])

    fill = np.exp(-(((az + 40 + 180) % 360 - 180) ** 2) / (2 * 35**2) - ((el - 25) ** 2) / (2 * 20**2))
    img += fill[..., None] * 0.5 * np.array([0.96, 0.99, 1.04])

    return img


def encode(lin):
    return Image.fromarray((np.sqrt(np.clip(lin / RANGE, 0, 1)) * 255 + 0.5).astype(np.uint8), "RGB")


def chain(lin):
    levels = [encode(lin)]
    cur = lin

    while min(levels[-1].size) > 4:
        h, w = cur.shape[:2]
        cur = cur.reshape(h // 2, 2, w // 2, 2, 3).mean(axis=(1, 3))
        im = Image.fromarray(np.clip(cur / RANGE * 255, 0, 255).astype(np.uint8), "RGB").filter(ImageFilter.GaussianBlur(0.6))
        cur = np.asarray(im, dtype=np.float64) / 255 * RANGE
        levels.append(encode(cur))

    return levels


def irradiance_sh(lin):
    x, y, z, el, _ = directions()
    solid = np.cos(np.radians(el)) * (2 * np.pi / W) * (np.pi / H)
    basis = [np.full_like(x, 0.282095), 0.488603 * y, 0.488603 * z, 0.488603 * x, 1.092548 * x * y, 1.092548 * y * z, 0.315392 * (3 * z * z - 1), 1.092548 * x * z, 0.546274 * (x * x - y * y)]
    norm = [0.282095, 0.488603, 0.488603, 0.488603, 1.092548, 1.092548, 0.315392, 1.092548, 0.546274]
    band = [np.pi] + [2 * np.pi / 3] * 3 + [np.pi / 4] * 5
    out = []

    for b, k, a in zip(basis, norm, band):
        coeff = (lin * (b * solid)[..., None]).sum(axis=(0, 1))
        out.append(coeff * a * k / np.pi)

    return out


def write_sh(coeffs):
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "src", "client", "carstudio.zig")
    values = ", ".join(f"{v:.5f}" for c in coeffs for v in c)

    with open(path, "w") as f:
        f.write(f"pub const sh = [27]f32{{ {values} }};\n")


def main():
    lin = studio()
    write_sh(irradiance_sh(lin))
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
