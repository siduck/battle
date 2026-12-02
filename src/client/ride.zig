const std = @import("std");
const rl = @import("raylib");
const shared = @import("shared");

const Vec3 = shared.math.Vec3;
const Quat = rl.Quaternion;

pub const Fit = struct {
    saddle: Vec3 = .{},
    left: Vec3 = .{},
    right: ?Vec3 = null,
    peg: Vec3 = .{},
    pillion: Vec3 = .{},
    pillion_peg: Vec3 = .{},
    lean: f32 = 0.4,
    knee: f32 = 0.45,
};

pub const Hold = enum { bars, waist };

pub const Reach = struct { weight: f32 = 0, target: Vec3 = .{}, pole: Vec3 = .{ .z = 1 }, grip: Vec3 = .{ .y = 1 }, stretch: f32 = 1 };

pub const Overlay = struct {
    torso: Vec3 = .{},
    head: [2]f32 = .{ 0, 0 },
    hips: Vec3 = .{},
    roll: f32 = 0,
    arms: [2]Reach = @splat(.{}),
    legs: [2]Reach = @splat(.{}),
    neck: Reach = .{},
    tilt: f32 = 0,
};

pub const Targets = struct {
    seat: Vec3,
    hands: [2]Vec3,
    feet: [2]Vec3,
    toes: [2]f32,
    knees: [2]f32,
    lean: f32,
    hold: Hold,
    twist: f32 = 0,
    act: Overlay = .{},
};

pub const Ready = struct {
    drop: f32,
    feet: [2]rl.Vector3,
    toes: [2]f32,
    hands: [2]rl.Vector3,
    fingers: [2]rl.Vector3,
    thumbs: [2]rl.Vector3,
    elbows: [2]rl.Vector3,
    head: f32,
    shift: f32 = 0,
    breath: f32 = 0,
    lean: f32 = 0,
};

const hip_height = 0.1;

const Limb = struct { root: usize = 0, mid: usize = 0, end: usize = 0 };

const Hand = struct { middle: usize = 0, index: usize = 0, pinky: usize = 0 };

pub const Skeleton = struct {
    ok: bool = false,
    hips: usize = 0,
    spine1: usize = 0,
    spine2: usize = 0,
    chest: usize = 0,
    neck: usize = 0,
    arms: [2]Limb = @splat(.{}),
    legs: [2]Limb = @splat(.{}),
    hands: [2]Hand = @splat(.{}),
    under: [64]u64 = @splat(0),

    pub fn init(bones: []const rl.BoneInfo) Skeleton {
        var s: Skeleton = .{};

        if (bones.len > 64) return s;

        var found: u32 = 0;
        const wanted = .{
            .{ "DEF-hips", &s.hips },
            .{ "DEF-spine.001", &s.spine1 },
            .{ "DEF-spine.002", &s.spine2 },
            .{ "DEF-spine.003", &s.chest },
            .{ "DEF-neck", &s.neck },
            .{ "DEF-upper_arm.L", &s.arms[0].root },
            .{ "DEF-forearm.L", &s.arms[0].mid },
            .{ "DEF-hand.L", &s.arms[0].end },
            .{ "DEF-upper_arm.R", &s.arms[1].root },
            .{ "DEF-forearm.R", &s.arms[1].mid },
            .{ "DEF-hand.R", &s.arms[1].end },
            .{ "DEF-thigh.L", &s.legs[0].root },
            .{ "DEF-shin.L", &s.legs[0].mid },
            .{ "DEF-foot.L", &s.legs[0].end },
            .{ "DEF-thigh.R", &s.legs[1].root },
            .{ "DEF-shin.R", &s.legs[1].mid },
            .{ "DEF-foot.R", &s.legs[1].end },
            .{ "DEF-f_middle.01.L", &s.hands[0].middle },
            .{ "DEF-f_index.01.L", &s.hands[0].index },
            .{ "DEF-f_pinky.01.L", &s.hands[0].pinky },
            .{ "DEF-f_middle.01.R", &s.hands[1].middle },
            .{ "DEF-f_index.01.R", &s.hands[1].index },
            .{ "DEF-f_pinky.01.R", &s.hands[1].pinky },
        };

        for (bones, 0..) |bone, i| {
            const name = std.mem.sliceTo(&bone.name, 0);

            inline for (wanted) |pair| {
                if (std.mem.eql(u8, name, pair[0])) {
                    pair[1].* = i;
                    found += 1;
                }
            }

            var at: c_int = @intCast(i);

            while (at >= 0) : (at = bones[@intCast(at)].parent) s.under[@intCast(at)] |= @as(u64, 1) << @intCast(i);
        }

        s.ok = found == wanted.len;

        return s;
    }
};

fn add(a: rl.Vector3, b: rl.Vector3) rl.Vector3 {
    return .{ .x = a.x + b.x, .y = a.y + b.y, .z = a.z + b.z };
}

fn sub(a: rl.Vector3, b: rl.Vector3) rl.Vector3 {
    return .{ .x = a.x - b.x, .y = a.y - b.y, .z = a.z - b.z };
}

fn mul(a: rl.Vector3, k: f32) rl.Vector3 {
    return .{ .x = a.x * k, .y = a.y * k, .z = a.z * k };
}

fn dot(a: rl.Vector3, b: rl.Vector3) f32 {
    return a.x * b.x + a.y * b.y + a.z * b.z;
}

fn cross(a: rl.Vector3, b: rl.Vector3) rl.Vector3 {
    return .{ .x = a.y * b.z - a.z * b.y, .y = a.z * b.x - a.x * b.z, .z = a.x * b.y - a.y * b.x };
}

fn length(a: rl.Vector3) f32 {
    return @sqrt(dot(a, a));
}

fn unit(a: rl.Vector3) rl.Vector3 {
    const n = length(a);

    return if (n > 1e-6) mul(a, 1 / n) else .{ .x = 0, .y = 1, .z = 0 };
}

fn qmul(a: Quat, b: Quat) Quat {
    return .{
        .x = a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y,
        .y = a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
        .z = a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w,
        .w = a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z,
    };
}

fn qconj(q: Quat) Quat {
    return .{ .x = -q.x, .y = -q.y, .z = -q.z, .w = q.w };
}

fn qrot(q: Quat, v: rl.Vector3) rl.Vector3 {
    const u: rl.Vector3 = .{ .x = q.x, .y = q.y, .z = q.z };
    const t = mul(cross(u, v), 2);

    return add(add(v, mul(t, q.w)), cross(u, t));
}

fn pitched(angle: f32) Quat {
    return .{ .x = @sin(angle * 0.5), .y = 0, .z = 0, .w = @cos(angle * 0.5) };
}

fn yawed(angle: f32) Quat {
    return .{ .x = 0, .y = @sin(angle * 0.5), .z = 0, .w = @cos(angle * 0.5) };
}

fn rolled(angle: f32) Quat {
    return .{ .x = 0, .y = 0, .z = @sin(angle * 0.5), .w = @cos(angle * 0.5) };
}

fn mix(a: rl.Vector3, b: rl.Vector3, k: f32) rl.Vector3 {
    return add(a, mul(sub(b, a), k));
}

fn partial(q: Quat, k: f32) Quat {
    const s: f32 = if (q.w < 0) -1 else 1;
    const r: Quat = .{ .x = q.x * s * k, .y = q.y * s * k, .z = q.z * s * k, .w = 1 + (q.w * s - 1) * k };
    const n = @sqrt(r.x * r.x + r.y * r.y + r.z * r.z + r.w * r.w);

    return .{ .x = r.x / n, .y = r.y / n, .z = r.z / n, .w = r.w / n };
}

fn point(v: Vec3, k: f32) rl.Vector3 {
    return .{ .x = v.x * k, .y = v.y * k, .z = v.z * k };
}

fn between(a: rl.Vector3, b: rl.Vector3) Quat {
    const u = unit(a);
    const v = unit(b);
    const c = cross(u, v);
    const q: Quat = .{ .x = c.x, .y = c.y, .z = c.z, .w = 1 + dot(u, v) };
    const n = @sqrt(q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w);

    if (n < 1e-6) return .{ .x = 1, .y = 0, .z = 0, .w = 0 };

    return .{ .x = q.x / n, .y = q.y / n, .z = q.z / n, .w = q.w / n };
}

fn frame(along: rl.Vector3, side: rl.Vector3) Quat {
    const x = unit(along);
    const y = unit(sub(side, mul(x, dot(side, x))));
    const z = cross(x, y);
    const trace = x.x + y.y + z.z;

    if (trace > 0) {
        const s = @sqrt(trace + 1) * 2;

        return .{ .x = (y.z - z.y) / s, .y = (z.x - x.z) / s, .z = (x.y - y.x) / s, .w = s * 0.25 };
    }

    if (x.x > y.y and x.x > z.z) {
        const s = @sqrt(1 + x.x - y.y - z.z) * 2;

        return .{ .x = s * 0.25, .y = (y.x + x.y) / s, .z = (z.x + x.z) / s, .w = (y.z - z.y) / s };
    }

    if (y.y > z.z) {
        const s = @sqrt(1 + y.y - x.x - z.z) * 2;

        return .{ .x = (y.x + x.y) / s, .y = s * 0.25, .z = (z.y + y.z) / s, .w = (z.x - x.z) / s };
    }

    const s = @sqrt(1 + z.z - x.x - y.y) * 2;

    return .{ .x = (z.x + x.z) / s, .y = (z.y + y.z) / s, .z = s * 0.25, .w = (x.y - y.x) / s };
}

fn carry(sk: *const Skeleton, pose: []rl.Transform, bone: usize, by: rl.Vector3) void {
    var rest = sk.under[bone];

    while (rest != 0) : (rest &= rest - 1) {
        const p = &pose[@ctz(rest)];

        p.translation = add(p.translation, by);
    }
}

pub fn turn(sk: *const Skeleton, pose: []rl.Transform, bone: usize, q: Quat) void {
    const pivot = pose[bone].translation;
    var rest = sk.under[bone];

    while (rest != 0) : (rest &= rest - 1) {
        const p = &pose[@ctz(rest)];

        p.translation = add(pivot, qrot(q, sub(p.translation, pivot)));
        p.rotation = qmul(q, p.rotation);
    }
}

fn reach(sk: *const Skeleton, pose: []rl.Transform, limb: Limb, target: rl.Vector3, pole: rl.Vector3) void {
    const a = pose[limb.root].translation;
    const b = pose[limb.mid].translation;
    const c = pose[limb.end].translation;
    const upper = length(sub(b, a));
    const lower = length(sub(c, b));
    const to = sub(target, a);
    const d = std.math.clamp(length(to), @abs(upper - lower) + 0.002, upper + lower - 0.002);
    const u = unit(to);
    const bend = unit(sub(pole, mul(u, dot(pole, u))));
    const cosine = std.math.clamp((upper * upper + d * d - lower * lower) / (2 * upper * d), -1, 1);
    const elbow = add(a, add(mul(u, upper * cosine), mul(bend, upper * @sqrt(1 - cosine * cosine))));
    const end = add(a, mul(u, d));
    const old_side = sub(c, a);
    const straight = length(cross(unit(sub(b, a)), unit(old_side))) < 0.02;

    turn(sk, pose, limb.root, qmul(frame(sub(elbow, a), sub(end, a)), qconj(frame(sub(b, a), if (straight) pole else old_side))));

    const mid = pose[limb.mid].translation;

    turn(sk, pose, limb.mid, between(sub(pose[limb.end].translation, mid), sub(end, mid)));
}

fn grasp(sk: *const Skeleton, pose: []rl.Transform, i: usize, grip: rl.Vector3, fingers: rl.Vector3, thumb: rl.Vector3, pole: rl.Vector3) void {
    const arm = sk.arms[i];
    const hand = sk.hands[i];

    reach(sk, pose, arm, sub(grip, mul(unit(fingers), 0.08)), pole);

    const along = sub(pose[hand.middle].translation, pose[arm.end].translation);
    const across = sub(pose[hand.index].translation, pose[hand.pinky].translation);

    turn(sk, pose, arm.end, qmul(frame(fingers, thumb), qconj(frame(along, across))));
}

pub fn ready(sk: *const Skeleton, bind: []const rl.Transform, pose: []rl.Transform, t: Ready) void {
    for (pose) |*p| {
        p.translation.y -= t.drop;
        p.translation.x += t.shift;
    }

    turn(sk, pose, sk.spine1, rolled(t.lean));
    turn(sk, pose, sk.spine2, pitched(-t.breath * 0.6));
    turn(sk, pose, sk.chest, pitched(-t.breath));

    for (0..2) |i| {
        const side: f32 = if (i == 0) 1 else -1;
        const leg = sk.legs[i];

        reach(sk, pose, leg, .{ .x = t.feet[i].x, .y = bind[leg.end].translation.y, .z = t.feet[i].z }, .{ .x = side * 0.45, .y = 0.2, .z = 1 });

        const flat = qmul(yawed(t.toes[i]), bind[leg.end].rotation);

        turn(sk, pose, leg.end, qmul(flat, qconj(pose[leg.end].rotation)));
        grasp(sk, pose, i, t.hands[i], t.fingers[i], t.thumbs[i], t.elbows[i]);
    }

    turn(sk, pose, sk.neck, yawed(t.head));
}

pub fn hold(sk: *const Skeleton, pose: []rl.Transform, arm: usize, wrist: rl.Vector3, pole: rl.Vector3) void {
    reach(sk, pose, sk.arms[arm], wrist, pole);
}

pub fn apply(sk: *const Skeleton, bind: []const rl.Transform, pose: []rl.Transform, t: Targets, scale: f32, aim: f32) void {
    const unscale = 1 / scale;
    const act = t.act;
    const seated = t.seat.add(.{ .y = hip_height }).add(act.hips);
    const hips = point(seated, unscale);
    const shift = sub(hips, pose[sk.hips].translation);

    for (pose) |*p| p.translation = add(p.translation, shift);

    const spine = sub(pose[sk.neck].translation, pose[sk.hips].translation);
    const lean = t.lean * (1 - aim * 0.5);
    const bow = lean - std.math.atan2(spine.z, spine.y);

    turn(sk, pose, sk.hips, pitched(bow * 0.45));
    turn(sk, pose, sk.spine1, pitched(bow * 0.25));
    turn(sk, pose, sk.spine2, pitched(bow * 0.18));
    turn(sk, pose, sk.chest, pitched(bow * 0.12));
    turn(sk, pose, sk.neck, pitched(-bow * 0.85));

    if (t.twist != 0) {
        turn(sk, pose, sk.spine2, yawed(t.twist * 0.45));
        turn(sk, pose, sk.chest, yawed(t.twist * 0.4));
        turn(sk, pose, sk.neck, yawed(-t.twist * 0.6));
    }

    const torso = act.torso;

    if (torso.x != 0 or torso.y != 0 or torso.z != 0) {
        for ([_]usize{ sk.spine1, sk.spine2, sk.chest }, [_]f32{ 0.3, 0.35, 0.35 }) |bone, share| {
            turn(sk, pose, bone, qmul(yawed(torso.y * share), qmul(pitched(torso.x * share), rolled(torso.z * share))));
        }
    }

    if (act.neck.weight > 0) {
        const goal = point(act.neck.target, unscale);
        const slide = mul(sub(goal, pose[sk.neck].translation), act.neck.weight * 0.34);

        for (pose) |*p| p.translation = add(p.translation, .{ .x = slide.x, .y = 0, .z = slide.z * 0.5 });

        const pivot = pose[sk.spine1].translation;

        turn(sk, pose, sk.spine1, partial(between(sub(pose[sk.neck].translation, pivot), sub(goal, pivot)), act.neck.weight));
    }

    const nod = qmul(yawed(act.head[0] - torso.y * 0.55), qmul(pitched(act.head[1] - torso.x * 0.5), rolled(-torso.z * 0.55 + act.tilt)));

    turn(sk, pose, sk.neck, nod);

    for (0..2) |i| {
        const side: f32 = if (i == 0) 1 else -1;
        const kick = act.legs[i];
        const ankle = mix(point(t.feet[i], unscale), point(seated.add(kick.target), unscale), kick.weight);
        const leg = sk.legs[i];

        reach(sk, pose, leg, ankle, mix(.{ .x = side * t.knees[i], .y = 0.35, .z = 1 }, point(kick.pole, 1), kick.weight));

        const flat = qmul(pitched(t.toes[i]), bind[leg.end].rotation);

        turn(sk, pose, leg.end, partial(qmul(flat, qconj(pose[leg.end].rotation)), 1 - kick.weight));
    }

    if (aim > 0.999) return;

    for (0..2) |i| {
        const side: f32 = if (i == 0) 1 else -1;
        const grip = rl.Vector3{ .x = t.hands[i].x * unscale, .y = t.hands[i].y * unscale, .z = t.hands[i].z * unscale };
        const fingers = unit(switch (t.hold) {
            .bars => .{ .x = -side * 0.15, .y = -0.45, .z = 0.9 },
            .waist => .{ .x = -side * 0.5, .y = -0.1, .z = 0.85 },
        });
        const thumb: rl.Vector3 = switch (t.hold) {
            .bars => .{ .x = -side, .y = 0, .z = 0 },
            .waist => .{ .x = 0, .y = 1, .z = 0 },
        };
        const palm: rl.Vector3 = switch (t.hold) {
            .bars => .{ .x = 0, .y = 0.035, .z = 0 },
            .waist => .{ .x = side * 0.025, .y = 0, .z = 0 },
        };
        const arm = sk.arms[i];
        const hand = sk.hands[i];
        const move = act.arms[i];
        const w = move.weight;
        var wrist = add(sub(grip, mul(fingers, 0.08)), palm);
        var pole = rl.Vector3{ .x = side * 0.75, .y = -0.6, .z = -0.35 };

        if (w > 0 and move.stretch != 1) {
            const k = 1 + (move.stretch - 1) * w;

            carry(sk, pose, arm.mid, mul(sub(pose[arm.mid].translation, pose[arm.root].translation), k - 1));
            carry(sk, pose, arm.end, mul(sub(pose[arm.end].translation, pose[arm.mid].translation), k - 1));
        }

        if (w > 0) {
            const held = add(pose[sk.chest].translation, point(move.target, unscale));
            const toward = unit(sub(held, pose[arm.root].translation));

            wrist = mix(wrist, sub(held, mul(toward, 0.07)), w);
            pole = mix(pole, point(move.pole, 1), w);
        }

        reach(sk, pose, arm, wrist, pole);

        var point_to = fingers;
        var over = thumb;

        if (w > 0) {
            const axis = unit(point(move.grip, 1));
            const forearm = sub(pose[arm.end].translation, pose[arm.mid].translation);
            const open = unit(sub(forearm, mul(axis, dot(forearm, axis))));

            point_to = unit(mix(fingers, open, w));
            over = unit(mix(thumb, axis, w));
        }

        const along = sub(pose[hand.middle].translation, pose[arm.end].translation);
        const across = sub(pose[hand.index].translation, pose[hand.pinky].translation);

        turn(sk, pose, arm.end, qmul(frame(point_to, over), qconj(frame(along, across))));
    }
}
