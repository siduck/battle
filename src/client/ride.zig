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

pub const Targets = struct {
    seat: Vec3,
    hands: [2]Vec3,
    feet: [2]Vec3,
    toes: [2]f32,
    knees: [2]f32,
    lean: f32,
    hold: Hold,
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

fn turn(sk: *const Skeleton, pose: []rl.Transform, bone: usize, q: Quat) void {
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

fn yawed(angle: f32) Quat {
    return .{ .x = 0, .y = @sin(angle * 0.5), .z = 0, .w = @cos(angle * 0.5) };
}

fn hold(sk: *const Skeleton, pose: []rl.Transform, i: usize, grip: rl.Vector3, fingers: rl.Vector3, thumb: rl.Vector3, pole: rl.Vector3) void {
    const arm = sk.arms[i];
    const hand = sk.hands[i];

    reach(sk, pose, arm, sub(grip, mul(unit(fingers), 0.08)), pole);

    const along = sub(pose[hand.middle].translation, pose[arm.end].translation);
    const across = sub(pose[hand.index].translation, pose[hand.pinky].translation);

    turn(sk, pose, arm.end, qmul(frame(fingers, thumb), qconj(frame(along, across))));
}

pub fn ready(sk: *const Skeleton, bind: []const rl.Transform, pose: []rl.Transform, t: Ready) void {
    for (pose) |*p| p.translation.y -= t.drop;

    for (0..2) |i| {
        const side: f32 = if (i == 0) 1 else -1;
        const leg = sk.legs[i];

        reach(sk, pose, leg, .{ .x = t.feet[i].x, .y = bind[leg.end].translation.y, .z = t.feet[i].z }, .{ .x = side * 0.45, .y = 0.2, .z = 1 });

        const flat = qmul(yawed(t.toes[i]), bind[leg.end].rotation);

        turn(sk, pose, leg.end, qmul(flat, qconj(pose[leg.end].rotation)));
        hold(sk, pose, i, t.hands[i], t.fingers[i], t.thumbs[i], t.elbows[i]);
    }

    turn(sk, pose, sk.neck, yawed(t.head));
}

pub fn apply(sk: *const Skeleton, bind: []const rl.Transform, pose: []rl.Transform, t: Targets, scale: f32, aim: f32) void {
    const unscale = 1 / scale;
    const hips = rl.Vector3{ .x = t.seat.x * unscale, .y = (t.seat.y + hip_height) * unscale, .z = t.seat.z * unscale };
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

    for (0..2) |i| {
        const side: f32 = if (i == 0) 1 else -1;
        const ankle = rl.Vector3{ .x = t.feet[i].x * unscale, .y = t.feet[i].y * unscale, .z = t.feet[i].z * unscale };
        const leg = sk.legs[i];

        reach(sk, pose, leg, ankle, .{ .x = side * t.knees[i], .y = 0.35, .z = 1 });

        const flat = qmul(pitched(t.toes[i]), bind[leg.end].rotation);

        turn(sk, pose, leg.end, qmul(flat, qconj(pose[leg.end].rotation)));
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
        const wrist = add(sub(grip, mul(fingers, 0.08)), palm);
        const arm = sk.arms[i];
        const hand = sk.hands[i];

        reach(sk, pose, arm, wrist, .{ .x = side * 0.75, .y = -0.6, .z = -0.35 });

        const along = sub(pose[hand.middle].translation, pose[arm.end].translation);
        const across = sub(pose[hand.index].translation, pose[hand.pinky].translation);

        turn(sk, pose, arm.end, qmul(frame(fingers, thumb), qconj(frame(along, across))));
    }
}
