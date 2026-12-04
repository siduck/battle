import math
import os

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector

scene = bpy.context.scene
body = [o for o in scene.objects if o.type == "MESH"][0]
me = body.data
me.transform(body.matrix_world)
body.parent = None
body.matrix_world = Matrix.Identity(4)

for o in [o for o in scene.objects if o.type != "MESH"]:
    bpy.data.objects.remove(o)

CX = 0.06
RAKE = math.radians(22.0)
AXIS = np.array([0.0, -math.sin(RAKE), math.cos(RAKE)])
SHIFT = float(os.environ.get("VESPA_SHIFT", "0.04"))
PIVOT = np.array([CX - SHIFT, 0.55, 0.0])
TURN = math.radians(float(os.environ.get("VESPA_TURN", "-32")))
GROUND = -0.748
RADIUS = float(os.environ.get("VESPA_R", "0.178"))


def turn(p, angle):
    v = p - PIVOT
    c, s = math.cos(angle), math.sin(angle)

    return PIVOT + v * c + np.cross(AXIS, v) * s + AXIS * (v @ AXIS)[..., None] * (1 - c)


def ramp(a, b, x):
    return np.clip((x - a) / (b - a), 0, 1)


co = np.empty(len(me.vertices) * 3, np.float64)
me.vertices.foreach_get("co", co)
co = co.reshape(-1, 3)
x, y, z = co[:, 0], co[:, 1], co[:, 2]
rel = co - PIVOT
off = rel - np.outer(rel @ AXIS, AXIS)
reach = np.linalg.norm(off, axis=1)
head = ramp(0.11, 0.19, z) * (y > 0.12) * (y < 0.56)
head = np.maximum(head, (z > 0.19) * (y > 0.12))
levers = (y > 0.18) * (y < 0.45) * (z > 0.03) * (reach > 0.12)
fender = ramp(0.548, 0.598, y) * ramp(-0.12, -0.17, z)
weight = np.clip(np.maximum(np.maximum(head, levers), fender), 0, 1)
moved = np.array([turn(p, TURN * w) for p, w in zip(co, weight)])
moved[:, 0] += SHIFT * weight
me.vertices.foreach_set("co", moved.astype(np.float32).ravel())
me.update()
print("UNSTEER verts", int((weight > 0).sum()), "full", int((weight >= 1).sum()))

low = moved[(moved[:, 2] < GROUND + 0.015) & (moved[:, 1] > 0.4)]
front = np.array([CX, float(np.median(low[:, 1])) + float(os.environ.get("FRONT_DY", "0")), GROUND + RADIUS])
print("CONTACT front", len(low), np.round(np.percentile(low[:, 1], [10, 50, 90]), 3))
rear = np.array([CX, -0.447, GROUND + RADIUS])
print("AXLE front", np.round(front, 3), "rear", np.round(rear, 3))

tex = [n for n in me.materials[0].node_tree.nodes if n.type == "TEX_IMAGE"][0].image
w, h = tex.size
px = np.empty(w * h * 4, np.float32)
tex.pixels.foreach_get(px)
px = px.reshape(h, w, 4)
bm = bmesh.new()
bm.from_mesh(me)
uv_layer = bm.loops.layers.uv[0]
bm.faces.ensure_lookup_table()
bm.verts.ensure_lookup_table()


def centre(f):
    return np.array(f.calc_center_median())


def wheel_zone(c, axle, half, wide):
    d = math.hypot(c[1] - axle[1], c[2] - axle[2])

    if d < RADIUS * 1.08 and abs(c[0] - axle[0]) < half:
        return True

    if RADIUS * 0.72 < d < RADIUS * 1.16 and -half - 0.09 < c[0] - axle[0] < half + 0.05:
        return True

    return d < RADIUS * 1.12 and abs(c[0] - axle[0]) < wide and c[2] < axle[2] - RADIUS * 0.2


doomed = []
counts = {"stand": 0, "front": 0, "rear": 0, "skin": 0}

def colour_of(f):
    u, v = np.mean([tuple(l[uv_layer].uv) for l in f.loops], 0) % 1

    return px[min(h - 1, int(v * h)), min(w - 1, int(u * w)), :3]


def screen(c, f):
    if c[2] < 0.12 or c[1] < 0.36:
        return False

    col = colour_of(f)
    lum = float(col.mean())
    sat = float(col.max() - col.min())

    lamp = c[1] > 0.48 and math.hypot(c[0] - CX, c[2] - 0.255) < 0.095

    if lamp or abs(c[0] - CX) > 0.16:
        return False

    return c[2] > 0.34 or (lum > 0.55 and sat < 0.2)


for f in bm.faces:
    c = centre(f)

    if screen(c, f):
        counts["screen"] = counts.get("screen", 0) + 1
        doomed.append(f)
        continue

    if 0.07 < c[1] < 0.34 and c[2] < -0.5:
        counts["stand"] += 1
        doomed.append(f)
    elif wheel_zone(c, front, float(os.environ.get("FRONT_HALF", "0.075")), 0.12):
        counts["front"] += 1
        doomed.append(f)
    elif wheel_zone(c, rear, float(os.environ.get("REAR_HALF", "0.07")), 0.1):
        counts["rear"] += 1
        doomed.append(f)
    elif (c[2] < -0.6 and -0.3 < c[1] < 0.07) or (c[2] < -0.5 and 0.5 < c[1] < 0.6):
        counts["fins"] = counts.get("fins", 0) + 1
        doomed.append(f)
    elif c[0] < CX - 0.05 and 0.1 < c[1] < 0.36 and c[2] > 0.05:
        counts["lever"] = counts.get("lever", 0) + 1
        doomed.append(f)
    elif c[0] < CX - 0.06 and math.hypot(c[1] - rear[1], c[2] - rear[2]) < RADIUS * 1.25 and c[2] < -0.44:
        counts["skin"] += 1
        doomed.append(f)

bmesh.ops.delete(bm, geom=doomed, context="FACES")
loose = [v for v in bm.verts if not v.link_faces]
bmesh.ops.delete(bm, geom=loose, context="VERTS")
print("DELETE", counts)

bm.to_mesh(me)
bm.free()

me.calc_loop_triangles()
uv = me.uv_layers[0].data
plate = []

for t in me.loop_triangles:
    c = np.mean([tuple(me.vertices[v].co) for v in t.vertices], 0)
    n = me.polygons[t.polygon_index].normal

    if c[1] < -0.6 and -0.01 < c[0] < 0.15 and -0.43 < c[2] < -0.26 and n.y < -0.4:
        plate.append([tuple(uv[i].uv) for i in t.loops])

from PIL import Image, ImageDraw

mask = Image.new("L", (w, h), 0)
draw = ImageDraw.Draw(mask)

for tri in plate:
    draw.polygon([(u % 1 * w, v % 1 * h) for u, v in tri], fill=255)

inside = np.asarray(mask) > 0
values = px[inside][:, :3]
bright = values[values.mean(1) > np.percentile(values.mean(1), 60)]
colour = np.median(bright, 0) if len(bright) else np.array([0.8, 0.8, 0.8])
grain = np.random.default_rng(3).normal(0, 0.008, (int(inside.sum()), 1))
px[..., :3][inside] = np.clip(colour + grain, 0, 1)
tex.pixels.foreach_set(px.ravel())
tex.update()
tex.pack()
print("PLATE faces", len(plate), "pixels", int(inside.sum()), "colour", np.round(colour, 3))

def fork_test(p):
    rel = p - PIVOT
    off = rel - np.outer(rel @ AXIS, AXIS)
    r = np.linalg.norm(off, axis=1)
    x, y, z = p[:, 0], p[:, 1], p[:, 2]
    head = (z > 0.15) * (y > 0.12) * ((y < 0.56) | (z > 0.19))
    lever = (y > 0.18) * (y < 0.45) * (z > 0.03) * (r > 0.12)
    fend = (y > 0.573) * (z < -0.145)

    return head | lever | fend


poly_centres = np.array([tuple(p.center) for p in me.polygons])
is_fork = fork_test(poly_centres)
fork = body.copy()
fork.data = me.copy()
fork.name = "vespa_steer"
scene.collection.objects.link(fork)


def keep_faces(o, keep):
    b = bmesh.new()
    b.from_mesh(o.data)
    b.faces.ensure_lookup_table()
    bmesh.ops.delete(b, geom=[f for f in b.faces if not keep[f.index]], context="FACES")
    b.to_mesh(o.data)
    b.free()


keep_faces(fork, is_fork)


def mirror_bars(o):
    b = bmesh.new()
    b.from_mesh(o.data)
    b.faces.ensure_lookup_table()

    def mid(f):
        return f.calc_center_median()

    gone = [f for f in b.faces if mid(f).x < CX - 0.1 and mid(f).z > 0.03 and mid(f).y < 0.62]
    source = [f for f in b.faces if mid(f).x > CX + 0.1 and mid(f).z > 0.03 and mid(f).y < 0.62]
    copy = bmesh.ops.duplicate(b, geom=source)
    fresh = [g for g in copy["geom"] if isinstance(g, bmesh.types.BMFace)]
    verts = {v for f in fresh for v in f.verts}

    for v in verts:
        v.co.x = 2 * CX - v.co.x

    bmesh.ops.reverse_faces(b, faces=fresh, flip_multires=False)
    bmesh.ops.delete(b, geom=gone, context="FACES")
    b.to_mesh(o.data)
    b.free()
    print("BARS mirrored", len(source), "dropped", len(gone))


if os.environ.get("MIRROR_BARS", "1") == "1":
    mirror_bars(fork)
keep_faces(body, ~is_fork)
body["spin"] = 0
fork["spin"] = 3
print("STEER faces", int(is_fork.sum()), "body", int((~is_fork).sum()))


def material(name, colour, metal, rough):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = [n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED"][0]
    b.inputs["Base Color"].default_value = (*colour, 1)
    b.inputs["Metallic"].default_value = metal
    b.inputs["Roughness"].default_value = rough

    return m


def wheel(value, axle):
    cx, cy, cz = axle
    r = RADIUS
    rim = 0.127 * r / 0.215 * 1.06
    bm = bmesh.new()

    def point(dx, radius, a):
        return bm.verts.new((cx + dx, cy + radius * math.cos(a), cz + radius * math.sin(a)))

    def lathe(profile, segments, mat, smooth, closed=True):
        rows = [[point(dx, radius, i / segments * math.tau) for dx, radius in profile] for i in range(segments)]
        count = len(profile) if closed else len(profile) - 1

        for i in range(segments):
            for j in range(count):
                k = (j + 1) % len(profile)
                f = bm.faces.new((rows[i][j], rows[(i + 1) % segments][j], rows[(i + 1) % segments][k], rows[i][k]))
                f.material_index = mat
                f.smooth = smooth

    hw = 0.046
    mid = (r + rim) / 2
    hh = (r - rim) / 2 + 0.004
    tyre = []

    for j in range(12):
        a = j / 12 * math.tau
        ca, sa = math.cos(a), math.sin(a)
        tyre.append((hw * math.copysign(abs(ca) ** 0.6, ca), mid + hh * math.copysign(abs(sa) ** 0.75, sa)))

    lathe(tyre, 36, 0, True)
    lip = rim + 0.012
    disc = [
        (0.043, lip), (0.040, rim + 0.002), (0.034, rim - 0.006), (0.028, rim - 0.016), (0.022, 0.082),
        (0.024, 0.062), (0.03, 0.05), (0.03, 0.04), (-0.03, 0.04), (-0.03, 0.05), (-0.024, 0.062),
        (-0.022, 0.082), (-0.028, rim - 0.016), (-0.034, rim - 0.006), (-0.040, rim + 0.002), (-0.043, lip),
    ]
    lathe(disc, 28, 1, True)
    lathe([(0.05, 0.0), (0.05, 0.03), (0.034, 0.04), (-0.034, 0.04), (-0.05, 0.03), (-0.05, 0.0)], 16, 2, True, False)

    for i in range(5):
        a = i / 5 * math.tau

        for side in (1, -1):
            dx = side * 0.026
            centre_r = 0.072
            cyy, czz = centre_r * math.cos(a), centre_r * math.sin(a)
            verts = []

            for k in range(6):
                b = k / 6 * math.tau
                verts.append(bm.verts.new((cx + dx, cy + cyy + 0.007 * math.cos(b), cz + czz + 0.007 * math.sin(b))))

            tops = [bm.verts.new((v.co.x + side * 0.006, v.co.y, v.co.z)) for v in verts]

            for k in range(6):
                f = bm.faces.new((verts[k], verts[(k + 1) % 6], tops[(k + 1) % 6], tops[k]))
                f.material_index = 2
                f.smooth = False

            cap = bm.faces.new(tops if side > 0 else tops[::-1])
            cap.material_index = 2

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    made = []
    looks = (
        (f"tyre{value}", (0.022, 0.022, 0.024), 0.0, 0.85),
        (f"rim{value}", (0.42, 0.43, 0.44), 1.0, 0.3),
        (f"hub{value}", (0.6, 0.61, 0.63), 1.0, 0.12),
    )

    for kind, look in enumerate(looks):
        piece = bm.copy()
        bmesh.ops.delete(piece, geom=[f for f in piece.faces if f.material_index != kind], context="FACES")

        for f in piece.faces:
            f.material_index = 0

        m = bpy.data.meshes.new(look[0])
        piece.to_mesh(m)
        piece.free()
        m.materials.append(material(*look))
        m.uv_layers.new(name="UVMap")
        ob = bpy.data.objects.new(look[0], m)
        ob["spin"] = value
        scene.collection.objects.link(ob)
        made.append(ob)

    bm.free()
    print("WHEEL", value, sum(len(o.data.polygons) for o in made), "faces")

    return made


wheel(1, front)
wheel(2, rear)


def top_at(p, half, ys, zmax=1.0, zmin=-1.0):
    sel = (np.abs(p[:, 0] - CX) < half) & (p[:, 1] > ys[0]) & (p[:, 1] < ys[1]) & (p[:, 2] < zmax) & (p[:, 2] > zmin)

    return float(p[sel, 2].max())


pts = np.array([tuple(v.co) for v in body.data.vertices])
fpts = np.array([tuple(v.co) for v in fork.data.vertices])
seat_z = top_at(pts, 0.06, (-0.2, -0.1), 0.15)
pillion_z = top_at(pts, 0.06, (-0.42, -0.36), 0.12)
floor_z = top_at(pts, 0.1, (0.18, 0.32), -0.3)
grips = fpts[(fpts[:, 2] > 0.15) & (fpts[:, 2] < 0.29) & (fpts[:, 1] < 0.5)]
left = grips[np.argmax(grips[:, 0])]
right = grips[np.argmin(grips[:, 0])]
print("FIT seat", round(seat_z, 3), "pillion", round(pillion_z, 3), "floor", round(floor_z, 3), "grip ends", np.round(left, 3), np.round(right, 3))

marks = {
    "pivot": PIVOT + np.array([SHIFT, 0, 0]),
    "pivot_up": PIVOT + np.array([SHIFT, 0, 0]) + AXIS * 0.3,
    "axle_front": front,
    "axle_front_top": front + np.array([0, 0, RADIUS]),
    "axle_rear": rear,
    "axle_rear_top": rear + np.array([0, 0, RADIUS]),
    "saddle": np.array([CX, -0.13, seat_z]),
    "pillion": np.array([CX, -0.44, pillion_z]),
    "floor": np.array([CX + 0.13, 0.36, floor_z]),
    "pillion_floor": np.array([CX + 0.2, 0.1, floor_z]),
    "grip_left": left + np.array([-0.045, 0, 0]),
    "grip_right": right + np.array([0.045, 0, 0]),
}

for k, v in marks.items():
    scene["mark_" + k] = [float(c) for c in v]

total = sum(sum(len(p.vertices) - 2 for p in o.data.polygons) for o in scene.objects if o.type == "MESH")
print("PRE total triangles", total)
