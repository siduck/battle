import json
import os
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Matrix

args = sys.argv[sys.argv.index("--") + 1 :]
src, geo, params, out = args[0], args[1], args[2], args[3]
g = np.load(geo)
p = json.load(open(params))
co, keep, sel = g["co"].copy(), g["keep"], g["sel"]

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
scene = bpy.context.scene
body = [o for o in scene.objects if o.type == "MESH"][0]
body.data.transform(body.matrix_world)
body.parent = None
body.matrix_world = Matrix.Identity(4)

for o in [o for o in scene.objects if o.type != "MESH"]:
    bpy.data.objects.remove(o)

me = body.data
assert len(me.vertices) == len(co)
me.vertices.foreach_set("co", co.astype(np.float32).ravel())

if me.has_custom_normals:
    bpy.context.view_layer.objects.active = body
    body.select_set(True)
    bpy.ops.mesh.customdata_custom_splitnormals_clear()

me.update()
flag = me.attributes.new("flag", "INT", "FACE")
flag.data.foreach_set("value", (sel.astype(np.int32) + 2 * (~keep).astype(np.int32)).tolist())
bm = bmesh.new()
bm.from_mesh(me)
layer = bm.faces.layers.int["flag"]
bmesh.ops.delete(bm, geom=[f for f in bm.faces if f[layer] >= 2], context="FACES")

mirror = p.get("mirror")

if mirror is not None:
    seam = float(mirror.get("x", 0.0))
    side = 1 if mirror.get("keep", "pos") == "pos" else -1
    dead = [f for f in bm.faces if (f.calc_center_median().x - seam) * side < 0]
    bmesh.ops.delete(bm, geom=dead, context="FACES")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")

    for v in bm.verts:
        if (v.co.x - seam) * side < mirror.get("snap", 0.004):
            v.co.x = seam

    faces = list(bm.faces)
    dup = bmesh.ops.duplicate(bm, geom=faces)
    new_faces = [e for e in dup["geom"] if isinstance(e, bmesh.types.BMFace)]
    new_verts = [e for e in dup["geom"] if isinstance(e, bmesh.types.BMVert)]

    for v in new_verts:
        v.co.x = 2 * seam - v.co.x

    bmesh.ops.reverse_faces(bm, faces=new_faces)
    skip = []

    for lo, hi in mirror.get("no_copy", []):
        for f in new_faces:
            c = f.calc_center_median()

            if all(lo[i] < c[i] < hi[i] for i in range(3)):
                skip.append(f)

    skip = list(set(skip))
    bmesh.ops.delete(bm, geom=skip, context="FACES")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    on_seam = [v for v in bm.verts if abs(v.co.x - seam) < 1e-6]
    bmesh.ops.remove_doubles(bm, verts=on_seam, dist=1e-5)
    print("MIRROR faces", len(faces), "copied", len(new_faces) - len(skip))

for lo, hi, times, factor in p.get("smooth", []):
    verts = [v for v in bm.verts if all(lo[i] < v.co[i] < hi[i] for i in range(3)) and not v.is_boundary]

    for _ in range(times):
        bmesh.ops.smooth_vert(bm, verts=verts, factor=factor, use_axis_x=True, use_axis_y=True, use_axis_z=True)

    print("SMOOTH", len(verts))

bm.to_mesh(me)
bm.free()

for poly in me.polygons:
    poly.use_smooth = True

body.name = "scan"
steer = body.copy()
steer.data = me.copy()
steer.name = "steer"
scene.collection.objects.link(steer)


def remove(ob, want):
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    layer = bm.faces.layers.int["flag"]
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f[layer] != want], context="FACES")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    bm.to_mesh(ob.data)
    bm.free()
    ob.data.attributes.remove(ob.data.attributes["flag"])


remove(body, 0)
remove(steer, 1)

for ob in [o for o in (body, steer) if len(o.data.vertices)]:
    q = np.array([tuple(v.co) for v in ob.data.vertices])
    print("PART", ob.name, len(ob.data.polygons), q.min(0).round(3), q.max(0).round(3))

if out.endswith(".blend"):
    bpy.ops.wm.save_as_mainfile(filepath=out)
else:
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.export_scene.gltf(filepath=out, use_selection=True, export_format="GLB", export_yup=True, export_apply=True, export_image_format="AUTO")

print("CLEAN", out)
