import argparse
import ctypes
import io
import json
import os
import re
import struct

import numpy as np
from PIL import Image

LIB = ctypes.CDLL(os.path.expanduser(os.environ.get("MESHOPT_LIB", "~/.cache/battle/libmeshopt.so")))
F32P = ctypes.POINTER(ctypes.c_float)
U32P = ctypes.POINTER(ctypes.c_uint)
SZ = ctypes.c_size_t
LIB.meshopt_simplifyWithAttributes.restype = SZ
LIB.meshopt_simplifyWithAttributes.argtypes = [U32P, U32P, SZ, F32P, SZ, SZ, F32P, SZ, F32P, SZ, ctypes.c_void_p, SZ, ctypes.c_float, ctypes.c_uint, F32P]
LIB.meshopt_optimizeVertexCache.restype = None
LIB.meshopt_optimizeVertexCache.argtypes = [U32P, U32P, SZ, SZ]
COMPONENT = {5120: np.int8, 5121: np.uint8, 5122: np.int16, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}
WIDTH = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}
ATLAS = 2048
PAD = 4
MASK = 1024
COAT_ROUGH_FLOOR = 14 / 255


def ptr(a, t):
    return a.ctypes.data_as(t)


def load(path):
    doc = json.load(open(path))
    base = os.path.dirname(path)
    blob = open(os.path.join(base, doc["buffers"][0]["uri"]), "rb").read()

    return doc, blob, base


def accessor(doc, blob, index):
    acc = doc["accessors"][index]
    view = doc["bufferViews"][acc["bufferView"]]
    dtype = np.dtype(COMPONENT[acc["componentType"]])
    width = WIDTH[acc["type"]]
    item = dtype.itemsize * width
    stride = view.get("byteStride", 0) or item
    start = view.get("byteOffset", 0) + acc.get("byteOffset", 0)
    buf = np.frombuffer(blob, np.uint8, stride * (acc["count"] - 1) + item, start)
    rows = np.lib.stride_tricks.as_strided(buf, (acc["count"], stride), (stride, 1))
    out = np.ascontiguousarray(rows[:, :item]).view(dtype).reshape(acc["count"], width)

    if acc.get("normalized"):
        out = out.astype(np.float32) / np.iinfo(dtype).max

    return out


def local(node):
    if "matrix" in node:
        return np.array(node["matrix"], np.float64).reshape(4, 4).T

    t = np.eye(4)
    t[:3, 3] = node.get("translation", [0, 0, 0])
    x, y, z, w = node.get("rotation", [0, 0, 0, 1])
    r = np.eye(4)
    r[:3, :3] = [[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)], [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)], [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]]
    s = np.diag(list(node.get("scale", [1, 1, 1])) + [1])

    return t @ r @ s


def parts(doc, blob):
    out = []

    def walk(i, parent):
        node = doc["nodes"][i]
        world = parent @ local(node)

        if "mesh" in node:
            for p in doc["meshes"][node["mesh"]]["primitives"]:
                a = p["attributes"]
                pos = accessor(doc, blob, a["POSITION"]).astype(np.float64)
                nrm = accessor(doc, blob, a["NORMAL"]).astype(np.float64)
                uv = accessor(doc, blob, a["TEXCOORD_0"]).astype(np.float64) if "TEXCOORD_0" in a else None
                idx = accessor(doc, blob, p["indices"]).ravel().astype(np.uint32) if "indices" in p else np.arange(len(pos), dtype=np.uint32)
                pos = pos @ world[:3, :3].T + world[:3, 3]
                inv = np.linalg.inv(world[:3, :3]).T
                nrm = nrm @ inv.T
                nrm /= np.maximum(np.linalg.norm(nrm, axis=1, keepdims=True), 1e-9)

                if np.linalg.det(world[:3, :3]) < 0:
                    idx = idx.reshape(-1, 3)[:, ::-1].ravel().copy()

                out.append({"name": node.get("name", ""), "material": p.get("material", 0), "pos": pos, "nrm": nrm, "uv": uv, "idx": idx})

        for c in node.get("children", []):
            walk(c, world)

    for r in doc["scenes"][doc.get("scene", 0)]["nodes"]:
        walk(r, np.eye(4))

    return out


def image(doc, base, mat_index, size):
    m = doc["materials"][mat_index]
    pbr = m.get("pbrMetallicRoughness", {})
    factor = np.array(pbr.get("baseColorFactor", [1, 1, 1, 1]), np.float32)
    tex = pbr.get("baseColorTexture")

    if tex is None:
        return Image.fromarray(np.full((size, size, 3), np.clip(factor[:3] ** (1 / 2.2) * 255 + 0.5, 0, 255), np.uint8))

    src = doc["images"][doc["textures"][tex["index"]]["source"]]
    im = Image.open(os.path.join(base, src["uri"])).convert("RGB")

    if im.size != (size, size):
        im = im.resize((size, size), Image.LANCZOS)

    if np.any(factor[:3] != 1):
        a = np.asarray(im).astype(np.float32) * factor[:3]
        im = Image.fromarray(np.clip(a + 0.5, 0, 255).astype(np.uint8))

    return im


def tile_size(doc, base, mat_index):
    tex = doc["materials"][mat_index].get("pbrMetallicRoughness", {}).get("baseColorTexture")

    if tex is None:
        return 0

    src = doc["images"][doc["textures"][tex["index"]]["source"]]

    return max(Image.open(os.path.join(base, src["uri"])).size)


def pow2(n):
    return 1 << max(6, int(np.ceil(np.log2(max(n, 1)))))


def pack(sizes, order, atlas):
    free = [(0, 0, atlas)]
    out = {}

    for m in order:
        want = sizes[m]
        fits = sorted((f for f in free if f[2] >= want), key=lambda f: (f[2], f[1], f[0]))

        if not fits:
            return None

        x, y, sz = fits[0]
        free.remove(fits[0])

        while sz > want:
            sz //= 2
            free += [(x + sz, y, sz), (x, y + sz, sz), (x + sz, y + sz, sz)]

        out[m] = (x, y, sz)

    return out


def layout(doc, base, used, wheel_mats, cap):
    global ATLAS, MASK
    textured = [m for m in used if tile_size(doc, base, m) > 0]
    sizes = {m: pow2(tile_size(doc, base, m)) if m in textured else 64 for m in used}
    sizes[-1] = 64
    order = sorted(sizes, key=lambda m: (-sizes[m], m not in wheel_mats, m))
    shrink = 1

    while True:
        for atlas in (2048, 4096):
            if atlas > cap:
                continue

            tiles = pack({m: max(min(v, 256), v // shrink) for m, v in sizes.items()}, order, atlas)

            if tiles:
                ATLAS, MASK = atlas, atlas // 2
                flat = tiles.pop(-1)

                return tiles, flat, shrink

        shrink *= 2


def to_atlas(uv, tile):
    x, y, s = tile
    uv = np.clip(uv, 0, 1)

    return np.stack(((x + PAD + uv[:, 0] * (s - 2 * PAD)) / ATLAS, (y + PAD + uv[:, 1] * (s - 2 * PAD)) / ATLAS), 1)


def flat_uv(n, slot):
    return np.tile([(slot[0] + slot[2] / 2) / ATLAS, (slot[1] + slot[2] / 2) / ATLAS], (n, 1))


def merge(items):
    pos, nrm, uv, idx = [], [], [], []
    base = 0

    for it in items:
        pos.append(it["pos"])
        nrm.append(it["nrm"])
        uv.append(it["auv"])
        idx.append(it["idx"] + base)
        base += len(it["pos"])

    return {"pos": np.concatenate(pos).astype(np.float32), "nrm": np.concatenate(nrm).astype(np.float32), "uv": np.concatenate(uv).astype(np.float32), "idx": np.concatenate(idx).astype(np.uint32)}


def simplify(m, target):
    tris = len(m["idx"]) // 3

    if tris <= target:
        return m

    attrs = np.ascontiguousarray(np.concatenate((m["nrm"], m["uv"]), 1), np.float32)
    weights = np.array((0.4, 0.4, 0.4, 16, 16), np.float32)
    out = np.zeros(len(m["idx"]), np.uint32)
    err = ctypes.c_float(0)

    for options in (0, 1 << 5):
        n = LIB.meshopt_simplifyWithAttributes(ptr(out, U32P), ptr(m["idx"], U32P), len(m["idx"]), ptr(m["pos"], F32P), len(m["pos"]), 12, ptr(attrs, F32P), attrs.shape[1] * 4, ptr(weights, F32P), attrs.shape[1], None, target * 3, ctypes.c_float(1.0), options, ctypes.pointer(err))

        if n <= target * 3 * 1.1:
            break

    return dict(m, idx=out[:n].copy())


def compact(m):
    idx = m["idx"].copy()
    LIB.meshopt_optimizeVertexCache(ptr(idx, U32P), ptr(m["idx"].copy(), U32P), len(idx), len(m["pos"]))
    used, remap = np.unique(idx, return_inverse=True)

    return {"pos": m["pos"][used], "nrm": m["nrm"][used], "uv": m["uv"][used], "idx": remap.astype(np.uint32)}


def pad4(b, fill=b"\0"):
    return b + fill * ((4 - len(b) % 4) % 4)


def write_glb(path, name, m, material=None, png=None):
    m = compact(m)
    n = len(m["pos"])
    if n >= 65536:
        raise SystemExit(f"{name}: {n} vertices, raylib needs < 65536")

    idx = m["idx"].astype(np.uint16)
    col = np.full((n, 4), 255, np.uint8)
    chunks = [m["pos"].astype(np.float32).tobytes(), m["nrm"].astype(np.float32).tobytes(), m["uv"].astype(np.float32).tobytes(), col.tobytes(), idx.tobytes()]
    blob = b""
    views = []

    for i, c in enumerate(chunks):
        views.append({"buffer": 0, "byteOffset": len(blob), "byteLength": len(c), "target": 34963 if i == 4 else 34962})
        blob = pad4(blob + c)

    acc = [
        {"bufferView": 0, "componentType": 5126, "count": n, "type": "VEC3", "min": m["pos"].min(0).tolist(), "max": m["pos"].max(0).tolist()},
        {"bufferView": 1, "componentType": 5126, "count": n, "type": "VEC3"},
        {"bufferView": 2, "componentType": 5126, "count": n, "type": "VEC2"},
        {"bufferView": 3, "componentType": 5121, "normalized": True, "count": n, "type": "VEC4"},
        {"bufferView": 4, "componentType": 5123, "count": len(idx), "type": "SCALAR"},
    ]
    prim = {"attributes": {"POSITION": 0, "NORMAL": 1, "TEXCOORD_0": 2, "COLOR_0": 3}, "indices": 4}
    doc = {"asset": {"version": "2.0", "generator": "dronefire faithful.py"}, "scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"name": name, "mesh": 0}], "meshes": [{"primitives": [prim]}], "accessors": acc, "bufferViews": views, "buffers": [{}]}

    if material is not None:
        doc["materials"] = [material]
        prim["material"] = 0

        if png is not None:
            views.append({"buffer": 0, "byteOffset": len(blob), "byteLength": len(png)})
            blob = pad4(blob + png)
            doc["images"] = [{"bufferView": len(views) - 1, "mimeType": "image/png"}]
            doc["samplers"] = [{"magFilter": 9729, "minFilter": 9987}]
            doc["textures"] = [{"sampler": 0, "source": 0}]
            material["pbrMetallicRoughness"]["baseColorTexture"] = {"index": 0}

    doc["buffers"][0]["byteLength"] = len(blob)
    js = pad4(json.dumps(doc, separators=(",", ":")).encode(), b" ")
    out = struct.pack("<III", 0x46546C67, 2, 12 + 8 + len(js) + 8 + len(blob)) + struct.pack("<II", len(js), 0x4E4F534A) + js + struct.pack("<II", len(blob), 0x004E4942) + blob
    open(path, "wb").write(out)

    return len(idx) // 3


def png_bytes(im):
    b = io.BytesIO()
    im.save(b, "PNG", optimize=True)

    return b.getvalue()


def fit(src, dst):
    sc, dc = src.mean(0), dst.mean(0)
    a, b = src - sc, dst - dc
    s = (a * b).sum() / (a * a).sum()

    return s, dc - s * sc


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("gltf")
    ap.add_argument("dest")
    ap.add_argument("--front", required=True, help="x,y,z of the game's left front wheel centre")
    ap.add_argument("--rear", required=True, help="x,y,z of the game's left rear wheel centre")
    ap.add_argument("--budget", type=int, default=30000)
    ap.add_argument("--wheels", default=r"(?i)^wheel")
    ap.add_argument("--front-tag", default=r"(?i)wheel_?f|front")
    ap.add_argument("--drop", default=r"(?i)glows?(_|$)")
    ap.add_argument("--atlas-cap", type=int, default=4096)
    ap.add_argument("--mid", default="7448,4409")
    ap.add_argument("--distant", type=int, default=1327)
    args = ap.parse_args()

    doc, blob, base = load(args.gltf)
    items = parts(doc, blob)
    dropped = [it["name"] for it in items if args.drop and re.search(args.drop, it["name"])]
    items = [it for it in items if it["name"] not in dropped]
    front = np.array([float(v) for v in args.front.split(",")])
    rear = np.array([float(v) for v in args.rear.split(",")])
    wheel_items = [it for it in items if re.search(args.wheels, it["name"])]
    rest = [it for it in items if it not in wheel_items]
    glassy = {i for i, m in enumerate(doc["materials"]) if m.get("alphaMode") == "BLEND"}
    groups = {}

    for it in wheel_items:
        key = re.sub(r"(?i)_pivot.*|_(rims?|tires?|tyres?).*", "", it["name"])
        groups.setdefault(key, []).append(it)

    corners = []

    for key, its in groups.items():
        p = np.concatenate([i["pos"] for i in its])
        lo, hi = p.min(0), p.max(0)
        corners.append({"key": key, "items": its, "centre": (lo + hi) / 2, "radius": float(max(hi[1] - lo[1], hi[2] - lo[2]) / 2)})

    if len(corners) != 4:
        raise SystemExit(f"expected 4 wheels, got {[c['key'] for c in corners]}")

    fronts = [c for c in corners if re.search(args.front_tag, c["key"])]
    if len(fronts) != 2:
        fronts = sorted(corners, key=lambda c: -c["centre"][2])[:2]

    fz = np.mean([c["centre"][2] for c in fronts])
    rz = np.mean([c["centre"][2] for c in corners if c not in fronts])
    turn = np.diag([1.0, 1.0, 1.0]) if fz > rz else np.diag([-1.0, 1.0, -1.0])

    for it in items:
        it["pos"] = it["pos"] @ turn.T
        it["nrm"] = it["nrm"] @ turn.T

    for c in corners:
        c["centre"] = turn @ c["centre"]

    src_c, dst_c = [], []

    for c in corners:
        is_front = c in fronts
        g = front if is_front else rear
        src_c.append(c["centre"])
        dst_c.append(np.array([g[0] if c["centre"][0] < 0 else -g[0], g[1], g[2]]))

    s, t = fit(np.array(src_c), np.array(dst_c))
    resid = np.abs(np.array(src_c) * s + t - np.array(dst_c)).max()

    for it in items:
        it["pos"] = it["pos"] * s + t

    for c in corners:
        c["centre"] = c["centre"] * s + t
        c["radius"] *= s

    used = sorted({it["material"] for it in items if it["material"] not in glassy})
    tiles, flat_slot, shrink = layout(doc, base, used, {i["material"] for i in wheel_items}, args.atlas_cap)
    atlas = Image.new("RGB", (ATLAS, ATLAS), (0, 0, 0))

    for m, (x, y, sz) in tiles.items():
        atlas.paste(image(doc, base, m, sz), (x, y))

    uv_out = int(sum(((it["uv"] < -0.01) | (it["uv"] > 1.01)).any(1).sum() for it in items if it["uv"] is not None))

    for it in items:
        if it["material"] in glassy or it["material"] not in tiles:
            it["auv"] = flat_uv(len(it["pos"]), flat_slot)
        elif it["uv"] is None or tile_size(doc, base, it["material"]) == 0:
            it["auv"] = flat_uv(len(it["pos"]), tiles[it["material"]])
        else:
            it["auv"] = to_atlas(it["uv"], tiles[it["material"]])

    mask = np.zeros((MASK, MASK, 3), np.float32)
    mask[..., 2] = 1
    k = MASK / ATLAS

    for m in used:
        mat = doc["materials"][m]
        pbr = mat.get("pbrMetallicRoughness", {})
        x, y, sz = tiles[m]
        x0, y0, n = int(x * k), int(y * k), int(sz * k)
        rough = np.full((n, n), pbr.get("roughnessFactor", 1.0), np.float32)
        metal = np.full((n, n), pbr.get("metallicFactor", 1.0), np.float32)
        mr = pbr.get("metallicRoughnessTexture")

        if mr is not None:
            src = doc["images"][doc["textures"][mr["index"]]["source"]]
            a = np.asarray(Image.open(os.path.join(base, src["uri"])).convert("RGB").resize((n, n), Image.LANCZOS)).astype(np.float32) / 255
            rough *= a[..., 1]
            metal *= a[..., 2]

        cc = mat.get("extensions", {}).get("KHR_materials_clearcoat")

        if cc:
            w = np.full((n, n), cc.get("clearcoatFactor", 0), np.float32)

            if "clearcoatTexture" in cc:
                src = doc["images"][doc["textures"][cc["clearcoatTexture"]["index"]]["source"]]
                w *= np.asarray(Image.open(os.path.join(base, src["uri"])).convert("RGB").resize((n, n), Image.LANCZOS)).astype(np.float32)[..., 0] / 255

            top = max(cc.get("clearcoatRoughnessFactor", 0), COAT_ROUGH_FLOOR)
            rough = rough + (top - rough) * w

        occ = mat.get("occlusionTexture")
        ao = np.ones((n, n), np.float32)

        if occ is not None:
            src = doc["images"][doc["textures"][occ["index"]]["source"]]
            ao = np.asarray(Image.open(os.path.join(base, src["uri"])).convert("RGB").resize((n, n), Image.LANCZOS)).astype(np.float32)[..., 0] / 255

        mask[y0 : y0 + n, x0 : x0 + n] = np.stack((np.maximum(rough, COAT_ROUGH_FLOOR), metal, ao), -1)

    for m in doc["materials"]:
        if "normalTexture" in m or "emissiveTexture" in m:
            print("WARN material", m.get("name"), "has normal or emissive maps this importer does not carry yet")

    os.makedirs(args.dest, exist_ok=True)
    glass = [it for it in rest if it["material"] in glassy]
    body = [it for it in rest if it["material"] not in glassy]
    wheel_out = {}
    boxes = [tiles[i["material"]] for c in corners for i in c["items"] if i["material"] in tiles]
    crop = (min(b[0] for b in boxes), min(b[1] for b in boxes), max(b[0] + b[2] for b in boxes), max(b[1] + b[2] for b in boxes))
    pot = lambda v: v & (v - 1) == 0

    if not (pot(crop[2] - crop[0]) and pot(crop[3] - crop[1])):
        crop = (0, 0, ATLAS, ATLAS)


    for label, want_front in (("wheel", True), ("wheelR", False)):
        c = next(c for c in corners if (c in fronts) == want_front and c["centre"][0] < 0)
        its = [dict(i, pos=i["pos"] - c["centre"]) for i in c["items"]]
        wm = merge(its)
        wm["uv"] = np.stack(((wm["uv"][:, 0] * ATLAS - crop[0]) / (crop[2] - crop[0]), (wm["uv"][:, 1] * ATLAS - crop[1]) / (crop[3] - crop[1])), 1).astype(np.float32)
        wheel_out[label] = (wm, c)

    glass_m = merge(glass) if glass else None
    glass_tris = len(glass_m["idx"]) // 3 if glass_m else 0
    wheel_tris = sum(2 * len(w[0]["idx"]) // 3 for w in wheel_out.values())
    body_m = merge(body)
    body_src = len(body_m["idx"]) // 3
    target = args.budget - wheel_tris - glass_tris
    body_m = simplify(body_m, target)
    wheel_atlas = atlas.crop(crop)
    report = {"scale": float(s), "offset": t.tolist(), "axle_residual": float(resid), "source_tris": sum(len(i["idx"]) // 3 for i in items), "body_source": body_src, "body_target": target, "dropped": dropped, "atlas": ATLAS, "downscaled": shrink, "uv_outside": uv_out}
    plain = lambda nm, a=1.0: {"name": nm, "pbrMetallicRoughness": {"baseColorFactor": [1, 1, 1, a], "metallicFactor": 0, "roughnessFactor": 1}, "doubleSided": True}
    report["body"] = write_glb(f"{args.dest}/body.glb", "body", body_m, plain("body_mat"), png_bytes(atlas))

    for lvl, tgt in zip(("body.lod1", "body.lod2"), [int(v) for v in args.mid.split(",")]):
        report[lvl] = write_glb(f"{args.dest}/{lvl}.glb", lvl, simplify(body_m, tgt))

    whole = [{"pos": body_m["pos"], "nrm": body_m["nrm"], "auv": body_m["uv"], "idx": body_m["idx"]}]

    for c in corners:
        for i in c["items"]:
            whole.append(i)

    report["body.lod3"] = write_glb(f"{args.dest}/body.lod3.glb", "body.lod3", simplify(merge(whole), args.distant))

    if glass_m:
        gm = next(m for i, m in enumerate(doc["materials"]) if i in glassy)
        gp = gm.get("pbrMetallicRoughness", {})
        mat = {"name": "glass_mat", "alphaMode": "BLEND", "doubleSided": True, "pbrMetallicRoughness": {"baseColorFactor": gp.get("baseColorFactor", [1, 1, 1, 0.5]), "metallicFactor": gp.get("metallicFactor", 0), "roughnessFactor": gp.get("roughnessFactor", 0.5)}}
        report["glass"] = write_glb(f"{args.dest}/glass.glb", "glass", glass_m, mat)

    for label, (wm, c) in wheel_out.items():
        report[label] = write_glb(f"{args.dest}/{label}.glb", label, wm, plain(f"{label}_mat"), png_bytes(wheel_atlas))
        report[label + "_radius"] = c["radius"]

    report["total"] = report["body"] + glass_tris + 2 * report["wheel"] + 2 * report["wheelR"]
    Image.fromarray(np.clip(mask * 255 + 0.5, 0, 255).astype(np.uint8)).save(f"{args.dest}/body.mat.png")
    Image.fromarray(np.full((64, 64, 3), 128, np.uint8)).save(f"{args.dest}/body.nrm.png")
    wmask = (np.clip(mask[crop[1] // 2 : crop[3] // 2, crop[0] // 2 : crop[2] // 2] * 255 + 0.5, 0, 255)).astype(np.uint8)

    for label in ("wheel", "wheelR"):
        Image.fromarray(wmask).save(f"{args.dest}/{label}.mat.png")
        Image.fromarray(np.full((64, 64, 3), 128, np.uint8)).save(f"{args.dest}/{label}.nrm.png")

    print(json.dumps(report, indent=1))


main()
