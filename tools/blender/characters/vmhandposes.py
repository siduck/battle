import math

import numpy as np

import vmhandgeo as hg

RAKE = math.radians(16)
GRIP_TOP = np.array([0.0, 0.023, 0.0])
TRIGGER = np.array([0.0, 0.058, -0.017])


def grip_axes(rake=RAKE):
    s, c = math.sin(rake), math.cos(rake)

    return np.array([0, -s, -c]), np.array([0, c, -s])


WRAP = -0.35


def axis_angle(axis, angle):
    a = hg.unit(axis)
    k = np.array([[0, -a[2], a[1]], [a[2], 0, -a[0]], [-a[1], a[0], 0]])

    return np.eye(3) + math.sin(angle) * k + (1 - math.cos(angle)) * k @ k


def grip_proxy(rake=RAKE, fat=0.0, low=0.0):
    d, fwd = grip_axes(rake)
    rot = np.stack([np.array([1.0, 0, 0]), fwd, -d], axis=1)
    p = hg.Proxy()
    p.box(GRIP_TOP + d * 0.055, rot, (0.0155 + fat, 0.024 + fat, 0.058), 0.009)
    p.box((0, 0.06, 0.032), np.eye(3), (0.021, 0.22, 0.032), 0.004)
    p.box((0, 0.068, -0.027), np.eye(3), (0.006, 0.032, 0.003), 0.002)
    p.box((0, 0.098, -0.012), np.eye(3), (0.006, 0.004, 0.016), 0.002)

    return p


def guard_proxy(r=0.024):
    p = hg.Proxy()
    p.cyl((0, -0.2, r), (0, 0.2, r), r)

    return p


def handle_proxy(r=0.0145):
    p = hg.Proxy()
    p.cyl((0, -0.055, 0), (0, 0.055, 0), r)

    return p


def mag_proxy():
    p = hg.Proxy()
    p.box((0, 0, 0), np.eye(3), (0.0135, 0.034, 0.065), 0.006)

    return p


def solve_grip():
    d, fwd = grip_axes()
    rot = np.stack([d, fwd, np.cross(d, fwd)], axis=1) @ hg.ry(-0.2)
    wrist = np.array((0.035, -0.052, -0.028))
    centre = GRIP_TOP + d * 0.05
    turn = axis_angle(d, WRAP)
    pose = hg.Pose("grip_r", turn @ rot, centre + turn @ (wrist - centre), forearm=(0.35, -0.88, -0.3))
    proxy = grip_proxy()

    for f in ("middle", "ring", "pinky"):
        hg.grasp(pose, proxy, f, preset=(0.1, 0.25, 0.15))

    hg.reach(pose, "index", TRIGGER, [(0.0, 0.9, 0.06), (0.2, 1.6, 0.08), (0.1, 1.0, 0.08)])
    hg.thumb_fit(pose, proxy, np.array([-0.021, 0.03, -0.024]), [(0.4, 1.4, 0.15), (0.1, 1.0, 0.15), (-1.6, 0.2, 0.3), (0.0, 0.8, 0.2), (0.0, 0.8, 0.2)])

    return pose, proxy


def solve_vgrip_mid():
    pose, proxy = solve_vgrip()
    pose.name = "vgrip_l"
    pose.forearm = (0.5, -0.82, -0.26)

    return pose, proxy


def solve_vgrip():
    pose, proxy = solve_grip()
    pose.name = "vgrip_low_l"
    pose.forearm = (0.25, -0.3, -0.92)
    hg.grasp(pose, proxy, "index", preset=(0.1, 0.25, 0.15))
    hg.thumb_fit(pose, proxy, np.array([-0.021, 0.03, -0.024]), [(0.4, 1.4, 0.15), (0.1, 1.0, 0.15), (-1.6, 0.2, 0.3), (0.0, 0.8, 0.2), (0.0, 0.8, 0.2)])

    return pose, proxy


def solve_guard():
    rot = hg.frame(np.array([-1.0, 0.55, 0.12]), np.array([0.25, 0.0, -1.0]))
    pose = hg.Pose("guard_l", rot, (0.052, -0.035, -0.022), forearm=(0.5, -0.82, -0.26))
    proxy = guard_proxy()

    for f in hg.FINGERS:
        hg.grasp(pose, proxy, f, preset=(0.15, 0.25, 0.15))

    hg.thumb_fit(pose, proxy, np.array([0.03, 0.062, 0.012]), [(0.2, 1.4, 0.15), (-0.4, 0.8, 0.15), (-1.6, 0.2, 0.3), (0.0, 0.6, 0.2), (0.0, 0.6, 0.2)])

    return pose, proxy


def solve_cup():
    d, fwd = grip_axes()
    rot = np.stack([d, fwd, np.cross(d, fwd)], axis=1) @ hg.ry(-0.25) @ hg.rz(-0.22)
    pose = hg.Pose("cup_l", rot, (0.056, -0.028, -0.03), forearm=(0.35, -0.85, -0.4))
    proxy = grip_proxy(fat=0.017)

    for f in hg.FINGERS:
        hg.grasp(pose, proxy, f, preset=(0.1, 0.3, 0.2))

    hg.thumb_fit(pose, proxy, np.array([0.03, 0.085, -0.008]), [(0.0, 1.2, 0.15), (-0.2, 0.8, 0.15), (-1.6, 0.2, 0.3), (0.0, 0.5, 0.25), (0.0, 0.5, 0.25)])

    return pose, proxy


FIST_TURN = 2.2


def solve_fist():
    turn = hg.ry(FIST_TURN)
    rot = turn @ hg.frame(np.array([-0.55, 0.15, -0.82]), np.array([0.8, -0.1, 0.55]))
    pose = hg.Pose("fist_r", rot, turn @ np.array((0.04, -0.004, 0.05)), forearm=tuple(turn @ np.array((0.35, -0.8, -0.5))))
    proxy = handle_proxy()

    for f in hg.FINGERS:
        hg.grasp(pose, proxy, f, preset=(0.2, 0.4, 0.3))

    hg.thumb_fit(pose, proxy, turn @ np.array([-0.012, 0.03, 0.012]), [(0.4, 1.4, 0.15), (0.0, 1.2, 0.15), (-1.6, 0.2, 0.3), (0.0, 0.8, 0.2), (0.0, 0.8, 0.2)])

    return pose, proxy


def solve_mag():
    rot = np.stack([np.array([0, 0.0, -1.0]), np.array([0, 1.0, 0]), np.array([1.0, 0, 0])], axis=1)
    rot = rot @ hg.rz(0.1)
    pose = hg.Pose("mag_l", rot, (0.033, -0.07, -0.012), forearm=(0.3, -0.7, -0.65))
    proxy = mag_proxy()

    for f in hg.FINGERS:
        hg.grasp(pose, proxy, f, preset=(0.1, 0.25, 0.15))

    hg.thumb_fit(pose, proxy, np.array([-0.017, 0.0, -0.01]), [(0.4, 1.4, 0.15), (0.0, 1.0, 0.15), (-1.6, 0.2, 0.3), (0.0, 0.8, 0.2), (0.0, 0.8, 0.2)])

    return pose, proxy


def rest_pose():
    return hg.Pose("rest", np.eye(3), (0, 0, 0), fingers={f: [0.2, 0.25, 0.15] for f in hg.FINGERS}, thumb=(0.7, 0.35, -0.8, 0.15, 0.1), forearm=(0, -1, 0))


def lowered(solve, name, forearm):
    def run():
        pose, proxy = solve()
        pose.name = name
        pose.forearm = forearm

        return pose, proxy

    return run


SOLVERS = {
    "grip_r": solve_grip,
    "guard_l": solve_guard,
    "cup_l": solve_cup,
    "fist_r": solve_fist,
    "mag_l": solve_mag,
    "grip_low_r": lowered(solve_grip, "grip_low_r", (0.25, -0.3, -0.92)),
    "vgrip_low_l": solve_vgrip,
    "vgrip_l": solve_vgrip_mid,
}

LEFT = ("guard_l", "cup_l", "mag_l", "vgrip_low_l", "vgrip_l")
