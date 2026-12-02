import json
import math
import os
import struct
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE.parent / "near"))
sys.path.insert(0, str(HERE.parent / "scan"))
sys.path.insert(0, os.environ.get("PYLIB", os.path.expanduser("~/.cache/battle/pylib")))

import numpy as np

import near
import path
import props
from scene import CUTOUT, DECAL, GROUND, ROAD, SOLID, Occluders, Scene

SCALE = 0.9
BASE = [(-300, 260, 150), (330, 260, 160), (460, 10, 170), (300, -250, 150), (-120, -290, 170), (-420, -90, 150)]
CORNERS = [(x * SCALE, z * SCALE, r) for x, z, r in BASE]
SPACING = 2.0
HALF_ROAD = 9.0
LIM = 12.5
FIELD_HALF = 480.0
FIELD_STEP = 2.5
RAIL_HALF = 440.0
RAIL_STEP = 1.25
START_ALONG = 215.0
CELL = 48.0
FAR_CELL = 290.0
DOMAIN_X = 1150.0
DOMAIN_Z = 760.0
LIGHT = {"sun_dir": [-0.48, 0.52, -0.70], "sun_light": [1.12, 0.98, 0.74], "sky_fill": [0.50, 0.58, 0.72], "ground_fill": [0.50, 0.47, 0.36]}
GRASS_A = np.array([0.30, 0.45, 0.14])
GRASS_B = np.array([0.40, 0.50, 0.18])
GRAVEL_T = np.array([0.62, 0.58, 0.50])
DIRT_T = np.array([0.46, 0.35, 0.22])
ASPHALT_T = np.array([0.47, 0.47, 0.475])


ASPHALT, PAINT_LAYER, GRASS_LAYER, DIRT_LAYER, GRAVEL_LAYER, CONCRETE_LAYER = 0, 5, 2, 3, 4, 7


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)

    return t * t * (3 - 2 * t)


def known(scene):
    return {id(d) for e in scene.items.values() for d, _ in e}


def added(scene, before):
    found = {}

    for (key, lod, kind), entries in scene.items.items():
        for data, _ in entries:
            if id(data) not in before:
                found[id(data)] = (data, kind)

    return list(found.values())


class Events:
    def __init__(self, T):
        bend = np.roll(T.pts, -4, 0) + np.roll(T.pts, 4, 0) - 2 * T.pts
        curve = near.smooth_loop((bend * T.nrm).sum(1) / 16.0, 5)
        arc = np.abs(curve) > 0.0035
        n = T.n
        self.curve = curve
        self.arc = arc
        self.starts = [i for i in range(n) if arc[i] and not arc[i - 1]]
        self.ends = [i for i in range(n) if not arc[i] and arc[i - 1]]
        ahead = np.full(n, 1e9)
        behind = np.full(n, 1e9)

        for s in self.starts:
            gap = ((s - np.arange(n)) % n) * T.spacing
            ahead = np.minimum(ahead, gap)

        for e in self.ends:
            gap = ((np.arange(n) - e) % n) * T.spacing
            behind = np.minimum(behind, gap)

        self.ahead = ahead
        self.behind = behind
        self.brake = smooth(150.0, 90.0, ahead) * smooth(-5.0, 15.0, ahead) * (~arc)
        self.exit = smooth(70.0, 10.0, behind) * (~arc)
        mid = np.zeros(n)

        for s in self.starts:
            e = min(self.ends, key=lambda e: (e - s) % n)
            length = (e - s) % n
            centre = (s + length // 2) % n
            gap = np.minimum((np.arange(n) - centre) % n, (centre - np.arange(n)) % n)
            mid = np.maximum(mid, smooth(length * 0.55, 0.0, gap.astype(float)))

        self.apex = mid
        self.turn = arc.astype(float)


def corner_mid(ev, s, n):
    e = min(ev.ends, key=lambda e: (e - s) % n)

    return (s + ((e - s) % n) // 2) % n, (e - s) % n


class Track:
    def __init__(self):
        pts, kinds, spacing = path.resample_closed(*path.centreline(CORNERS), SPACING)
        f = path.fillets(CORNERS)
        origin = f[0]["b"] + f[0]["d1"] * START_ALONG
        start = int(np.argmin(np.linalg.norm(pts - origin, axis=1)))
        self.pts = np.roll(pts, -start, 0)
        self.kind = np.roll(kinds, -start, 0)
        self.n = len(self.pts)
        self.spacing = spacing
        self.length = self.n * spacing
        t = np.roll(self.pts, -1, 0) - np.roll(self.pts, 1, 0)
        t /= np.linalg.norm(t, axis=1, keepdims=True)
        self.tan = t
        self.nrm = np.stack([t[:, 1], -t[:, 0]], 1)
        self.halfs = np.full((self.n, 2), HALF_ROAD)
        self.lim = np.full((self.n, 2), LIM)
        self.lo = 0
        self.hi = self.n
        self.cfg = {"asphalt": 0.40, "rubber": 1.0, "kerb_bend": 0.0022, "kerbs": [], "decal_boost": 1.25}
        s = np.arange(self.n) * spacing
        w = 2 * np.pi / self.length
        self.profile_s = s
        self.coarse = self.pts[::4]
        self.corner_pts = np.array([(c[0], c[1]) for c in CORNERS])
        self.visual = False
        self.bluffs = []
        self.peaks = []

    def dress(self):
        self.visual = True
        m = 235
        out = self.side(m, "outer")
        c = self.pts[m] + self.nrm[m] * out * 92
        self.bluffs = [(c[0], c[1], self.tan[m, 0], self.tan[m, 1], self.nrm[m, 0] * out, self.nrm[m, 1] * out, 150.0, 42.0, 38.0)]
        self.peaks = [(-610.0, -262.0, 175.0, 265.0)]

    def profile(self, s):
        w = 2 * np.pi / self.length
        s = np.asarray(s)

        return 4.2 * np.sin(w * s + 0.7) + 2.3 * np.sin(2 * w * s + 2.1) + 0.9 * np.sin(3 * w * s + 0.3) + 3.0

    def nearest(self, x, z):
        shape = np.shape(x)
        x = np.asarray(x, float).ravel()
        z = np.asarray(z, float).ravel()
        d_out = np.empty(len(x))
        s_out = np.empty(len(x))
        lat_out = np.empty(len(x))
        offs = np.arange(-6, 7)

        for a in range(0, len(x), 16000):
            px = x[a : a + 16000]
            pz = z[a : a + 16000]
            d2 = (px[:, None] - self.coarse[None, :, 0]) ** 2 + (pz[:, None] - self.coarse[None, :, 1]) ** 2
            k = d2.argmin(1) * 4
            idx = (k[:, None] + offs) % self.n
            ax = self.pts[idx, 0]
            az = self.pts[idx, 1]
            bx = self.pts[(idx + 1) % self.n, 0]
            bz = self.pts[(idx + 1) % self.n, 1]
            sx = bx - ax
            sz = bz - az
            t = np.clip(((px[:, None] - ax) * sx + (pz[:, None] - az) * sz) / (sx * sx + sz * sz), 0, 1)
            cx = ax + sx * t
            cz = az + sz * t
            dist = np.hypot(px[:, None] - cx, pz[:, None] - cz)
            j = dist.argmin(1)
            r = np.arange(len(j))
            d_out[a : a + 16000] = dist[r, j]
            wrap = (k + offs[j]) % self.n
            s_out[a : a + 16000] = (wrap + t[r, j]) * self.spacing
            side = (px - cx[r, j]) * self.nrm[wrap, 0] + (pz - cz[r, j]) * self.nrm[wrap, 1]
            lat_out[a : a + 16000] = side

        return d_out.reshape(shape), s_out.reshape(shape), lat_out.reshape(shape)

    def mountains(self, x, z):
        cx, cz = 15.0, -12.0
        q = np.hypot((x - cx) / 566.0, (z - cz) / 347.0)
        ridge = 1.0 - np.abs(2 * near.value_noise(x, z, 0.0042, 91) - 1)
        peaks = 0.35 + 0.95 * ridge ** 1.4
        detail = 0.9 + 0.2 * near.value_noise(x, z, 0.018, 92)
        base = smooth(1.12, 2.05, q)
        steps = 0.55 + 0.45 * near.value_noise(x, z, 0.0016, 93)

        return base * base * 260.0 * peaks * detail * steps + smooth(1.0, 1.5, q) * 22.0

    def natural(self, x, z):
        hills = 5.0 * (near.value_noise(x, z, 0.0055, 5) - 0.5) + 2.2 * (near.value_noise(x, z, 0.019, 6) - 0.5) + 0.5 * (near.value_noise(x, z, 0.06, 7) - 0.5)

        return hills + self.mountains(x, z)

    def landmarks(self, x, z, d):
        total = np.zeros(np.shape(x))

        for cx, cz, ux, uz, ax, az, length, width, height in self.bluffs:
            a = (x - cx) * ux + (z - cz) * uz
            b = (x - cx) * ax + (z - cz) * az + 9.0 * (near.value_noise(x, z, 0.03, 96) - 0.5)
            along = np.clip(1 - (a / length) ** 2, 0, 1) ** 1.2
            rough = 0.8 + 0.4 * near.value_noise(x, z, 0.05, 97) + 0.15 * (near.value_noise(x, z, 0.16, 98) - 0.5)
            cross = smooth(-width * 0.55, -width * 0.05, b) * (1 - smooth(width * 0.3, width * 1.5, b))
            total += height * along * cross * rough

        for cx, cz, radius, height in self.peaks:
            r = np.hypot(x - cx, z - cz) / radius
            ridge = 1 + 0.18 * (near.value_noise(x, z, 0.012, 99) - 0.5)
            total += height * np.exp(-(r ** 1.6) * 1.8) * ridge

        return total * smooth(42.0, 75.0, d)

    def sample(self, x, z):
        d, s, _ = self.nearest(x, z)
        k = 1 - smooth(15.0, 80.0, d)
        base = self.natural(x, z)

        if self.visual:
            base = base + self.landmarks(x, z, d)

        y = base * (1 - k) + self.profile(s) * k

        return y, d

    def height(self, x, z):
        return self.sample(np.asarray(x, float), np.asarray(z, float))[0]

    def ground_normal(self, x, z):
        e = 0.6
        dx = self.height(x + e, z) - self.height(x - e, z)
        dz = self.height(x, z + e) - self.height(x, z - e)
        n = np.stack([-dx, np.full(np.shape(x), 2 * e), -dz], -1)

        return n / np.linalg.norm(n, axis=-1, keepdims=True)

    def level(self, ids):
        return self.height

    rail_height = height

    def fold(self, index, offsets):
        return offsets

    def ranged(self, index, grow=0):
        return np.ones(np.shape(index), bool)

    def side(self, index, name):
        if name in ("outer", "inner"):
            away = 1 if (self.pts[index] - self.pts.mean(0)) @ self.nrm[index] > 0 else -1

            return away if name == "outer" else -away

        if name == "north":
            return -1 if self.nrm[index, 1] > 0 else 1

        if name == "south":
            return 1 if self.nrm[index, 1] > 0 else -1

        return int(name)


class SpeedScene(Scene):
    def shade(self, data, kind):
        if kind != GROUND or self.ground is None:
            return super().shade(data, kind)

        p = data["pos"]
        surface = self.ground(p[:, 0], p[:, 2])
        deep = p[:, 1] < surface - 0.4

        if not deep.any():
            return super().shade(data, kind)

        lifted = dict(data)
        lifted["pos"] = p.copy()
        lifted["pos"][deep, 1] = surface[deep]

        return super().shade(lifted, kind)


class NoOrtho:
    def pixels(self, x, z):
        return np.zeros((len(x), 4))


def forest_mask(x, z):
    return np.clip((near.value_noise(x, z, 0.0075, 31) - 0.42) * 3.2, 0, 1)


def ground_attr(T, x, z, y, d, nrm):
    n1 = near.value_noise(x, z, 0.11, 3)
    n2 = near.value_noise(x, z, 0.013, 4)
    n3 = near.value_noise(x, z, 0.43, 5)
    steep = 1 - nrm[..., 1]
    w = np.zeros(x.shape + (4,))
    gravel = smooth(13.6, 11.0, d) * (d > 9.3)
    woods = forest_mask(x, z) * smooth(16.0, 30.0, d)
    soil = np.clip((near.value_noise(x, z, 0.021, 74) - 0.66) * 4.0, 0, 1) * smooth(22.0, 40.0, d)
    scree = smooth(0.1, 0.19, steep)
    dirt = np.clip((n2 - 0.5) * 3.2, 0, 1) * 0.45 + scree * 0.9 + smooth(20, 16, d) * 0.12 + woods * 0.35 + soil * 0.8
    paved = (d < 9.6).astype(float)
    grass = np.clip(1 - dirt - gravel, 0, 1)
    w[..., 0] = paved
    w[..., 1] = grass * (1 - paved)
    w[..., 2] = np.clip(dirt, 0, 1) * (1 - paved) * (1 - gravel)
    w[..., 3] = gravel * (1 - paved) + scree * smooth(0.14, 0.2, steep) * 0.4
    w /= np.maximum(w.sum(-1, keepdims=True), 1e-6)
    high = smooth(60, 190, y)
    lush = np.clip((0.45 - near.value_noise(x, z, 0.05, 72)) * 2.5, 0, 1)
    dry = np.clip((near.value_noise(x, z, 0.035, 71) - 0.5) * 2.6, 0, 1) * 0.7 + np.clip((near.value_noise(x, z, 0.009, 77) - 0.45) * 2.0, 0, 1) * 0.5
    meadow = np.clip((near.value_noise(x, z, 0.008, 75) - 0.55) * 3.0, 0, 1)
    scrub = np.clip((near.value_noise(x, z, 0.03, 76) - 0.6) * 3.5, 0, 1) * smooth(25.0, 45.0, d)
    grass_t = GRASS_A[None] + (GRASS_B - GRASS_A)[None] * np.clip(n2 * 1.6 - 0.3, 0, 1)[..., None]
    grass_t = grass_t * (1 + (np.array([1.22, 1.03, 0.65]) - 1) * (dry + high * 0.4)[..., None]) * (1 + (np.array([0.86, 0.96, 0.82]) - 1) * lush[..., None])
    grass_t = grass_t * (1 + (np.array([0.9, 1.0, 1.08]) - 1) * meadow[..., None]) * (1 - 0.18 * scrub[..., None]) * (1 + (np.array([1.05, 1.0, 0.85]) - 1) * scrub[..., None])
    grass_t = grass_t * (1 - 0.32 * woods[..., None]) * (1 + (np.array([1.0, 0.95, 0.9]) - 1) * woods[..., None])
    stripes = (np.sin(d * np.pi / 7.0) > 0) * smooth(14.5, 16.5, d) * (1 - smooth(34.0, 44.0, d))
    grass_t = grass_t * (1 + 0.055 * (stripes * 2 - 1) * smooth(14.5, 16.5, d) * (1 - smooth(34.0, 44.0, d)))[..., None]
    glum = (grass_t @ np.array([0.3, 0.59, 0.11]))[..., None]
    grass_t = glum + (grass_t - glum) * 0.86
    canon = np.stack([ASPHALT_T] * x.size).reshape(x.shape + (3,))
    dirt_t = DIRT_T * (1 + (np.array([0.88, 0.92, 1.02]) - 1) * scree[..., None]) * (1 - 0.15 * woods[..., None])
    tint = canon * w[..., 0:1] + grass_t * w[..., 1:2] + dirt_t * w[..., 2:3] + GRAVEL_T * w[..., 3:4]
    tint = tint * (0.9 + 0.2 * n1)[..., None] * (0.94 + 0.12 * n3)[..., None]
    tint = haze(tint.reshape(-1, 3), d.reshape(-1)).reshape(tint.shape)

    return w, tint


def crease_of(y, r):
    pad = np.pad(y, 2, mode="edge")
    mean = sum(pad[2 + j : pad.shape[0] - 2 + j, 2 + i : pad.shape[1] - 2 + i] for j in (-2, 0, 2) for i in (-2, 0, 2)) / 9.0

    return np.clip((y - mean) / (r * 0.6), -1.5, 1.5)


HAZE_T = np.array([0.58, 0.64, 0.75])
ROCK_COOL = np.array([0.42, 0.45, 0.52])
ROCK_WARM = np.array([0.64, 0.50, 0.36])
ROCK_DARK = np.array([0.32, 0.30, 0.30])
SNOW_T = np.array([0.86, 0.88, 0.93])


def rock_weight(pos, nrm, d, far):
    x, y, z = pos[:, 0], pos[:, 1], pos[:, 2]
    ny = nrm[:, 1]
    lump = near.value_noise(x, z, 0.03, 64) - 0.5
    w = np.maximum(smooth(0.9, 0.78, ny + 0.06 * lump), smooth(140.0, 182.0, y + 25 * lump) * smooth(0.99, 0.9, ny))
    w = np.clip((w - 0.5) * 1.7 + 0.5 + lump * 0.5, 0, 1)

    if not far:
        w = w * smooth(18.0, 26.0, d)

    return w


def rock_tone(pos, nrm, crease, d, tint):
    x, y, z = pos[:, 0], pos[:, 1], pos[:, 2]
    ny = nrm[:, 1]
    warm = np.clip(near.value_noise(x, z, 0.0045, 59) * 1.9 - 0.45, 0, 1)
    broad = near.value_noise(x, z, 0.0012, 61)
    warm = np.clip(warm + 0.45 * (1 - smooth(90.0, 230.0, y)) - 0.15, 0, 1)
    colour = ROCK_COOL[None] * (1 - warm[:, None]) + ROCK_WARM[None] * warm[:, None]
    colour = colour * (1 - 0.5 * broad[:, None]) + ROCK_DARK[None] * 0.5 * broad[:, None]
    warp = y + 18.0 * (near.value_noise(x, z, 0.006, 57) - 0.5)
    strata = 0.5 + 0.5 * np.sin(warp * 0.09 + 2.0 * near.value_noise(x, z, 0.012, 58))
    mid = near.value_noise(x, z + y * 0.5, 0.022, 55)
    big = near.value_noise(x, z, 0.0085, 54)
    cliff = smooth(0.8, 0.5, ny)
    colour = colour * (0.74 + 0.18 * strata + 0.14 * mid + 0.18 * big - 0.16 * cliff)[:, None]
    colour = colour * (1 - 0.45 * np.clip(-crease * 1.3, 0, 1) + 0.14 * np.clip(crease * 1.3, 0, 1))[:, None]
    up = smooth(0.62, 0.9, ny)
    moss = near.value_noise(x, z, 0.02, 56)
    green = np.clip(up * 0.7 + (moss - 0.5) * 1.4, 0, 0.75) * (1 - smooth(115.0, 185.0, y))
    colour = colour * (1 - green[:, None]) + tint * green[:, None]
    line = y + 34 * (near.value_noise(x, z, 0.008, 60) - 0.5) + 14 * (near.value_noise(x, z, 0.03, 62) - 0.5)
    snow = smooth(212.0, 262.0, line) * smooth(0.5, 0.78, ny + 0.1 * (mid - 0.5))
    colour = colour * (1 - snow[:, None] * 0.82) + SNOW_T * snow[:, None] * 0.82

    return haze(colour, d)


def haze(colour, d):
    far = smooth(240.0, 950.0, d)[:, None]
    lum = colour @ np.array([0.3, 0.59, 0.11])
    colour = colour * (1 - far * 0.22) + lum[:, None] * np.array([0.92, 0.97, 1.08]) * far * 0.22

    return colour * (1 - far * 0.3) + HAZE_T * (0.55 + 0.6 * lum[:, None]) * far * 0.3


def terrain_parts(scene, lod, key, tris, pos, flat_w, flat_t, flat_n, raw, crease, d, far):
    wr = rock_weight(pos, raw, d, far)
    tone = rock_tone(pos, raw, crease, d, flat_t)
    lo = wr[tris].min(1)
    hi = wr[tris].max(1)
    rock = lo > 0.97
    grass = hi < 0.03
    mixed = ~rock & ~grass

    for sel, layer, layer_b, weight, colour in (
        (rock, props.GROUND_ROCK, props.GROUND_ROCK, 0.0, tone),
        (mixed, GRASS_LAYER, props.GROUND_ROCK, wr, flat_t * (1 - wr[:, None]) + tone * wr[:, None]),
    ):
        if not sel.any():
            continue

        used, inverse = np.unique(tris[sel].reshape(-1), return_inverse=True)
        w = weight if np.isscalar(weight) else weight[used]
        scene.add(GROUND, (lod,), pos[used], inverse.reshape(-1, 3), np.zeros((len(used), 2)), colour[used], flat_n[used], layer, layer_b, w, key=key)

    if grass.any():
        near.add_ground(scene, lod, key, tris[grass], pos, flat_w, flat_t, flat_n)

    return wr, tone


def relief_normals(T, x, z, r, d):
    e = r * 0.5
    lift = 1 + 0.5 * smooth(20.0, 70.0, d)
    dx = (T.height(x + e, z) - T.height(x - e, z)) / (2 * e)
    dz = (T.height(x, z + e) - T.height(x, z - e)) / (2 * e)

    return np.stack([-dx * lift, np.ones(np.shape(x)), -dz * lift], -1)


def add_cell(T, scene, key, rect, r, lod, far, taken_rock):
    x0, z0, x1, z1 = rect
    nx = int(round((x1 - x0) / r))
    nz = int(round((z1 - z0) / r))
    xs = x0 + (np.arange(nx + 3) - 1) * r
    zs = z0 + (np.arange(nz + 3) - 1) * r
    gx, gz = np.meshgrid(xs, zs)
    y, d = T.sample(gx, gz)
    gy, gx_ = np.gradient(y, r)
    raw_all = np.stack([-gx_, np.full(y.shape, 1.0), -gy], -1)
    raw_all /= np.linalg.norm(raw_all, axis=-1, keepdims=True)
    nrm_all = relief_normals(T, gx, gz, r, d)
    nrm_all /= np.linalg.norm(nrm_all, axis=-1, keepdims=True)
    crease = crease_of(y, r)[1:-1, 1:-1].reshape(-1)
    y = y[1:-1, 1:-1]
    d = d[1:-1, 1:-1]
    nrm = nrm_all[1:-1, 1:-1]
    raw = raw_all[1:-1, 1:-1].reshape(-1, 3)
    gx = gx[1:-1, 1:-1]
    gz = gz[1:-1, 1:-1]
    under = (d < 13.8) & (not far)
    py = y - np.where(under, 0.08 + 0.05 * lod, 0.0)
    w, tint = ground_attr(T, gx, gz, y, d, raw_all[1:-1, 1:-1])
    pos = np.stack([gx, py, gz], -1).reshape(-1, 3)
    flat_w = w.reshape(-1, 4)
    flat_t = tint.reshape(-1, 3)
    flat_n = nrm.reshape(-1, 3)
    row = nx + 1
    j, i = np.mgrid[0:nz, 0:nx]
    a = (j * row + i).reshape(-1)
    tris = np.concatenate([np.stack([a, a + row + 1, a + row], 1), np.stack([a, a + 1, a + row + 1], 1)])
    dtri = d.reshape(-1)[tris]
    hidden = (dtri.max(1) < 8.8) | ((dtri.min(1) > 9.4) & (dtri.max(1) < 13.2) & (lod < 2))
    tris = tris[~hidden]
    wr, tone = terrain_parts(scene, lod, key, tris, pos, flat_w, flat_t, flat_n, raw, crease, d.reshape(-1), False)
    skirt_t = flat_t * (1 - wr[:, None]) + tone * wr[:, None]

    edges = []

    for sel in (np.arange(nx), np.arange(nx) + nz * row, np.arange(nz) * row, np.arange(nz) * row + nx):
        pass

    top = np.arange(nx + 1)
    runs = [(top, np.roll(top, -1)[:-1]), ]
    lines = [np.arange(nx + 1), np.arange(nx + 1) + nz * row, np.arange(nz + 1) * row, np.arange(nz + 1) * row + nx]

    for line in lines:
        e0 = line[:-1]
        e1 = line[1:]
        m = len(e0)
        topi = np.concatenate([e0, e1])
        low = pos[topi] - [0, 4.0 + 0.5 * lod, 0]
        verts = np.concatenate([pos[topi], low])
        t = np.arange(m)
        st = np.concatenate([np.stack([t, t + m, t + 3 * m], 1), np.stack([t, t + 3 * m, t + 2 * m], 1)])
        source = np.concatenate([topi, topi])
        main = np.where(wr[source] > 0.5, props.GROUND_ROCK, near.LAYER[flat_w[source].argmax(1)])
        scene.add(GROUND, (lod,), verts, st, np.zeros((len(verts), 2)), skirt_t[source], flat_n[source], main, weight=0.0, key=key)


def build_ground(T, scene):
    cells = {}
    n_cells = 0

    gx = np.arange(-DOMAIN_X, DOMAIN_X + 1, CELL)
    gz = np.arange(-DOMAIN_Z, DOMAIN_Z + 1, CELL)
    near_keys = set()

    for xi in range(len(gx) - 1):
        for zi in range(len(gz) - 1):
            cx = (gx[xi] + gx[xi + 1]) / 2
            cz = (gz[zi] + gz[zi + 1]) / 2
            dist = float(T.nearest(np.array([cx]), np.array([cz]))[0][0])

            if dist < 150:
                near_keys.add((xi, zi))

    for xi, zi in sorted(near_keys):
        x0, z0 = gx[xi], gz[zi]
        rect = (x0, z0, x0 + CELL, z0 + CELL)
        key = (int(np.floor((x0 + CELL / 2) / CELL)), int(np.floor((z0 + CELL / 2) / CELL)))
        cx = x0 + CELL / 2
        cz = z0 + CELL / 2
        dist = float(T.nearest(np.array([cx]), np.array([cz]))[0][0]) - 34

        for lod in range(3):
            r = (3.0 if dist <= 26 else 6.0 if dist <= 68 else 12.0) if lod == 0 else ((6.0 if dist <= 68 else 12.0) if lod == 1 else 12.0)
            add_cell(T, scene, key, rect, r, lod, False, None)

        n_cells += 1

    print("near cells", n_cells)
    far = 0
    step = FAR_CELL
    fx0 = -math.ceil(DOMAIN_X / step) * step
    fz0 = -math.ceil(DOMAIN_Z / step) * step

    for x0 in np.arange(fx0, DOMAIN_X, step):
        for z0 in np.arange(fz0, DOMAIN_Z, step):
            key = (1000 + int(np.floor((x0 + step / 2) / FAR_CELL)), 1000 + int(np.floor((z0 + step / 2) / FAR_CELL)))
            sub = 18.0
            nx = int(round(step / sub))
            sx = step / nx
            xs = x0 + np.arange(nx + 1) * sx
            zs = z0 + np.arange(nx + 1) * sx
            lat_x, lat_z = np.meshgrid(xs, zs)
            keep = np.ones((nx, nx), bool)

            for qi in range(nx):
                for qj in range(nx):
                    mx = xs[qi] + sx / 2
                    mz = zs[qj] + sx / 2
                    cxk = int(np.floor((mx + DOMAIN_X) / CELL))
                    czk = int(np.floor((mz + DOMAIN_Z) / CELL))

                    if (cxk, czk) in near_keys:
                        keep[qj, qi] = False

            if not keep.any():
                continue

            add_far(T, scene, key, xs, zs, keep)
            far += 1

    print("far cells", far)


def add_far(T, scene, key, xs, zs, keep):
    nx = len(xs) - 1
    r = xs[1] - xs[0]
    ext_x = np.concatenate([[xs[0] - r], xs, [xs[-1] + r]])
    ext_z = np.concatenate([[zs[0] - r], zs, [zs[-1] + r]])
    gx, gz = np.meshgrid(ext_x, ext_z)
    y, d = T.sample(gx, gz)
    gy, gx_ = np.gradient(y, r)
    raw_all = np.stack([-gx_, np.full(y.shape, 1.0), -gy], -1)
    raw_all /= np.linalg.norm(raw_all, axis=-1, keepdims=True)
    nrm_all = relief_normals(T, gx, gz, r, d)
    nrm_all /= np.linalg.norm(nrm_all, axis=-1, keepdims=True)
    crease = crease_of(y, r)[1:-1, 1:-1].reshape(-1)
    y = y[1:-1, 1:-1]
    d = d[1:-1, 1:-1]
    nrm = nrm_all[1:-1, 1:-1]
    raw = raw_all[1:-1, 1:-1].reshape(-1, 3)
    gx = gx[1:-1, 1:-1]
    gz = gz[1:-1, 1:-1]
    w, tint = ground_attr(T, gx, gz, y, d, raw_all[1:-1, 1:-1])
    under = np.pad(~keep, 1, constant_values=True)
    sunk = under[:-1, :-1] & under[1:, :-1] & under[:-1, 1:] & under[1:, 1:]
    y = y - np.where(sunk, 4.0, 0.0)
    pos = np.stack([gx, y, gz], -1).reshape(-1, 3)
    flat_w = w.reshape(-1, 4)
    flat_t = tint.reshape(-1, 3)
    flat_n = nrm.reshape(-1, 3)
    row = nx + 1
    j, i = np.nonzero(keep | ~keep)
    a = j * row + i
    tris = np.concatenate([np.stack([a, a + row + 1, a + row], 1), np.stack([a, a + 1, a + row + 1], 1)])
    wr, tone = terrain_parts(scene, 2, key, tris, pos, flat_w, flat_t, flat_n, raw, crease, d.reshape(-1), True)
    skirt_t = flat_t * (1 - wr[:, None]) + tone * wr[:, None]

    for line, other in (
        (np.arange(nx), keep[0, :]),
        (np.arange(nx) + nx * row, keep[-1, :]),
    ):
        pass

    for ring in (0, 1, 2, 3):
        if ring == 0:
            line = np.arange(nx + 1)
            ok = keep[0, :]
        elif ring == 1:
            line = np.arange(nx + 1) + nx * row
            ok = keep[-1, :]
        elif ring == 2:
            line = np.arange(nx + 1) * row
            ok = keep[:, 0]
        else:
            line = np.arange(nx + 1) * row + nx
            ok = keep[:, -1]

        e0 = line[:-1][ok]
        e1 = line[1:][ok]

        if len(e0) == 0:
            continue

        m = len(e0)
        topi = np.concatenate([e0, e1])
        low = pos[topi] - [0, 14.0, 0]
        verts = np.concatenate([pos[topi], low])
        t = np.arange(m)
        st = np.concatenate([np.stack([t, t + m, t + 3 * m], 1), np.stack([t, t + 3 * m, t + 2 * m], 1)])
        source = np.concatenate([topi, topi])
        main = np.where(wr[source] > 0.5, props.GROUND_ROCK, near.LAYER[flat_w[source].argmax(1)])
        scene.add(GROUND, (2,), verts, st, np.zeros((len(verts), 2)), skirt_t[source], flat_n[source], main, weight=0.0, key=key)


def repair_zones(T, ev, line):
    zones = []
    n = T.n
    rng = np.random.default_rng(17)

    for k, s in enumerate(ev.starts):
        a = (s - int(rng.uniform(52, 64))) % n
        b = (s - int(rng.uniform(14, 24))) % n
        ids = (a + np.arange((b - a) % n)) % n
        centre = float(np.mean(line[ids]))
        half = float(rng.uniform(2.6, 3.6))
        zones.append((a, b, max(centre - half, -HALF_ROAD + 0.6), min(centre + half, HALF_ROAD - 0.6), 0.19))

        if k % 2 == 0:
            m, length = corner_mid(ev, s, n)
            a = (m - length // 5) % n
            b = (m + length // 6) % n
            side = float(np.sign(np.mean(line[(a + np.arange((b - a) % n)) % n])) or 1)
            zones.append((a, b, 1.2 if side > 0 else -HALF_ROAD + 0.6, HALF_ROAD - 0.6 if side > 0 else -1.2, 0.14))

    zones.append(((-38) % n, 6, -HALF_ROAD + 0.6, HALF_ROAD - 0.6, 0.1))

    return zones


def zone_mask(T, zones, idx, offs):
    m = np.zeros(offs.shape)
    depth = np.zeros(offs.shape)
    n = T.n

    for a, b, lo, hi, dark in zones:
        length = (b - a) % n
        along = (idx[:, None] - a) % n
        inside = (along <= length).astype(float)
        lateral = smooth(lo - 0.5, lo + 0.2, offs) * (1 - smooth(hi - 0.2, hi + 0.5, offs))
        hit = inside * lateral
        m = np.maximum(m, hit)
        depth = np.maximum(depth, hit * dark)

    return m, depth


def road(T, scene, ev):
    line, bend = near.racing_line(T)
    braking = np.clip(near.smooth_loop(np.maximum.reduce([np.roll(bend, -k) for k in range(10, 55, 5)]) - bend, 6) * 40, 0, 1)
    zones = repair_zones(T, ev, line)
    s_all = np.arange(T.n) * T.spacing
    hue = np.ones((T.n, 3))
    back = (np.arange(T.n) >= 400) & (np.arange(T.n) < 525)
    grid = (np.arange(T.n) >= T.n - 70) | (np.arange(T.n) < 70)
    hue[back] = (1.05, 1.0, 0.93)
    hue[grid] = (0.95, 0.985, 1.04)
    hue = np.stack([near.smooth_loop(hue[:, k], 8) for k in range(3)], 1)

    for lod, (step, across) in enumerate(((1, 12), (2, 6), (5, 3))):
        ids = list(range(T.lo, T.hi, step)) + [T.hi]
        rows = []

        for raw in ids:
            i = raw % T.n
            hl, hr = T.halfs[i]
            inner = np.linspace(-hl + 0.47, hr - 0.47, across + 1)
            strips = [
                (np.array([-hl - 0.3, -hl + 0.0, -hl + 0.30]), "edge"),
                (np.array([-hl + 0.30, -hl + 0.47]), "paint"),
                (inner, "main"),
                (np.array([hr - 0.47, hr - 0.30]), "paint"),
                (np.array([hr - 0.30, hr + 0.0, hr + 0.3]), "edge"),
            ]
            rows.append((i, raw, strips))

        groups = []

        for k in range(len(rows) - 1):
            i = rows[k][0]
            key = (int(np.floor(T.pts[i, 0] / CELL)), int(np.floor(T.pts[i, 1] / CELL)))

            if groups and groups[-1][0] == key:
                groups[-1][2] = k + 1
            else:
                groups.append([key, k, k + 1])

        for key, first, last in groups:
            for s in range(5):
                kind = rows[first][2][s][1]
                offs = np.array([rows[k][2][s][0] for k in range(first, last + 1)])
                idx = np.array([rows[k][0] for k in range(first, last + 1)])
                raw = np.array([rows[k][1] for k in range(first, last + 1)])
                x = T.pts[idx, 0, None] + T.nrm[idx, 0, None] * offs
                z = T.pts[idx, 1, None] + T.nrm[idx, 1, None] * offs
                y = T.height(x, z) + 0.014
                hl = T.halfs[idx, 0, None]
                hr = T.halfs[idx, 1, None]
                outer = np.minimum(offs + hl, hr - offs)
                y = np.where(outer < -0.2, y - 0.06, y)
                grain = near.value_noise(x, z, 0.9, 11)
                broad = near.value_noise(x, z, 0.09, 12)
                mid = near.value_noise(x, z, 0.31, 13)
                along = s_all[idx][:, None] + 0 * offs

                if kind == "paint":
                    worn = ev.apex[idx, None] * 0.25 + ev.brake[idx, None] * 0.1
                    wear = np.clip(0.80 + 0.32 * mid + 0.22 * grain - 0.2 - worn * near.value_noise(along, offs, 0.4, 19), 0.55, 1.05)
                    tint = np.array([0.80, 0.79, 0.76])[None, None] * wear[..., None]
                    layer = PAINT_LAYER
                else:
                    sector = near.value_noise(along, np.zeros_like(offs), 1 / 150.0, 41) - 0.5
                    patchy = near.value_noise(along, offs, 1 / 17.0, 42) - 0.5
                    shade = T.cfg["asphalt"] + 0.08 * (broad - 0.5) + 0.04 * (mid - 0.5) + 0.16 * sector + 0.07 * patchy
                    shade = shade * (1 + 0.03 * np.exp(-((offs / 3.5) ** 2)))
                    repaired, depth = zone_mask(T, zones, idx, offs)
                    shade = shade * (1 - depth)
                    off = offs - line[idx, None]
                    breakup = 0.55 + 0.9 * near.value_noise(along, offs * 0.3, 1 / 21.0, 15)
                    old = 0.085 * np.exp(-((off / 2.3) ** 2)) * breakup
                    event = np.clip(ev.brake[idx, None] * 1.0 + ev.apex[idx, None] * 0.55 + ev.exit[idx, None] * 0.5, 0, 1.2)
                    pairs = 0.13 * np.exp(-(((np.abs(off) - 0.82) / 0.38) ** 2)) * event * (0.5 + near.value_noise(along, offs, 1 / 9.0, 16))
                    rubber = (old + pairs) * T.cfg["rubber"] * (1 - repaired * 0.7)
                    shade = shade * (1 - rubber)
                    tint = np.stack([shade, shade * 1.004, shade * 1.025], -1) * hue[idx][:, None, :]
                    tint = tint * (1 + repaired[..., None] * np.array([-0.02, 0.0, 0.03]))
                    dust = np.clip(1 - outer / 1.5, 0, 1) * (0.35 + 0.65 * near.value_noise(x, z, 0.55, 16))
                    tint = tint * (1 - dust[..., None] * 0.6) + np.array([0.46, 0.43, 0.37]) * (dust[..., None] * 0.6)
                    layer = ASPHALT

                pos = np.stack([x, y, z], -1)
                verts, tris = props.strip(pos)
                normal = T.ground_normal(x, z).reshape(-1, 3)
                scene.add(ROAD if lod == 0 else GROUND, (lod,), verts, tris, np.zeros((len(verts), 2)), tint.reshape(-1, 3), normal, layer, weight=1.0 if lod == 0 else 0.0, key=key)

    return line, braking, zones


def markings(T, scene, ev, line, zones):
    rng = np.random.default_rng(23)
    n = T.n
    tan = T.tan
    white = (0.86, 0.85, 0.82)
    seam = (0.16, 0.16, 0.17)
    start = 0
    hl, hr = T.halfs[start]
    count = int((hl + hr - 0.9) // 1.1)

    for k in range(count):
        o = -hl + 0.45 + (k + 0.5) * (hl + hr - 0.9) / count
        c = T.pts[start] + T.nrm[start] * o
        near.decal(T, scene, c, tan[start], 0.9, (hl + hr - 0.9) / count, "check", (0.82, 0.82, 0.80), 0.9, 0.034, (0, 1), 1)

    for slot in range(11):
        s = int(round(start - 3.0 - slot * 3.5)) % n
        lat = 2.6 * (1 if slot % 2 == 0 else -1)
        right = np.array([-tan[s, 1], tan[s, 0]])
        c = T.pts[s] + right * lat
        front = c + tan[s] * 2.7
        paint = float(rng.uniform(0.6, 0.95))
        near.decal(T, scene, front, right, 2.5, 0.2, "line", white, paint, 0.032, (0, 1))

        for end in (-1.16, 1.16):
            near.decal(T, scene, front - tan[s] * 0.55 + right * end, tan[s], 1.1, 0.16, "line", white, paint * float(rng.uniform(0.8, 1.0)), 0.032, (0, 1))

        o = float((c - T.pts[s]) @ T.nrm[s])
        near.path_decal(T, scene, s - 1, int(rng.integers(4, 8)), o + rng.uniform(-0.15, 0.15), 1.9, "skid", (0.55, 0.55, 0.55), rng.uniform(0.2, 0.42))
        near.decal(T, scene, c - tan[s] * rng.uniform(0, 1.5), tan[s], 1.5, 1.2, "stain", (0.5, 0.5, 0.5), rng.uniform(0.25, 0.5))

    for a, b, lo, hi, dark in zones:
        length = (b - a) % n

        for end in (a, b):
            mid = (lo + hi) / 2
            c = T.pts[end] + T.nrm[end] * mid
            near.decal(T, scene, c, T.nrm[end], hi - lo, 0.08, "line", seam, 0.34, 0.037, (0,))

        for edge in (lo, hi):
            if abs(edge) < HALF_ROAD - 1.0:
                near.path_decal(T, scene, a, length, edge, 0.07, "line", seam, 0.2, 0.037, (0,))

        if length > 12:
            for _ in range(2):
                s = (a + int(rng.integers(2, length - 2))) % n
                c = T.pts[s] + T.nrm[s] * rng.uniform(lo + 0.6, hi - 0.6)
                turn = rng.uniform(-0.5, 0.5)
                d = np.array([tan[s, 0] * math.cos(turn) - tan[s, 1] * math.sin(turn), tan[s, 0] * math.sin(turn) + tan[s, 1] * math.cos(turn)])
                near.decal(T, scene, c, d, rng.uniform(2.5, 4.5), rng.uniform(0.8, 1.2), "crack", (0.9, 0.9, 0.9), rng.uniform(0.25, 0.4), 0.03)

    for s in ev.starts:
        for k in range(int(rng.integers(3, 6))):
            length = int(rng.integers(8, 20))
            end = (s - int(rng.integers(0, 14))) % n
            begin = (end - length) % n
            lane = line[(begin + np.arange(length + 1)) % n] + rng.normal(0, 0.7) + np.linspace(0, rng.normal(0, 0.6), length + 1)
            alpha = float(rng.uniform(0.28, 0.55)) if k < 2 else float(rng.uniform(0.12, 0.25))
            near.path_decal(T, scene, begin, length, np.clip(lane, -HALF_ROAD + 1.5, HALF_ROAD - 1.5), rng.uniform(1.6, 1.9), "skid", (0.55, 0.55, 0.56), alpha, 0.034 + rng.random() * 0.004)

        m, span = corner_mid(ev, s, n)

        for k in range(int(rng.integers(1, 3))):
            length = int(rng.integers(6, 12))
            begin = (m - length // 2 + int(rng.integers(-6, 6))) % n
            lane = line[(begin + np.arange(length + 1)) % n] + np.linspace(rng.normal(0, 0.5), rng.normal(0, 1.2), length + 1)
            near.path_decal(T, scene, begin, length, np.clip(lane, -HALF_ROAD + 1.5, HALF_ROAD - 1.5), rng.uniform(1.6, 1.9), "skid", (0.55, 0.55, 0.56), float(rng.uniform(0.15, 0.3)), 0.035)

        e = min(ev.ends, key=lambda e: (e - s) % n)
        length = int(rng.integers(7, 14))
        lane = line[(e + np.arange(length + 1)) % n] + 0.4 * np.sin(np.linspace(0, rng.uniform(4, 8), length + 1)) + rng.normal(0, 0.5)
        near.path_decal(T, scene, e, length, np.clip(lane, -HALF_ROAD + 1.5, HALF_ROAD - 1.5), 1.7, "skid", (0.55, 0.55, 0.56), float(rng.uniform(0.25, 0.4)), 0.035)

        apex_side = T.side(m, "inner")
        c = T.pts[m] + T.nrm[m] * apex_side * (HALF_ROAD - 2.4)
        shade = float(rng.uniform(0.55, 0.7))
        near.decal(T, scene, c, tan[m], rng.uniform(3.5, 6.0), rng.uniform(1.6, 2.6), "patch", (shade, shade, shade * 1.03), float(rng.uniform(0.5, 0.75)), 0.026)

        for k in range(2):
            q = (m + int(rng.integers(-10, 10))) % n
            c = T.pts[q] + T.nrm[q] * apex_side * (HALF_ROAD - 1.4 - rng.uniform(0, 1.0))
            near.decal(T, scene, c, tan[q], rng.uniform(3.0, 6.0), rng.uniform(0.9, 1.4), "crack", (0.9, 0.9, 0.9), float(rng.uniform(0.3, 0.5)), 0.03)

    for _ in range(8):
        s = int(rng.integers(0, n))
        length = int(rng.integers(10, 30))
        lane = line[(s + np.arange(length + 1)) % n] + rng.normal(0, 1.4) + np.linspace(0, rng.normal(0, 0.8), length + 1)
        near.path_decal(T, scene, s, length, np.clip(lane, -HALF_ROAD + 1.5, HALF_ROAD - 1.5), rng.uniform(1.65, 1.95), "skid", (0.55, 0.55, 0.56), float(rng.uniform(0.08, 0.18)), 0.034 + rng.random() * 0.004)

    for k in range(9):
        s = int(rng.integers(70, n - 70))
        o = rng.uniform(-HALF_ROAD + 2.0, HALF_ROAD - 2.0)
        c = T.pts[s] + T.nrm[s] * o
        shade = float(rng.uniform(0.55, 0.78))
        near.decal(T, scene, c, tan[s], rng.uniform(1.5, 6.5), rng.uniform(0.9, 2.8), "patch", (shade, shade, shade * 1.03), float(rng.uniform(0.4, 0.7)), 0.026)

    for k in range(24):
        s = int(rng.integers(0, n))
        edge = rng.choice([-1, 1]) * (HALF_ROAD - rng.uniform(0.9, 2.6))
        c = T.pts[s] + T.nrm[s] * edge
        turn = rng.uniform(-0.4, 0.4) + (math.pi / 2 if rng.random() < 0.25 else 0)
        d = np.array([tan[s, 0] * math.cos(turn) - tan[s, 1] * math.sin(turn), tan[s, 0] * math.sin(turn) + tan[s, 1] * math.cos(turn)])
        near.decal(T, scene, c, d, rng.uniform(2.5, 6.5), rng.uniform(0.8, 1.5), "crack", (0.9, 0.9, 0.9), float(rng.uniform(0.25, 0.45)), 0.03, (0,))

    for k in range(12, n - 4, 23):
        side = -1 if ev.curve[k] > 0 else 1
        side = side if ev.arc[k] else T.side(k, "north")
        c = T.pts[k] + T.nrm[k] * side * (HALF_ROAD - 0.78)
        near.decal(T, scene, c, tan[k], 0.85, 0.5, "drain", (0.62, 0.62, 0.64), 1.0, 0.032)


def shoulder(T, scene, ev):
    rows_by_lod = ((0, 1, np.array([0.12, 0.6, 1.2, 1.9, 2.6, 3.1, 3.5, 3.95, 4.5])), (1, 3, np.array([0.12, 1.6, 3.5, 4.5])))
    grid = (np.arange(T.n) >= T.n - 64) | (np.arange(T.n) < 72)

    for lod, step, es in rows_by_lod:
        ids = np.array(list(range(0, T.n, step)) + [T.n]) % T.n

        for side, sign in ((0, -1), (1, 1)):
            off = sign * (T.halfs[ids, side][:, None] + es[None, :])
            x = T.pts[ids, 0, None] + T.nrm[ids, 0, None] * off
            z = T.pts[ids, 1, None] + T.nrm[ids, 1, None] * off
            y = T.height(x, z) - 0.012
            y[:, 0] -= 0.04
            e = np.broadcast_to(es[None, :], x.shape)
            n1 = near.value_noise(x, z, 0.45, 61)
            n2 = near.value_noise(x, z, 0.08, 62)
            n3 = near.value_noise(x, z, 1.3, 63)
            mix = smooth(1.0 + 0.6 * n2, 2.3 + 0.7 * n1, e)
            outside = ev.curve[ids, None] * sign < 0
            runoff = (ev.exit[ids, None] + ev.apex[ids, None] * 0.6) * outside * smooth(3.0, 0.6, e)
            gravel = np.array([0.50, 0.465, 0.40]) * (0.82 + 0.3 * n3)[..., None]
            gravel = gravel * (1 - 0.22 * runoff[..., None])
            dry = np.clip((near.value_noise(x, z, 0.035, 71) - 0.5) * 2.6, 0, 1) * 0.6
            verge = (GRASS_A + (GRASS_B - GRASS_A) * 0.4) * (1 + (np.array([1.25, 1.05, 0.62]) - 1) * (0.5 + 0.4 * n1 + dry)[..., None]) * 0.86
            tint = gravel * (1 - mix[..., None]) + verge * mix[..., None]
            contact = np.exp(-(((e - 3.5) / 0.42) ** 2))
            tint = tint * (1 - 0.42 * contact[..., None])
            weight = np.clip(mix + (n1 - 0.5) * 0.3, 0, 1)
            la = np.full(x.shape, GRAVEL_LAYER)
            lb = np.full(x.shape, GRASS_LAYER)
            paved = grid[ids][:, None] & (e < 3.9)

            if paved.any():
                tint = np.where(paved[..., None], np.array([0.58, 0.57, 0.545]) * (0.92 + 0.12 * n2)[..., None] * (1 - 0.3 * contact[..., None]), tint)
                la = np.where(paved, CONCRETE_LAYER, la)
                lb = np.where(paved, CONCRETE_LAYER, lb)
                weight = np.where(paved, 0.0, weight)

            normal = T.ground_normal(x, z)
            pos = np.stack([x, y, z], -1)

            for a in range(0, len(ids) - 1, 24 // step):
                b = min(a + 24 // step + 1, len(ids))
                verts, tris = props.strip(pos[a:b])
                mid_pt = pos[(a + b) // 2, len(es) // 2]
                key = (int(np.floor(T.pts[ids[(a + b) // 2], 0] / CELL)), int(np.floor(T.pts[ids[(a + b) // 2], 1] / CELL)))
                part = slice(a, b)
                lap = la[part].reshape(-1)
                lbp = lb[part].reshape(-1)
                scene.add(GROUND, (lod,), verts, tris, np.zeros((len(verts), 2)), tint[part].reshape(-1, 3), normal[part].reshape(-1, 3), lap, lbp, weight[part].reshape(-1), key=key)


def kerb_wear(T, scene, items):
    for data, kind in items:
        p = data["pos"]
        d, s, lat = T.nearest(p[:, 0], p[:, 2])
        e = d - HALF_ROAD
        chip = near.value_noise(p[:, 0], p[:, 2], 2.2, 81)
        grime = near.value_noise(p[:, 0], p[:, 2], 0.35, 82)
        dirt = np.clip((e - 0.75) / 0.45, 0, 1) * (0.5 + 0.5 * grime)
        rubber = np.clip(1 - e / 0.45, 0, 1) * (0.35 + 0.65 * near.value_noise(p[:, 0], p[:, 2], 0.6, 83))
        brown = np.array([0.40, 0.34, 0.26])
        t = data["tint"]
        t *= (0.9 + 0.16 * grime)[:, None]
        t[:] = t * (1 - dirt[:, None] * 0.55) + brown * (dirt[:, None] * 0.55)
        t *= (1 - 0.45 * rubber)[:, None]
        chipped = chip > 0.82
        t[chipped] = t[chipped] * 0.55 + np.array([0.33, 0.32, 0.30]) * 0.45


def barrier_wear(T, scene, items):
    for data, kind in items:
        if kind != SOLID:
            continue

        p = data["pos"]
        ground = T.height(p[:, 0], p[:, 2])
        lift = p[:, 1] - ground
        patch = near.value_noise(p[:, 0], p[:, 2], 0.12, 85)
        streak = near.value_noise(p[:, 0] * 1.0, p[:, 2] * 1.0, 0.9, 86)
        low = np.clip(1 - lift / 0.55, 0, 1)
        t = data["tint"]
        t *= (0.86 + 0.26 * patch)[:, None]
        mud = np.array([0.30, 0.26, 0.20])
        k = (low * (0.3 + 0.35 * streak))[:, None]
        t[:] = t * (1 - k) + mud * k


def barriers(T, scene, occ):
    bend = np.roll(T.pts, -3, 0) + np.roll(T.pts, 3, 0) - 2 * T.pts
    bend = near.smooth_loop((bend * T.nrm).sum(1) / 9.0, 6)
    lines = []

    for side, sign in ((0, -1), (1, 1)):
        line = T.pts + T.nrm * (sign * T.lim[:, side])[:, None]
        outer = (bend * sign < 0) & (np.abs(bend) > 0.0030)
        centre = np.zeros(T.n, bool)
        edge_ids = np.nonzero(outer & ~np.roll(outer, 1))[0]

        for e0 in edge_ids:
            run_len = 0

            while outer[(e0 + run_len) % T.n] and run_len < T.n:
                run_len += 1

            mid = e0 + run_len // 2

            for k in range(-12, 13):
                centre[(mid + k) % T.n] = True

        kind = np.where(centre, 2, 0)
        pit = (np.arange(T.n) > T.n - 60) | (np.arange(T.n) < 70)

        if sign > 0:
            kind[pit & (kind == 0)] = 1

        votes = np.stack([np.convolve(np.concatenate([(kind == k)[-5:], kind == k, (kind == k)[:5]]).astype(float), np.ones(11), "valid") for k in range(3)], 1)
        kind = votes.argmax(1)
        run = [0]
        order = list(range(T.n)) + [0]
        runs = []
        current = [order[0]]

        for i in order[1:]:
            if kind[i % T.n] != kind[current[0] % T.n]:
                current.append(i % T.n)
                runs.append(current)
                current = [i % T.n]
            else:
                current.append(i % T.n)

        runs.append(current)

        for ids in runs:
            ids = np.array(ids)

            if len(ids) < 2:
                continue

            points = line[ids]
            toward = -sign * T.nrm[ids]
            what = int(kind[ids[1] if len(ids) > 1 else ids[0]])
            build = (props.armco, props.wall, props.tyres)[what]
            build(scene, occ, points, toward, T.height)

            lines.append((side, sign, what))

    return lines


def kerb_extra(T, scene):
    pass


def place(T, i, sign, gap):
    away = T.nrm[i] * sign
    c = T.pts[i] + away * (T.lim[i, 0 if sign < 0 else 1] + gap)
    y = float(T.height(np.array([c[0]]), np.array([c[1]]))[0])

    return c, away, y


def frame_across(T, i, sign, gap):
    c, away, y = place(T, i, sign, gap)

    return props.Frame(c[0], y, c[1], away[1], -away[0]), c, away


def arrow_board(T, scene, occ, i, sign, turn_left):
    c = T.pts[i] + T.nrm[i] * sign * (T.lim[i, 0] + 3.2)
    y = float(T.height(np.array([c[0]]), np.array([c[1]]))[0])
    f = props.Frame(c[0], y, c[1], T.nrm[i, 0], T.nrm[i, 1])
    w, h = 6.4, 3.0
    dark = (0.07, 0.07, 0.08)

    for u in (-w / 2 + 0.3, w / 2 - 0.3):
        props.beam(scene, f.at(u, -0.4, 0.12), f.at(u, 1.2 + h, 0.12), 0.14, props.METAL, props.STEEL, (0, 1))

    props.face(scene, [f.at(-w / 2, 1.2, 0.0), f.at(w / 2, 1.2, 0.0), f.at(w / 2, 1.2 + h, 0.0), f.at(-w / 2, 1.2 + h, 0.0)], -f.v, props.PAINT, dark, 2.0)
    props.face(scene, [f.at(w / 2, 1.2, 0.04), f.at(-w / 2, 1.2, 0.04), f.at(-w / 2, 1.2 + h, 0.04), f.at(w / 2, 1.2 + h, 0.04)], f.v, props.METAL, props.DARK, 2.0)
    toward = 1 if turn_left else -1
    yellow = (0.95, 0.74, 0.08)

    for k in range(3):
        u0 = (-1.6 + k * 1.15) * toward * -1
        pts = [(u0 - 0.65 * toward, 1.2 + 0.25), (u0 + 0.25 * toward, 1.2 + h / 2), (u0 - 0.65 * toward, 1.2 + h - 0.25), (u0 - 0.1 * toward, 1.2 + h - 0.25), (u0 + 0.8 * toward, 1.2 + h / 2), (u0 - 0.1 * toward, 1.2 + 0.25)]
        quad_a = [f.at(pts[0][0], pts[0][1], -0.03), f.at(pts[1][0], pts[1][1], -0.03), f.at(pts[4][0], pts[4][1], -0.03), f.at(pts[5][0], pts[5][1], -0.03)]
        quad_b = [f.at(pts[1][0], pts[1][1], -0.03), f.at(pts[2][0], pts[2][1], -0.03), f.at(pts[3][0], pts[3][1], -0.03), f.at(pts[4][0], pts[4][1], -0.03)]

        for quad in (quad_a, quad_b):
            q = np.array(quad)

            if toward > 0:
                q = q[::-1]

            props.face(scene, q, -f.v, props.PAINT, yellow, 1.0, key=None)

    occ.box(f.o[0], f.o[2], f.u[0], f.u[2], w / 2, 0.15, f.o[1] + 4.2)


def distance_board(T, scene, occ, i, sign, bars):
    c = T.pts[i] + T.nrm[i] * sign * (T.lim[i, 0] + 1.6)
    y = float(T.height(np.array([c[0]]), np.array([c[1]]))[0])
    f = props.Frame(c[0], y, c[1], T.nrm[i, 0], T.nrm[i, 1])
    props.beam(scene, f.at(0, -0.3, 0.05), f.at(0, 2.2, 0.05), 0.1, props.METAL, props.STEEL, (0, 1))
    props.face(scene, [f.at(-0.7, 1.4, 0.0), f.at(0.7, 1.4, 0.0), f.at(0.7, 2.9, 0.0), f.at(-0.7, 2.9, 0.0)], -f.v, props.PAINT, (0.88, 0.87, 0.84), 1.0)
    props.face(scene, [f.at(0.7, 1.4, 0.03), f.at(-0.7, 1.4, 0.03), f.at(-0.7, 2.9, 0.03), f.at(0.7, 2.9, 0.03)], f.v, props.METAL, props.DARK, 1.0)

    for k in range(bars):
        u = (k - (bars - 1) / 2) * 0.36
        quad = [f.at(u - 0.09, 1.6, -0.02), f.at(u + 0.09, 1.6, -0.02), f.at(u + 0.34, 2.7, -0.02), f.at(u + 0.16, 2.7, -0.02)]
        props.face(scene, quad, -f.v, props.PAINT, (0.82, 0.06, 0.05), 1.0)

    occ.box(f.o[0], f.o[2], f.u[0], f.u[2], 0.8, 0.15, f.o[1] + 3.0)


def flag_pole(T, scene, occ, i, sign, gap, hue):
    c, away, y = place(T, i, sign, gap)
    f = props.Frame(c[0], y, c[1], T.nrm[i, 0], T.nrm[i, 1])
    props.beam(scene, f.at(0, -0.3, 0), f.at(0, 7.4, 0), 0.1, props.METAL, props.STEEL, (0, 1), 3)
    row = (0.5, 0.25)

    for k in range(2):
        w = 3.0
        face_ = [f.at(0.05, 6.9 - k * 1.7, 0.0), f.at(0.05 + w, 6.9 - k * 1.7, 0.0), f.at(0.05 + w, 5.5 - k * 1.7, 0.0), f.at(0.05, 5.5 - k * 1.7, 0.0)]
        tint = [(0.9, 0.2, 0.15), (0.15, 0.4, 0.85), (0.95, 0.8, 0.15)][(hue + k) % 3]
        props.face(scene, face_, -f.v, props.BANNER, tint, uv=[[0, 0.75], [1, 0.75], [1, 0.5], [0, 0.5]], lods=(0, 1))
        props.face(scene, face_[::-1], f.v, props.BANNER, tint, uv=[[1, 0.5], [0, 0.5], [0, 0.75], [1, 0.75]], lods=(0, 1))

    occ.box(c[0], c[1], f.u[0], f.u[2], 0.15, 0.15, y + 7)


def tent(scene, occ, frame, width, depth, tint):
    f = frame
    a, b = -width / 2, width / 2
    props.box(scene, f, a, b, 0, 2.6, 0, depth, props.PAINT, (0.92, 0.91, 0.87), 2.0, props.ALL, "lrfb", True)
    props.box(scene, f, a - 0.1, b + 0.1, -0.3, 0.1, -0.1, depth + 0.1, props.CONCRETE, props.CONCRETE_TINT, 2.0, props.ALL, "lrfbu")
    apex = 4.3
    mid = depth / 2
    roof_a = [f.at(a - 0.5, 2.5, -0.5), f.at(b + 0.5, 2.5, -0.5), f.at(b + 0.5, apex, mid), f.at(a - 0.5, apex, mid)]
    roof_b = [f.at(b + 0.5, 2.5, depth + 0.5), f.at(a - 0.5, 2.5, depth + 0.5), f.at(a - 0.5, apex, mid), f.at(b + 0.5, apex, mid)]
    props.face(scene, roof_a, props.unit(f.up * 1.0 - f.v * 1.1), props.PAINT, tint, 2.0)
    props.face(scene, roof_b, props.unit(f.up * 1.0 + f.v * 1.1), props.PAINT, tint, 2.0)

    for uu, n in ((a - 0.5, -f.u), (b + 0.5, f.u)):
        scene.add(SOLID, props.ALL, [f.at(uu, 2.5, -0.5), f.at(uu, 2.5, depth + 0.5), f.at(uu, apex, mid)], [[0, 1, 2]], [[0, 0], [1, 0], [0.5, 1]], tint, n, props.PAINT)

    for u in np.linspace(a, b, int(width // 2.5) + 1):
        for v in (0.1, depth - 0.1):
            props.beam(scene, f.at(u, 0, v), f.at(u, 2.6, v), 0.07, props.METAL, props.STEEL, (0,), 3)

    props.box(scene, f, a + 0.6, b - 0.6, 2.0, 2.45, -0.04, 0.02, props.BANNER, (0.95, 0.95, 0.95), 1.5, (0, 1), "f")
    c = f.at(0, 0, depth / 2)
    occ.box(c[0], c[2], f.u[0], f.u[2], width / 2, depth / 2, f.o[1] + 3.5)


def scenery(T, scene, occ, rng):
    taken = []
    n = T.n
    start = 0
    stand_side = 1
    cfg_buildings = []

    def add_stand(i, sign, gap, length, tiers):
        cfg_buildings.append({"type": "stand", "at": i, "side": sign, "gap": gap, "length": length, "tiers": tiers})

    cfg_buildings.append({"type": "gantry", "at": 0, "side": 1, "gap": 0.0})
    add_stand(0, 1, 9.0, 64, 9)
    add_stand(40, 1, 9.0, 40, 7)
    add_stand(-40, 1, 9.0, 40, 7)
    add_stand(-6, -1, 11.0, 36, 6)
    cfg_buildings.append({"type": "tower", "at": 6, "side": -1, "gap": 14.0})
    cfg_buildings.append({"type": "garage", "at": 40, "side": -1, "gap": 26.0, "bays": 8})
    cfg_buildings.append({"type": "garage", "at": -30, "side": -1, "gap": 26.0, "bays": 6})
    cfg_buildings.append({"type": "post", "at": 80, "side": 1, "gap": 3.0, "variant": 0})
    cfg_buildings.append({"type": "post", "at": -80, "side": -1, "gap": 3.0, "variant": 1})
    ev = Events(T)

    for k, s0 in enumerate(ev.starts):
        m, span = corner_mid(ev, s0, n)
        cfg_buildings.append({"type": "post", "at": int((m + span // 4) % n), "side": "outer", "gap": 4.5, "variant": k})
    T.cfg["buildings"] = cfg_buildings
    T.cfg["houses"] = []
    taken += near.buildings(T, scene, occ)

    for k in range(8):
        i = (-60 + k * 5) % n
        taken.append((T.pts[i] - T.nrm[i] * 30, 12.0))

    tents = [(i, -1, 52.0, 18, 7, (0.90, 0.88, 0.84)) for i in (52, 60)] + [(i, 1, 40.0, 14, 7, (0.12, 0.36, 0.7)) for i in (24, 34, 98, -48, -62)]

    for i, sign, gap, w, d, tint in tents:
        fr, c, away = frame_across(T, i % n, sign, gap)
        tent(scene, occ, fr, w, d, tint)
        taken.append((c, 11.0))

    for k, i in enumerate(range(-88, 100, 22)):
        for sign in (-1, 1):
            flag_pole(T, scene, occ, i % n, sign, 2.2, k + (0 if sign > 0 else 1))

    bend = np.roll(T.pts, -4, 0) + np.roll(T.pts, 4, 0) - 2 * T.pts
    curve = near.smooth_loop((bend * T.nrm).sum(1) / 16.0, 5)
    on_arc = np.abs(curve) > 0.0035
    starts = [i for i in range(n) if on_arc[i] and not on_arc[i - 1]]

    for s in starts:
        sign_left = curve[(s + 25) % n] > 0

        for dist, bars in ((300, 3), (200, 2), (100, 1)):
            i = (s - int(dist / SPACING)) % n

            if not on_arc[i]:
                distance_board(T, scene, occ, i, -1 if sign_left else 1, bars)
                distance_board(T, scene, occ, i, 1 if sign_left else -1, bars)

                for sg in (-1, 1):
                    taken.append((T.pts[i] + T.nrm[i] * sg * (T.lim[i, 0] + 1.6), 5.0))

        for back in (72,):
            i = (s - int(back / SPACING)) % n
            outer = -1 if sign_left else 1
            arrow_board(T, scene, occ, i, outer, sign_left)
            taken.append((T.pts[i] + T.nrm[i] * outer * (T.lim[i, 0] + 3.2), 7.0))

    return taken


def roadside(T, scene, occ, rng, taken):
    n = T.n
    cells = {}
    ev = Events(T)

    def free(x, z, spacing):
        i, j = int(x // 6), int(z // 6)

        for di in (-1, 0, 1):
            for dj in (-1, 0, 1):
                for ox, oz in cells.get((i + di, j + dj), []):
                    if (x - ox) ** 2 + (z - oz) ** 2 < spacing**2:
                        return False

        if T.nearest(np.array([x]), np.array([z]))[0][0] < 15.5:
            return False

        return not any((x - p[0]) ** 2 + (z - p[1]) ** 2 < r**2 for p, r in taken)

    def claim(x, z):
        cells.setdefault((int(x // 6), int(z // 6)), []).append((x, z))

    def ground(x, z):
        return float(T.height(np.array([x]), np.array([z]))[0])

    def tree(x, z, height, kind, detail=True):
        y = ground(x, z)

        if kind == 0:
            props.spruce(scene, occ, x, y, z, height, rng, detail)
        elif kind == 1:
            props.birch(scene, occ, x, y, z, height * 0.95, rng)
        else:
            props.broadleaf(scene, occ, x, y, z, height * 0.9, rng, detail)

    def group(c, radius, count, kinds, heights, shrubs, rocks):
        placed = 0

        for k in range(count * 3):
            if placed >= count:
                break

            a = rng.uniform(0, 2 * np.pi)
            r = radius * np.sqrt(rng.random())
            x, z = c[0] + np.cos(a) * r, c[1] + np.sin(a) * r

            if not free(x, z, 3.4):
                continue

            claim(x, z)
            tree(x, z, float(rng.uniform(*heights)), int(rng.choice(kinds)), placed < 1)
            placed += 1

        for k in range(shrubs):
            a = rng.uniform(0, 2 * np.pi)
            r = radius * rng.uniform(0.8, 1.35)
            x, z = c[0] + np.cos(a) * r, c[1] + np.sin(a) * r

            if free(x, z, 1.6):
                props.shrub(scene, x, ground(x, z), z, rng.uniform(0.6, 1.3), rng)

        for k in range(rocks):
            a = rng.uniform(0, 2 * np.pi)
            r = radius * rng.uniform(0.5, 1.2)
            x, z = c[0] + np.cos(a) * r, c[1] + np.sin(a) * r

            if free(x, z, 2.0):
                size = float(rng.uniform(0.7, 1.8))
                props.boulder(scene, x, ground(x, z) + size * 0.1, z, size, rng, tuple(np.array(near.ROCK_TINT) * rng.uniform(0.85, 1.15)))

        return placed

    count = 0
    grove_at = 700
    out = T.side(grove_at, "outer")

    for k in range(16):
        i = (grove_at - 40 + k * 5) % n
        lateral = rng.uniform(19, 40)
        c = T.pts[i] + T.nrm[i] * out * lateral
        x, z = c[0] + rng.uniform(-2, 2), c[1] + rng.uniform(-2, 2)

        if free(x, z, 4.0):
            claim(x, z)
            tree(x, z, float(rng.uniform(9, 14)), 1 if rng.random() < 0.7 else 2, True)
            count += 1

    for k in range(10):
        i = (grove_at - 30 + k * 7) % n
        c = T.pts[i] + T.nrm[i] * out * rng.uniform(17, 24)

        if free(c[0], c[1], 1.6):
            props.shrub(scene, c[0], ground(c[0], c[1]), c[1], rng.uniform(0.7, 1.3), rng)

    inner = -out

    for k in range(4):
        i = (grove_at - 30 + k * 18) % n
        count += group(T.pts[i] + T.nrm[i] * inner * rng.uniform(24, 32), 8.0, 6, [0], (10.5, 15.0), 3, 0)

    m = 235
    bluff_out = T.side(m, "outer")

    for k in range(9):
        i = (m - 40 + k * 10) % n
        c = T.pts[i] + T.nrm[i] * bluff_out * rng.uniform(52, 66)
        y = ground(c[0], c[1])

        for j in range(2):
            x, z = c[0] + rng.uniform(-5, 5), c[1] + rng.uniform(-5, 5)
            size = float(rng.uniform(2.2, 4.5) if j == 0 else rng.uniform(1.0, 2.2))
            props.boulder(scene, x, ground(x, z) + size * 0.15, z, size, rng, tuple(np.array((0.60, 0.55, 0.47)) * rng.uniform(0.85, 1.1)))

    for k in range(6):
        i = (m - 30 + k * 12) % n
        c = T.pts[i] + T.nrm[i] * bluff_out * rng.uniform(96, 112)
        count += group(c, 7.0, 3, [0], (8.0, 12.0), 0, 0)

    s = 0

    while s < n:
        s += int(rng.integers(14, 30))
        i = s % n

        if ev.arc[i] and rng.random() < 0.5:
            continue

        sign = 1 if rng.random() < 0.5 else -1
        sizes = rng.random()
        c = T.pts[i] + T.nrm[i] * sign * rng.uniform(19, 30)

        if not free(c[0], c[1], 9.0):
            continue

        mix = [0, 0, 2] if sizes < 0.55 else ([0, 2, 2] if sizes < 0.85 else [2])
        count += group(c, rng.uniform(5.0, 8.5), int(rng.integers(3, 7)), mix, (7.5, 13.0), int(rng.integers(1, 3)), int(rng.integers(0, 2)))
        s += int(rng.integers(6, 22))

    return count


def forests(T, scene, occ, rng, taken):
    cells = {}
    chosen = []
    xs = np.arange(-1100, 1100, 6.0)
    zs = np.arange(-720, 720, 6.0)
    gx, gz = np.meshgrid(xs, zs)
    gx = gx.ravel() + rng.uniform(-3, 3, gx.size)
    gz = gz.ravel() + rng.uniform(-3, 3, gz.size)
    y, d = T.sample(gx, gz)
    mask = near.value_noise(gx, gz, 0.0075, 31)
    mask2 = near.value_noise(gx, gz, 0.03, 32)
    density = np.clip((mask - 0.42) * 3.2, 0, 1) * (0.55 + 0.6 * mask2)
    altitude_ok = y < 150 * (0.8 + 0.4 * near.value_noise(gx, gz, 0.01, 33))
    keep = (d > 20) & (d < 700) & altitude_ok & (rng.random(gx.size) < density * 0.75)
    nrm = T.ground_normal(gx[keep], gz[keep])
    keep_idx = np.nonzero(keep)[0]
    keep_idx = keep_idx[nrm[:, 1] > 0.86]
    count = {"near": 0, "mid": 0, "far": 0}
    spacing_near = 5.2

    def free(x, z, spacing):
        i, j = int(x // 8), int(z // 8)

        for di in (-1, 0, 1):
            for dj in (-1, 0, 1):
                for ox, oz in cells.get((i + di, j + dj), []):
                    if (x - ox) ** 2 + (z - oz) ** 2 < spacing**2:
                        return False

        return not any((x - p[0]) ** 2 + (z - p[1]) ** 2 < r**2 for p, r in taken)

    for k in keep_idx:
        x, z, dist = float(gx[k]), float(gz[k]), float(d[k])
        yy = float(y[k])
        spacing = 5.5 if dist < 60 else (9.0 if dist < 160 else 15.0)

        if not free(x, z, spacing):
            continue

        cells.setdefault((int(x // 8), int(z // 8)), []).append((x, z))
        height = float(rng.uniform(7.0, 13.5)) * (1.0 if dist < 300 else 1.5)
        pick = rng.random()
        broad = pick > 0.72

        if dist < 30 and rng.random() < 0.4:
            if pick < 0.5:
                props.spruce(scene, occ, x, yy, z, height, rng, True)
            elif pick < 0.72:
                props.birch(scene, occ, x, yy, z, height * 0.95, rng)
            else:
                props.broadleaf(scene, occ, x, yy, z, height * 0.9, rng, True)

            count["near"] += 1
        elif dist < 100:
            if pick < 0.5:
                props.spruce(scene, occ, x, yy, z, height, rng, False)
            elif pick < 0.72:
                props.birch(scene, occ, x, yy, z, height * 0.95, rng)
            else:
                props.broadleaf(scene, occ, x, yy, z, height * 0.9, rng, False)

            count["mid"] += 1
        else:
            if dist > 300 and rng.random() < 0.3:
                continue

            key = (1000 + int(np.floor(x / FAR_CELL)), 1000 + int(np.floor(z / FAR_CELL)))
            props.far_tree(scene, x, yy, z, height, rng, key, 0.5 < pick < 0.72, broad)
            count["far"] += 1

    print("forest", count)
    shrubs = 0

    for _ in range(520):
        i = int(rng.integers(0, T.n))
        sign = 1 if rng.random() < 0.5 else -1
        c, away, y0 = place(T, i, sign, rng.uniform(4, 40))

        if not free(c[0], c[1], 2.2):
            continue

        cells.setdefault((int(c[0] // 8), int(c[1] // 8)), []).append((c[0], c[1]))
        props.shrub(scene, c[0], y0, c[1], rng.uniform(0.4, 1.2), rng)
        shrubs += 1

    for _ in range(110):
        i = int(rng.integers(0, T.n))
        sign = 1 if rng.random() < 0.5 else -1
        c, away, y0 = place(T, i, sign, rng.uniform(6, 60))

        if not free(c[0], c[1], 3.0):
            continue

        size = float(rng.uniform(0.4, 1.0) if rng.random() < 0.8 else rng.uniform(1.0, 2.0))
        props.boulder(scene, c[0], y0 + size * 0.1, c[1], size, rng, tuple(np.array(near.ROCK_TINT) * rng.uniform(0.85, 1.2)))

    for _ in range(900):
        x = float(rng.uniform(-900, 900))
        z = float(rng.uniform(-620, 620))
        yy, dd = T.sample(np.array([x]), np.array([z]))
        yy, dd = float(yy[0]), float(dd[0])

        if dd < 60 or yy < 80:
            continue

        size = float(rng.uniform(3, 9))
        props.boulder(scene, x, yy + size * 0.1, z, size, rng, tuple(np.array(near.ROCK_TINT) * rng.uniform(0.9, 1.25)))

    print("shrubs", shrubs)


def write_field(T, out):
    count = int(round(2 * FIELD_HALF / FIELD_STEP)) + 1
    ax = -FIELD_HALF + np.arange(count) * FIELD_STEP
    gx, gz = np.meshgrid(ax, ax)
    y, d = T.sample(gx, gz)
    edge = (d - HALF_ROAD).astype("<f4")
    blob = bytearray(b"DFTF")
    blob += struct.pack("<Iff", count, FIELD_HALF, FIELD_STEP)
    blob += y.astype("<f4").tobytes()
    blob += edge.tobytes()
    blob += struct.pack("<I", 0)
    rc = int(round(2 * RAIL_HALF / RAIL_STEP)) + 1
    rax = -RAIL_HALF + np.arange(rc) * RAIL_STEP
    rx, rz = np.meshgrid(rax, rax)
    dd = T.nearest(rx, rz)[0]
    sd = LIM - dd
    value = np.where((sd > -1.5) & (sd < 4.0), sd, 99.0)
    data = np.clip(np.round(value * 100), -32000, 32000).astype("<i2")
    blob += b"RAIL" + struct.pack("<Iff", rc, RAIL_HALF, RAIL_STEP) + data.tobytes()
    out.write_bytes(bytes(blob))
    print("field", len(blob))


def write_route(T, out, ramp_notes):
    lines = ['const api = @import("api.zig");\n', "pub const samples = [_]api.RouteSample{"]

    for i in range(T.n):
        lines.append(f"    .{{ .x = {T.pts[i, 0]:.2f}, .z = {T.pts[i, 1]:.2f}, .left = {LIM - 1:.2f}, .right = {LIM - 1:.2f} }},")

    lines += ["};\n", "pub const route: api.Route = .{", "    .samples = &samples,", f"    .spacing = {T.spacing:.4f},", "    .grid = .{"]
    tan = T.tan
    right = np.stack([-tan[:, 1], tan[:, 0]], 1)

    for k in range(11):
        back = 6.0 + k * 7.0
        idx = int(round(-back / T.spacing)) % T.n
        lat = 2.6 * (1 if k % 2 == 0 else -1)
        p = T.pts[idx] + right[idx] * lat
        yaw = math.atan2(tan[idx, 0], tan[idx, 1])
        lines.append(f"        .{{ .x = {p[0]:.2f}, .z = {p[1]:.2f}, .yaw = {yaw:.4f} }},")

    lines += ["    },", "};"]
    out.write_text("\n".join(lines) + "\n")


def tally(scene, label):
    v = sum(len(d["pos"]) for e in scene.items.values() for d, _ in e)
    t = sum(len(tr) for e in scene.items.values() for _, tr in e)
    print("TALLY", label, "verts", v, "tris", t, "approx MB", round((v * 20 + t * 6) / 1e6, 2))


def main():
    out_dir = Path(sys.argv[1])
    zig_dir = Path(sys.argv[2])
    near.set_cell(CELL, FAR_CELL)
    props.LEAFY = False
    T = Track()

    if "--fields" not in sys.argv:
        T.dress()

    print("length", T.length, "n", T.n, "start", T.pts[0], "tan", T.tan[0])
    zz = T.profile(np.arange(T.n) * T.spacing)
    print("height range", zz.min(), zz.max(), "max grade", np.abs(np.diff(np.append(zz, zz[0]))).max() / T.spacing)
    info = {"start_sample": 0, "grid_first": 3.0, "grid_gap": 3.5, "grid_side": 2.6}
    (out_dir / "track_info.json").write_text(json.dumps(info))
    T.cfg["track"] = str(out_dir / "track_info.json")

    if "--fields" in sys.argv:
        write_field(T, zig_dir / "speedway_field.bin")
        write_route(T, zig_dir / "speedway_route.zig", None)
        return

    rng = np.random.default_rng(7)
    cell = 0.5
    ox, oz = 480.0, 330.0
    xs = np.arange(-ox, ox, cell)
    zs = np.arange(-oz, oz, cell)
    gx, gz = np.meshgrid(xs, zs)
    height_grid = T.height(gx, gz).astype(np.float32)
    occ = Occluders(height_grid, -ox, -oz, cell)
    scene = SpeedScene(occ, LIGHT)
    scene.ground = T.height
    scene.contact = 0.32
    scene.saturation = 1.04
    build_ground(T, scene)
    tally(scene, 'ground')
    ev = Events(T)
    line, braking, zones = road(T, scene, ev)
    tally(scene, 'road')
    shoulder(T, scene, ev)
    tally(scene, 'shoulder')
    markings(T, scene, ev, line, zones)
    tally(scene, 'markings')
    before = known(scene)
    found = near.kerbs(T, scene, NoOrtho())
    kerb_wear(T, scene, added(scene, before))
    print("kerb runs", len(found))
    tally(scene, 'kerbs')
    before = known(scene)
    barriers(T, scene, occ)
    barrier_wear(T, scene, added(scene, before))
    tally(scene, 'barriers')
    taken = scenery(T, scene, occ, rng)
    tally(scene, 'scenery')
    print("roadside clusters", roadside(T, scene, occ, rng, taken))
    tally(scene, 'roadside')
    forests(T, scene, occ, rng, taken)
    tally(scene, 'forests')
    for (k, lod, kind), entries in scene.items.items():
        for data, _ in entries:
            span = (data["uv"].max(0) - data["uv"].min(0))

            if span.max() > 60:
                p = data["pos"]
                print("BAD uv", kind, lod, k, len(p), span, p.min(0), p.max(0), data["la"][0])
                data["uv"] = np.mod(data["uv"], 32.0)

    out_dir.mkdir(parents=True, exist_ok=True)
    chunks, stats, size = scene.write(out_dir / "near.bin")
    print("chunks", chunks, "bytes", size)
    print("tris per lod [road ground solid cutout decal]", stats.tolist())


if __name__ == "__main__":
    main()
