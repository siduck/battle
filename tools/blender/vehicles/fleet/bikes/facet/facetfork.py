import numpy as np


def islands(me):
    parent = list(range(len(me.vertices)))

    def find(x):
        while parent[x] != x:
            parent[x] = parent[parent[x]]
            x = parent[x]

        return x

    for e in me.edges:
        a, b = find(e.vertices[0]), find(e.vertices[1])

        if a != b:
            parent[a] = b

    groups = {}

    for p in me.polygons:
        groups.setdefault(find(p.vertices[0]), []).append(p.index)

    return groups.values()


def lamp_box(lo, hi):
    return lo[2] >= 1.339 and max(abs(lo[0]), abs(hi[0])) <= 0.181 and (lo[0] <= -0.179 or hi[0] >= 0.179)


def steered(o):
    if o.name != "Object_6":
        return None

    me = o.data
    co = np.empty(len(me.vertices) * 3, np.float32)
    me.vertices.foreach_get("co", co)
    co = co.reshape(-1, 3)
    marks = [0] * len(me.polygons)

    for faces in islands(me):
        pts = co[sorted({v for f in faces for v in me.polygons[f].vertices})]
        lo, hi = pts.min(0), pts.max(0)
        grip = np.abs(pts[:, 0]).min() >= 0.39
        front = lo[1] >= 0.642 and not lamp_box(lo, hi)

        if grip or front:
            for f in faces:
                marks[f] = 1

    return marks
