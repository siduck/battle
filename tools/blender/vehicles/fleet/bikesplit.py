import json
import os
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector

here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, here)

import look

args = sys.argv[sys.argv.index("--") + 1 :]
src, out = args[0], args[1]
outer = float(os.environ.get("RING_OUT", "1.12"))
os.makedirs(out, exist_ok=True)

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene


def import_body(path):
    before = set(scene.objects)
    bpy.ops.import_scene.gltf(filepath=path)
    new = [o for o in scene.objects if o not in before]
    ob = [o for o in new if o.type == "MESH"][0]
    ob.data.transform(ob.matrix_world)
    ob.parent = None
    ob.matrix_world = Matrix.Identity(4)

    for o in new:
        if o is not ob:
            bpy.data.objects.remove(o)

    return ob


def fit_wheel(co, sign):
    length = co[:, 1] * sign
    tip = length.max()
    best = None

    for r in np.arange(0.18, 0.5, 0.0025):
        cy, cz = sign * (tip - r), r
        d = np.hypot(co[:, 1] - cy, co[:, 2] - cz)
        hits = int(((np.abs(d - r) < 0.008) & (np.abs(co[:, 0]) < 0.2)).sum())

        if best is None or hits > best[0]:
            best = (hits, r, cy, cz)

    _, r, cy, cz = best
    d = np.hypot(co[:, 1] - cy, co[:, 2] - cz)
    rim = co[(np.abs(d - r) < 0.02)]
    x = float(np.median(rim[:, 0]))
    half = float(np.percentile(np.abs(rim[:, 0] - x), 90)) + 0.01

    return Vector((x, cy, cz)), float(r), half


def source_mask(ob, path, keys):
    if not path or not os.path.exists(path):
        return None

    src_ob = import_body(path)
    names = [m.name if m else "" for m in src_ob.data.materials]
    wanted = {i for i, n in enumerate(names) if any(k in n for k in keys)}

    if not wanted:
        bpy.data.objects.remove(src_ob)
        return None

    def centres(o):
        c = np.array([tuple(p.center) for p in o.data.polygons])
        lo, hi = c.min(0), c.max(0)

        return (c - lo) / np.maximum(hi - lo, 1e-6)

    a = centres(src_ob)
    b = centres(ob)
    flags = np.array([p.material_index in wanted for p in src_ob.data.polygons])
    bpy.data.objects.remove(src_ob)
    out = np.zeros(len(b), bool)

    for i in range(0, len(b), 512):
        d = ((b[i : i + 512, None, :] - a[None, :, :]) ** 2).sum(2)
        out[i : i + 512] = flags[d.argmin(1)]

    print("MASK", int(out.sum()), "of", len(out))

    return out


def ring_mask(ob, centre, r, half):
    out = np.zeros(len(ob.data.polygons), bool)
    vs = ob.data.vertices

    for p in ob.data.polygons:
        ok = True

        for i in p.vertices:
            v = vs[i].co
            d = ((v.y - centre.y) ** 2 + (v.z - centre.z) ** 2) ** 0.5

            if d > r * outer or d < r * 0.5 or abs(v.x - centre.x) > half * 1.6 + 0.01:
                ok = False
                break

        out[p.index] = ok

    return out


def near_axle(ob, mask, centre, r, half):
    out = mask.copy()
    vs = ob.data.vertices

    for p in ob.data.polygons:
        if not out[p.index]:
            continue

        for i in p.vertices:
            v = vs[i].co

            if ((v.y - centre.y) ** 2 + (v.z - centre.z) ** 2) ** 0.5 > r * outer or abs(v.x - centre.x) > half * 1.6 + 0.01:
                out[p.index] = False
                break

    if reach(ob, out, centre) >= r * 0.95:
        return out

    return out | ring_mask(ob, centre, r, half)


def reach(ob, mask, centre):
    best = 0.0
    vs = ob.data.vertices

    for p in ob.data.polygons:
        if mask[p.index]:
            for i in p.vertices:
                v = vs[i].co
                best = max(best, ((v.y - centre.y) ** 2 + (v.z - centre.z) ** 2) ** 0.5)

    return best


def part(ob, picked, centre, r, label):
    me = ob.data.copy()
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.faces.ensure_lookup_table()
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if not picked[f.index]], context="FACES")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    bm.to_mesh(me)
    bm.free()
    me.transform(Matrix.Translation(-Vector((0, centre.y, centre.z))))
    wheel = bpy.data.objects.new(label, me)
    scene.collection.objects.link(wheel)
    print("WHEEL", label, "faces", int(picked.sum()), "centre", [round(c, 3) for c in centre], "r", round(r, 3))

    return wheel


def remove(ob, picked):
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bm.faces.ensure_lookup_table()
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if picked[f.index]], context="FACES")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    bm.to_mesh(ob.data)
    bm.free()


body = import_body(os.path.join(src, "body.glb"))
co = np.empty(len(body.data.vertices) * 3, np.float32)
body.data.vertices.foreach_get("co", co)
co = co.reshape(-1, 3)
front = fit_wheel(co, -1)
rear = fit_wheel(co, 1)
source = args[2] if len(args) > 2 else ""
mask = source_mask(body, source, ["bike_wheel", "dike_disk"])

if mask is None:
    pick_f = ring_mask(body, *front)
    pick_r = ring_mask(body, *rear)
else:
    pick_f = near_axle(body, mask, *front)
    pick_r = near_axle(body, mask, *rear)

pick_r &= ~pick_f
wheel_f = part(body, pick_f, front[0], front[1], "wheelF")
wheel_r = part(body, pick_r, rear[0], rear[1], "wheelR")
remove(body, pick_f | pick_r)

look.export(body, os.path.join(out, "body.glb"), images=True)
look.export(wheel_f, os.path.join(out, "wheelF.glb"), images=False)
look.export(wheel_r, os.path.join(out, "wheelR.glb"), images=False)

info = {
    "front": [0.0, front[0].z, -front[0].y],
    "rear": [0.0, rear[0].z, -rear[0].y],
    "wheel": front[1],
    "rear_wheel": rear[1],
    "body_tris": sum(len(p.vertices) - 2 for p in body.data.polygons),
    "front_tris": sum(len(p.vertices) - 2 for p in wheel_f.data.polygons),
    "rear_tris": sum(len(p.vertices) - 2 for p in wheel_r.data.polygons),
}

with open(os.path.join(out, "split.json"), "w") as f:
    json.dump(info, f)

print("SPLIT", json.dumps(info))
