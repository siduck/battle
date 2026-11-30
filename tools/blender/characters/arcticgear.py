import math

from mathutils import Matrix, Vector
from mathutils.noise import noise as pnoise

import realgear as g
import realkit as rk
import swatgear as sg

SIDES = sg.SIDES

NAME = "arcticops"
BODY = {"arm": 1.17, "leg": 1.08, "torso": (1.09, 1.12), "cargo": True, "quilt": 0.009, "quilt_pitch": 0.066, "quilt_zone": (0.9, 1.46)}
FACES = 2400
ROLE = "parka"
TINY = ("thenar", "knuckle", "gtab", "matstrap", "buckle", "cstrap", "legstrap", "kneestrap", "pocketflap", "bungee", "antenna", "knob", "hubcap", "chin", "tab", "drag", "shroud", "cupring", "rail", "light", "radio_body", "goggle_clip", "handle")
LOD2_DROP = TINY + ("magp", "admin", "radio", "side", "bpouch", "legpouch", "platform", "fpock", "kneesoft", "thumb", "finger", "hood", "goggle_frame", "hub", "cup", "mat")



def wobble(ob, amp, scale):
    for v in ob.data.vertices:
        v.co += v.normal * amp * pnoise(v.co * scale)

    return ob


def quilt(ob, amp, pitch, axis=2):
    for v in ob.data.vertices:
        t = v.co[axis]
        v.co += v.normal * amp * (abs(math.sin(math.pi * t / pitch)) ** 0.6 - 0.5)

    return ob


def ring(z, rx, ry, cy, n, p=2.0, x0=0.0):
    return [(x0 + x, cy + y, z) for x, y in rk.superellipse(rx, ry, n, p, math.pi / 2)]


def tube(name, pts, radii, n):
    rings = []

    for i, p in enumerate(pts):
        a = pts[max(i - 1, 0)]
        b = pts[min(i + 1, len(pts) - 1)]
        x, y, _ = rk.frame(b - a)
        rings.append([tuple(p + (x * math.cos(2 * math.pi * k / n) + y * math.sin(2 * math.pi * k / n)) * radii[i]) for k in range(n)])

    return rk.loft(name, rings)


def band(name, pts, h, t):
    verts, faces = [], []
    n = len(pts)

    for i, p in enumerate(pts):
        d = pts[min(i + 1, n - 1)] - pts[max(i - 1, 0)]
        out = Vector((d.y, -d.x, 0)).normalized()

        if out.dot(Vector((p.x, p.y - 0.008, 0))) < 0:
            out = -out

        for k, (o, z) in enumerate(((0, -h / 2), (t, -h / 2), (t, h / 2), (0, h / 2))):
            verts.append(tuple(p + out * o + Vector((0, 0, z))))

    for i in range(n - 1):
        for k in range(4):
            a, b = i * 4 + k, i * 4 + (k + 1) % 4
            faces.append((a, b, b + 4, a + 4))

    faces.append((3, 2, 1, 0))
    faces.append(((n - 1) * 4, (n - 1) * 4 + 1, (n - 1) * 4 + 2, (n - 1) * 4 + 3))
    ob = rk.obj(name, verts, faces)
    rk.fix_normals(ob)

    return ob


def goggles(hi):
    sfx = "_hi" if hi else ""
    E = g.Ellip(Vector((0, 0.008, 1.683)), 0.087, 0.107, 0.32)
    out = []
    fr = g.panel("goggle_frame" + sfx, E, -80, 80, -0.037, 0.03, 24 if hi else 8, 4 if hi else 2, 0.011, gap=0.006, bulge=0.002)
    g.bevel(fr, 0.003, 2 if hi else 1, 30)
    out.append(g.role(fr, "rubber"))
    ln = g.panel("goggle_lens" + sfx, E, -73, 73, -0.03, 0.023, 24 if hi else 8, 4 if hi else 2, 0.006, gap=0.0125, bulge=0.004)
    g.bevel(ln, 0.0025, 2 if hi else 1, 30)
    out.append(g.role(ln, "lens"))
    pts = [E.M(80, -0.003, 0.01)]

    for k in range(13 if hi else 7):
        a = math.radians(90 + 180 * k / ((13 if hi else 7) - 1))
        pts.append(Vector((0.149 * math.sin(a), 0.01 - 0.162 * math.cos(a), 1.68)))

    pts.append(E.M(-80, -0.003, 0.01))
    out.append(g.role(band("goggle_strap" + sfx, pts, 0.032, 0.004), "webbing"))

    for side, sx in SIDES:
        c = E.M(sx * 80, -0.001, 0.012)
        d = Vector((sx, 0.25, 0)).normalized()
        out.append(g.role(g.cyl("goggle_clip" + side + sfx, c, c + d * 0.012, 0.016, 12 if hi else 6, 0.014), "rubber"))

    return out


def collar(hi):
    sfx = "_hi" if hi else ""
    n = 36 if hi else 16
    prof = [(1.448, 0.118, 0.112, 0.022), (1.49, 0.112, 0.106, 0.022), (1.516, 0.106, 0.1, 0.022), (1.528, 0.1, 0.094, 0.022), (1.527, 0.09, 0.085, 0.022), (1.49, 0.088, 0.083, 0.022)]
    ob = rk.loft("pcollar" + sfx, [ring(z, rx, ry, cy, n) for z, rx, ry, cy in prof])

    if hi:
        g.subsurf(ob, 1)

    out = [g.role(ob, "parka")]
    pts = []

    for k in range(9 if hi else 6):
        a = math.radians(108 + 144 * k / ((9 if hi else 6) - 1))
        pts.append(Vector((0.118 * math.sin(a), 0.03 - 0.112 * math.cos(a), 1.488 + 0.006 * math.cos(a))))

    radii = [0.022 + 0.014 * math.sin(math.pi * k / (len(pts) - 1)) for k in range(len(pts))]
    hood = tube("hood" + sfx, pts, radii, 14 if hi else 7)

    if hi:
        g.subsurf(hood, 1)
        wobble(hood, 0.004, 30.0)

    out.append(g.role(hood, "parka"))

    return out


def skirt(hi):
    sfx = "_hi" if hi else ""
    n = 40 if hi else 18
    prof = [(0.995, 0.192, 0.142), (0.93, 0.203, 0.15), (0.875, 0.21, 0.156), (0.866, 0.209, 0.155), (0.862, 0.198, 0.146), (0.92, 0.19, 0.139)]
    ob = rk.loft("skirt" + sfx, [ring(z, rx, ry, 0.016, n, 2.3) for z, rx, ry in prof])

    if hi:
        g.subsurf(ob, 2)
        quilt(ob, 0.008, 0.066)
        wobble(ob, 0.003, 18.0)

    return [g.role(ob, "parka")]


def helmet(hi):
    bits = [o for o in sg.helmet_bits(hi) if not o.name.startswith("chin")]
    shell = sg.helmet_shell(hi)

    return [shell] + bits + [sg.chin_strap(hi)]


def carrier(hi, fit):
    import bpy

    out = []
    cover = ("plate_", "cummer", "strap")

    for o in sg.carrier(hi, fit):
        if o.name.startswith(("hydro", "molle_hydro", "velcro_back")):
            bpy.data.objects.remove(o)
            continue

        if o.name.startswith(cover):
            g.role(o, "platecover")

        out.append(o)

    return out


def pack(hi, fit):
    F, Bk = sg.plate_surfaces(fit)
    yc = Bk.ys + 0.032 + 0.062
    zc = 1.235
    segs = 3 if hi else 1
    sfx = "_hi" if hi else ""
    out = []
    main = rk.rbox("apack" + sfx, (0.27, 0.124, 0.31), (0, yc, zc), 0.04 if hi else 0.035, segs)

    if hi:
        g.subsurf(main, 1)
        wobble(main, 0.004, 9.0)

    out.append(g.role(main, "pack"))
    out.append(g.role(rk.rbox("fpock" + sfx, (0.2, 0.045, 0.15), (0, yc + 0.072, zc - 0.05), 0.02, segs), "pack"))
    out.append(g.role(rk.rbox("fflap" + sfx, (0.205, 0.05, 0.03), (0, yc + 0.072, zc + 0.022), 0.01, segs), "pack"))

    for k, z in enumerate((zc - 0.085, zc + 0.085)):
        out.append(g.role(rk.rbox(f"cstrap{k}" + sfx, (0.282, 0.134, 0.02), (0, yc, z), 0.006, 1), "strap"))

    hz = zc + 0.155
    out.append(g.role(g.strap("handle" + sfx, [Vector((-0.04, yc, hz - 0.004)), Vector((-0.03, yc, hz + 0.022)), Vector((0.03, yc, hz + 0.022)), Vector((0.04, yc, hz - 0.004))], 0.022, 0.005, up=(0, 1, 0)), "strap"))
    mz = zc - 0.155 - 0.042
    mat = g.cyl("mat" + sfx, (-0.17, yc + 0.012, mz), (0.17, yc + 0.012, mz), 0.044, 20 if hi else 10)

    if hi:
        g.bevel(mat, 0.008, 3, 30)

    out.append(g.role(mat, "mat"))

    for k, x in enumerate((-0.09, 0.09)):
        out.append(g.role(g.cyl(f"matstrap{k}" + sfx, (x - 0.011, yc + 0.012, mz), (x + 0.011, yc + 0.012, mz), 0.047, 20 if hi else 10), "strap"))

    if hi:
        for sx in (-1, 1):
            for k in range(4):
                r = 0.04 - 0.01 * k
                c = Vector((sx * 0.1705, yc + 0.012, mz))
                rr = [c + Vector((0, r * math.cos(2 * math.pi * i / 24), r * math.sin(2 * math.pi * i / 24))) for i in range(25)]
                out.append(g.role(g.strap(f"matend{sx}{k}", rr, 0.002, 0.002, up=(1, 0, 0)), "thread"))

    return out


def belt(hi, fit):
    W = g.Wrap(fit, (0, 0.015, 0), (0, 0, 1), (0, -1, 0), (1, 0, 0))
    out = []
    b = g.panel("belt", W, -180, 180, 0.99, 1.034, 48 if hi else 20, 2 if hi else 1, 0.012, closed=True, gap=0.006)
    g.bevel(b, 0.004, 2 if hi else 1, 30)
    out.append(g.role(b, "strap"))
    bm = g.frame(W, 0, 1.012, 0.02)
    out.append(g.role(g.placed_box("buckle", bm, (0.06, 0.012, 0.042), (0, -0.006, 0), 0.004, 2 if hi else 1), "polymer"))

    for side, sx in SIDES:
        out += sg.pouch(hi, "bpouch" + side, W, sx * 58, 0.965, 0.02, 0.085, 0.105, 0.042, flap=True)

    return out


def glove(hi, B, side, sx):
    n = 18 if hi else 10
    cuff = rk.loft("gcuff" + side + ("_hi" if hi else ""), [[(sx * x, 0.067 + a, 1.442 + b) for a, b in rk.superellipse(r, r * 0.92, n)] for x, r in ((0.655, 0.057), (0.69, 0.056), (0.712, 0.05))])

    if hi:
        g.subsurf(cuff, 1)
        quilt(cuff, 0.003, 0.018, 0)

    return sg.glove_relaxed(hi, B, side, sx) + [g.role(cuff, "glove")]


def boot(hi, B, side, sx):
    x0 = sx * 0.089
    out = []

    for o in sg.boot(hi, B, side, sx):
        if o.name.startswith(("lace", "bootcollar")):
            rk.select([o])
            import bpy

            bpy.data.objects.remove(o)
            continue

        for v in o.data.vertices:
            v.co.x = x0 + (v.co.x - x0) * 1.14
            v.co.y = -0.02 + (v.co.y + 0.02) * 1.06
            v.co.z *= 1.06

        out.append(o)

    n = 28 if hi else 12
    ga = rk.loft("gaiter" + side + ("_hi" if hi else ""), [ring(z, rx, ry, 0.026, n, x0=x0) for z, rx, ry in ((0.185, 0.07, 0.086), (0.22, 0.069, 0.08), (0.27, 0.066, 0.073), (0.33, 0.064, 0.07))])

    if hi:
        g.subsurf(ga, 1)
        wobble(ga, 0.003, 40.0)

    out.append(g.role(ga, "gaiter"))
    out.append(g.role(rk.loft("gstrap" + side + ("_hi" if hi else ""), [ring(z, 0.073, 0.089, 0.026, n, x0=x0) for z in (0.178, 0.196)]), "webbing"))

    return out


def knees(hi, B):
    import bpy

    out = []

    for o, bone in sg.pads(hi, B):
        if o.name.startswith("knee"):
            out.append((o, bone))
        else:
            bpy.data.objects.remove(o)

    return out


def hidden(p):
    x, y, z = p
    ax = abs(x)

    if z < 0.3 or ax > 0.68:
        return True

    if 0.997 < z < 1.028 and ax < 0.25:
        return True

    return False


def roles():
    import crewmats as cm
    import realmats as rm

    return {
        "parka": lambda: _camo_mat("parka", "#d4d9dd", "#aab3bb", "#8c96a0", "#a8a69c", 0.16),
        "gaiter": lambda: _camo_mat("gaiter", "#dde1e4", "#b0b8bf", "#8f99a2", "#a19d92", 0.0),
        "helmet": lambda: _camo_mat("helmet", "#cdd3d8", "#a3acb5", "#87919b", "#a19d92", 0.0),
        "platecover": lambda: _camo_mat("platecover", "#c6ccd1", "#9ea7b0", "#838d97", "#a19d92", 0.0),
        "plastic": lambda: cm.nylon("plastic", "#4a5157", "#6c737a", 0.0),
        "patch": lambda: rm.patch("patch", "#8b9399"),
        "knit": lambda: cm.knit("knit", "#2b2f34"),
        "lens": lambda: cm.lens("lens", "#6b3c0c", "#e09a36", "#f4cb80", 1.665, 1.71),
        "rubber": lambda: rm.flat_noise("rubber", "#2a2d31", 0.08, 0.06, 500.0),
        "nylon": lambda: cm.nylon("nylon", "#6f7880", "#959ea5", 0.0),
        "webbing": lambda: cm.webbing("webbing", "#5d656d", "#7f878e"),
        "strap": lambda: cm.nylon("strap", "#59616a", "#7c848c", 0.0),
        "pack": lambda: cm.nylon("pack", "#8a939b", "#aab2b9", 0.0),
        "mat": lambda: cm.cloth("mat", "#4f6070", "#6d7d8b", "#6a6a62", 0.0),
        "glove": lambda: cm.glove("glove", "#525a62", "#3b4147", "#737b83"),
        "leather": lambda: cm.leather("leather", "#5a626a", "#7a838b", "#6c747b"),
        "sole": lambda: cm.sole("sole", "#232528"),
        "hardplastic": lambda: rm.hardplastic("hardplastic", "#6b747c"),
        "polymer": lambda: rm.polymer("polymer", "#33373c"),
        "thread": lambda: rm.flat_noise("thread", "#6c747b", 0.06, 0.12, 900.0),
    }


def _camo_mat(name, *a):
    import realmats as rm

    nb = rm.NB(name)

    return nb.out(_camo_into(nb, *a))


def _camo_into(nb, base_hex, p1_hex, p2_hex, grime_hex, quilt_dark):
    import realmats as rm

    c = rm.shade(nb, rm.col(base_hex), 0.05, 0.035, 380.0, 2.5)
    rs = nb.math("MAXIMUM", nb.wave(110.0, "X", profile="SAW"), nb.wave(110.0, "Z", profile="SAW"))
    c = nb.mul(c, nb.ramp(rs, 1.0, 1.04, 0.93, 1.0))
    warp = nb.noise(7.0, 3.0, 0.6)
    a = nb.math("ADD", nb.noise(2.4, 5.0, 0.62, nb.scale_vec(1.0, 1.0, 0.55)), nb.math("MULTIPLY", warp, 0.08))
    f1 = nb.ramp(a, 0.0, 0.85, 0.585, 0.6)
    c = nb.mix(f1, c, rm.shade(nb, rm.col(p1_hex), 0.08, 0.05, 380.0))
    b = nb.math("ADD", nb.noise(3.6, 5.0, 0.65, nb.scale_vec(1.3, 0.8, 0.7)), nb.math("MULTIPLY", warp, 0.1))
    f2 = nb.ramp(b, 0.0, 0.9, 0.635, 0.65)
    c = nb.mix(f2, c, rm.col(p2_hex))
    c = nb.mul(c, nb.ramp(nb.point, 0.86 - quilt_dark, 1.0, 0.38, 0.5))
    c = rm.edge_wear(nb, c, rm.col("#eef0f1"), 0.35, 0.53, 0.6)
    grime = nb.ramp(nb.noise(5.0, 4.0, 0.6), 0.0, 0.18, 0.45, 0.8)
    c = nb.mix(grime, c, rm.col(grime_hex))

    return rm.dust_low(nb, c, rm.col(grime_hex), 0.05, 0.45, 0.45)


def trim_sleeves(limit=0.685):
    import bmesh
    import bpy

    high = bpy.data.objects["body_high"]
    bm = bmesh.new()
    bm.from_mesh(high.data)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if abs(v.co.x) > limit], context="VERTS")
    bm.to_mesh(high.data)
    bm.free()


def groups(B, tree):
    trim_sleeves()
    out = []
    out.append(("rigid:DEF-head", [sg.head(False, B)], [sg.head(True, B)]))
    out.append(("rigid:DEF-head", helmet(False) + goggles(False), helmet(True) + goggles(True)))
    out.append(("transfer", collar(False), collar(True)))
    out.append(("transfer", skirt(False), skirt(True)))
    out.append(("transfer", carrier(False, tree), carrier(True, tree)))
    out.append(("rigid:DEF-spine.003", pack(False, tree), pack(True, tree)))
    out.append(("transfer", belt(False, tree), belt(True, tree)))

    for side, sx in SIDES:
        out.append((f"glove:{side}", glove(False, B, side, sx) + [sg.mitt_lod2(B, side, sx)], glove(True, B, side, sx)))
        out.append((f"boot:{side}", boot(False, B, side, sx), boot(True, B, side, sx)))

    for (lo, bone), (hi, _) in zip(knees(False, B), knees(True, B)):
        out.append((f"rigid:{bone}", [lo], [hi]))

    return out
