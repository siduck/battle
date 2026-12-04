import math
import sys

import bpy
import numpy as np
from mathutils import Matrix

args = sys.argv[sys.argv.index("--") + 1 :]
src, out, length = args[0], args[1], float(args[2])

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
o = [o for o in bpy.context.scene.objects if o.type == "MESH"][0]
me = o.data
me.transform(o.matrix_world)
co = np.array([tuple(v.co) for v in me.vertices])
span = co.max(0) - co.min(0)

if span[0] > span[1]:
    co = co @ np.array(Matrix.Rotation(math.radians(90), 3, "Z")).T

co[:, :2] *= -1
k = length / (co[:, 1].max() - co[:, 1].min())
co *= k
lo, hi = co.min(0), co.max(0)
co -= [(lo[0] + hi[0]) / 2, (lo[1] + hi[1]) / 2, lo[2]]
img = me.materials[0].node_tree.nodes["Image Texture"].image if "Image Texture" in me.materials[0].node_tree.nodes else [n for n in me.materials[0].node_tree.nodes if n.type == "TEX_IMAGE"][0].image
w, h = img.size
px = np.empty(w * h * 4, np.float32)
img.pixels.foreach_get(px)
px = px.reshape(h, w, 4)
uv = me.uv_layers[0].data
faces = np.array([list(p.vertices) for p in me.polygons])
fuv = np.array([[tuple(uv[i].uv) for i in p.loop_indices] for p in me.polygons]).mean(1) % 1
col = px[(fuv[:, 1] * h).astype(int).clip(0, h - 1), (fuv[:, 0] * w).astype(int).clip(0, w - 1), :3]
np.savez(out, co=co, faces=faces, col=col)
print("DUMP", co.min(0), co.max(0), len(faces))
