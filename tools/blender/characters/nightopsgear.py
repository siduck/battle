import math

from mathutils import Vector

import crewmats as cm
import realgear as g
import realkit as rk
import swatgear as sg
from realmats import NB, col, dust_low

SIDES = sg.SIDES
NAME = "nightops"
BODY = {"arm": 1.13}
FACES = 2200
ROLE = "night_fatigues"
HEAD_E = (Vector((0, 0.006, 1.672)), 0.077, 0.101, 0.13)


def camo(name):
    nb = NB(name)
    c = cm.cloth_layers(nb, "#484b50", "#5f6267")
    dark = nb.ramp(nb.noise(8.0, 2.0, 0.55), 0.0, 1.0, 0.53, 0.57)
    c = nb.mix(dark, c, cm.cloth_layers(nb, "#36383c", "#4b4d51"))
    lite = nb.ramp(nb.noise(12.0, 2.0, 0.5, nb.scale_vec(1.4, 0.8, 1.1)), 0.0, 1.0, 0.6, 0.63)
    c = nb.mix(lite, c, cm.cloth_layers(nb, "#55585c", "#6a6d71"))
    c = dust_low(nb, c, col("#58534a"), 0.06, 0.5, 0.35)

    return nb.out(c)


def roles():
    return dict(ROLES)


ROLES = {
    "night_fatigues": lambda: camo("night_fatigues"),
    "knit": lambda: cm.knit("knit", "#2f3134"),
    "helmet": lambda: cm.shell("helmet", "#202124", "#4a4c50", "#2a2b2e"),
    "nylon": lambda: cm.nylon("nylon", "#1b1c1e", "#38393c", 0.12),
    "webbing": lambda: cm.webbing("webbing", "#4b4e53", "#65686d"),
    "plastic": lambda: cm.nylon("plastic", "#34363a", "#55585c", 0.0),
    "polymer": lambda: cm.plastic("polymer", "#222326", "#424447", "#36383b"),
    "hardplastic": lambda: cm.plastic("hardplastic", "#3d4045", "#5c5f64", "#4a4d52"),
    "patch": lambda: cm.flat("patch", "#3a3c40"),
    "nvg": lambda: cm.plastic("nvg", "#26282b", "#4c4f53", "#3a3c40"),
    "lens": lambda: cm.lens("lens", "#0f1412", "#33483e", "#5a7466", 1.655, 1.69),
    "glasses": lambda: cm.lens("glasses", "#121314", "#3c4248", "#626a72", 1.66, 1.69),
    "glove": lambda: cm.glove("glove", "#1c1d1f", "#3e3d3a", "#46484b"),
    "metal": lambda: cm.metal("metal", "#64676b", "#a3a6aa"),
}

TINY = sg.TINY + ("cable", "lensring", "gstrap", "nvgarm", "battcap")
LOD2_DROP = sg.LOD2_DROP + TINY + ("batt", "tubeo", "nvgplate")


def hidden(p):
    return sg.hidden(p)


def smooth_path(pts, rounds=2):
    pts = [Vector(p) for p in pts]

    for _ in range(rounds):
        out = [pts[0]]

        for a, b in zip(pts, pts[1:]):
            out += [a.lerp(b, 0.25), a.lerp(b, 0.75)]

        out.append(pts[-1])
        pts = out

    return pts


def tube(name, pts, r, sides):
    rings = []

    for i, p in enumerate(pts):
        d = pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]
        x, y, z = rk.frame(d)
        rings.append([tuple(p + x * math.cos(2 * math.pi * k / sides) * r + y * math.sin(2 * math.pi * k / sides) * r) for k in range(sides)])

    return rk.loft(name, rings)


def nvg(hi):
    sfx = "_hi" if hi else ""
    segs = 2 if hi else 1
    E = g.Ellip(sg.HELMET_C, 0.124, 0.142, 0.12, flare=0.22)
    out = []
    pm = g.frame(E, 0, 0.045, 0.0)
    out.append(g.role(g.placed_box("nvgplate" + sfx, pm, (0.062, 0.009, 0.04), (0, -0.004, 0), 0.004, segs), "nvg"))
    out.append(g.role(g.placed_box("nvgarm" + sfx, pm, (0.03, 0.018, 0.034), (0, -0.017, -0.022), 0.005, segs), "nvg"))
    out.append(g.role(rk.rbox("nvgbridge" + sfx, (0.046, 0.028, 0.026), (0, -0.137, 1.705), 0.007, segs), "nvg"))
    out.append(g.role(rk.rbox("nvghouse" + sfx, (0.15, 0.04, 0.04), (0, -0.136, 1.673), 0.01 if hi else 0.009, 3 if hi else 1), "nvg"))
    n = 16 if hi else 8

    for k, x in enumerate((-0.054, -0.019, 0.019, 0.054)):
        outer = abs(x) > 0.03
        sx = 1 if x > 0 else -1
        a = Vector((x, -0.152, 1.672))
        b = a + Vector((sx * 0.008 if outer else 0.0, -0.036 if outer else -0.042, 0))
        nm = ("tubeo" if outer else "tube") + str(k) + sfx
        out.append(g.role(g.cyl(nm, a, b, 0.0165 if outer else 0.0175, n, 0.0155 if outer else 0.0165), "nvg"))
        d = (b - a).normalized()
        out.append(g.role(g.cyl("lens" + str(k) + sfx, b - d * 0.004, b + d * 0.002, 0.0135, n), "lens"))

        if hi:
            out.append(g.role(g.cyl("lensring" + str(k) + sfx, b - d * 0.012, b - d * 0.004, 0.0172 if outer else 0.0182, n), "metal"))

    bm = g.frame(E, 180, 0.03, 0.0)
    out.append(g.role(g.placed_box("batt" + sfx, bm, (0.078, 0.036, 0.052), (0, -0.018, 0), 0.008, segs), "nvg"))
    out.append(g.role(g.placed_box("battcap" + sfx, bm, (0.03, 0.01, 0.03), (0.0, -0.038, 0.0), 0.003, segs), "metal"))
    pts = smooth_path([E.M(u, v, 0.006) for u, v in ((172, 0.058), (150, 0.08), (110, 0.095), (60, 0.085), (22, 0.06))], 1)
    out.append(g.role(tube("cable" + sfx, pts, 0.0035, 6 if hi else 4), "nvg"))

    return out


def glasses(hi):
    sfx = "_hi" if hi else ""
    c, rx, ry, rz = HEAD_E
    H = g.Ellip(c, rx, ry, rz)
    lens = g.panel("glasslens" + sfx, H, -76, 76, -0.015, 0.013, 24 if hi else 8, 3 if hi else 1, 0.004, gap=0.005, bulge=0.002)

    if hi:
        g.bevel(lens, 0.0015, 2, 40)

    strap = g.panel("gstrap" + sfx, H, -180, 180, -0.006, 0.006, 32 if hi else 12, 1, 0.003, closed=True, gap=0.002)

    return [g.role(lens, "glasses"), g.role(strap, "rubber")]


def groups(B, tree):
    groups = []
    groups.append(("rigid:DEF-head", [sg.head(False, B)], [sg.head(True, B)]))
    bits = [[o for o in sg.helmet_bits(hi) if not o.name.startswith(("chin", "shroud"))] + [sg.chin_strap(hi)] for hi in (False, True)]
    groups.append(("rigid:DEF-head", [sg.helmet_shell(False), *bits[0], *nvg(False), *glasses(False)], [sg.helmet_shell(True), *bits[1], *nvg(True), *glasses(True)]))
    groups.append(("transfer", sg.carrier(False, tree), sg.carrier(True, tree)))
    groups.append(("transfer", sg.belt(False, tree), sg.belt(True, tree)))

    for side, sx in SIDES:
        lo, hi = sg.thigh_rig(False, tree, B, side, sx), sg.thigh_rig(True, tree, B, side, sx)

        for o in lo + hi:
            if o.name.startswith("legstrap"):
                sg.open_inner(o)

        skin = ("hanger", "legstrap")
        groups.append((f"rigid:DEF-thigh.{side}", [o for o in lo if not o.name.startswith(skin)], [o for o in hi if not o.name.startswith(skin)]))
        groups.append(("transfer", [o for o in lo if o.name.startswith(skin)], [o for o in hi if o.name.startswith(skin)]))
        groups.append((f"glove:{side}", sg.glove_relaxed(False, B, side, sx) + [sg.mitt_lod2(B, side, sx)], sg.glove_relaxed(True, B, side, sx)))
        groups.append((f"boot:{side}", sg.boot(False, B, side, sx), sg.boot(True, B, side, sx)))

    for (lo, bone), (hi, _) in zip(sg.pads(False, B, 0.0), sg.pads(True, B, 0.0)):
        if lo.name.startswith(("shoulderpad", "elbow")):
            continue

        groups.append((f"rigid:{bone}", [lo], [hi]))

    return groups
