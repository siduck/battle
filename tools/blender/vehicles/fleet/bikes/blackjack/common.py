import json
import os

import numpy as np

frame = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "frame.json")))
M = np.array(frame["r1"])
R1 = M[:, :3]
RC = M[:, 3]
S = np.array(frame["steer"])
DD = S[:3]
P = S[3:6]
TH = float(S[6])
A0 = S[7:10]
F = np.array([0, -DD[2], DD[1]])


def to_bike(co):
    co = co.copy()
    co[:, 0] *= -1
    co[:, 1] *= -1

    return (co - RC) @ R1.T


def turn(p, ang):
    v = p - P

    return P + v * np.cos(ang) + np.cross(DD, v) * np.sin(ang) + np.outer(v @ DD, DD) * (1 - np.cos(ang))


def front_mask(p, cfg):
    q = turn(p, -TH)
    t = (q - P) @ DD
    b = (q - P) @ F
    x = q[:, 0]
    plane = np.hypot(q[:, 1] - A0[1], q[:, 2] - A0[2])
    low = t < cfg["t_split"]
    lower = low & (np.abs(x) < cfg["x_low"]) & (((b > cfg["b_wheel"]) & (plane < cfg["r_wheel"])) | (b > cfg["b_leg"]))
    bp = (p - P) @ F
    upper = ~low & (((b > cfg["b_top"]) & (bp > cfg["b_top"])) | ((q[:, 2] > cfg["z_bars"]) & (p[:, 2] > cfg["z_bars"]) & (b > cfg["b_bars"])))

    return lower | upper, q
