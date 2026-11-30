import math

from mathutils import Matrix, Vector
from mathutils.noise import noise as pnoise

import crewmats as cm
import realgear as g
import realkit as rk
import realmats as rm
import swatgear as sg
from realmats import NB, col, dust_low, edge_wear, shade

SIDES = sg.SIDES
NAME = "jungleops"
BODY = sg.BODY
FACES = sg.FACES
ROLE = "tiger"
HELMET_C = sg.HELMET_C
TINY = sg.TINY + ("scrim", "net", "gstrap", "phandle", "pzip")
LOD2_DROP = sg.LOD2_DROP + ("scrim", "net", "gstrap", "phandle", "pzip", "ppock", "pstrap", "wrapknot")


def camo(nb, base, light, dark, brown, stretch=6.0, scale=7.0):
    v = nb.scale_vec(1.0, 1.0, stretch)
    a = nb.noise(scale, 4.0, 0.6, v)
    b = nb.noise(scale * 1.3, 4.0, 0.6, nb.scale_vec(1.0, 1.0, stretch * 0.8, nb.scale_vec(1.0, 1.0, 1.0)))
    c = nb.mix(nb.ramp(a, 0.0, 1.0, 0.52, 0.56), base, light)
    c = nb.mix(nb.ramp(b, 0.0, 1.0, 0.58, 0.62), c, brown)
    d = nb.noise(scale * 0.9, 5.0, 0.65, nb.scale_vec(1.3, 1.3, stretch * 1.2))

    return nb.mix(nb.ramp(d, 0.0, 1.0, 0.4, 0.37), c, dark)


def tiger(name="tiger"):
    nb = NB(name)
    c = camo(nb, col("#817e59"), col("#4f5d36"), col("#1d1f17"), col("#5a4530"))
    c = nb.mul(c, nb.ramp(nb.noise(3.5, 4.0, 0.55), 0.88, 1.12, 0.3, 0.7))
    rs = nb.math("MAXIMUM", nb.wave(95.0, "X", profile="SAW"), nb.wave(95.0, "Z", profile="SAW"))
    c = nb.mul(c, nb.ramp(rs, 1.0, 1.08, 0.93, 1.0))
    c = edge_wear(nb, c, col("#a39d7a"), 0.45, 0.5, 0.58)
    c = nb.mul(c, nb.ramp(nb.point, 0.8, 1.0, 0.38, 0.5))
    c = dust_low(nb, c, col("#5f5442"), 0.06, 0.5, 0.45)

    return nb.out(c)


def cover():
    nb = NB("cover")
    c = camo(nb, col("#817e59"), col("#4f5d36"), col("#1d1f17"), col("#5a4530"), 4.0, 12.0)
    c = nb.mul(c, nb.ramp(nb.noise(300.0, 2.0, 0.6), 0.92, 1.08, 0.3, 0.7))
    c = edge_wear(nb, c, col("#a39d7a"), 0.6, 0.5, 0.58)

    return nb.out(c)


def scrim():
    nb = NB("scrim")
    c = nb.mix(nb.ramp(nb.noise(40.0, 3.0), 0.0, 1.0, 0.45, 0.55), col("#6e6a48"), col("#3f4a2c"))

    return nb.out(nb.mul(c, nb.ramp(nb.wave(300.0, "Z", distort=2.0), 0.8, 1.1)))


def roles():
    return {
        "tiger": tiger,
        "cover": cover,
        "scrim": scrim,
        "net": lambda: rm.flat_noise("net", "#3d4530", 0.1, 0.12, 700.0),
        "knit": lambda: rm.knit("knit", "#1d2418"),
        "wrap": lambda: cm.cloth("wrap", "#28311f", "#3d4831", "#5f5442", 0.0),
        "lens": lambda: cm.lens("lens", "#121417", "#3c4650", "#59646e", 1.66, 1.7),
        "gstrap": lambda: rm.webbing("gstrap", "#1b1c1d", "#353637"),
        "nylon": lambda: rm.nylon("nylon", "#2b3122", "#4a5240"),
        "webbing": lambda: rm.webbing("webbing", "#262b1d", "#454c38"),
        "pack": lambda: rm.nylon("pack", "#30352a", "#4e5442"),
        "patch": lambda: rm.patch("patch", "#5c6148"),
        "polymer": lambda: rm.polymer("polymer", "#232421"),
        "hardplastic": lambda: rm.hardplastic("hardplastic", "#76654a"),
        "plastic": lambda: rm.nylon("plastic", "#2d3125", "#4f5444"),
        "rubber": lambda: rm.flat_noise("rubber", "#1d1e1c", 0.08, 0.06, 500.0),
        "padsoft": lambda: rm.nylon("padsoft", "#5f5039", "#7d6c50"),
        "glove": lambda: rm.glove("glove", "#1e1f1d", "#3c3a35"),
        "leather": lambda: rm.leather("leather", "#4a3323"),
        "canvas": lambda: cm.cloth("canvas", "#4f5536", "#6b7050", "#5f5442", 0.5),
    }


def hidden(p):
    return sg.hidden(p)


def wobble(ob, amp, scale):
    for v in ob.data.vertices:
        v.co += v.normal * amp * pnoise(v.co * scale)

    return ob


def head_ring(z, rx, ry, cy, n, slant=True):
    ring = []

    for x, y in rk.superellipse(rx, ry, n, 2.0, math.pi / 2):
        yy = cy + y
        ring.append((x, yy, z + (0.33 * max(0.0, yy + 0.02) if slant else 0.0)))

    return ring


def face_wrap(hi):
    n = 28 if hi else 14
    sfx = "_hi" if hi else ""
    prof = [(1.561, 0.054, 0.062, -0.03), (1.578, 0.068, 0.084, -0.016), (1.6, 0.077, 0.097, -0.006), (1.624, 0.081, 0.103, -0.001), (1.648, 0.082, 0.105, 0.002)]
    rings = [head_ring(z, rx, ry, cy, n, k < 3) for k, (z, rx, ry, cy) in enumerate(prof)]
    ob = rk.loft("wrap" + sfx, rings, True, True)

    if hi:
        g.subsurf(ob, 2)
        wobble(ob, 0.0035, 45.0)

    out = [g.role(ob, "wrap")]
    out.append(g.role(rk.ellipsoid("wrapknot" + sfx, (0.0, 0.108, 1.622), 0.026, 0.018, 0.02, 14 if hi else 8, 8 if hi else 5), "wrap"))

    return out


def glasses(hi):
    sfx = "_hi" if hi else ""
    E = g.Ellip(Vector((0, 0.006, 1.68)), 0.082, 0.106, 0.06)
    lens = g.panel("glens" + sfx, E, -80, 80, -0.016, 0.015, 18 if hi else 8, 2 if hi else 1, 0.006, gap=0.003, taper=lambda v: 1.0)

    if hi:
        g.bevel(lens, 0.0015, 2, 40)

    band = g.panel("gstrap" + sfx, E, 78, 282, -0.008, 0.008, 16 if hi else 6, 1, 0.003, gap=0.003)

    return [g.role(lens, "lens"), g.role(band, "gstrap")]


def scrim_bits(hi):
    E = g.Ellip(HELMET_C, 0.124, 0.142, 0.12, flare=0.22)
    sfx = "_hi" if hi else ""
    out = []
    spots = ((150, 0.01, 0.07), (178, 0.0, 0.085), (-152, 0.012, 0.065), (128, 0.02, 0.05), (-126, 0.022, 0.055))

    for k, (u, v, L) in enumerate(spots):
        top = E.M(u, v, 0.004)
        outw = (top - HELMET_C)
        outw.z = 0
        outw.normalize()
        pts = [top, top + outw * 0.006 + Vector((0, 0, -L * 0.35)), top + outw * 0.009 + Vector((0.004 * math.sin(k * 2.1), 0, -L * 0.7)), top + outw * 0.01 + Vector((0, 0, -L))]
        out.append(g.role(g.strap(f"scrim{k}" + sfx, pts, 0.016, 0.003, up=tuple(outw)), "scrim"))

    for k, (u, v) in enumerate(((20, 0.1), (-25, 0.095), (90, 0.09), (-80, 0.098), (160, 0.1))):
        p = E.M(u, v, 0.003)
        q = E.M(u + 35, v - 0.012, 0.003)
        out.append(g.role(g.strap(f"scrimtop{k}" + sfx, [p, p.lerp(q, 0.5) + (p - HELMET_C).normalized() * 0.006, q], 0.022, 0.003), "scrim"))

    if hi:
        for a in range(-160, 181, 20):
            pts = [E.M(a, v, 0.0025) for v in [0.02 + 0.01 * i for i in range(10)]]
            out.append(g.role(g.strap(f"net_u{a}" + sfx, pts, 0.0016, 0.0012), "net"))

        for v in (0.03, 0.05, 0.07, 0.09):
            pts = [E.M(u, v, 0.0025) for u in range(-180, 181, 10)]
            out.append(g.role(g.strap(f"net_v{v}" + sfx, pts, 0.0016, 0.0012), "net"))

    return out


def assault_pack(hi, fit):
    F, Bk = sg.plate_surfaces(fit)
    y0 = Bk.ys + 0.036
    segs = 3 if hi else 1
    sfx = "_hi" if hi else ""
    out = []
    main = rk.rbox("pack" + sfx, (0.27, 0.11, 0.33), (0, y0 + 0.055, 1.235), 0.035 if hi else 0.03, segs)

    if hi:
        g.subsurf(main, 1)
        wobble(main, 0.003, 10.0)

    out.append(g.role(main, "pack"))
    out.append(g.role(rk.rbox("ppock" + sfx, (0.2, 0.04, 0.17), (0, y0 + 0.118, 1.19), 0.016, segs), "pack"))

    for side, sx in SIDES:
        for k, z in enumerate((1.14, 1.3)):
            out.append(g.role(rk.rbox(f"pstrap{side}{k}" + sfx, (0.026, 0.118, 0.022), (sx * 0.125, y0 + 0.058, z), 0.004, 1), "webbing"))

        out.append(g.role(g.strap("pzip" + side + sfx, [Vector((sx * 0.12, y0 + 0.1, 1.07)), Vector((sx * 0.12, y0 + 0.112, 1.25)), Vector((sx * 0.06, y0 + 0.1, 1.4))], 0.006, 0.003), "polymer"))

    hm = Vector((0, y0 + 0.05, 1.405))
    out.append(g.role(g.strap("phandle" + sfx, [hm + Vector((-0.04, 0, -0.004)), hm + Vector((-0.03, 0, 0.018)), hm + Vector((0.03, 0, 0.018)), hm + Vector((0.04, 0, -0.004))], 0.026, 0.005, up=(0, 1, 0)), "webbing"))

    if hi:
        pm = Matrix.Translation((0, y0 + 0.11, 1.255))
        out.append(g.role(g.placed_box("pvelcro_hi", pm @ Matrix.Rotation(math.pi, 4, "Z"), (0.12, 0.002, 0.05), (0, -0.001, 0), 0.001, 1), "velcro"))
        out.append(g.role(g.molle_rows("molle_pack_hi", g.Bent(y0 + 0.11 + 0.002, 1.08, 0.5, 1, 0.0), -0.1, 0.1, 0.0, 0.06, 0.0, 2, 0.038, 0.034), "webbing"))

    return out


def carrier(hi, fit):
    return [o for o in sg.carrier(hi, fit) if not o.name.startswith(("hydro", "molle_hydro", "velcro_back", "drag"))]


def boot(hi, B, side, sx):
    out = sg.boot(hi, B, side, sx)

    for o in out:
        if o.name.startswith("shaft"):
            g.role(o, "canvas")

    return out


def groups(B, tree):
    out = []
    out.append(("rigid:DEF-head", [sg.head(False, B)], [sg.head(True, B)]))
    bits = [[o for o in sg.helmet_bits(hi) if not o.name.startswith("chin")] + [sg.chin_strap(hi)] for hi in (False, True)]

    for o in bits[0] + bits[1]:
        if o.name.startswith(("rail", "hub", "shroud")):
            g.role(o, "plastic")

    shell = [sg.helmet_shell(False), sg.helmet_shell(True)]

    for o in shell:
        g.role(o, "cover")

    out.append(("rigid:DEF-head", [shell[0], *bits[0], *face_wrap(False), *glasses(False), *scrim_bits(False)], [shell[1], *bits[1], *face_wrap(True), *glasses(True), *scrim_bits(True)]))
    out.append(("transfer", carrier(False, tree), carrier(True, tree)))
    out.append(("transfer", assault_pack(False, tree), assault_pack(True, tree)))
    out.append(("transfer", sg.belt(False, tree), sg.belt(True, tree)))

    for side, sx in SIDES:
        out.append((f"glove:{side}", sg.glove_relaxed(False, B, side, sx) + [sg.mitt_lod2(B, side, sx)], sg.glove_relaxed(True, B, side, sx)))
        out.append((f"boot:{side}", boot(False, B, side, sx), boot(True, B, side, sx)))

    grow = (BODY["arm"] - 1) * 0.06

    for (lo, bone), (hi, _) in zip(sg.pads(False, B, grow), sg.pads(True, B, grow)):
        if lo.name.startswith("knee"):
            if lo.name.startswith("kneesoft"):
                g.role(lo, "padsoft")
                g.role(hi, "padsoft")

            out.append((f"rigid:{bone}", [lo], [hi]))

    return out
