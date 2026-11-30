import math
import os
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

args = sys.argv[sys.argv.index("--") + 1 :]
out = args[0]
style = args[1] if len(args) > 1 else "pickup"
wagon = style == "carrier"

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene

WB = 3.085
TRACK = 1.56
TYRE_R = 0.39
TYRE_W = 0.265
RIM_R = 0.225
FRONT_Y = -1.56
REAR_Y = FRONT_Y + WB
ARCH_R = 0.47
PAINT = (0.40, 0.47, 0.34) if wagon else (0.72, 0.44, 0.26)

materials = {}


def mat(name, rgb):
    if name in materials:
        return materials[name]

    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bs = m.node_tree.nodes["Principled BSDF"]
    bs.inputs["Base Color"].default_value = (*[c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in rgb], 1)
    bs.inputs["Roughness"].default_value = 0.6
    materials[name] = m

    return m


M = {
    "paint": mat("Paint", PAINT),
    "trim": mat("Trim", (0.05, 0.05, 0.055)),
    "chrome": mat("Chrome", (0.55, 0.56, 0.58)),
    "glass": mat("Glass", (0.05, 0.06, 0.07)),
    "lamp": mat("LampFront", (0.85, 0.86, 0.84)),
    "rear": mat("LampRear", (0.75, 0.06, 0.05)),
    "amber": mat("LampAmber", (0.95, 0.55, 0.08)),
    "inside": mat("Interior", (0.12, 0.12, 0.13)),
    "seat": mat("InteriorSeat", (0.2, 0.19, 0.18)),
    "tyre": mat("Tyre", (0.04, 0.04, 0.045)),
    "rim": mat("Rim", (0.38, 0.39, 0.41)),
    "disc": mat("Disc", (0.3, 0.29, 0.28)),
    "caliper": mat("Caliper", (0.6, 0.1, 0.08)),
    "steel": mat("Steel", (0.22, 0.22, 0.23)),
    "hook": mat("Hook", (0.7, 0.12, 0.08)),
    "plate": mat("Plate", (0.78, 0.77, 0.72)),
    "stripe": mat("Stripe", (0.85, 0.84, 0.8)),
}

objects = []


def new_obj(name, bm, material):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    scene.collection.objects.link(ob)
    me.materials.append(material)
    objects.append(ob)

    return ob


def arc(cx, cz, r, a0, a1, n):
    return [(cx + r * math.cos(a0 + (a1 - a0) * k / n), cz + r * math.sin(a0 + (a1 - a0) * k / n)) for k in range(n + 1)]


def profile(w, zb, zt, rb=0.1, rt=0.14, tumble=0.04, crown=0.02, n=3):
    wt = w - tumble
    pts = [(0.0, zb), (w - rb, zb)]
    pts += arc(w - rb, zb + rb, rb, -math.pi / 2, 0, n)[1:]
    pts += [(w, (zb + zt) * 0.5)]
    pts += arc(wt - rt, zt - rt, rt, 0, math.pi / 2, n)
    pts += [(wt * 0.5, zt + crown * 0.7), (0.0, zt + crown)]

    return pts


def loft(name, sections, material, cap=True):
    bm = bmesh.new()
    rings = []

    for y, pts in sections:
        half = [(x, z) for x, z in pts]
        full = half + [(-x, z) for x, z in reversed(half[1:-1])]
        rings.append([bm.verts.new((x, y, z)) for x, z in full])

    n = len(rings[0])

    for a, b in zip(rings, rings[1:]):
        for k in range(n):
            bm.faces.new((a[k], a[(k + 1) % n], b[(k + 1) % n], b[k]))

    if cap:
        bm.faces.new(rings[0])
        bm.faces.new(list(reversed(rings[-1])))

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])

    return new_obj(name, bm, material)


def rbox(name, center, size, material, radius=0.03, segments=2):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)

    for v in bm.verts:
        v.co = Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2])) + Vector(center)

    ob = new_obj(name, bm, material)

    if radius > 0:
        bev = ob.modifiers.new("b", "BEVEL")
        bev.width = min(radius, min(size) * 0.45)
        bev.segments = segments
        bev.limit_method = "ANGLE"
        apply(ob)

    return ob


def cyl(name, center, radius, depth, axis, material, segs=16, bevel=0.0):
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=segs, radius1=radius, radius2=radius, depth=depth)
    rot = {"x": Matrix.Rotation(math.pi / 2, 4, "Y"), "y": Matrix.Rotation(math.pi / 2, 4, "X"), "z": Matrix.Identity(4)}[axis]
    bmesh.ops.transform(bm, matrix=Matrix.Translation(center) @ rot, verts=bm.verts)
    ob = new_obj(name, bm, material)

    if bevel > 0:
        b = ob.modifiers.new("b", "BEVEL")
        b.width = bevel
        b.segments = 2
        b.limit_method = "ANGLE"
        apply(ob)

    return ob


def apply(ob):
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob

    for m in list(ob.modifiers):
        bpy.ops.object.modifier_apply(modifier=m.name)


def cut(ob, cutter):
    mod = ob.modifiers.new("cut", "BOOLEAN")
    mod.object = cutter
    mod.operation = "DIFFERENCE"
    mod.solver = "EXACT"
    apply(ob)


def cutter_box(center, size):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)

    for v in bm.verts:
        v.co = Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2])) + Vector(center)

    me = bpy.data.meshes.new("cutter")
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new("cutter", me)
    scene.collection.objects.link(ob)

    return ob


def cutter_cyl(center, radius, depth):
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=40, radius1=radius, radius2=radius, depth=depth)
    bmesh.ops.transform(bm, matrix=Matrix.Translation(center) @ Matrix.Rotation(math.pi / 2, 4, "Y"), verts=bm.verts)
    me = bpy.data.meshes.new("cutter")
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new("cutter", me)
    scene.collection.objects.link(ob)

    return ob


def drop(ob):
    bpy.data.objects.remove(ob)


def front_sections():
    rows = [
        (-2.60, 0.80, 0.50, 0.95, 0.10, 0.10),
        (-2.54, 0.87, 0.44, 1.02, 0.11, 0.12),
        (-2.40, 0.91, 0.42, 1.07, 0.11, 0.13),
        (-2.10, 0.925, 0.41, 1.10, 0.11, 0.14),
        (-1.50, 0.93, 0.41, 1.12, 0.11, 0.14),
        (-1.00, 0.93, 0.41, 1.14, 0.11, 0.14),
        (-0.40, 0.93, 0.41, 1.16, 0.11, 0.14),
        (0.20, 0.93, 0.41, 1.17, 0.11, 0.14),
        (0.86, 0.925, 0.41, 1.17, 0.11, 0.14),
    ]

    return [(y, profile(w, zb, zt, rb, rt, crown=0.025 if y < -1.0 else 0.01)) for y, w, zb, zt, rb, rt in rows]


def bed_sections():
    rows = [(0.88, 0.925, 0.41, 1.15), (1.7, 0.925, 0.41, 1.15), (2.45, 0.92, 0.42, 1.14), (2.62, 0.90, 0.44, 1.12)]

    return [(y, profile(w, zb, zt, 0.1, 0.06, tumble=0.01, crown=0.0)) for y, w, zb, zt in rows]


def cabin_sections():
    rows = [
        (-1.16, 0.90, 1.14, 1.17, 0.03),
        (-0.86, 0.89, 1.14, 1.47, 0.07),
        (-0.58, 0.88, 1.14, 1.75, 0.12),
        (-0.36, 0.875, 1.14, 1.81, 0.13),
        (0.40, 0.87, 1.14, 1.81, 0.13),
        (0.84, 0.865, 1.14, 1.80, 0.12),
        (0.86, 0.86, 1.14, 1.78, 0.11),
    ] if not wagon else [
        (-1.16, 0.90, 1.14, 1.17, 0.03),
        (-0.86, 0.89, 1.14, 1.47, 0.07),
        (-0.58, 0.88, 1.14, 1.75, 0.12),
        (-0.36, 0.875, 1.14, 1.82, 0.13),
        (1.80, 0.87, 1.14, 1.83, 0.13),
        (2.40, 0.865, 1.14, 1.80, 0.12),
        (2.52, 0.85, 1.14, 1.72, 0.10),
    ]
    out = []

    for y, w, zb, zt, rt in rows:
        pts = [(0.0, zb), (w, zb)]
        pts += [(w - 0.03, zb + (zt - zb) * 0.3), (w - 0.09, zb + (zt - zb) * 0.75)]
        pts += arc(w - 0.12 - rt, zt - rt, rt, 0, math.pi / 2, 3)
        pts += [(0.0, zt + 0.015)]
        out.append((y, pts))

    return out


body = loft("body_front", front_sections(), M["paint"])
bed = loft("bed", bed_sections() if not wagon else [(y, profile(w, zb, zt, 0.1, 0.1, tumble=0.01, crown=0.0)) for y, w, zb, zt in ((0.88, 0.925, 0.41, 1.17), (2.40, 0.92, 0.42, 1.16), (2.60, 0.89, 0.46, 1.13))], M["paint"])
cab = loft("cabin", cabin_sections(), M["paint"])

for y in (FRONT_Y, REAR_Y):
    c = cutter_cyl((0, y, TYRE_R), ARCH_R, 2.4)
    cut(body if y < 0 else bed, c)
    drop(c)

if not wagon:
    c = cutter_box((0, 1.75, 1.35), (1.66, 1.62, 0.94))
    cut(bed, c)
    drop(c)
c = cutter_box((0, -2.60, 0.76), (1.0, 0.12, 0.26))
cut(body, c)
drop(c)

for side in (1, -1):
    c = cutter_box((side * 0.70, -2.55, 0.95), (0.34, 0.14, 0.12))
    cut(body, c)
    drop(c)

for ob in (cab,):
    me = ob.data

    for p in me.polygons:
        c = p.center
        n = p.normal
        x = abs(c.x)

        if c.z < 1.20 or c.z > 1.70:
            continue

        side = abs(n.z) < 0.5 and abs(n.x) > 0.6
        front = n.y < -0.35 and c.y < -0.5 and x < 0.74
        pillars = abs(c.y + 0.06) < 0.06 or c.y < -0.62 or (c.y > 0.80 and not wagon) or (wagon and (abs(c.y - 1.0) < 0.07 or c.y > 2.36))
        back = wagon and n.y > 0.45 and c.y > 2.3 and x < 0.66 and c.z < 1.68

        if (side and not pillars) or front or back:
            p.material_index = 1

    me.materials.append(M["glass"])


def flare(y, side):
    bm = bmesh.new()
    segs = 14
    prof = [(0.0, 0.0), (0.07, 0.0), (0.085, 0.03), (0.07, 0.075), (0.0, 0.085)]
    rings = []

    for k in range(segs + 1):
        a = math.radians(-8 + 196 * k / segs)
        ca, sa = math.cos(a), math.sin(a)
        ring = []

        for dx, dr in prof:
            r = ARCH_R + dr - 0.02
            ring.append(bm.verts.new((side * (0.905 + dx), y - ca * r, TYRE_R + sa * r)))

        rings.append(ring)

    for a, b in zip(rings, rings[1:]):
        for k in range(len(prof) - 1):
            f = bm.faces.new((a[k], a[k + 1], b[k + 1], b[k]))

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])

    return new_obj(f"flare{y}{side}", bm, M["trim"])


for y in (FRONT_Y, REAR_Y):
    for side in (1, -1):
        flare(y, side)

rbox("bumper_f", (0, -2.60, 0.52), (1.90, 0.22, 0.24), M["trim"], 0.06, 3)
rbox("skid", (0, -2.50, 0.40), (1.1, 0.30, 0.06), M["steel"], 0.02)
rbox("bumper_r", (0, 2.64, 0.53), (1.88, 0.16, 0.20), M["trim"], 0.05, 3)
rbox("step_r", (0, 2.70, 0.50), (0.6, 0.12, 0.05), M["steel"], 0.015)
rbox("winch", (0, -2.73, 0.52), (0.48, 0.12, 0.14), M["steel"], 0.03)
cyl("winch_drum", (0, -2.74, 0.52), 0.06, 0.40, "x", M["trim"], 14)

for side in (1, -1):
    rbox(f"hook{side}", (side * 0.55, -2.74, 0.42), (0.05, 0.08, 0.08), M["hook"], 0.015)
    cyl(f"fog{side}", (side * 0.72, -2.715, 0.55), 0.055, 0.03, "y", M["lamp"], 14)
    rbox(f"step{side}", (side * 0.98, -0.25, 0.43), (0.14, 1.9, 0.05), M["trim"], 0.02)
    rbox(f"rail{side}", (side * 0.68, 0.25, 1.84), (0.05, 1.1, 0.04), M["trim"], 0.015)

for k in range(5):
    rbox(f"grille{k}", (0, -2.60, 0.67 + k * 0.052), (0.96, 0.04, 0.022), M["chrome" if k % 2 == 0 else "trim"], 0.008)

rbox("grille_back", (0, -2.565, 0.76), (0.98, 0.02, 0.26), M["trim"], 0)

for side in (1, -1):
    x = side * 0.70
    rbox(f"lamp_house{side}", (x, -2.54, 0.95), (0.33, 0.05, 0.11), M["chrome"], 0.012)
    cyl(f"proj_a{side}", (x - side * 0.08, -2.57, 0.95), 0.038, 0.03, "y", M["lamp"], 16)
    cyl(f"proj_b{side}", (x + side * 0.05, -2.57, 0.95), 0.032, 0.03, "y", M["lamp"], 16)
    rbox(f"drl{side}", (x, -2.57, 0.905), (0.28, 0.02, 0.012), M["lamp"], 0)
    rbox(f"ind{side}", (side * 0.86, -2.53, 0.95), (0.05, 0.04, 0.08), M["amber"], 0.01)
    rbox(f"tail{side}", (side * 0.905, 2.60, 0.96), (0.05, 0.08, 0.30), M["rear"], 0.015)
    rbox(f"tail_rev{side}", (side * 0.905, 2.605, 0.86), (0.051, 0.07, 0.07), M["lamp"], 0.01)
    rbox(f"mirror_arm{side}", (side * 0.97, -0.95, 1.22), (0.12, 0.05, 0.04), M["trim"], 0.01)
    rbox(f"mirror{side}", (side * 1.07, -0.95, 1.27), (0.08, 0.13, 0.17), M["trim"], 0.03)
    rbox(f"mirror_glass{side}", (side * 1.07, -0.88, 1.27), (0.065, 0.005, 0.14), M["glass"], 0)

    for y in (-0.62, 0.30):
        rbox(f"handle{side}{y}", (side * 0.935, y, 1.06), (0.02, 0.14, 0.035), M["trim"], 0.008)

    for y in (-1.12, -0.10, 0.82):
        rbox(f"seam{side}{y}", (side * 0.93, y, 0.80), (0.006, 0.006, 0.70), M["trim"], 0)

    rbox(f"seam_low{side}", (side * 0.93, -0.25, 0.47), (0.006, 1.45, 0.006), M["trim"], 0)
    rbox(f"stripe{side}", (side * 0.931, 0.2, 0.92), (0.004, 3.4, 0.07), M["stripe"], 0)

for side in (1, -1):
    rbox(f"bpillar{side}", (side * 0.855, -0.08, 1.44), (0.05, 0.15, 0.52), M["trim"], 0.012)
    rbox(f"cpillar{side}", (side * 0.85, 0.80 if not wagon else 1.0, 1.44), (0.05, 0.16, 0.52), M["trim"], 0.012)

    if wagon:
        rbox(f"dpillar{side}", (side * 0.84, 2.36, 1.43), (0.05, 0.22, 0.50), M["paint"], 0.012)

if not wagon:
    rbox("rear_glass", (0, 0.868, 1.50), (1.10, 0.01, 0.30), M["glass"], 0)
rbox("hood_seam_l", (0.62, -1.80, 1.135), (0.006, 1.40, 0.006), M["trim"], 0)
rbox("hood_seam_r", (-0.62, -1.80, 1.135), (0.006, 1.40, 0.006), M["trim"], 0)
rbox("hood_seam_b", (0, -1.08, 1.165), (1.24, 0.006, 0.006), M["trim"], 0)
rbox("tailgate_seam", (0, 2.615, 0.62), (1.6, 0.006, 0.006), M["trim"], 0)
rbox("tailgate_handle", (0, 2.62, 1.05), (0.22, 0.02, 0.05), M["trim"], 0.01)
rbox("plate_r", (0, 2.72, 0.53), (0.42, 0.01, 0.12), M["plate"], 0)
rbox("plate_f", (0, -2.715, 0.40), (0.42, 0.01, 0.11), M["plate"], 0)
rbox("lightbar", (0, -0.40, 1.86 if not wagon else 1.93), (1.3, 0.14, 0.07), M["trim"], 0.02)

for k in range(6 if not wagon else 0):
    rbox(f"beacon{k}", (-0.55 + k * 0.22, -0.475, 1.86), (0.16, 0.02, 0.05), M["amber"], 0)

if not wagon:
    rbox("bed_floor", (0, 1.75, 0.885), (1.64, 1.6, 0.02), M["steel"], 0)

    for k in range(6):
        rbox(f"bed_rib{k}", (-0.65 + k * 0.26, 1.75, 0.9), (0.05, 1.58, 0.02), M["steel"], 0)

    cyl("spare", (0, 1.40, 1.05), 0.36, 0.25, "x", mat("Spare", (0.04, 0.04, 0.045)), 24, 0.03)
    cyl("spare_rim", (0.13, 1.40, 1.05), 0.2, 0.02, "x", mat("SpareHub", (0.38, 0.39, 0.41)), 16)

    for side in (1, -1):
        rbox(f"jerry{side}", (side * 0.55, 2.25, 1.10), (0.18, 0.36, 0.42), mat("Jerry", (0.2, 0.32, 0.18)), 0.03)
else:
    cyl("spare", (0, 2.75, 0.95), 0.36, 0.24, "y", mat("Spare", (0.04, 0.04, 0.045)), 24, 0.03)
    cyl("spare_rim", (0, 2.875, 0.95), 0.2, 0.02, "y", mat("SpareHub", (0.38, 0.39, 0.41)), 16)
    for side in (1, -1):
        rbox(f"rack_rail{side}", (side * 0.66, 1.0, 1.90), (0.04, 2.6, 0.04), M["trim"], 0.012)

    for k in range(6):
        rbox(f"rack_bar{k}", (0, -0.15 + k * 0.46, 1.91), (1.34, 0.04, 0.025), M["trim"], 0.008)
    rbox("rear_seat2", (0, 1.6, 0.68), (1.36, 0.5, 0.14), M["seat"], 0.05)
    rbox("rear_back2", (0, 1.85, 0.98), (1.36, 0.10, 0.52), M["seat"], 0.04)
    rbox("cargo", (0, 2.1, 0.55), (1.7, 0.8, 0.02), M["inside"], 0)

rbox("dash", (0, -0.92, 1.10), (1.50, 0.40, 0.16), M["inside"], 0.04)
rbox("console", (0, -0.45, 0.75), (0.24, 0.9, 0.22), M["inside"], 0.03)

for side in (1, -1):
    rbox(f"seat{side}", (side * 0.37, -0.35, 0.68), (0.50, 0.52, 0.14), M["seat"], 0.05)
    rbox(f"back{side}", (side * 0.37, -0.10, 0.98), (0.50, 0.14, 0.58), M["seat"], 0.05)
    rbox(f"head{side}", (side * 0.37, -0.09, 1.34), (0.26, 0.10, 0.16), M["seat"], 0.04)

rbox("rear_seat", (0, 0.42, 0.68), (1.36, 0.28, 0.14), M["seat"], 0.05)
rbox("rear_back", (0, 0.70, 0.98), (1.36, 0.10, 0.52), M["seat"], 0.04)
rbox("floor", (0, -0.15, 0.52), (1.70, 1.9, 0.02), M["inside"], 0)
bpy.ops.mesh.primitive_torus_add(major_radius=0.18, minor_radius=0.022, major_segments=20, minor_segments=6, location=(-0.37, -0.70, 1.17), rotation=(math.radians(62), 0, 0))
sw = bpy.context.active_object
sw.data.materials.append(M["inside"])
objects.append(sw)


def wheel(name, at, rear=False):
    bm = bmesh.new()
    segs = 32
    hw = TYRE_W / 2
    prof = [(-hw * 0.9, RIM_R + 0.01), (-hw, RIM_R + 0.05), (-hw, TYRE_R - 0.06), (-hw * 0.85, TYRE_R - 0.012), (-hw * 0.55, TYRE_R), (hw * 0.55, TYRE_R), (hw * 0.85, TYRE_R - 0.012), (hw, TYRE_R - 0.06), (hw, RIM_R + 0.05), (hw * 0.9, RIM_R + 0.01)]
    rings = []

    for k in range(segs):
        a = 2 * math.pi * k / segs
        rings.append([bm.verts.new((x, math.cos(a) * r, math.sin(a) * r)) for x, r in prof])

    for k in range(segs):
        a, b = rings[k], rings[(k + 1) % segs]

        for j in range(len(prof) - 1):
            bm.faces.new((a[j], b[j], b[j + 1], a[j + 1]))

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bmesh.ops.reverse_faces(bm, faces=bm.faces[:])
    tyre = new_obj(name + "_tyre", bm, M["tyre"])

    bm = bmesh.new()
    rprof = [(-hw * 0.95, RIM_R + 0.012), (-hw * 0.95, RIM_R), (-hw * 0.6, RIM_R - 0.012), (hw * 0.7, RIM_R - 0.012), (hw * 0.95, RIM_R), (hw * 0.95, RIM_R + 0.012)]
    rings = []

    for k in range(segs):
        a = 2 * math.pi * k / segs
        rings.append([bm.verts.new((x, math.cos(a) * r, math.sin(a) * r)) for x, r in rprof])

    for k in range(segs):
        a, b = rings[k], rings[(k + 1) % segs]

        for j in range(len(rprof) - 1):
            bm.faces.new((a[j], b[j], b[j + 1], a[j + 1]))

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bmesh.ops.reverse_faces(bm, faces=bm.faces[:])
    rim = new_obj(name + "_rim", bm, M["rim"])
    parts = [tyre, rim]
    face = -hw * 0.55
    parts.append(cyl(name + "_hub", (face, 0, 0), 0.07, 0.05, "x", M["rim"], 16, 0.01))
    parts.append(cyl(name + "_cap", (face - 0.03, 0, 0), 0.035, 0.02, "x", M["chrome"], 12))

    for k in range(6):
        a = 2 * math.pi * k / 6
        sp = rbox(name + f"_spoke{k}", (face + 0.005, 0, (0.07 + RIM_R) / 2), (0.035, 0.05, RIM_R - 0.07), M["rim"], 0.01)
        sp.data.transform(Matrix.Rotation(a, 4, "X"))

    for k in range(6):
        a = 2 * math.pi * (k + 0.5) / 6
        cyl(name + f"_nut{k}", (face - 0.02, math.cos(a) * 0.045, math.sin(a) * 0.045), 0.009, 0.015, "x", M["chrome"], 6)

    parts.append(cyl(name + "_disc", (hw * 0.15, 0, 0), RIM_R * 0.8, 0.025, "x", M["disc"], 24))
    cal = rbox(name + "_caliper", (hw * 0.1, 0, RIM_R * 0.62), (0.06, 0.12, 0.08), M["caliper"], 0.015)
    cal.data.transform(Matrix.Rotation(math.radians(35 if not rear else 145), 4, "X"))

    group = [o for o in objects if o.name.startswith(name)]

    for o in group:
        o.data.transform(Matrix.Translation(at))

    return group


for y in (FRONT_Y, REAR_Y):
    for side in (1, -1):
        for o in wheel(f"w{y:+.2f}{side}", (side * TRACK / 2, y, TYRE_R), rear=y > 0):
            if side > 0:
                c = Matrix.Translation((side * TRACK / 2, y, TYRE_R))
                o.data.transform(c @ Matrix.Rotation(math.pi, 4, "Z") @ c.inverted())

for o in objects:
    if o.type != "MESH":
        continue

    for p in o.data.polygons:
        p.use_smooth = True

bpy.ops.object.select_all(action="DESELECT")

for o in objects:
    if o.name in bpy.data.objects:
        o.select_set(True)

bpy.context.view_layer.objects.active = objects[0]
bpy.ops.object.join()
joined = bpy.context.view_layer.objects.active
joined.name = "pickup"

try:
    bpy.ops.object.shade_smooth_by_angle(angle=math.radians(38))
except (AttributeError, RuntimeError):
    pass

bm = bmesh.new()
bm.from_mesh(joined.data)
bmesh.ops.triangulate(bm, faces=bm.faces[:])
bm.to_mesh(joined.data)
bm.free()
print("PICKUP tris", len(joined.data.polygons), [round(v, 3) for v in joined.dimensions])
os.makedirs(os.path.dirname(out), exist_ok=True)
bpy.ops.export_scene.gltf(filepath=out, use_selection=True, export_format="GLB", export_yup=True, export_apply=True)
print("DONE", out)
