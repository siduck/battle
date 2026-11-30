import os
import sys

import bpy
import numpy as np
from mathutils import Vector

here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, here)

import msimp
import spec as S

args = sys.argv[sys.argv.index("--") + 1 :]
name = args[0]
src_info = S.SOURCES[name]
cfg = S.VEHICLES[name]
out = os.path.join(S.MID20, f"{name}_mid.glb")
os.makedirs(S.MID20, exist_ok=True)
air = cfg["kind"] == "jet"

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
bpy.ops.import_scene.gltf(filepath=os.path.expanduser(src_info["src"]))


def box(o):
    co = np.empty(len(o.data.vertices) * 3, np.float32)
    o.data.vertices.foreach_get("co", co)
    co = co.reshape(-1, 3) @ np.array(o.matrix_world)[:3, :3].T + np.array(o.matrix_world)[:3, 3]

    return co.min(0).tolist(), co.max(0).tolist()


ground = min(box(o)[0][2] for o in scene.objects if o.type == "MESH")

for o in [o for o in scene.objects if o.type == "MESH"]:
    lo, hi = box(o)
    d = [hi[i] - lo[i] for i in range(3)]
    tris = sum(len(p.vertices) - 2 for p in o.data.polygons)

    if "ColMesh" in o.name or "ShadowMesh" in o.name or any(k in o.name for k in src_info.get("drop", [])):
        bpy.data.objects.remove(o, do_unlink=True)
    elif max(d) > 1.2 and d[2] < 0.05 and lo[2] < ground + 0.05 and tris < 15000:
        print("DROP STAND", o.name)
        bpy.data.objects.remove(o, do_unlink=True)

meshes = [o for o in scene.objects if o.type == "MESH"]
bpy.ops.object.select_all(action="DESELECT")

for o in meshes:
    o.select_set(True)

bpy.context.view_layer.objects.active = meshes[0]

try:
    bpy.ops.object.convert(target="MESH")
except RuntimeError as e:
    print("CONVERT", e)

for o in [o for o in scene.objects if o.type == "MESH"]:
    if o.data.shape_keys:
        o.shape_key_clear()

meshes = [o for o in scene.objects if o.type == "MESH"]
bpy.ops.object.select_all(action="DESELECT")

for o in meshes:
    o.select_set(True)

bpy.context.view_layer.objects.active = meshes[0]
bpy.ops.object.parent_clear(type="CLEAR_KEEP_TRANSFORM")

if len(meshes) > 1:
    bpy.ops.object.join()

ob = bpy.context.view_layer.objects.active
ob.name = name
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

for o in [o for o in scene.objects if o.type != "MESH"]:
    bpy.data.objects.remove(o, do_unlink=True)

lo, hi = box(ob)
if src_info.get("rot"):
    ob.data.transform(__import__("mathutils").Matrix.Rotation(np.radians(src_info["rot"]), 4, "Z"))

length = src_info.get("length")

if length:
    k = length / max(hi[i] - lo[i] for i in range(3))
    ob.data.transform(__import__("mathutils").Matrix.Diagonal((k, k, k, 1)))
    lo, hi = box(ob)

ob.data.transform(__import__("mathutils").Matrix.Translation((-(lo[0] + hi[0]) / 2, -(lo[1] + hi[1]) / 2, -lo[2])))


def match(n, keys):
    return any(k == n or k in n for k in keys)


def wheel_auto(ob):
    import bmesh

    me = ob.data
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.faces.ensure_lookup_table()
    seen = set()
    comps = []

    for f in bm.faces:
        if f.index in seen:
            continue

        stack, comp = [f], []
        seen.add(f.index)

        while stack:
            g = stack.pop()
            comp.append(g.index)

            for v in g.verts:
                for h in v.link_faces:
                    if h.index not in seen:
                        seen.add(h.index)
                        stack.append(h)

        co = np.array([v.co[:] for i in comp for v in bm.faces[i].verts])
        comps.append((comp, co.min(0), co.max(0)))

    lo, hi = box(ob)
    width = hi[0] - lo[0]
    height = hi[2] - lo[2]
    wheels = []

    for comp, a, b in comps:
        d = b - a
        c = (a + b) / 2
        r = max(d[1], d[2]) / 2

        if 0.18 < d[1] < 1.6 and 0.18 < d[2] < 1.6 and abs(d[1] - d[2]) < 0.2 * max(d[1], d[2]) and c[2] < height * 0.45 and abs(c[0]) > width * 0.22 and d[0] < r * 1.4 and a[2] < r * 0.6:
            wheels.append((a, b))

    pick = set()

    for comp, a, b in comps:
        for wa, wb in wheels:
            pad = np.array([0.02, 0.02, 0.02])

            if np.all(a >= wa - pad) and np.all(b <= wb + pad):
                pick.update(comp)
                break

    bm.free()
    slots = {}

    for p in me.polygons:
        if p.index not in pick:
            continue

        src = me.materials[p.material_index]
        key = p.material_index

        if key not in slots:
            m = src.copy() if src else bpy.data.materials.new("w")
            m.name = (src.name if src else "w") + "_whl"
            me.materials.append(m)
            slots[key] = len(me.materials) - 1

        p.material_index = slots[key]

    print("WHEELAUTO", len(wheels), "wheels", len(pick), "faces")


if src_info.get("shift_y"):
    ob.data.transform(__import__("mathutils").Matrix.Translation((0, src_info["shift_y"], 0)))

if src_info.get("drop_mats"):
    import bmesh

    names = [m.name if m else "" for m in ob.data.materials]
    gone = {i for i, n in enumerate(names) if match(n, src_info["drop_mats"])}
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.material_index in gone], context="FACES")
    bm.to_mesh(ob.data)
    bm.free()

if src_info.get("wheel_auto"):
    wheel_auto(ob)

mats = [m.name if m else "" for m in ob.data.materials]
wheel_keys = cfg.get("wheel_mats", [])
wheel = {i for i, n in enumerate(mats) if wheel_keys and match(n, wheel_keys)}
glass = {i for i, n in enumerate(mats) if match(n, cfg.get("glass", [])) and i not in wheel}
budget = src_info.get("tris", 16000 if air else 18000)
groups = []


def wheel_polys(ob, wheel):
    me = ob.data
    co = np.empty(len(me.vertices) * 3, np.float32)
    me.vertices.foreach_get("co", co)
    co = co.reshape(-1, 3)
    quads = {}

    for p in me.polygons:
        if p.material_index in wheel:
            c = p.center
            quads.setdefault((c.x > 0, c.y > 0), []).extend(p.vertices)

    cyl = []

    for q, vs in quads.items():
        a = co[vs]
        lo, hi = a.min(0), a.max(0)
        c = (lo + hi) / 2
        r = max(hi[2] - lo[2], hi[1] - lo[1]) / 2
        xl, xh = np.percentile(a[:, 0], 3), np.percentile(a[:, 0], 97)
        cyl.append((np.array([(xl + xh) / 2, c[1], c[2]]), r, max((xh - xl) / 2, r * 0.3)))

    out = set()

    for p in me.polygons:
        v = co[list(p.vertices)]

        for c, r, hw in cyl:
            if np.all((v[:, 1] - c[1]) ** 2 + (v[:, 2] - c[2]) ** 2 <= (r * 1.05) ** 2) and np.all(np.abs(v[:, 0] - c[0]) <= hw * 1.35):
                out.add(p.index)
                break

    return out


INSIDE_KEYS = ("interior", "seat", "Banco", "Painel", "console", "steering", "armrest", "Interior", "CPIT", "internal")
inside = {i for i, n in enumerate(mats) if any(k in n for k in INSIDE_KEYS + tuple(src_info.get("inside", []))) and i not in wheel and i not in glass}

if wheel and not air:
    wp = wheel_polys(ob, wheel)
    print("WHEELPOLYS", len(wp))
    groups.append({"name": "wheels", "polys": wp, "tris": src_info.get("wheel_tris", 10000), "error": src_info.get("wheel_error", 0.05), "options": msimp.PERMISSIVE | (msimp.PRUNE if src_info.get("wheel_prune", True) else 0), "protect": not src_info.get("wheel_loose")})
    wheel = set()

if inside:
    groups.append({"name": "inside", "mats": inside, "tris": src_info.get("inside_tris", 2500), "error": 1.0, "options": msimp.PRUNE | msimp.PERMISSIVE})

if wheel:
    groups.append({"name": "wheels", "mats": wheel, "tris": src_info.get("wheel_tris", 10000), "error": src_info.get("wheel_error", 0.0012), "options": msimp.PERMISSIVE if src_info.get("wheel_loose") else 0, "protect": not src_info.get("wheel_loose")})

if glass:
    groups.append({"name": "glass", "mats": glass, "tris": src_info.get("glass_tris", 1600), "error": 0.004, "options": msimp.LOCK_BORDER})

groups.append({"name": "body", "mats": None, "tris": budget, "error": src_info.get("error", 0.03), "options": msimp.PRUNE | msimp.PERMISSIVE})
msimp.reduce(ob, groups)

for mat in bpy.data.materials:
    if not mat.use_nodes:
        continue

    nt = mat.node_tree

    for link in list(nt.links):
        if link.to_node.type == "BSDF_PRINCIPLED" and link.to_socket.name == "Alpha":
            nt.links.remove(link)

    for n in nt.nodes:
        if n.type == "BSDF_PRINCIPLED":
            n.inputs["Alpha"].default_value = 1.0

lo, hi = box(ob)
print("MID", name, len(ob.data.polygons), [round(hi[i] - lo[i], 3) for i in range(3)])
bpy.ops.object.select_all(action="DESELECT")
ob.select_set(True)
bpy.context.view_layer.objects.active = ob
bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", use_selection=True, export_apply=False, export_materials="EXPORT", export_image_format="AUTO", export_normals=True, export_texcoords=True)
print("WROTE", out)
