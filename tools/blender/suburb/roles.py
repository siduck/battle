import numpy as np

KIT = "japan"
STONE = {"rock", "stonefence", "planter"}
DEFAULT = {
    "rock": 24,
    "stonefence": 14,
    "planter": 14,
    "blockwall": 5,
    "pole": 5,
    "crate": 4,
    "firewood": 4,
    "fence": 4,
    "shed": 4,
    "toolshed": 4,
    "ramen": 4,
    "compost": 4,
    "bed": 4,
    "noren": 7,
    "lantern": 7,
    "laundry": 7,
    "awning": 7,
    "shutter": 6,
}
PROPS = ["ac", "crate", "bikerack", "blockwall", "mirror", "awning", "planter", "rock", "guardrail", "meter", "noren", "lantern", "drum", "potted", "ramen", "postbox", "shutter", "board", "stonefence", "bin", "lamp", "cone", "signal", "pole", "vending", "kanji", "bench", "wheelie", "shed", "toolshed", "fence", "laundry", "bed", "greenhouse", "grill", "barrow", "firewood", "compost", "olive"]
LEAF = 26
PLANTS = {"potted", "planter", "bed", "greenhouse", "olive"}
TILE = {0: 1.2, 4: 0.9, 5: 1.6, 6: 2.4, 7: 0.6, 10: 1.1, 14: 1.0, 15: 1.0, 24: 4.0, LEAF: 0.8}
TOPS = np.array([0.48, 0.55, 0.32])
UNDERS = np.array([0.27, 0.40, 0.31])
MIDS = np.array([0.38, 0.50, 0.27])
STONE_BASE = np.array([0.42, 0.39, 0.34])
MOSS = np.array([0.40, 0.43, 0.31])


def rand(n, k=0):
    return float(np.modf(np.sin(n[0] * 12.9898 + n[1] * 78.233 + n[2] * 37.719 + k * 4.1414) * 43758.5453)[0]) % 1.0


def leafy(name, rgb):
    r, g, b = rgb
    hi = max(r, g, b)
    lo = min(r, g, b)
    floor = 0.07 if name in PLANTS else 0.12

    return g > r * 1.03 and g > b * 1.08 and (hi - lo) / max(hi, 1e-4) > floor


def classify(name, rgb, normal, centre):
    base = DEFAULT.get(name, 15)
    r, g, b = rgb
    hi = max(r, g, b)
    lo = min(r, g, b)
    sat = (hi - lo) / max(hi, 1e-4)

    if hi < 0.12:
        return 0

    if leafy(name, rgb):
        return LEAF

    if name in STONE:
        return base

    if b > r * 1.06 and hi > 0.55 and sat < 0.3:
        return 10 if name == "greenhouse" else 0

    if r > b * 1.15 and r >= g and g > r * 0.74 and sat < 0.55 and hi < 0.82:
        return 4 if base != 7 else 7

    if sat > 0.3:
        return 7 if base == 7 else 15

    return base


def recolour(name, rgb, layer, normal):
    if layer == LEAF:
        lum = float(rgb.mean())
        up = 0.5 + 0.5 * float(normal[1])
        hue = np.where(up > 0.5, MIDS + (TOPS - MIDS) * (up - 0.5) * 2, UNDERS + (MIDS - UNDERS) * up * 2)
        hue = hue + (rand(normal) - 0.5) * np.array([0.08, 0.04, 0.03])
        tone = hue * (lum / hue.mean()) * (0.95 + 0.1 * rand(normal, 1)) * (0.9 + 0.16 * up)
        tone = tone * 0.85 + tone.mean() * 0.15

        return np.tile(tone, (3, 1))

    if name == "rock" and layer == 24:
        up = max(float(normal[1]), 0.0)
        tone = STONE_BASE + (MOSS - STONE_BASE) * 0.35 * up * up
        tone = tone * (1.0 + 0.07 * float(normal[1]) - 0.08 * max(-float(normal[1]), 0.0)) * (0.96 + 0.08 * rand(normal, 2))
        lum = rgb.mean(1, keepdims=True) / max(float(rgb.mean()), 1e-4)

        return tone[None, :] * (0.9 + 0.1 * lum)

    return rgb
