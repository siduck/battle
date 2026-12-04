import sys

import bmesh
import bpy
import numpy as np
from mathutils import Matrix

args = sys.argv[sys.argv.index("--") + 1 :]
src, geo, out = args[0], args[1], args[2]
g = np.load(geo)
co, sel, drop = g["co"].copy(), g["sel"], g["drop"]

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
print("CUSTOM", me.has_custom_normals)
body.name = "scan"
steer = body.copy()
steer.data = me.copy()
steer.name = "steer"
scene.collection.objects.link(steer)


def remove(ob, mask):
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bm.faces.ensure_lookup_table()
    bmesh.ops.delete(bm, geom=[bm.faces[i] for i in np.where(mask)[0]], context="FACES")
    loose = [v for v in bm.verts if not v.link_faces]
    bmesh.ops.delete(bm, geom=loose, context="VERTS")
    bm.to_mesh(ob.data)
    bm.free()


remove(body, drop | sel)
remove(steer, drop | ~sel)

for ob in (body, steer):
    p = np.array([tuple(v.co) for v in ob.data.vertices])
    print("PART", ob.name, len(ob.data.polygons), p.min(0).round(3), p.max(0).round(3))

bpy.ops.object.select_all(action="SELECT")
bpy.ops.export_scene.gltf(filepath=out, use_selection=True, export_format="GLB", export_yup=True, export_apply=True, export_image_format="AUTO")
print("CLEAN", out)
