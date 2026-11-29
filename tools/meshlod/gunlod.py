import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import meshlod as ml
import numpy as np
import png

ERRORS = tuple(float(e) for e in os.environ.get("GUN_ERRORS", "0.004 0.012").split())
images = {}


def image(doc, blob, index):
    if index not in images:
        view = doc["bufferViews"][doc["images"][index]["bufferView"]]
        start = view.get("byteOffset", 0)
        data = blob[start : start + view["byteLength"]]
        images[index] = png.decode(data).astype(np.float32) / 255

    return images[index]


def texel(doc, blob, prim, mat):
    info = mat.get("pbrMetallicRoughness", {}).get("baseColorTexture")
    uv_name = f"TEXCOORD_{info.get('texCoord', 0)}" if info else None

    if info is None or uv_name not in prim["attributes"]:
        return np.ones(4, np.float32)

    pixels = image(doc, blob, doc["textures"][info["index"]]["source"])
    h, w = pixels.shape[:2]
    uv = ml.accessor(doc, blob, prim["attributes"][uv_name])
    x = np.mod(uv[:, 0], 1) * w - 0.5
    y = np.mod(uv[:, 1], 1) * h - 0.5
    x0 = np.floor(x).astype(np.int64)
    y0 = np.floor(y).astype(np.int64)
    fx = (x - x0)[:, None]
    fy = (y - y0)[:, None]
    x1 = (x0 + 1) % w
    y1 = (y0 + 1) % h
    x0 %= w
    y0 %= h
    top = pixels[y0, x0] * (1 - fx) + pixels[y0, x1] * fx
    bottom = pixels[y1, x0] * (1 - fx) + pixels[y1, x1] * fx

    return top * (1 - fy) + bottom * fy


def process(path):
    images.clear()
    doc, blob = ml.read_glb(path)
    pos, nrm, col, idx = ml.gather(doc, blob, texel)
    size = float((pos.max(0) - pos.min(0)).max())
    welded, src_of = ml.weld(pos, col, idx)
    wpos = np.ascontiguousarray(pos[src_of], np.float32)
    wcol = np.ascontiguousarray(col[src_of], np.float32)
    lock = ml.protect_flags(wpos, wcol)
    material = {"name": "gun", "pbrMetallicRoughness": {"baseColorFactor": [1, 1, 1, 1], "metallicFactor": 0.1, "roughnessFactor": 0.55}}
    stem = path[:-4]
    report = [f"{os.path.basename(stem)} {len(idx) // 3}"]

    for level, error in enumerate(ERRORS, 1):
        simplified, _ = ml.simplify(wpos, wcol, welded, 3, error * size, lock)
        rp, rn, rc, ri = ml.build_render(wpos, nrm, wcol, simplified, False, src_of)
        ml.write_glb(f"{stem}.lod{level}.glb", rp, rn, rc, ri, material)
        report.append(f"L{level} {len(ri) // 3}")

    print(" ".join(report))


for p in sys.argv[1:]:
    process(p)
