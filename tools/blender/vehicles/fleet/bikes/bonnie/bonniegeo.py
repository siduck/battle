import json
import math
import sys

import numpy as np

d = np.load(sys.argv[1])
p = json.load(open(sys.argv[2]))
out = sys.argv[3]
co, faces, col = d["co"].copy(), d["faces"], d["col"]


def rot_y(co, a, pivot_x):
    c, s = math.cos(a), math.sin(a)
    x = co[:, 0] - pivot_x
    z = co[:, 2].copy()

    return np.stack([x * c - z * s + pivot_x, co[:, 1], x * s + z * c], 1)


def rot_z(co, a, pivot):
    c, s = math.cos(a), math.sin(a)
    x, y = co[:, 0] - pivot[0], co[:, 1] - pivot[1]

    return np.stack([x * c - y * s + pivot[0], x * s + y * c + pivot[1], co[:, 2]], 1)


def axis_rotate(v, k, a):
    c, s = math.cos(a), math.sin(a)

    return v * c + np.cross(k, v) * s + np.outer(v @ k, k) * (1 - c)


co = rot_y(co, math.radians(p["roll"]), p.get("roll_x", 0.0))
co = rot_z(co, math.radians(p.get("yaw", 0.0)), (0.0, 0.68))
co[:, 2] -= co[:, 2].min()
head = np.array([p.get("head_x", 0.0), p["head"][0], p["head"][1]])
rake = math.radians(p["rake"])
axis = np.array([0.0, -math.sin(rake), -math.cos(rake)])
fwd = np.array([0.0, -math.cos(rake), math.sin(rake)])
cen = co[faces].mean(1)
f = (cen - head) @ fwd
steered = np.where(cen[:, 2] < p["cut_z"], f > p["cut"], f > p["cut_hi"])
bars = (cen[:, 2] > p["bars_z"]) & (cen[:, 1] < p["bars_y"]) & (f > p["bars_cut"]) & (cen[:, 0] * p["bars_side"] > p["bars_x"])
wheel = np.hypot(cen[:, 1] - p["front"][0], cen[:, 2] - p["front"][1]) < p["front"][2]
steered |= wheel
steered |= bars
keep_out = np.zeros(len(faces), bool)

for box in p.get("not_steered", []):
    lo, hi = np.array(box[0]), np.array(box[1])
    keep_out |= np.all((cen > lo) & (cen < hi), 1)

steered &= ~keep_out
drop = np.zeros(len(faces), bool)

for box in p.get("drop", []):
    lo, hi = np.array(box[0]), np.array(box[1])
    drop |= np.all((cen > lo) & (cen < hi), 1)

moved = np.zeros(len(co), bool)
moved[faces[steered].ravel()] = True
pinned = np.zeros(len(co), bool)
pinned[faces[~steered].ravel()] = True
w = np.where(moved & pinned, 0.5, np.where(moved, 1.0, 0.0))
v = co - head
turned = axis_rotate(v, axis, math.radians(p["unsteer"])) + head
co = co + (turned - co) * w[:, None]
rolled = co.copy()
rolled[:, [0, 2]] -= head[[0, 2]]
rolled = rot_y(rolled, math.radians(p.get("steer_roll", 0.0)), 0.0)
rolled[:, [0, 2]] += head[[0, 2]]
co = co + (rolled - co) * w[:, None]
co[:, 0] += p.get("shift_x", 0.0) * w
co[:, 0] -= p.get("centre_x", 0.0)
co[:, 2] -= co[faces[~steered & ~drop].ravel(), 2].min()
low = co[faces][:, :, 2].min(1)
drop |= steered & (low < p.get("front_floor", -1.0))
np.savez(out, co=co, faces=faces, col=col, sel=steered, drop=drop)
print("STEERED", int(steered.sum()), "DROP", int(drop.sum()), "of", len(faces))
