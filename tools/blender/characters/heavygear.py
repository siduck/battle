import math

from mathutils import Matrix, Vector

import crewmats as cm
import realgear as g
import realkit as rk
import swatgear as sg

SIDES = sg.SIDES
BODY_ROLE = "heavy_uniform"
FACE_C = Vector((0, 0.004, 1.665))

ROLES = {
    "heavy_uniform": lambda: cm.cloth("heavy_uniform", "#56603d", "#717a56", "#5d5444", 0.45),
    "nylon": lambda: cm.nylon("nylon", "#2c2f2e", "#4f5251", 0.2),
    "pouch": lambda: cm.nylon("pouch", "#7d6b4a", "#9c8a66", 0.25),
    "webbing": lambda: cm.webbing("webbing", "#9a855d", "#b6a27a"),
    "armour": lambda: cm.shell("armour", "#2e3130", "#5b5f5c", "#3d4038"),
    "helmet": lambda: cm.shell("helmet", "#2b2e2d", "#5a5e5b", "#3b3e37"),
    "visor": lambda: cm.lens("visor", "#11161b", "#56636e", "#7f8c97", 1.67, 1.75),
    "knit": lambda: cm.knit("knit", "#1f2120"),
    "plastic": lambda: cm.plastic("plastic", "#3a3d3c", "#5f6261", "#4a4d4c"),
    "hardplastic": lambda: cm.plastic("hardplastic", "#2f3231", "#5b5e5d", "#464948"),
    "polymer": lambda: cm.plastic("polymer", "#232526", "#4a4d50"),
    "rubber": lambda: cm.flat("rubber", "#1b1c1d", 0.08, 0.06, 500.0),
    "glove": lambda: cm.glove("glove", "#282a29", "#7e6f52", "#4c4e4c"),
    "leather": lambda: cm.leather("leather", "#25221f", "#4a443d", "#3f3a33"),
    "velcro": lambda: cm.flat("velcro", "#2a2b2c", 0.1, 0.25, 900.0),
    "patch": lambda: cm.flat("patch", "#6f6a58", 0.08, 0.1, 700.0),
    "metal": lambda: cm.metal("metal", "#4a4c4b", "#8c8e8c"),
    "strap": lambda: cm.webbing("strap", "#2a2c2b", "#4c4e4d"),
}

DARK_STRAPS = ("legstrap", "kneestrap", "armstrap", "hanger", "bungee", "chin")

TINY = ("antenna", "knob", "hubcap", "bungee", "tab", "buckle_bar", "slide_end", "gtab", "drag", "shroud", "rail", "hanger", "legstrap", "kneestrap", "thenar", "knuckle", "bootcollar", "radio_body", "bolt", "vrail", "gren_cap", "tstrap", "lace")
LOD2_DROP = ("mag", "flap", "admin", "radio", "pmag", "dump", "ifak", "legpouch", "holster_hood", "elbow", "kneesoft", "hub", "grip", "platform", "gren", "throat", "armplate", "finger", "thumb", "hydro", "light")


def hidden(p):
    x, y, z = p
    ax = abs(x)

    if z < 0.235 or ax > 0.722:
        return True

    if 0.957 < z < 0.99 and ax < 0.25:
        return True

    if 1.07 < z < 1.245 and ax < 0.21:
        return True

    return 1.245 <= z < 1.41 and ax < 0.12


def sfx(hi):
    return "_hi" if hi else ""


def orient(ob, centre):
    c = Vector(centre)
    score = sum(p.area * p.normal.dot(p.center - c) for p in ob.data.polygons)

    if score < 0:
        for p in ob.data.polygons:
            p.flip()

        ob.data.update()

    return ob


def recolour(obs, old, new):
    for o in obs:
        if o.get("role") == old:
            o["role"] = new

    return obs


def helmet(hi):
    out = [recolour([sg.helmet_shell(hi)], "helmet", "helmet")[0]]

    for o in sg.helmet_bits(hi):
        if o.name.startswith(("cup", "chin")):
            bpy_remove(o)
            continue

        out.append(o)

    E = g.Ellip(FACE_C, 0.1, 0.121, 0.17)

    def mtaper(v):
        return 0.74 + 0.26 * min(1.0, max(0.0, (v + 0.105) / 0.1))

    mand = g.panel("mandible" + sfx(hi), E, -106, 106, -0.108, 0.004, 22 if hi else 9, 8 if hi else 3, 0.018, taper=mtaper, bulge=0.01)
    g.bevel(mand, 0.006 if hi else 0.005, 2 if hi else 1, 30)
    out.append(g.role(mand, "helmet"))
    nape = g.panel("nape" + sfx(hi), E, 107, 253, -0.095, 0.01, 16 if hi else 7, 4 if hi else 2, 0.014, gap=0.006, bulge=0.004)
    g.bevel(nape, 0.004, 2 if hi else 1, 30)
    out.append(g.role(nape, "helmet"))
    vis = g.panel("visor" + sfx(hi), E, -84, 84, -0.004, 0.086, 22 if hi else 8, 8 if hi else 2, 0.006, gap=0.008, bulge=0.004)

    if hi:
        g.bevel(vis, 0.002, 2, 40)

    out.append(g.role(vis, "visor"))
    edge = [E.M(u, 0.002, 0.02) for u in range(-84, 85, 6 if hi else 14)]
    out.append(g.role(g.strap("vrail" + sfx(hi), edge, 0.012, 0.008, up=(0, 0, 1)), "plastic"))

    for side, sx in SIDES:
        side_pts = [E.M(sx * 86, v, 0.016) for v in (0.0, 0.03, 0.06, 0.088)]
        out.append(g.role(g.strap("vrail" + side + sfx(hi), side_pts, 0.014, 0.008, up=(sx, 0, 0)), "plastic"))
        b = E.M(sx * 92, -0.04, 0.026)
        nrm = (E.M(sx * 92, -0.04, 0.05) - b).normalized()
        out.append(g.role(g.cyl("bolt" + side + sfx(hi), b - nrm * 0.004, b + nrm * 0.006, 0.011, 12 if hi else 6), "metal"))

    return out


def bpy_remove(o):
    import bpy

    bpy.data.objects.remove(o)


def carrier(hi, fit):
    F, Bk = sg.plate_surfaces(fit)
    nu, nv = (16, 18) if hi else (6, 7)
    T = 0.046
    out = []
    fp = g.panel("plate_front" + sfx(hi), F, -0.162, 0.162, -0.01, 0.40, nu, nv, T, cut=0.07, bulge=0.008)
    bp = g.panel("plate_back" + sfx(hi), Bk, -0.168, 0.168, -0.01, 0.40, nu, nv, T, cut=0.055, bulge=0.006)

    for p in (fp, bp):
        g.bevel(p, 0.011 if hi else 0.01, 3 if hi else 1, 30)
        out.append(g.role(p, "nylon"))

    torso = g.Wrap(fit, (0, 0.012, 0), (0, 0, 1), (0, -1, 0), (1, 0, 0))

    for side, sx in SIDES:
        u0, u1 = (44, 136) if sx > 0 else (-136, -44)
        cb = g.panel("cummer" + side + sfx(hi), torso, u0, u1, 1.05, 1.27, 12 if hi else 6, 3 if hi else 2, 0.022, gap=0.004)
        g.bevel(cb, 0.005, 2 if hi else 1, 30)
        out.append(g.role(cb, "nylon"))

    for side, sx in SIDES:
        S = g.Wrap(fit, (sx * 0.112, 0.014, 1.30), (1, 0, 0), (0, -1, 0), (0, 0, 1))
        st = g.panel("strap" + side + sfx(hi), S, 20, 156, -0.034, 0.034, 18 if hi else 7, 2 if hi else 1, 0.024, gap=0.004)
        g.bevel(st, 0.005, 2 if hi else 1, 30)
        out.append(g.role(st, "nylon"))

    t = T + 0.004
    pouches = []

    for i, u in enumerate((-0.1, -0.034, 0.034, 0.1)):
        pouches += sg.pouch(hi, f"magp{i}", F, u, 0.088, t, 0.062, 0.13, 0.052, flap=False, mags=True)

    pouches += sg.pouch(hi, "admin", F, 0.0, 0.222, t, 0.23, 0.085, 0.034, flap=True)
    pouches += sg.pouch(hi, "radio", F, 0.105, 0.318, t, 0.062, 0.1, 0.046, flap=False)
    pouches += sg.pouch(hi, "light", F, -0.1, 0.312, t, 0.05, 0.075, 0.038, flap=True)
    radio_top = g.frame(F, 0.105, 0.318, t)
    out.append(g.role(g.placed_box("radio_body" + sfx(hi), radio_top, (0.05, 0.034, 0.05), (0, -0.022, 0.06), 0.006, 2 if hi else 1), "polymer"))
    a0 = radio_top @ Vector((0.012, -0.024, 0.085))
    out.append(g.role(g.cyl("antenna" + sfx(hi), a0, a0 + Vector((0.006, 0.022, 0.11)), 0.0055, 8 if hi else 5, 0.003), "rubber"))
    pouches += sg.pouch(hi, "hydro", Bk, 0.0, 0.18, t, 0.23, 0.28, 0.05, flap=False)
    out += recolour(pouches, "nylon", "pouch")
    hm = g.frame(Bk, 0.0, 0.392, t)
    out.append(g.role(g.strap("drag" + sfx(hi), [hm @ Vector((-0.05, 0, 0)), hm @ Vector((-0.04, -0.02, 0.03)), hm @ Vector((0.04, -0.02, 0.03)), hm @ Vector((0.05, 0, 0))], 0.03, 0.006, up=tuple(hm.col[1][:3])), "webbing"))

    for side, sx in SIDES:
        for k, u in enumerate((80, 104)):
            M = g.frame(torso, sx * u, 1.13, 0.026)
            c0 = M @ Vector((0, -0.032, -0.045))
            c1 = M @ Vector((0, -0.032, 0.04))
            out.append(g.role(g.cyl(f"gren{side}{k}" + sfx(hi), c0, c1, 0.03, 14 if hi else 8), "pouch"))
            out.append(g.role(g.cyl(f"gren_cap{side}{k}" + sfx(hi), c1 - Vector((0, 0, 0.012)), c1 + Vector((0, 0, 0.008)), 0.033, 14 if hi else 8, 0.029), "pouch"))
            out.append(g.role(g.placed_box(f"tstrap{side}{k}" + sfx(hi), M, (0.026, 0.008, 0.06), (0, -0.062, 0.0), 0.002, 1), "webbing"))

    if hi:
        out.append(g.role(g.molle_rows("molle_back_l", Bk, -0.16, -0.125, 0.03, 0.38, t, 9, 0.038, 0.034), "webbing"))
        out.append(g.role(g.molle_rows("molle_back_r", Bk, 0.125, 0.16, 0.03, 0.38, t, 9, 0.038, 0.034), "webbing"))
        out.append(g.role(g.molle_rows("molle_hydro", Bk, -0.1, 0.1, 0.06, 0.3, t + 0.05, 5, 0.038, 0.034), "webbing"))
        out.append(g.role(g.molle_rows("molle_front", F, -0.155, 0.155, 0.015, 0.16, t, 4, 0.038, 0.034), "webbing"))

        for side, sx in SIDES:
            u0, u1 = (50, 130) if sx > 0 else (-130, -50)
            out.append(g.role(g.molle_rows("molle_cb" + side, torso, u0, u1, 1.18, 1.26, 0.026, 2, 9.0, 0.034), "webbing"))

        pm = g.frame(F, 0.0, 0.222, t + 0.036)
        out.append(g.role(g.placed_box("velcro_admin", pm, (0.1, 0.002, 0.05), (0, -0.001, 0.0), 0.001, 1), "velcro"))

    return out


def collar(hi):
    n = 28 if hi else 14
    prof = [(1.43, 0.168, 0.128, 0.03), (1.468, 0.158, 0.12, 0.028), (1.5, 0.138, 0.108, 0.026), (1.522, 0.118, 0.098, 0.024), (1.518, 0.103, 0.088, 0.022), (1.48, 0.1, 0.084, 0.022)]
    rings = [[(x, cy + y, z + 0.006 * max(0.0, y / ry) * (k < 4) - 0.01 * max(0.0, -y / ry) * (k < 4)) for x, y in rk.superellipse(rx, ry, n, 2.4, math.pi / 2)] for k, (z, rx, ry, cy) in enumerate(prof)]
    ob = orient(rk.loft("collar" + sfx(hi), rings, True, True), (0, 0.03, 1.4))

    if hi:
        g.subsurf(ob, 1)

    out = [g.role(ob, "nylon")]
    M = Matrix.Translation((0, -0.128, 1.462)) @ Matrix.Rotation(math.radians(16), 4, "X")
    tg = g.placed_box("throat" + sfx(hi), M, (0.15, 0.024, 0.105), (0, 0, 0), 0.012 if hi else 0.01, 3 if hi else 1)
    out.append(g.role(tg, "nylon"))

    return out


def arm_armour(hi, B, side, sx):
    out = []
    Rs = Matrix((Vector((0, -sx, 0)), Vector((0, 0, -1)), Vector((sx, 0, 0)))).transposed()
    Es = g.Ellip(Vector((sx * 0.205, 0.04, 1.43)), 0.092, 0.09, 0.14, Rs)
    sp = g.panel("pauldron" + side + sfx(hi), Es, -78, 78, -0.012, 0.11, 14 if hi else 4, 8 if hi else 3, 0.017, gap=0.01, bulge=0.006)
    g.bevel(sp, 0.005, 2 if hi else 1, 30)
    out.append((g.role(sp, "helmet"), "transfer"))
    R = Matrix((Vector((0, 0, sx)), Vector((0, -1, 0)), Vector((sx, 0, 0)))).transposed()
    Ea = g.Ellip(Vector((sx * 0.335, 0.067, 1.441)), 0.071, 0.071, 0.5, R)
    ap = g.panel("armplate" + side + sfx(hi), Ea, sx * 90 - 85, sx * 90 + 85, -0.07, 0.055, 14 if hi else 5, 6 if hi else 2, 0.012, gap=0.004, bulge=0.004)
    g.bevel(ap, 0.004, 2 if hi else 1, 30)
    out.append((g.role(ap, "nylon"), f"DEF-upper_arm.{side}"))
    st = g.panel("armstrap" + side + sfx(hi), Ea, -180, 180, -0.05, -0.028, 16 if hi else 8, 1, 0.004, closed=True, gap=0.002)
    out.append((g.role(st, "webbing"), f"DEF-upper_arm.{side}"))

    return out


def leg_armour(hi, fit, B):
    out = []

    for side, sx in SIDES:
        hip, knee = B[f"DEF-thigh.{side}"]
        W = g.Wrap(fit, (hip.x, 0.0, 0), (0, 0, 1), (0, -1, 0), (sx, 0, 0))
        u0, u1 = (-28, 62) if sx > 0 else (-62, 28)
        tp = g.panel("thighplate" + side + sfx(hi), W, u0, u1, 0.64, 0.86, 10 if hi else 4, 8 if hi else 3, 0.014, gap=0.014, bulge=0.007)
        g.bevel(tp, 0.004, 2 if hi else 1, 30)
        out.append((g.role(tp, "nylon"), f"rigid:DEF-thigh.{side}"))

    F, Bk = sg.plate_surfaces(fit)
    G = g.Bent(F.ys - 0.02, 0.79, 0.22, -1, 0.0)

    def gtaper(v):
        return 0.62 + 0.38 * min(1.0, max(0.0, v / 0.16))

    gp = g.panel("groin" + sfx(hi), G, -0.085, 0.085, 0.0, 0.17, 8 if hi else 3, 8 if hi else 3, 0.012, taper=gtaper, bulge=0.006)
    g.bevel(gp, 0.005, 2 if hi else 1, 30)
    out.append((g.role(gp, "nylon"), "seg:DEF-hips,DEF-thigh.L,DEF-thigh.R"))

    return out


def build(B, tree):
    groups = raw_build(B, tree)

    for _, los, his in groups:
        for o in los + his:
            if o.name.startswith(DARK_STRAPS) and o.get("role") == "webbing":
                o["role"] = "strap"

    return groups


def raw_build(B, tree):
    groups = []
    groups.append(("rigid:DEF-head", [sg.head(False, B)], [sg.head(True, B)]))
    groups.append(("rigid:DEF-head", helmet(False), helmet(True)))
    groups.append(("transfer", carrier(False, tree), carrier(True, tree)))
    groups.append(("transfer", collar(False), collar(True)))
    groups.append(("transfer", recolour(sg.belt(False, tree), "nylon", "nylon"), sg.belt(True, tree)))

    for side, sx in SIDES:
        lo, hi = sg.thigh_rig(False, tree, B, side, sx), sg.thigh_rig(True, tree, B, side, sx)

        if sx > 0:
            for o in lo + hi:
                bpy_remove(o)

            lo, hi = [], []

        groups.append((f"rigid:DEF-thigh.{side}", [o for o in lo if not o.name.startswith("hanger")], [o for o in hi if not o.name.startswith("hanger")]))
        groups.append(("transfer", [o for o in lo if o.name.startswith("hanger")], [o for o in hi if o.name.startswith("hanger")]))
        groups.append((f"glove:{side}", sg.glove(False, B, side, sx), sg.glove(True, B, side, sx)))
        groups.append((f"boot:{side}", sg.boot(False, B, side, sx), sg.boot(True, B, side, sx)))

        for (lo_o, bone), (hi_o, _) in zip(arm_armour(False, B, side, sx), arm_armour(True, B, side, sx)):
            groups.append((bone if bone == "transfer" else f"rigid:{bone}", [lo_o], [hi_o]))

    for (lo_o, w), (hi_o, _) in zip(leg_armour(False, tree, B), leg_armour(True, tree, B)):
        groups.append((w, [lo_o], [hi_o]))

    keep = ("kneecap", "kneestrap")

    for (lo_o, bone), (hi_o, _) in zip(sg.pads(False, B, 0.012), sg.pads(True, B, 0.012)):
        if lo_o.name.startswith(keep):
            groups.append((f"rigid:{bone}", [lo_o], [hi_o]))
        else:
            bpy_remove(lo_o)
            bpy_remove(hi_o)

    return groups
