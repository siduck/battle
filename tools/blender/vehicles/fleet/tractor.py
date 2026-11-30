import math
import os
import sys

import bpy
from mathutils import Matrix

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
args = sys.argv[sys.argv.index("--") + 1 :]
out = args[0]

bpy.ops.wm.read_factory_settings(use_empty=True)

import vparts as V

V.set_paint((0.30, 0.46, 0.42))
M = V.M
yellow = V.mat("RimPaint", (0.78, 0.62, 0.14))
M["rim"].node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.2, 0.2, 0.21, 1)
roof = V.mat("Roof", (0.82, 0.8, 0.74))

FRONT = (-1.081, 0.84, 0.414, 0.28, 0.25)
REAR = (1.229, 1.03, 0.79, 0.46, 0.47)

hood = [
    (-1.95, V.profile(0.36, 0.62, 1.18, 0.08, 0.12, tumble=0.0, crown=0.02)),
    (-1.85, V.profile(0.42, 0.58, 1.26, 0.08, 0.14, tumble=0.02, crown=0.03)),
    (-1.0, V.profile(0.44, 0.56, 1.32, 0.08, 0.15, tumble=0.02, crown=0.03)),
    (0.30, V.profile(0.46, 0.56, 1.38, 0.08, 0.15, tumble=0.02, crown=0.02)),
]
V.loft("hood", hood, M["paint"])

for k in range(6):
    V.rbox(f"grille{k}", (0, -1.97, 0.72 + k * 0.08), (0.62, 0.03, 0.035), M["trim"], 0.006)

V.rbox("grille_back", (0, -1.94, 0.92), (0.64, 0.02, 0.5), M["trim"], 0)

for side in (1, -1):
    V.cyl(f"head{side}", (side * 0.25, -1.96, 1.12), 0.06, 0.04, "y", M["lamp"], 16)
    V.rbox(f"head_house{side}", (side * 0.25, -1.94, 1.12), (0.17, 0.05, 0.15), M["chrome"], 0.015)

    for k in range(5):
        V.rbox(f"vent{side}{k}", (side * 0.445, -1.5 + k * 0.12, 1.05), (0.01, 0.06, 0.24), M["trim"], 0)

V.rbox("weights", (0, -2.10, 0.70), (0.9, 0.28, 0.42), M["steel"], 0.03)

for k in range(4):
    V.rbox(f"weight_seam{k}", (-0.34 + k * 0.226, -2.245, 0.70), (0.01, 0.01, 0.40), M["trim"], 0)

V.rbox("axle_f", (0, FRONT[0], FRONT[2]), (1.4, 0.14, 0.14), M["steel"], 0.02)
V.rbox("frame", (0, -0.6, 0.52), (0.6, 2.6, 0.18), M["steel"], 0.03)

for side in (1, -1):
    V.rbox(f"guard_f{side}", (side * FRONT[1], FRONT[0], FRONT[2] + 0.48), (0.32, 0.72, 0.03), M["trim"], 0.015)

V.cyl("exhaust", (0.30, -0.35, 1.95), 0.05, 1.20, "z", M["steel"], 12)
V.cyl("exhaust_guard", (0.30, -0.35, 1.75), 0.07, 0.5, "z", M["trim"], 12)
V.cyl("filter", (-0.30, -0.35, 1.62), 0.09, 0.45, "z", M["trim"], 14, 0.01)
V.cyl("tank", (-0.42, 0.55, 0.85), 0.2, 0.5, "y", M["paint"], 16, 0.02)

CY0, CY1 = 0.25, 1.30
CZ0, CZ1 = 1.38, 2.62
CX = 0.66

V.rbox("platform", (0, (CY0 + CY1) / 2, CZ0 - 0.04), (1.5, CY1 - CY0 + 0.1, 0.08), M["steel"], 0.015)

for sx in (1, -1):
    for y in (CY0, CY1):
        V.rbox(f"post{sx}{y}", (sx * CX, y, (CZ0 + CZ1) / 2), (0.06, 0.06, CZ1 - CZ0), M["trim"], 0.012)

    V.rbox(f"glass_side{sx}", (sx * CX, (CY0 + CY1) / 2, (CZ0 + CZ1) / 2 + 0.15), (0.012, CY1 - CY0 - 0.06, CZ1 - CZ0 - 0.3), M["glass"], 0)
    V.rbox(f"door_frame{sx}", (sx * (CX + 0.008), (CY0 + CY1) / 2, CZ0 + 0.28), (0.02, CY1 - CY0 - 0.06, 0.03), M["trim"], 0)
    V.rbox(f"handle{sx}", (sx * (CX + 0.02), CY1 - 0.15, CZ0 + 0.55), (0.02, 0.03, 0.14), M["trim"], 0.006)
    V.rbox(f"mirror_arm{sx}", (sx * (CX + 0.15), CY0, CZ1 - 0.25), (0.3, 0.03, 0.03), M["trim"], 0)
    V.rbox(f"mirror{sx}", (sx * (CX + 0.3), CY0, CZ1 - 0.35), (0.04, 0.12, 0.2), M["trim"], 0.02)

    for k in range(4):
        V.rbox(f"step{sx}{k}", (sx * (CX + 0.12), CY0 + 0.15, 0.55 + k * 0.22), (0.18, 0.22, 0.03), M["steel"], 0.008)

for y in (CY0, CY1):
    V.rbox(f"glass_end{y}", (0, y, (CZ0 + CZ1) / 2 + 0.15), (2 * CX - 0.06, 0.012, CZ1 - CZ0 - 0.3), M["glass"], 0)
    V.rbox(f"rail_end{y}", (0, y, CZ0 + 0.28), (2 * CX - 0.06, 0.03, 0.03), M["trim"], 0)

V.rbox("roof", (0, (CY0 + CY1) / 2, CZ1 + 0.06), (2 * CX + 0.24, CY1 - CY0 + 0.32, 0.12), roof, 0.05, 3)

for sx in (1, -1):
    for y in (CY0 - 0.12, CY1 + 0.12):
        V.rbox(f"work{sx}{y}", (sx * 0.5, y, CZ1 + 0.03), (0.12, 0.05, 0.08), M["lamp"], 0.01)

V.rbox("beacon_base", (0.45, 1.0, CZ1 + 0.14), (0.1, 0.1, 0.04), M["trim"], 0)
V.cyl("beacon", (0.45, 1.0, CZ1 + 0.21), 0.05, 0.1, "z", M["amber"], 12)
V.rbox("seat", (0, 0.95, CZ0 + 0.22), (0.5, 0.45, 0.14), M["seat"], 0.05)
V.rbox("seat_back", (0, 1.15, CZ0 + 0.5), (0.5, 0.1, 0.5), M["seat"], 0.04)
V.rbox("dash", (0, 0.40, CZ0 + 0.45), (0.5, 0.2, 0.5), M["inside"], 0.03)
V.cyl("column", (0, 0.5, CZ0 + 0.75), 0.03, 0.35, "z", M["inside"], 8)
bpy.ops.mesh.primitive_torus_add(major_radius=0.18, minor_radius=0.02, major_segments=20, minor_segments=6, location=(0, 0.55, CZ0 + 0.92), rotation=(math.radians(35), 0, 0))
sw = bpy.context.active_object
sw.data.materials.append(M["inside"])
V.objects.append(sw)

for sx in (1, -1):
    bm = V.bmesh.new()
    segs = 16
    rings = []

    for k in range(segs + 1):
        a = math.radians(-10 + 200 * k / segs)
        ca, sa = math.cos(a), math.sin(a)
        ring = []

        for x in (sx * (REAR[1] - REAR[3] * 0.62), sx * (REAR[1] + REAR[3] * 0.62)):
            for dr in (0.0, 0.05):
                r = REAR[2] + 0.1 + dr
                ring.append(bm.verts.new((x, REAR[0] - ca * r, REAR[2] + sa * r)))

        rings.append(ring)

    for a, b in zip(rings, rings[1:]):
        for i, j in ((0, 2), (3, 1), (1, 0), (2, 3)):
            bm.faces.new((a[i], a[j], b[j], b[i]))

    V.bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    V.new_obj(f"fender{sx}", bm, M["paint"])
    V.rbox(f"tail{sx}", (sx * REAR[1], REAR[0] + 0.55, REAR[2] + 0.75), (0.08, 0.05, 0.1), M["rear"], 0.01)

for sx in (1, -1):
    V.rbox(f"link{sx}", (sx * 0.35, 1.75, 0.55), (0.06, 0.8, 0.08), M["steel"], 0.015)
    V.rbox(f"lift{sx}", (sx * 0.3, 1.55, 0.9), (0.05, 0.08, 0.6), M["steel"], 0.01)

V.rbox("toplink", (0, 1.65, 1.15), (0.06, 0.6, 0.07), M["steel"], 0.015)
V.cyl("pto", (0, 1.62, 0.62), 0.05, 0.25, "y", M["steel"], 10)
V.rbox("drawbar", (0, 1.85, 0.42), (0.18, 0.6, 0.06), M["hook"], 0.015)

for (y, x, r, w, rr), lugs, rear in ((FRONT, 22, False), (REAR, 26, True)):
    for side in (1, -1):
        for o in V.wheel(f"w{y:+.2f}{side}", (side * x, y, r), rear=rear, tyre_r=r, tyre_w=w, rim_r=rr, spokes=8, lugs=lugs):
            if side > 0:
                c = Matrix.Translation((side * x, y, r))
                o.data.transform(c @ Matrix.Rotation(math.pi, 4, "Z") @ c.inverted())

V.finish(out)
