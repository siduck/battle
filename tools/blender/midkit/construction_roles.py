import numpy as np

KIT = "construction"
PANES = {10}
CONCRETE = {"tower", "tower2", "core", "precast", "pipes", "blocks", "vault"}
CONTAINER = {"box_red", "box_blue", "box_green"}
CLOTH = {"bag", "sandbags", "wrap"}
WOOD = {"timber", "pallet", "spool"}
STEEL = {"frame", "framebay", "rebar", "rebarmat", "tplate", "skip", "drums", "starter"}
PLASTIC = {"barrier", "cone", "pedbar", "ibc", "sign"}
PLY = {"hoarding", "formwork"}
SOIL = {"spoil"}
FRESH = {"crane", "silo", "barrier", "cone", "pedbar", "sign", "lights", "genset", "mixer", "lamp", "ibc"}
SKIP = {"puddle", "tracks", "gravel"}
PROPS = sorted(CONCRETE | CONTAINER | CLOTH | WOOD | STEEL | PLASTIC | PLY | SOIL | FRESH | {"cabins", "fence", "pilewall", "scaffold", "scafstack"})


def hsv(rgb):
    hi = max(rgb)
    lo = min(rgb)
    sat = (hi - lo) / max(hi, 1e-4)

    return hi, lo, sat


def warm(rgb):
    r, g, b = rgb

    return r > b * 1.25 and r >= g


def yellow(rgb):
    r, g, b = rgb

    return r > b * 1.8 and g > b * 1.4 and g > r * 0.62


def classify(name, rgb, normal, centre):
    hi, lo, sat = hsv(rgb)
    up = normal[1] > 0.7

    if hi < 0.09:
        return 0

    if name in ("cabins", "crane") and rgb[2] > rgb[0] * 1.15 and hi < 0.3 and abs(normal[1]) < 0.3:
        return 10

    if name in CONTAINER:
        return 19 if sat > 0.15 or hi > 0.3 else 3

    if name in CLOTH:
        return 23

    if name in SOIL:
        return 18

    if name in WOOD:
        return 4 if warm(rgb) and not yellow(rgb) else 15

    if name in PLY:
        if warm(rgb) and hi < 0.75:
            return 26

        return 15

    if name in PLASTIC:
        return 15

    if name == "cabins":
        if sat < 0.18 and hi > 0.25:
            return 27

        return 15

    if name == "pilewall":
        return 19 if sat < 0.3 else 27

    if name in ("scaffold",):
        return 17 if yellow(rgb) or warm(rgb) else 15

    if name in CONCRETE:
        if sat < 0.25:
            return 5

        if yellow(rgb):
            return 15

        if warm(rgb):
            return 26 if hi > 0.3 else 27

        return 15

    if name in STEEL:
        if yellow(rgb) or sat > 0.55:
            return 15

        return 27 if warm(rgb) else 3

    if name in FRESH:
        return 15

    return 15


def lum(c):
    return c @ np.array([0.3, 0.59, 0.11])


def toward(c, amount):
    y = lum(c)[:, None]

    return y + (c - y) * amount


def recolour(name, c, layer, normal):
    if name in FRESH and layer == 15:
        return toward(c, 0.88)

    if layer in (5, 26, 18):
        return toward(c, 0.72) * np.array([1.03, 1.0, 0.95])

    if layer == 4:
        return toward(c, 0.7)

    if layer in (27, 3):
        return toward(c, 0.75)

    if layer == 19:
        return toward(c, 0.72)

    if layer == 23:
        return toward(c, 0.78)

    return toward(c, 0.85)
