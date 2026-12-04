import json
import math
import os
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector

args = sys.argv[sys.argv.index("--") + 1 :]
src, out = args[0], args[1]
cfg = json.loads(os.environ.get("XSR", "{}"))
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
bpy.ops.import_scene.gltf(filepath=src)
ob = [o for o in scene.objects if o.type == "MESH"][0]
ob.data = ob.data.copy()
ob.data.transform(ob.matrix_world)
ob.parent = None
ob.matrix_world = Matrix.Identity(4)

for o in [o for o in scene.objects if o.type != "MESH"]:
    bpy.data.objects.remove(o)

me = ob.data
me.transform(Matrix.Rotation(math.radians(cfg.get("roll", 0)), 4, "Y") @ Matrix.Rotation(math.radians(cfg.get("yaw", 0)), 4, "Z"))
co = np.array([tuple(v.co) for v in me.vertices])
lo = co.min(0)
me.transform(Matrix.Translation((0, 0, -lo[2])))
print("SIZE", np.round(co.max(0) - co.min(0), 3))


def centres():
    return np.array([tuple(p.center) for p in me.polygons])


def inside(c, box):
    a, b = np.array(box[0]), np.array(box[1])

    return np.all((c >= a) & (c <= b), axis=1)


def delete(mask, label):
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.faces.ensure_lookup_table()
    bmesh.ops.delete(bm, geom=[bm.faces[i] for i in np.where(mask)[0]], context="FACES")
    bm.to_mesh(me)
    bm.free()
    print("DROP", label, int(mask.sum()))


for i, box in enumerate(cfg.get("drop", [])):
    delete(inside(centres(), box), f"box{i}")


def small_islands(limit):
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.faces.ensure_lookup_table()
    seen = np.zeros(len(bm.faces), bool)
    kill = []

    for f in bm.faces:
        if seen[f.index]:
            continue

        stack, group = [f], []
        seen[f.index] = True

        while stack:
            g = stack.pop()
            group.append(g.index)

            for e in g.edges:
                for n in e.link_faces:
                    if not seen[n.index]:
                        seen[n.index] = True
                        stack.append(n)

        if len(group) < limit:
            kill += group

    bm.free()
    mask = np.zeros(len(me.polygons), bool)
    mask[kill] = True

    return mask


delete(small_islands(cfg.get("islands", 40)), "islands")
steer = cfg.get("steer")

if steer:
    head = Vector(steer["head"])
    rake = math.radians(steer["rake"])
    axis = Vector((0, math.sin(rake), math.cos(rake)))
    c = centres()
    rel = c - np.array(head)
    ahead = -(rel[:, 1] * math.cos(rake) - rel[:, 2] * math.sin(rake))
    pick = (ahead > steer["ahead"]) & (c[:, 2] > steer["zmin"])

    for box in steer.get("add", []):
        pick |= inside(c, box)

    for box in steer.get("keep", []):
        pick &= ~inside(c, box)

    bm = bmesh.new()
    bm.from_mesh(me)
    bm.faces.ensure_lookup_table()
    bm.edges.ensure_lookup_table()
    seams = [e for e in bm.edges if len(e.link_faces) == 2 and pick[e.link_faces[0].index] != pick[e.link_faces[1].index]]
    bmesh.ops.split_edges(bm, edges=seams)
    bm.faces.ensure_lookup_table()
    verts = {v for i in np.where(pick)[0] for v in bm.faces[i].verts}
    rot = Matrix.Rotation(math.radians(steer["angle"]), 4, axis)

    for v in verts:
        v.co = head + rot @ (v.co - head)

    layer = bm.faces.layers.int.new("steer")

    for i in np.where(pick)[0]:
        bm.faces[i][layer] = 1

    bm.to_mesh(me)
    bm.free()
    print("STEER faces", int(pick.sum()), "verts", len(verts))

for rule in cfg.get("smooth", []):
    bm = bmesh.new()
    bm.from_mesh(me)
    a, b = np.array(rule["box"][0]), np.array(rule["box"][1])
    verts = [v for v in bm.verts if np.all((np.array(v.co) >= a) & (np.array(v.co) <= b)) and not v.is_boundary]

    for _ in range(rule.get("repeat", 4)):
        bmesh.ops.smooth_vert(bm, verts=verts, factor=rule.get("factor", 0.5), use_axis_x=True, use_axis_y=True, use_axis_z=True)

    bm.to_mesh(me)
    bm.free()
    print("SMOOTH", len(verts))


def material(name, colour, rough):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = [n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED"][0]
    bsdf.inputs["Base Color"].default_value = (*colour, 1)
    bsdf.inputs["Roughness"].default_value = rough

    return m


def sweep(name, path, radius, mat, sides=12):
    bm = bmesh.new()
    path = [Vector(q) for q in path]
    radii = radius if isinstance(radius, list) else [radius] * len(path)
    rows = []

    for i, q in enumerate(path):
        t = (path[min(i + 1, len(path) - 1)] - path[max(i - 1, 0)]).normalized()
        side = t.cross(Vector((0, 0, 1)))

        if side.length < 1e-4:
            side = t.cross(Vector((0, 1, 0)))

        side.normalize()
        up = side.cross(t).normalized()
        rows.append([bm.verts.new(q + (side * math.cos(k / sides * math.tau) + up * math.sin(k / sides * math.tau)) * radii[i]) for k in range(sides)])

    for r0, r1 in zip(rows, rows[1:]):
        for k in range(sides):
            f = bm.faces.new((r0[k], r0[(k + 1) % sides], r1[(k + 1) % sides], r1[k]))
            f.smooth = True

    bm.faces.new(rows[0][::-1])
    bm.faces.new(rows[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    m = bpy.data.meshes.new(name)
    bm.to_mesh(m)
    bm.free()
    m.materials.append(mat)
    m.uv_layers.new(name="UVMap")
    o = bpy.data.objects.new(name, m)
    scene.collection.objects.link(o)

    return o


for i, box in enumerate(cfg.get("drop_after", [])):
    delete(inside(centres(), box), f"after{i}")

for i, (a, b, ra, rb) in enumerate(cfg.get("arms", [])):
    arm = material("arm", (0.03, 0.031, 0.034), 0.35)
    sweep(f"arm{i}", [a, [(u + v) / 2 for u, v in zip(a, b)], b], [ra, (ra + rb) / 2, rb], arm, 10)

bar = cfg.get("bar")

if bar:
    c = centres()
    a, b = np.array(bar["cut"][0]), np.array(bar["cut"][1])
    cut = np.all((c >= a) & (c <= b), 1) & (np.abs(c[:, 0]) > bar["keep_x"])
    delete(cut, "bars")
    delete(small_islands(cfg.get("islands", 40)), "islands")
    black = material("bar", (0.02, 0.021, 0.024), 0.2)
    rubber = material("grip", (0.025, 0.025, 0.027), 0.8)
    alu = material("lever", (0.5, 0.51, 0.53), 0.3)
    y0, z0, half, back, rise = bar["y"], bar["z"], bar["half"], bar["back"], bar["rise"]

    def at(x):
        u = abs(x) / half

        return (x, y0 + back * u * u, z0 + rise * u)

    xs = [half * k / 10 for k in range(-10, 11)]
    sweep("steer_bar", [at(x) for x in xs], 0.0115, black)

    for sign in (-1, 1):
        grip = [at(sign * half * k / 10) for k in (6.4, 7.5, 8.6, 9.7)]
        sweep(f"steer_grip{sign}", grip, [0.0165, 0.0175, 0.0175, 0.0165], rubber)
        end = [at(sign * half * 0.97), (sign * (half + 0.025), *at(sign * half)[1:])]
        sweep(f"steer_end{sign}", end, 0.0155, alu)
        sw = [at(sign * half * 0.55), at(sign * half * 0.635)]
        sweep(f"steer_switch{sign}", sw, 0.024, black)
        p0 = Vector(at(sign * half * 0.6)) + Vector((0, -0.035, 0.0))
        p1 = Vector(at(sign * half * 0.98)) + Vector((0, -0.07, -0.01))
        lever = [p0, p0.lerp(p1, 0.5) + Vector((0, -0.012, 0)), p1]
        sweep(f"steer_lever{sign}", [tuple(q) for q in lever], [0.006, 0.0055, 0.005], alu, 8)

    print("BAR built")

if cfg.get("split"):
    bm = bmesh.new()
    bm.from_mesh(me)
    layer = bm.faces.layers.int.get("steer")
    piece = bm.copy()
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if layer and f[layer]], context="FACES")
    bm.to_mesh(me)
    bm.free()
    m2 = bpy.data.meshes.new("steer")
    layer2 = piece.faces.layers.int.get("steer")
    bmesh.ops.delete(piece, geom=[f for f in piece.faces if not (layer2 and f[layer2])], context="FACES")
    piece.to_mesh(m2)
    piece.free()
    m2.materials.clear()

    for m in me.materials:
        m2.materials.append(m)

    o2 = bpy.data.objects.new("steer", m2)
    scene.collection.objects.link(o2)

ob.name = "body"

for o in scene.objects:
    if "steer" in o.data.attributes:
        o.data.attributes.remove(o.data.attributes["steer"])

bpy.ops.object.select_all(action="SELECT")
bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", export_yup=True, export_apply=True, export_normals=True, export_texcoords=True, export_materials="EXPORT", export_image_format="AUTO")
print("TRIS", sum(len(p.vertices) - 2 for o in scene.objects if o.type == "MESH" for p in o.data.polygons))
