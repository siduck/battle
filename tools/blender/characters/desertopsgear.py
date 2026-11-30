from mathutils import Vector

import crewmats as cm
import realgear as g
import realkit as rk
import realmats as rm
import scoutgear as sc
import swatgear as sg

SIDES = sg.SIDES

NAME = "desertops"
BODY = {"arm": 1.13}
FACES = 2200
ROLE = "uniform"
TINY = sg.TINY + ("glassarm", "gogstrap", "veilfold")
LOD2_DROP = sg.LOD2_DROP + TINY + ("gogframe", "glassbar")
KNEE = ("kneesoft", "kneecap", "kneestrap")


def sfx(hi):
    return "_hi" if hi else ""


def face(hi):
    out = [sc.head(hi)]
    veil = sc.shell("veil", hi, 1.566, 1.676, 0.003, 0.008, -0.006, rings=5 if hi else 3, floor=1.585, sag=0.01, dip=0.01, cap=True)

    if hi:
        g.subsurf(veil, 1)
        sc.wobble(veil, 0.0025, 26.0, 1.0)

    out.append(g.role(veil, "wrap"))

    for k, (z, tl) in enumerate(((1.598, -0.022), (1.634, 0.018))):
        f = sc.shell(f"veilfold{k}", hi, z - 0.009, z + 0.009, 0.008 + 0.01 * (1.66 - z) / 0.1, 0.005, tl, rings=3 if hi else 2, floor=1.585, sag=0.01)

        if hi:
            g.subsurf(f, 1)
            sc.wobble(f, 0.0015, 30.0, 7.0 + k)

        out.append(g.role(f, "wrap"))

    return out


def glasses(hi):
    E = g.Ellip(Vector((0, 0.006, 1.69)), 0.083, 0.105, 0.2)
    out = []
    lens = g.panel("glasses" + sfx(hi), E, -78, 78, -0.0125, 0.0115, 22 if hi else 9, 2 if hi else 1, 0.003, gap=0.014, bulge=0.0015)

    if hi:
        g.bevel(lens, 0.0012, 2, 40)

    out.append(g.role(lens, "lens"))
    bar = g.panel("glassbar" + sfx(hi), E, -80, 80, 0.0105, 0.0155, 22 if hi else 9, 1, 0.004, gap=0.013)
    out.append(g.role(bar, "polymer"))

    for side, sx in SIDES:
        u0, u1 = sorted((sx * 78, sx * 112))
        arm = g.panel("glassarm" + side + sfx(hi), E, u0, u1, 0.004, 0.011, 4 if hi else 2, 1, 0.003, gap=0.009)
        out.append(g.role(arm, "polymer"))

    return out


def helmet_goggles(hi):
    E = g.Ellip(sg.HELMET_C, 0.124, 0.142, 0.12, flare=0.22)
    out = []
    st = g.panel("gogstrap" + sfx(hi), E, -180, 180, 0.066, 0.086, 40 if hi else 16, 1, 0.003, closed=True, gap=0.002)
    out.append(g.role(st, "webbing"))
    fr = g.panel("gogframe" + sfx(hi), E, -52, 52, 0.056, 0.098, 18 if hi else 7, 3 if hi else 1, 0.01, gap=0.004, bulge=0.002)

    if hi:
        g.bevel(fr, 0.004, 2, 35)

    out.append(g.role(fr, "rubber"))
    lens = g.panel("goglens" + sfx(hi), E, -46, 46, 0.062, 0.092, 16 if hi else 6, 2 if hi else 1, 0.003, gap=0.0125, bulge=0.002)
    out.append(g.role(lens, "goglens"))

    return out


def knees(hi, B):
    return [(o, bone) for o, bone in sg.pads(hi, B, 0.0) if o.name.startswith(KNEE)]


def keep(p):
    return 0.7 < p.z < 0.96 and abs(p.x) < 0.2


def hidden(p):
    return sg.hidden(p)


def arid(name, base_hex, light_hex, dark_hex, wear_hex):
    nb = rm.NB(name)
    c = cm.cloth_layers(nb, base_hex, wear_hex)
    a = nb.ramp(nb.noise(7.0, 2.0, 0.45, nb.scale_vec(1.0, 1.0, 0.55)), 0.0, 0.7, 0.56, 0.6)
    c = nb.mix(a, c, rm.col(light_hex))
    b = nb.ramp(nb.noise(9.0, 2.0, 0.45, nb.scale_vec(1.3, 0.8, 0.6)), 0.0, 0.6, 0.6, 0.64)
    c = nb.mix(b, c, rm.col(dark_hex))
    x = nb.math("ABSOLUTE", nb.sep()[0])
    z = nb.sep()[2]
    cuff = nb.math("MULTIPLY", nb.ramp(x, 0.0, 1.0, 0.632, 0.642), nb.ramp(x, 1.0, 0.0, 0.7, 0.712))
    seam = nb.math("MULTIPLY", nb.math("MULTIPLY", nb.ramp(x, 0.0, 1.0, 0.196, 0.201), nb.ramp(x, 1.0, 0.0, 0.207, 0.212)), nb.ramp(z, 0.0, 1.0, 1.36, 1.4))
    hem = nb.math("MULTIPLY", nb.ramp(x, 0.0, 1.0, 0.25, 0.26), nb.ramp(z, 0.0, 1.0, 1.2, 1.3))
    hem = nb.math("MULTIPLY", hem, nb.ramp(x, 1.0, 0.0, 0.262, 0.272))
    dark = rm.col(dark_hex)
    c = nb.mix(nb.math("MULTIPLY", cuff, 0.6), c, dark)
    c = nb.mix(nb.math("MULTIPLY", nb.math("MAXIMUM", seam, hem), 0.55), c, dark)
    c = rm.dust_low(nb, c, rm.col("#7a6d55"), 0.06, 0.5, 0.35)

    return nb.out(c)


def shemagh(name, base_hex, wear_hex, stripe_hex):
    nb = rm.NB(name)
    c = cm.cloth_layers(nb, base_hex, wear_hex)
    z = nb.sep()[2]
    band = nb.math("MAXIMUM", nb.math("MULTIPLY", nb.ramp(z, 0.0, 1.0, 1.585, 1.588), nb.ramp(z, 1.0, 0.0, 1.596, 1.599)), nb.math("MULTIPLY", nb.ramp(z, 0.0, 1.0, 1.603, 1.605), nb.ramp(z, 1.0, 0.0, 1.608, 1.61)))
    c = nb.mix(nb.math("MULTIPLY", band, 0.8), c, rm.col(stripe_hex))
    weave = nb.ramp(nb.wave(140.0, "Z", distort=0.3), 0.94, 1.05)

    return nb.out(nb.mul(c, weave))


def roles():
    return {
        "uniform": lambda: arid("uniform", "#93876b", "#a99d80", "#5f5039", "#a3987c"),
        "nylon": lambda: cm.nylon("nylon", "#4e5540", "#6c735b", 0.12),
        "webbing": lambda: cm.webbing("webbing", "#3e4433", "#5c624f"),
        "patch": lambda: rm.patch("patch", "#7e806f"),
        "velcro": lambda: cm.flat("velcro", "#40463a", 0.1, 0.25, 900.0),
        "thread": lambda: cm.flat("thread", "#3a3f31", 0.06, 0.12, 900.0),
        "polymer": lambda: rm.polymer("polymer", "#2c2c2a"),
        "hardplastic": lambda: rm.hardplastic("hardplastic", "#454b3a"),
        "helmet": lambda: rm.helmet("helmet", "#5f5039"),
        "plastic": lambda: cm.nylon("plastic", "#3b3a33", "#5a584e", 0.06),
        "rubber": lambda: cm.flat("rubber", "#232220", 0.08, 0.06, 500.0),
        "metal": lambda: cm.metal("metal", "#4f4d48", "#85827a"),
        "glove": lambda: cm.glove("glove", "#2b2c2e", "#47443f", "#4c4d50"),
        "leather": lambda: cm.leather("leather", "#4b3727", "#6b5039", "#3e2d20"),
        "sole": lambda: cm.sole("sole", "#252220"),
        "lace": lambda: cm.flat("lace", "#3a2d22", 0.1, 0.1, 900.0),
        "wrap": lambda: shemagh("wrap", "#5d5c42", "#76755a", "#3a3326"),
        "lens": lambda: cm.lens("lens", "#101214", "#45505c", "#6f7b88", 1.68, 1.705),
        "goglens": lambda: cm.lens("goglens", "#3a2a1a", "#7a6040", "#a08a6a", 1.765, 1.8),
    }


def loosen(ob, bone, d):
    a, b = bone
    ax = (b - a).normalized()

    for v in ob.data.vertices:
        r = v.co - a
        r = r - ax * r.dot(ax)

        if r.length > 1e-6:
            v.co += r.normalized() * d


def groups(B, tree):
    out = []
    out.append(("rigid:DEF-head", face(False) + glasses(False), face(True) + glasses(True)))
    bits = [[o for o in sg.helmet_bits(hi) if not o.name.startswith("chin")] + [sg.chin_strap(hi)] for hi in (False, True)]
    out.append(("rigid:DEF-head", [sg.helmet_shell(False), *helmet_goggles(False), *bits[0]], [sg.helmet_shell(True), *helmet_goggles(True), *bits[1]]))
    out.append(("transfer", sg.carrier(False, tree), sg.carrier(True, tree)))
    out.append(("transfer", sg.belt(False, tree), sg.belt(True, tree)))

    for side, sx in SIDES:
        lo, hi = sg.thigh_rig(False, tree, B, side, sx), sg.thigh_rig(True, tree, B, side, sx)

        for o in lo + hi:
            if o.name.startswith("legstrap"):
                sg.open_inner(o)
                loosen(o, B[f"DEF-thigh.{side}"], 0.009)

        skin = ("hanger", "legstrap")
        out.append((f"rigid:DEF-thigh.{side}", [o for o in lo if not o.name.startswith(skin)], [o for o in hi if not o.name.startswith(skin)]))
        out.append(("transfer", [o for o in lo if o.name.startswith(skin)], [o for o in hi if o.name.startswith(skin)]))
        out.append((f"glove:{side}", sg.glove_relaxed(False, B, side, sx) + [sg.mitt_lod2(B, side, sx)], sg.glove_relaxed(True, B, side, sx)))
        out.append((f"boot:{side}", sg.boot(False, B, side, sx), sg.boot(True, B, side, sx)))

    for (lo, bone), (hi, _) in zip(knees(False, B), knees(True, B)):
        out.append((f"rigid:{bone}", [lo], [hi]))

    return out
