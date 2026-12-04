import json
import math
import os
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.kdtree import KDTree

here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, here)

import look

args = sys.argv[sys.argv.index("--") + 1 :]
work, out = args[0], args[1]
os.makedirs(out, exist_ok=True)
bpy.ops.wm.open_mainfile(filepath=os.path.join(work, "bake.blend"))
scene = bpy.context.scene
info = json.load(open(os.path.join(work, "info.json")))
T = json.load(open(os.environ.get("TUNE", os.path.join(here, "centeroadtune.json"))))
LUMA = np.array([0.2126, 0.7152, 0.0722], np.float32)
lin = look.lin
smooth = look.smooth


def gl(v):
    return np.stack([v[..., 0], v[..., 2], -v[..., 1]], -1)


def unit(v):
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-6)


def load(label):
    d = dict(np.load(os.path.join(work, f"{label}.npz")))
    d = {k: v.astype(np.float32) for k, v in d.items()}
    meta = json.load(open(os.path.join(work, f"{label}.json")))

    if "ids_hi" in d:
        hi_id = np.rint(d["ids_hi"] * 255).astype(np.int32)
        hit = (hi_id > 0) & (hi_id == np.rint(d["ids"] * 255).astype(np.int32))

        for key in ("ids", "base", "gloss", "glow"):
            src = d[key + "_hi"]
            d[key] = np.where(hit if src.ndim == 2 else hit[..., None], src, d[key])

        print("HIGHIDS", label, round(float(hit.mean()), 3), flush=True)

    index = np.rint(d["ids"] * 255).astype(np.int32) - 1
    mask = index >= 0
    index = np.clip(index, 0, len(meta["cats"]) - 1)
    cat = np.array(meta["cats"])[index]
    cat[~mask] = "NONE"

    return d, meta, index, mask, cat


def nearest(points, query, sel):
    tree = KDTree(len(points))

    for i, p in enumerate(points):
        tree.insert(p, i)

    tree.balance()
    dist = np.full(query.shape[:2], 9.0, np.float32)
    vec = np.zeros(query.shape, np.float32)
    ys, xs = np.nonzero(sel)

    for y, x in zip(ys.tolist(), xs.tolist()):
        p = query[y, x]
        co, i, dd = tree.find(p)
        dist[y, x] = dd
        vec[y, x] = (p[0] - co[0], p[1] - co[1], p[2] - co[2])

    return dist, vec


def boundary_points(ob, cats, step=0.003):
    me = ob.data
    bm = bmesh.new()
    bm.from_mesh(me)
    keep = {i for i, m in enumerate(me.materials) if m["cat"] in cats}
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.material_index not in keep], context="FACES")
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=2e-4)
    pts = []

    for e in bm.edges:
        if e.is_boundary:
            a, b = e.verts[0].co, e.verts[1].co
            n = max(1, int((a - b).length / step))
            pts += [tuple(a + (b - a) * (k / n)) for k in range(n + 1)]

    bm.free()

    return np.array(pts, np.float32)


def pick_normal(d, cat, mask, cats):
    n = unit(d["nrm"] * 2 - 1)
    h = d["nrm_high"] * 2 - 1
    hl = np.linalg.norm(h, axis=-1)
    h = unit(h)
    w = smooth(T["high_agree"], T["high_full"], np.sum(n * h, -1)) * (hl > 0.5) * np.isin(cat, cats) * mask

    return unit(n + (h - n) * w[..., None])


def save_png(px, path):
    size = px.shape[0]
    img = bpy.data.images.new(os.path.basename(path), size, size, alpha=False)
    img.colorspace_settings.name = "Non-Color"
    full = np.ones((size, size, 4), np.float32)
    full[..., :3] = np.clip(px[..., :3], 0, 1)
    img.pixels.foreach_set(full.ravel())
    img.update()
    img.filepath_raw = path
    img.file_format = "PNG"
    img.save()
    bpy.data.images.remove(img)


def down(a, k):
    s = a.shape[0] // k

    return a.reshape(s, k, s, k, *a.shape[2:]).mean((1, 3))


def write_maps(label, col, rough, metal, occ, n):
    size = col.shape[0]
    k = 2
    nn = unit(down(n, k)) * 0.5 + 0.5
    save_png(nn, os.path.join(out, f"{label}.nrm.png"))
    save_png(np.stack([down(rough, k), down(metal, k), np.clip(down(occ, k), 0, 1)], -1), os.path.join(out, f"{label}.mat.png"))
    img = bpy.data.images.new(f"{label}_tex", size, size, alpha=False)
    px = np.ones((size, size, 4), np.float32)
    px[..., :3] = look.srgb(np.clip(col, 0, 1))
    img.pixels.foreach_set(px.ravel())
    img.file_format = "JPEG"
    img.pack()

    return img


def soften(col, cat, mask, pos, reach=0.008, radius=2):
    h, w = cat.shape
    r = radius
    pad = lambda a, v: np.pad(a, [(r, r), (r, r)] + [(0, 0)] * (a.ndim - 2), constant_values=v)
    cp, kp, mp, pp = pad(col, 0), pad(cat, "NONE"), pad(mask, False), pad(pos, 1e3)
    edge = np.zeros((h, w), bool)
    total = np.zeros_like(col)
    count = np.zeros((h, w), np.float32)

    for dy in range(-r, r + 1):
        for dx in range(-r, r + 1):
            c = cp[r + dy : r + dy + h, r + dx : r + dx + w]
            k = kp[r + dy : r + dy + h, r + dx : r + dx + w]
            m = mp[r + dy : r + dy + h, r + dx : r + dx + w]
            q = pp[r + dy : r + dy + h, r + dx : r + dx + w]
            ok = m & mask & (np.linalg.norm(q - pos, axis=-1) < reach)
            near = max(abs(dx), abs(dy)) <= 1
            edge |= ok & (k != cat) & near
            weight = np.exp(-(dx * dx + dy * dy) / (r * r)) * ok
            total += c * weight[..., None]
            count += weight

    blur = total / np.maximum(count, 1e-6)[..., None]
    grow = edge.copy()

    for dy in range(-r, r + 1):
        for dx in range(-r, r + 1):
            grow |= np.pad(edge, r)[r + dy : r + dy + h, r + dx : r + dx + w] & mask

    fade = np.where(edge, 1.0, np.where(grow, 0.5, 0.0))
    print("SOFTEN", int(edge.sum()), int(grow.sum()), flush=True)

    return col + (blur - col) * fade[..., None]


def weave(p, face, tow, amount):
    ax = np.argmax(np.abs(face), -1)
    a = np.where(ax == 0, p[..., 1], p[..., 0])
    b = np.where(ax == 2, p[..., 1], p[..., 2])
    u = a / tow
    v = b / tow
    cell = np.where(np.mod(np.floor(u) + np.floor(v * 0.5 + u * 0.5), 2) < 1, 1.0, -1.0)
    lay = np.sin((u + v) * np.pi) * 0.5 * cell

    return lay * amount, lay


def clearcoat(col, p, face, lo, hi, seed, strength):
    height = float(hi[2] - lo[2])
    up = np.clip(face[..., 2], -1, 1)
    sky = smooth(lo[2] + height * 0.15, lo[2] + height * 0.95, p[..., 2]) * 0.6 + np.clip(up, 0, 1) * 0.4
    broad = look.fbm(p, 2.2, 3, seed) - 0.5
    flake = look.vnoise(p * 900.0, seed + 7) - 0.5
    sparkle = np.clip((look.vnoise(p * 1400.0, seed + 13) - 0.86) * 9, 0, 1)
    k = 1 + strength * (0.55 * (sky - 0.5) + 0.35 * broad + 0.25 * flake + 0.6 * sparkle)

    return col * k[..., None], flake


def texel_size(pos, sel):
    dx = np.linalg.norm(pos[:, 1:] - pos[:, :-1], axis=-1)
    ok = sel[:, 1:] & sel[:, :-1] & (dx < 0.02)

    return float(np.median(dx[ok])) if ok.any() else 0.0


def paint_body():
    d, meta, index, mask, cat = load("body")
    p = d["pos"]
    face = d["face"]
    lo, hi = np.array(meta["lo"]), np.array(meta["hi"])
    col = d["base"].copy()
    occ = np.clip(d["ao"], 0, 1)
    gloss = d["gloss"]
    rough = np.clip(gloss[..., 0], 0, 1)
    metal = np.clip(gloss[..., 1], 0, 1)
    glow = np.clip(d["glow"], 0, 1)
    of = lambda *ks: np.isin(cat, ks)
    fine = look.fbm(p, 60.0, 2, 23) - 0.5
    mid = look.fbm(p, 6.0, 3, 41) - 0.5
    broad = look.fbm(p, 1.2, 3, 11) - 0.5
    paint = of("PAINT")
    print("TEXEL paint mm", round(texel_size(p, paint) * 1000, 2), flush=True)
    n = pick_normal(d, cat, mask, ["PAINT", "BLACK", "GLOSSBLACK", "CARBON", "CHROME", "WINDOW", "LAMP", "MESH", "PIPE", "SRC", "CALIPER", "UNDER"])

    g = np.load(os.path.join(work, "gaps.npz"))
    near = paint | of("BLACK", "CARBON", "ACCENT")
    gd, gv = nearest(g["pts"], p, near)
    tx = texel_size(p, paint)
    gw = max(T["gap_half"], tx * T["gap_texels"])
    print("GAPWIDTH mm", round(gw * 1000, 2), flush=True)
    core = 1 - smooth(gw * 0.4, gw * 1.7, gd)
    lip = (1 - smooth(gw, gw + T["gap_lip"], gd)) * smooth(gw * 0.5, gw * 1.1, gd)
    fn = unit(gl(face))
    t = gl(gv)
    t = unit(t - fn * np.sum(t * fn, -1, keepdims=True))
    bend = (lip * T["gap_bend"] * near)[..., None]
    n = unit(n - t * bend)
    groove = 1 - smooth(gw, gw + T["gap_ao"], gd)

    lay, raw = weave(p, face, T["tow"], T["twill"])
    shell = lin(T["paint"]) * (1 + lay + T["paint_var"] * broad)[..., None]
    shell, flake = clearcoat(shell, p, face, lo, hi, 51, T["coat"])
    col = np.where(paint[..., None], shell, col)
    accent = of("ACCENT")
    trim = np.broadcast_to(lin(T["accent"]), col.shape) * (1 + T["paint_var"] * broad)[..., None]
    trim, aflake = clearcoat(trim, p, face, lo, hi, 77, T["coat"])
    col = np.where(accent[..., None], trim, col)
    height = float(hi[2] - lo[2])
    low = smooth(height * 0.32, height * 0.06, p[..., 2]) * np.clip(0.5 + 1.3 * mid, 0, 1)
    dust = lin((0.42, 0.38, 0.32))
    grime = (low * T["grime"])[..., None]
    col = np.where(of("PAINT", "ACCENT", "BLACK", "UNDER", "CARBON")[..., None], col + (dust - col) * grime, col)

    sel = of("BLACK")
    col = np.where(sel[..., None], lin(T["black"]) * (1 + 0.18 * mid + 0.12 * fine)[..., None], col)
    sel = of("GLOSSBLACK")
    col = np.where(sel[..., None], lin(T["gloss_black"]) * (1 + 0.06 * mid)[..., None], col)
    sel = of("CARBON")
    clay, twill = weave(p, face, T["tow"], T["twill"])
    col = np.where(sel[..., None], lin(T["carbon"]) * (1 + clay + 0.12 * broad)[..., None], col)
    sel = of("MESH")
    holes = np.clip((d["base"] @ LUMA - 0.05) * 6, 0, 1)
    mesh = lin(T["mesh"]) * (0.35 + 0.65 * holes)[..., None] * (1 + 0.1 * fine)[..., None]
    col = np.where(sel[..., None], mesh, col)
    sel = of("PIPE")
    tip = smooth(2.15, 2.3, p[..., 1])
    pipe = lin(T["pipe"]) * (1 + 0.08 * mid + 0.05 * fine)[..., None]
    pipe = pipe * (1 + np.array([0.08, -0.02, -0.12], np.float32) * tip[..., None]) * np.where(face[..., 1] < -0.5, 0.25, 1.0)[..., None]
    col = np.where(sel[..., None], pipe, col)
    sel = of("UNDER")
    col = np.where(sel[..., None], np.maximum(col, 0.008) * (1 + 0.2 * mid)[..., None] * 0.8, col)
    sel = of("CHROME")
    col = np.where(sel[..., None], lin(T["mirror"]) * (1 + 0.04 * mid)[..., None], col)
    sel = of("CALIPER")
    col = np.where(sel[..., None], lin(T["caliper"]) * (1 + 0.08 * mid)[..., None], col)

    sel = of("WINDOW", "GLASS")
    hit = d["inside"]
    hp = d["inside_pos"]
    depth = np.linalg.norm(hp - p, axis=-1)
    good = sel & (depth > 0.05) & (depth < 1.65) & (hit.max(-1) > 0.002)
    shade = (T["in_ao0"] + (1 - T["in_ao0"]) * np.clip(d["inside_ao"], 0, 1)) * np.exp(-depth * T["in_fall"]) * T["in_gain"]
    inner = np.where(good[..., None], hit * shade[..., None], lin(T["in_void"]))
    wp = boundary_points(bpy.data.objects["body"], ("WINDOW", "GLASS"))
    fd, _ = nearest(wp, p, sel)
    frit = smooth(T["frit"] + 0.004, T["frit"], fd)
    dots = smooth(T["frit"] + 0.025, T["frit"] + 0.004, fd) * (np.mod(np.floor(p[..., 0] / 0.006) + np.floor((p[..., 1] + p[..., 2]) / 0.006), 2) < 1)
    frit = np.maximum(frit, dots)
    glass = inner * np.array(T["glass_tint"], np.float32)
    glass = glass * (1 - frit[..., None]) + lin((0.012, 0.012, 0.013)) * frit[..., None]
    col = np.where(sel[..., None], glass, col)
    occ = np.where(sel, np.maximum(occ, 0.75), occ)

    sel = of("LAMP")
    lamp = np.nan_to_num(d.get("lamp", np.zeros_like(col)))
    ld = np.linalg.norm(d.get("lamp_pos", p) - p, axis=-1)
    seen = sel & (lamp.max(-1) > 0.0005) & (ld < 0.34)
    rear = p[..., 1] > 0
    front = seen & ~rear
    lum = lamp @ LUMA
    top = float(np.percentile(lum[front], T["head_pct"])) if front.any() else 1.0
    head = np.clip(lamp / max(top, 1e-4) * T["head_gain"], 0, T["head_cap"])
    head = head + ((head @ LUMA)[..., None] - head) * T["head_desat"]
    head = head * np.array(T["head_tint"], np.float32)
    led = smooth(top * T["led_from"], top * T["led_to"], lum)
    head = head + (lin(T["led"]) - head) * led[..., None]
    print("HEAD top", round(top, 4), "led share", round(float(led[front].mean()), 3), flush=True)
    tail_l = lamp @ LUMA
    red = lin(T["tail"]) * np.clip(T["tail_base"] + T["tail_gain"] * tail_l, 0, 2.0)[..., None]
    red = np.clip(np.maximum(red, lamp * np.array([T["tail_gain"], 0.25, 0.2], np.float32) * 0.6), 0, 0.92)
    lampc = np.where(rear[..., None], red, head)
    lampc = np.where(seen[..., None], lampc, lin(T["lamp_void"]))
    col = np.where(sel[..., None], lampc, col)
    occ = np.where(sel, np.maximum(occ, 0.85), occ)
    print("LAMP texels", int(sel.sum()), "seen", int(seen.sum()), "rear", int((sel & rear).sum()), flush=True)

    decal_on = np.zeros(p.shape[:2], bool)

    col = np.where(near[..., None], col * (1 - core * T["gap_dark"])[..., None], col)
    occ = np.where(near, occ * (1 - groove * T["gap_occ"]), occ)

    keep = {"ACCENT": 0.5, "PAINT": 0.5, "BLACK": 0.55, "GLOSSBLACK": 0.45, "CARBON": 0.5, "WINDOW": 0.0, "GLASS": 0.0, "LAMP": 0.15, "MESH": 0.6, "PIPE": 0.45, "CHROME": 0.3, "UNDER": 0.75, "SRC": 0.5, "CALIPER": 0.5, "INSIDE": 0.6}
    kk = np.zeros(cat.shape, np.float32)

    for key, value in keep.items():
        kk = np.where(cat == key, value, kk)

    shade = smooth(0.0, 0.85, occ)
    col = col * (1 - kk + kk * shade)[..., None]

    fixed = {
        "PAINT": (T["paint_rough"], T["paint_metal"]),
        "ACCENT": (T["accent_rough"], T["paint_metal"]),
        "WINDOW": (0.012, 0.0),
        "GLASS": (0.012, 0.0),
        "LAMP": (0.07, 0.0),
        "GLOSSBLACK": (0.08, 0.0),
        "MESH": (0.55, 0.5),
        "PIPE": (0.28, 0.95),
        "CHROME": (0.07, 0.95),
        "CARBON": (T["carbon_rough"], 0.15),
        "CALIPER": (0.3, 0.2),
    }

    for key, (r_value, m_value) in fixed.items():
        rough = np.where(cat == key, r_value, rough)
        metal = np.where(cat == key, m_value, metal)

    rough = np.where(paint | accent, np.clip(rough + low * 0.2 + core * 0.4 + 0.012 * flake + 0.01 * raw, 0.05, 1), rough)
    rough = np.where(of("BLACK"), np.clip(T["black_rough"] + 0.1 * mid, 0.3, 1), rough)
    metal = np.where(of("BLACK"), 0.05, metal)
    rough = np.where(of("CARBON"), np.clip(rough + 0.05 * twill, 0.065, 1), rough)
    rough = np.where(of("UNDER"), np.clip(rough, 0.6, 1), rough)
    metal = np.where(of("UNDER"), np.minimum(metal, 0.2), metal)
    rough = np.where(of("SRC", "INSIDE"), np.clip(rough, 0.2, 1), rough)

    col = soften(col, cat, mask, p)
    rm = soften(np.stack([rough, metal], -1), cat, mask, p)
    rough, metal = rm[..., 0], rm[..., 1]

    return write_maps("body", np.clip(col, 0, 1), np.clip(rough, 0, 1), np.clip(metal, 0, 1), occ, n)


def paint_wheel(label):
    d, meta, index, mask, cat = load(label)
    p = d["pos"]
    face = d["face"]
    col = d["base"].copy()
    occ = np.clip(d["ao"], 0, 1)
    rough = np.clip(d["gloss"][..., 0], 0, 1)
    metal = np.clip(d["gloss"][..., 1], 0, 1)
    of = lambda *ks: np.isin(cat, ks)
    mid = look.fbm(p, 8.0, 3, 41) - 0.5
    fine = look.fbm(p, 70.0, 2, 23) - 0.5
    r = np.sqrt(p[..., 1] ** 2 + p[..., 2] ** 2)
    ang = np.arctan2(p[..., 2], p[..., 1])
    radial = unit(np.stack([np.zeros_like(r), p[..., 1], p[..., 2]], -1))
    fr = np.sum(face * radial, -1)
    out_face = face[..., 0] < -0.5
    n = pick_normal(d, cat, mask, ["WHEEL", "RUBBER", "DISC", "NUT", "WCARBON", "SRC"])
    rmax = float(np.percentile(r[of("WHEEL")], 99.5))
    print("RIM radius", rmax, "tyre", float(r[of("RUBBER")].max()), flush=True)

    rim = of("WHEEL")
    base = lin(T["rim"]) * (1 + 0.06 * mid + 0.03 * fine)[..., None]
    lipz = rim & (r > rmax * T["lip_in"]) & out_face
    barrel = rim & (fr < -0.5)
    col = np.where(rim[..., None], base, col)
    col = np.where(lipz[..., None], lin(T["lip"]) * (1 + 0.04 * np.sin(r * 2400))[..., None], col)
    col = np.where(barrel[..., None], lin(T["rim"]) * 0.6, col)
    dust = lin((0.22, 0.17, 0.12))
    dk = (smooth(rmax * 0.95, rmax * 0.4, r) * T["brake_dust"] * np.clip(0.6 + mid, 0, 1))[..., None]
    col = np.where(rim[..., None], col + (dust - col) * dk, col)
    wc = of("WCARBON")
    wlay, _ = weave(p, face, T["wheel_tow"], T["twill"])
    col = np.where(wc[..., None], lin(T["wcarbon"]) * (1 + wlay + 0.05 * mid)[..., None], col)
    cap = of("NUT")
    nut = lin(T["nut"]) * (1 + 0.05 * fine)[..., None]
    ring = cap & (np.abs(r - 0.048) < 0.004)
    nut = np.where(ring[..., None], lin(T["nut_ring"]), nut)
    col = np.where(cap[..., None], nut, col)

    disc = of("DISC")
    rd = float(np.percentile(r[disc], 99.5)) if disc.any() else 0.2
    holes_r = [rd * 0.66, rd * 0.75, rd * 0.84]
    hole = np.zeros(r.shape, bool)

    for k_, rr in enumerate(holes_r):
        a = np.mod(ang / (2 * np.pi) * 24 + k_ * 0.33, 1)
        hole |= (np.abs(r - rr) < 0.0055) & (np.abs(a - 0.5) < 0.12)

    rings = 1 + 0.07 * np.sin(r * 900) + 0.05 * fine
    dcol = lin(T["disc"]) * rings[..., None]
    heat = smooth(0.12, 0.2, r)
    dcol = dcol * (1 + np.array([0.06, -0.02, -0.08], np.float32) * heat[..., None])
    dcol = np.where(hole[..., None], lin((0.01, 0.01, 0.01)), dcol)
    col = np.where(disc[..., None], dcol, col)

    tyre = of("RUBBER")
    rt = float(r[tyre].max()) if tyre.any() else 0.35
    side = np.abs(face[..., 0]) > 0.55
    ring = (np.abs(r - rt * 0.885) < 0.0018) | (np.abs(r - rt * 0.94) < 0.0012)
    bead = smooth(rt * 0.86, rt * 0.84, r)
    wall = lin((T["tyre"],) * 3) * (1 + 0.15 * mid + 0.08 * fine)[..., None]
    wall = wall * (1 + 0.35 * ring)[..., None] * (1 - 0.25 * bead)[..., None]
    src = d["base"] @ LUMA
    ref = float(np.median(src[tyre & side])) if (tyre & side).any() else 0.0
    letters = np.clip((src - ref) * T["letter_gain"], -0.4, 1.6)
    wall = wall * (1 + letters)[..., None]
    x = np.abs(p[..., 0])
    groove = np.zeros(r.shape, bool)
    width = float(x[tyre].max()) if tyre.any() else 0.15
    xc = p[..., 0] - float((p[..., 0][tyre].max() + p[..., 0][tyre].min()) / 2) if tyre.any() else p[..., 0]

    for gx in (-0.35, -0.12, 0.12, 0.35):
        groove |= np.abs(xc - gx * width) < 0.005

    tread = lin((T["tyre"] * 0.85,) * 3) * (1 + 0.2 * mid)[..., None]
    tread = np.where(groove[..., None], lin((0.006,) * 3), tread)
    tcol = np.where(side[..., None], wall, tread)
    col = np.where(tyre[..., None], tcol, col)

    keep = np.where(tyre, 0.45, np.where(disc, 0.5, 0.55))
    shade = smooth(0.0, 0.85, occ)
    col = col * (1 - keep + keep * shade)[..., None]
    inner = smooth(-0.02, width * 0.7, p[..., 0])
    col = col * (1 - 0.35 * inner * (~tyre))[..., None]

    rough = np.where(rim, T["rim_rough"] + 0.05 * mid, rough)
    metal = np.where(rim, T["rim_metal"], metal)
    rough = np.where(lipz, T["lip_rough"], rough)
    metal = np.where(lipz, 0.95, metal)
    rough = np.where(barrel, 0.5, rough)
    rough = np.where(cap, 0.3, rough)
    rough = np.where(wc, T["wcarbon_rough"] + 0.03 * mid, rough)
    metal = np.where(wc, 0.1, metal)
    metal = np.where(cap, 0.85, metal)
    rough = np.where(disc, np.where(hole, 0.9, 0.38 + 0.05 * fine), rough)
    metal = np.where(disc, np.where(hole, 0.0, T["disc_metal"]), metal)
    rough = np.where(tyre, np.where(side, 0.72, 0.88) + 0.05 * mid, rough)
    metal = np.where(tyre, 0.0, metal)

    col = soften(col, cat, mask, p)

    return write_maps(label, np.clip(col, 0, 1), np.clip(rough, 0, 1), np.clip(metal, 0, 1), occ, n)


body = bpy.data.objects["body"]
parts = {"body": body, "wheel": bpy.data.objects["wheel"], "wheelR": bpy.data.objects["wheelR"]}
images = {"body": paint_body(), "wheel": paint_wheel("wheel"), "wheelR": paint_wheel("wheelR")}

def dark_uv(ob):
    me = ob.data
    uv = me.uv_layers["Atlas"].data
    best = None

    for want in ("UNDER", "BLACK", "INSIDE"):
        for p in me.polygons:
            if me.materials[p.material_index]["cat"] == want and (best is None or p.area > best.area):
                best = p

        if best is not None:
            break

    return sum((uv[li].uv for li in best.loop_indices), Vector((0, 0))) / best.loop_total


def with_wheels(ob, spot_uv):
    hero = info["hero"]
    copies = [ob.copy()]
    copies[0].data = ob.data.copy()

    for label, hub in (("wheel", hero["front"]), ("wheelR", hero["rear"])):
        for side in (1, -1):
            c = parts[label].copy()
            c.data = parts[label].data.copy()
            turn = Matrix.Rotation(math.pi, 4, "Z") if side < 0 else Matrix.Identity(4)
            c.data.transform(Matrix.Translation(Vector((hub[0] * side, -hub[2], hub[1]))) @ turn)
            c.data.uv_layers["UVMap"].data.foreach_set("uv", np.tile(np.array(spot_uv, np.float32), len(c.data.loops)))
            c.data.materials.clear()
            c.data.materials.append(ob.data.materials[0])
            copies.append(c)

    for c in copies:
        scene.collection.objects.link(c)

    bpy.ops.object.select_all(action="DESELECT")

    for c in copies:
        c.select_set(True)

    bpy.context.view_layer.objects.active = copies[0]
    bpy.ops.object.join()
    far = bpy.context.view_layer.objects.active
    far.name = "far_src"

    return far


spot = dark_uv(body)

for label, ob in parts.items():
    look.finish(ob, images[label], label)

far_src = with_wheels(body, spot)
limits = {"lod1": int(os.environ.get("LOD1", "7600")), "lod2": int(os.environ.get("LOD2", "4500")), "lod3": int(os.environ.get("LOD3", "1500"))}
stats = {}

for lod, cap in limits.items():
    src = far_src if lod == "lod3" else body
    ratio = cap * 0.98 / len(src.data.polygons)

    best = None

    for attempt in range(10):
        low = look.decimate_copy(src, ratio, f"body.{lod}")
        got = len(low.data.polygons)

        if got <= cap and (best is None or got > best[1]):
            if best:
                bpy.data.objects.remove(best[0])

            best = (low, got)
        else:
            bpy.data.objects.remove(low)

        if best and best[1] > cap * 0.96:
            break

        ratio *= min(1.6, max(0.6, (cap * 0.985) / max(got, 1)))

    low, got = best

    look.export(low, os.path.join(out, f"body.{lod}.glb"), images=False)
    stats[lod] = got

look.export(body, os.path.join(out, "body.bare.glb"), images=False)

for label, ob in parts.items():
    look.export(ob, os.path.join(out, f"{label}.glb"), images=True)
    stats[label] = len(ob.data.polygons)

stats["total"] = stats["body"] + 2 * stats["wheel"] + 2 * stats["wheelR"]
print("STATS", json.dumps(stats))
json.dump(stats, open(os.path.join(out, "stats.json"), "w"))
