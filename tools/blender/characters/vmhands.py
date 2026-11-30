import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

import bmesh
import bpy
import numpy as np
from mathutils import Vector

import vmhandgeo as hg
import vmhandposes as hp

MODE = os.environ.get("MODE", "preview")
OUT = os.path.expanduser(os.environ.get("OUT", "~/.cache/df-patches/hands/work"))
ONLY = [p for p in os.environ.get("POSES", "").split(",") if p]

PART_COLORS = {
    "palm": (0.08, 0.08, 0.09),
    "index": (0.1, 0.1, 0.11),
    "middle": (0.1, 0.1, 0.11),
    "ring": (0.1, 0.1, 0.11),
    "pinky": (0.1, 0.1, 0.11),
    "thumb": (0.1, 0.1, 0.11),
    "pad": (0.2, 0.2, 0.2),
    "cuff": (0.07, 0.07, 0.08),
    "strap": (0.14, 0.14, 0.15),
    "tab": (0.16, 0.16, 0.17),
    "sleeve": (0.12, 0.16, 0.26),
}

PARTS = list(PART_COLORS)


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def to_object(name, m, left=False, rects=None):
    if left:
        verts, faces = hg.mirror(m)
    else:
        verts, faces = m.v, m.f

    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(map(float, p)) for p in verts], [], faces)
    me.update()
    ob = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(ob)

    for part in PARTS:
        mat = bpy.data.materials.get("p_" + part) or bpy.data.materials.new("p_" + part)
        mat.diffuse_color = (*PART_COLORS[part], 1)
        me.materials.append(mat)

    for poly, part in zip(me.polygons, m.part):
        poly.material_index = PARTS.index(part)

    if rects is not None:
        uvs = hg.apply_layout(m, rects)
        layer = me.uv_layers.new(name="UV")
        order = faces

        for poly, face in zip(me.polygons, order):
            src = list(reversed(face)) if left else list(face)

            for li, vi in zip(poly.loop_indices, [poly.vertices[k] for k in range(len(poly.vertices))]):
                layer.data[li].uv = uvs[vi]

    for poly in me.polygons:
        poly.use_smooth = True

    return ob


def proxy_object(name, proxy, left=False):
    objs = []

    for s in proxy.shapes:
        if s[0] == "box":
            bpy.ops.mesh.primitive_cube_add(size=2)
            o = bpy.context.active_object
            rot = s[2]
            o.matrix_world = Matrix4(rot, s[1], s[3])
            bev = o.modifiers.new("b", "BEVEL")
            bev.width = s[4]
            bev.segments = 3
        else:
            a, b, r = s[1], s[2], s[3]
            d = b - a
            bpy.ops.mesh.primitive_cylinder_add(radius=r, depth=float(np.linalg.norm(d)), location=tuple((a + b) / 2), vertices=24)
            o = bpy.context.active_object
            o.rotation_mode = "QUATERNION"
            o.rotation_quaternion = Vector((0, 0, 1)).rotation_difference(Vector(tuple(d)))

        bpy.context.view_layer.update()

        if left:
            o.matrix_world = Mirror() @ o.matrix_world

        mat = bpy.data.materials.get("proxy") or bpy.data.materials.new("proxy")
        mat.diffuse_color = (0.55, 0.5, 0.42, 1)
        o.data.materials.append(mat)
        objs.append(o)

    return objs


def Matrix4(rot, c, half):
    from mathutils import Matrix

    m = Matrix.Identity(4)

    for i in range(3):
        for j in range(3):
            m[i][j] = rot[i][j] * half[j]

        m[i][3] = c[i]

    return m


def Mirror():
    from mathutils import Matrix

    m = Matrix.Identity(4)
    m[0][0] = -1

    return m


def camera(loc, target, lens=40):
    cam = bpy.data.cameras.new("c")
    cam.lens = lens
    cam.clip_start = 0.005
    o = bpy.data.objects.new("c", cam)
    bpy.context.collection.objects.link(o)
    o.location = loc
    o.rotation_mode = "QUATERNION"
    o.rotation_quaternion = (Vector(target) - Vector(loc)).to_track_quat("-Z", "Y")
    bpy.context.scene.camera = o

    return o


def workbench(res=(700, 700)):
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_WORKBENCH"
    sc.display.shading.light = "STUDIO"
    sc.display.shading.color_type = "MATERIAL"
    sc.display.shading.show_cavity = True
    sc.display.shading.show_shadows = False
    sc.render.resolution_x, sc.render.resolution_y = res
    sc.render.film_transparent = False
    w = bpy.data.worlds.new("w")
    sc.world = w
    sc.display.shading.background_type = "VIEWPORT"
    sc.display.shading.background_color = (0.32, 0.33, 0.35)


def preview():
    names = ONLY or list(hp.SOLVERS)
    shots = []

    for name in names:
        reset()
        workbench()
        pose, proxy = hp.SOLVERS[name]()
        left = name in hp.LEFT
        m = hg.build(pose)
        to_object(name, m, left)
        proxy_object("proxy", proxy, left)
        sx = -1 if left else 1
        views = {
            "vm": ((sx * 0.13, -0.38, 0.17), (sx * 0.0, 0.03, -0.03)),
            "side": ((sx * 0.4, 0.02, -0.03), (0, 0.0, -0.03)),
            "under": ((-sx * 0.2, 0.25, -0.3), (0, 0.0, -0.03)),
            "other": ((-sx * 0.4, 0.0, 0.02), (0, 0.0, -0.03)),
        }

        for v, (loc, tgt) in views.items():
            camera(loc, tgt)
            path = f"{OUT}/prev_{name}_{v}.png"
            bpy.context.scene.render.filepath = path
            bpy.ops.render.render(write_still=True)
            shots.append(path)

    print("SHOTS", " ".join(shots))


os.makedirs(OUT, exist_ok=True)

if MODE == "preview":
    preview()


LOOKS = ["swat", "heavy", "desertops", "arcticops", "jungleops", "nightops"]

GLOVE_PARTS = ("palm", "index", "middle", "ring", "pinky", "thumb", "cuff")


def look_roles(look):
    import crewmats as cm
    import realmats as rm

    if look == "swat":
        import swatgear as m

        r = m.roles()

        return {"glove": r["glove"], "pad": lambda: cm.plastic("pad", "#2a2c30", "#4a4d52", "#3a3c40"), "strap": r["nylon"], "sleeve": r["uniform"]}

    if look == "heavy":
        import heavygear as m

        r = m.ROLES

        return {"glove": r["glove"], "pad": lambda: cm.plastic("pad", "#2d302f", "#545856", "#3d403e"), "strap": r["strap"], "sleeve": r["heavy_uniform"]}

    if look == "jungleops":
        import jungleopsgear as m

        r = m.roles()

        return {"glove": r["glove"], "pad": lambda: cm.plastic("pad", "#262824", "#474a42", "#363830"), "strap": r["gstrap"], "sleeve": r["tiger"]}

    if look == "nightops":
        import nightopsgear as m

        r = m.roles()

        return {"glove": r["glove"], "pad": lambda: cm.plastic("pad", "#26272a", "#47494d", "#36383b"), "strap": r["nylon"], "sleeve": r["night_fatigues"]}

    if look == "desertops":
        import desertopsgear as m

        r = m.roles()

        return {"glove": r["glove"], "pad": lambda: cm.plastic("pad", "#353634", "#5a5b57", "#45463f"), "strap": r["nylon"], "sleeve": r["uniform"]}

    import arcticgear as m

    r = m.roles()

    return {"glove": r["glove"], "pad": lambda: cm.plastic("pad", "#4a5158", "#6e767e", "#5a6168"), "strap": r["strap"], "sleeve": r["parka"]}


def role_of(part):
    if part in GLOVE_PARTS:
        return "glove"

    if part == "pad":
        return "pad"

    if part in ("strap", "tab"):
        return "strap"

    return "sleeve"


def rest_mesh():
    m = hg.build(hp.rest_pose())
    rects, _ = hg.layout(m)

    return m, rects


def cycles(samples=8):
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.samples = samples
    sc.cycles.use_denoising = False
    sc.cycles.device = "CPU"
    sc.render.threads_mode = "FIXED"
    sc.render.threads = 4
    w = bpy.data.worlds.new("w")
    w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[1].default_value = 1.0
    sc.world = w


def bake_image(ob, name, kind, res):
    img = bpy.data.images.new(name, res, res, alpha=False)

    for mat in ob.data.materials:
        nt = mat.node_tree
        n = nt.nodes.new("ShaderNodeTexImage")
        n.image = img
        nt.nodes.active = n

    bake = bpy.context.scene.render.bake
    bake.margin = 10
    bake.use_selected_to_active = False

    for o in bpy.context.scene.objects:
        o.select_set(o is ob)

    bpy.context.view_layer.objects.active = ob

    if kind == "DIFFUSE":
        bake.use_pass_direct = False
        bake.use_pass_indirect = False
        bake.use_pass_color = True
        bpy.ops.object.bake(type="DIFFUSE", pass_filter={"COLOR"})
    else:
        bpy.ops.object.bake(type=kind)

    for mat in ob.data.materials:
        nt = mat.node_tree

        for n in list(nt.nodes):
            if n.type == "TEX_IMAGE":
                nt.nodes.remove(n)

    return img


def save(img, path):
    img.filepath_raw = path
    img.file_format = "PNG"
    img.save()


def bake_all():
    res = int(os.environ.get("RES", "1024"))
    looks = [l for l in os.environ.get("LOOKS", ",".join(LOOKS)).split(",") if l]
    m, rects = rest_mesh()

    import json

    json.dump(rects, open(f"{OUT}/rects.json", "w"))

    reset()
    cycles(int(os.environ.get("SAMPLES", "16")))
    ob = to_object("rest", m, False, rects)
    ob.location.z = 1.15
    save(bake_image(ob, "ao", "AO", res), f"{OUT}/ao.png")

    for look in looks:
        reset()
        cycles(4)
        roles = look_roles(look)
        built = {k: f() for k, f in roles.items()}
        ob = to_object("rest", m, False, rects)
        me = ob.data
        me.materials.clear()

        for part in PARTS:
            me.materials.append(built[role_of(part)])

        for poly, part in zip(me.polygons, m.part):
            poly.material_index = PARTS.index(part)

        ob.location.z = 1.15
        bpy.context.view_layer.update()
        save(bake_image(ob, "a", "DIFFUSE", res), f"{OUT}/{look}_flat.png")
        ob.rotation_euler.x = -math.pi / 2
        ob.location.z = 1.3
        bpy.context.view_layer.update()
        save(bake_image(ob, "b", "DIFFUSE", res), f"{OUT}/{look}_hang.png")

    print("BAKED", looks)


if MODE == "bake":
    bake_all()


def export_all():
    import json

    dest = os.path.expanduser(os.environ.get("DEST", "~/projects/dronefire/src/client/assets/characters"))
    _, rects = rest_mesh()
    rects = json.load(open(f"{OUT}/rects.json")) if os.path.exists(f"{OUT}/rects.json") else rects
    names = ONLY or list(hp.SOLVERS)
    report = []

    for name in names:
        reset()
        cycles(int(os.environ.get("SAMPLES", "24")))
        pose, proxy = hp.SOLVERS[name]()
        left = name in hp.LEFT
        m = hg.build(pose)
        ob = to_object("vmhand_" + name, m, left, rects)
        props = proxy_object("proxy", proxy, left)

        for p in props:
            for mod in p.modifiers:
                bpy.context.view_layer.objects.active = p
                bpy.ops.object.modifier_apply(modifier=mod.name)

        me = ob.data
        me.color_attributes.new("Col", "BYTE_COLOR", "CORNER")
        me.color_attributes.active_color = me.color_attributes["Col"]
        mat = bpy.data.materials.new("vmhand")
        mat.use_nodes = True
        me.materials.clear()
        me.materials.append(mat)

        for poly in me.polygons:
            poly.material_index = 0

        bake = bpy.context.scene.render.bake
        bake.target = "VERTEX_COLORS"
        bake.use_selected_to_active = False

        for o in bpy.context.scene.objects:
            o.select_set(o is ob)

        bpy.context.view_layer.objects.active = ob
        bpy.ops.object.bake(type="AO")
        col = me.color_attributes["Col"]

        for d in col.data:
            a = d.color[0]
            k = 0.5 + 0.5 * a
            d.color = (k, k, k, 1.0)

        for p in props:
            bpy.data.objects.remove(p)

        for o in bpy.context.scene.objects:
            o.select_set(o is ob)

        tris = sum(len(p.vertices) - 2 for p in me.polygons)
        path = f"{dest}/vmhand_{name}.glb"
        bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_texcoords=True, export_normals=True, export_vertex_color="ACTIVE", export_all_vertex_colors=False, export_materials="EXPORT", export_yup=True, export_apply=True)
        report.append((name, tris))

    print("EXPORTED", report)


if MODE == "export":
    export_all()
