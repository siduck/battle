import json
import math
import sys

import numpy as np

d = np.load(sys.argv[1])
p = json.load(open(sys.argv[2]))
out = sys.argv[3]
co, faces, col = d["co"].copy(), d["faces"], d["col"]


def rot(co, axis, a, pivot):
    k = np.array(axis, float)
    k /= np.linalg.norm(k)
    v = co - pivot
    c, s = math.cos(a), math.sin(a)

    return v * c + np.cross(k, v) * s + np.outer(v @ k, k) * (1 - c) + pivot


co = rot(co, (0, 0, 1), math.radians(p["yaw"]), np.zeros(3))
co[:, 2] += p["lift"]
co = rot(co, (0, 1, 0), math.radians(p["roll"]), np.array([p["roll_x"], 0, 0]))
co = rot(co, (1, 0, 0), math.radians(p.get("pitch", 0.0)), np.zeros(3))
co[:, 0] -= p["centre_x"]
co[:, 1] -= p.get("centre_y", 0.0)
co[:, 2] -= p.get("floor", 0.0)
cen = co[faces].mean(1)
keep = np.zeros(len(faces), bool)

for lo, hi in p["keep"]:
    keep |= np.all((cen > np.array(lo)) & (cen < np.array(hi)), 1)

for lo, hi in p.get("drop", []):
    keep &= ~np.all((cen > np.array(lo)) & (cen < np.array(hi)), 1)

lum = col @ np.array([0.2126, 0.7152, 0.0722])
sat = (col.max(1) - col.min(1)) / np.maximum(col.max(1), 1e-3)
leaf = (sat > p["leaf_sat"]) & (col[:, 0] > col[:, 2] * 1.6) & (cen[:, 2] < p["leaf_z"])
keep &= ~leaf

head = np.array([0.0, p["head"][0], p["head"][1]])
rake = math.radians(p["rake"])
axis = np.array([0.0, -math.sin(rake), math.cos(rake)])
fwd = np.array([0.0, math.cos(rake), math.sin(rake)])
f = (cen - head) @ fwd
steered = np.where(cen[:, 2] < p["cut_z"], f > p["cut"], f > p["cut_hi"])

for lo, hi in p.get("steer_add", []):
    steered |= np.all((cen > np.array(lo)) & (cen < np.array(hi)), 1)

for lo, hi in p.get("steer_not", []):
    steered &= ~np.all((cen > np.array(lo)) & (cen < np.array(hi)), 1)

moved = np.zeros(len(co), bool)
moved[faces[steered & keep].ravel()] = True
pinned = np.zeros(len(co), bool)
pinned[faces[~steered & keep].ravel()] = True
w = np.where(moved & pinned, 0.5, np.where(moved, 1.0, 0.0))
turned = rot(co, axis, math.radians(p["unsteer"]), head)
co = co + (turned - co) * w[:, None]
co[:, 0] += p.get("steer_shift_x", 0.0) * w
np.savez(out, co=co, faces=faces, keep=keep, sel=steered)
print("KEEP", int(keep.sum()), "STEERED", int((steered & keep).sum()), "LEAF", int(leaf.sum()), "of", len(faces))
print("BOUNDS", co[faces[keep].ravel()].min(0).round(3), co[faces[keep].ravel()].max(0).round(3))
