import json
import math
import os
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Matrix

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common

args = sys.argv[sys.argv.index("--") + 1 :]
src, out = args[0], args[1]
cfg = json.load(open(args[2]))
os.makedirs(out, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
bpy.ops.import_scene.gltf(filepath=src)
ob = [o for o in scene.objects if o.type == "MESH"][0]
me = ob.data
me.transform(ob.matrix_world)
ob.parent = None
ob.matrix_world = Matrix.Identity(4)

for o in [o for o in scene.objects if o.type != "MESH"]:
    bpy.data.objects.remove(o)

co = common.to_bike(np.array([v.co for v in me.vertices]))
mask, q = common.front_mask(co, cfg["select"])
me.vertices.foreach_set("co", co.astype(np.float32).ravel())
me.update()

bm = bmesh.new()
bm.from_mesh(me)
bm.verts.ensure_lookup_table()
bm.faces.ensure_lookup_table()
fork_layer = bm.faces.layers.int.new("fork")

for f in bm.faces:
    f[fork_layer] = 1 if np.mean([mask[v.index] for v in f.verts]) > 0.5 else 0

seams = [e for e in bm.edges if len({f[fork_layer] for f in e.link_faces}) > 1]
bmesh.ops.split_edges(bm, edges=seams)
print("SEAM edges", len(seams))

loose = [v for v in bm.verts if not v.link_faces]
bmesh.ops.delete(bm, geom=loose, context="VERTS")
moved = set()

for f in bm.faces:
    if f[fork_layer]:
        for v in f.verts:
            if v.index not in moved:
                moved.add(v.index)
                v.co = common.turn(np.array([tuple(v.co)]), -common.TH)[0].tolist()

bm.to_mesh(me)
bm.free()
me.update()
co = np.array([v.co for v in me.vertices])


def tyre_radius(axle):
    sel = (np.abs(co[:, 0] - axle[0]) < 0.06) & (np.abs(co[:, 1] - axle[1]) < 0.035) & (co[:, 2] < axle[2])
    low = co[sel, 2].min()

    return float(axle[2] - low)


rear = np.zeros(3)
front = common.A0.copy()
rr, rf = tyre_radius(rear), tyre_radius(front)
print("RADII scan rear", round(rr, 4), "front", round(rf, 4), "wheelbase", round(float(np.linalg.norm(front - rear)), 4))
want = rf - rr
dy = front[1] - rear[1]
dz = front[2] - rear[2]
phi = math.atan2(dz, -dy) - math.atan2(want, math.hypot(dy, dz))
pitch = Matrix.Rotation(phi, 4, "X")
print("PITCH deg", math.degrees(phi))
me.transform(pitch)
co = np.array([v.co for v in me.vertices])
front = np.array(pitch.to_3x3()) @ front
span = co[:, 1].max() - co[:, 1].min()
k = cfg["length"] / span
lift = rr - 0
shift = Matrix.Translation((0, -(co[:, 1].max() + co[:, 1].min()) / 2, 0))
me.transform(shift)
co = np.array([v.co for v in me.vertices])
yshift = -(co[:, 1].max() + co[:, 1].min()) / 2
scale = Matrix.Diagonal((k, k, k, 1))
me.transform(scale)
co = np.array([v.co for v in me.vertices])
rear_axle = (np.array([0, 0, 0]) + np.array([0, -(np.array([v.co for v in me.vertices])[:, 1].max() * 0), 0])) * 0
ycen = float(np.array(shift.to_translation())[1])
rear_axle = np.array([0.0, (0 + ycen) * k, 0.0])
front_axle = np.array([0.0, (front[1] + ycen) * k, front[2] * k])
ground = rear_axle[2] - rr * k
me.transform(Matrix.Translation((0, 0, -ground)))
rear_axle[2] -= ground
front_axle[2] -= ground
co = np.array([v.co for v in me.vertices])
print("SCALE", round(k, 4), "size", (co.max(0) - co.min(0)).round(4).tolist(), "min z", round(float(co[:, 2].min()), 4))
front_axle[2] = rf * k
print("AXLES", f"{front_axle[1]:.4f},{front_axle[2]:.4f},{rf * k:.4f};{rear_axle[1]:.4f},{rear_axle[2]:.4f},{rr * k:.4f}")
pt = common.P.copy()
dd = common.DD.copy()
R = np.array(pitch.to_3x3())
head_dir = R @ dd
head = (R @ pt + np.array([0, ycen, 0])) * k - np.array([0, 0, ground])
t_top = cfg["head_t"] * k
head = head + head_dir * (t_top - (head @ head_dir - head @ head_dir))
rake = math.atan2(head_dir[1], head_dir[2])
print("HEAD", head.round(4).tolist(), "dir", head_dir.round(4).tolist(), "rake", round(rake, 4))
json.dump({"front": [float(v) for v in front_axle], "rear": [float(v) for v in rear_axle], "rf": float(rf * k), "rr": float(rr * k), "head": [float(v) for v in head], "dir": [float(v) for v in head_dir], "rake": float(rake), "scale": float(k)}, open(os.path.join(out, "geom.json"), "w"))


bm = bmesh.new()
bm.from_mesh(me)

for box in cfg["drop"]:
    lo, hi = np.array(box[0]), np.array(box[1])
    doomed = [f for f in bm.faces if all(np.all((np.array(v.co) >= lo) & (np.array(v.co) <= hi)) for v in f.verts)]
    bmesh.ops.delete(bm, geom=doomed, context="FACES")
    print("DROP", box, len(doomed))

for cy, cz, reach, half, ymax in cfg.get("cyl", []):
    doomed = [f for f in bm.faces if all(abs(v.co.x) < half and v.co.y < ymax and math.hypot(v.co.y - cy, v.co.z - cz) < reach for v in f.verts)]
    bmesh.ops.delete(bm, geom=doomed, context="FACES")
    print("CYL", cy, cz, len(doomed))

seen = set()
small = []

for f in bm.faces:
    if f in seen:
        continue

    stack = [f]
    group = []
    seen.add(f)

    while stack:
        g = stack.pop()
        group.append(g)

        for e in g.edges:
            for h in e.link_faces:
                if h not in seen:
                    seen.add(h)
                    stack.append(h)

    if len(group) < cfg.get("min_island", 0):
        small.extend(group)

bmesh.ops.delete(bm, geom=small, context="FACES")
bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
print("ISLANDS removed faces", len(small))
bm.to_mesh(me)
bm.free()
me.update()

img = [i for i in bpy.data.images if i.size[0] > 0][0]
mat = me.materials[0]
fork_mat = mat.copy()
fork_mat.name = "textured_fork"
me.materials.append(fork_mat)
attr = me.attributes["fork"]
vals = np.zeros(len(me.polygons), np.int32)
attr.data.foreach_get("value", vals)

for p in me.polygons:
    p.material_index = 1 if vals[p.index] else 0

me.attributes.remove(attr)
np.save(os.path.join(out, "fork_faces.npy"), vals)

if cfg.get("paint"):
    w, h = img.size
    px = np.empty(w * h * 4, np.float32)
    img.pixels.foreach_get(px)
    px = px.reshape(h, w, 4)
    from PIL import Image, ImageDraw

    uvl = me.uv_layers[0].data

    for rule in cfg["paint"]:
        lo, hi = np.array(rule["box"][0]), np.array(rule["box"][1])
        normal = rule.get("normal")
        region = Image.new("L", (w, h), 0)
        draw = ImageDraw.Draw(region)
        n = 0

        for p in me.polygons:
            c = np.array([me.vertices[v].co for v in p.vertices])

            if not np.all((c >= lo) & (c <= hi)):
                continue

            if normal and np.dot(np.array(p.normal), normal) < 0.3:
                continue

            draw.polygon([(uvl[i].uv[0] * w, uvl[i].uv[1] * h) for i in p.loop_indices], fill=255, outline=255)
            n += 1

        inside = np.asarray(region) > 0
        rgb = px[..., :3]
        lum = rgb @ np.array([0.2126, 0.7152, 0.0722])
        sat = rgb.max(-1) - rgb.min(-1)
        hit = inside & (lum > rule["lum"][0]) & (lum < rule["lum"][1]) & (sat < rule.get("sat", 1.0))
        keep = inside & ~hit
        colour = np.array(rule["colour"]) if "colour" in rule else np.median(rgb[keep], 0)
        noise = np.random.default_rng(3).normal(0, rule.get("noise", 0.01), (int(hit.sum()), 1))
        rgb[hit] = np.clip(colour + noise, 0, 1)
        px[..., :3] = rgb
        print("PAINT", rule["name"], "faces", n, "texels", int(inside.sum()), "painted", int(hit.sum()), np.round(colour, 3))

    img.pixels.foreach_set(px.ravel())
    img.update()

img.filepath_raw = os.path.join(out, "scan.png")
img.file_format = "PNG"
img.save()
img.filepath = os.path.join(out, "scan.png")
img.reload()
img.packed_files and img.unpack(method="REMOVE")
bpy.ops.object.select_all(action="SELECT")
bpy.ops.export_scene.gltf(filepath=os.path.join(out, "clean.gltf"), export_format="GLTF_SEPARATE", export_image_format="AUTO", export_apply=True)
print("WROTE", out)
