const std = @import("std");
const shared = @import("shared");
const feel = @import("feel.zig");

const Vec3 = shared.math.Vec3;
const Offset = feel.Offset;
const weapons = shared.weapons;

pub const Kind = enum { mag, pistol, shells, rocket, bolt, simple };

pub const Key = struct {
    t: f32,
    gun: Offset = .{},
    item: Vec3 = .{},
    hand: f32 = 0,
};

pub const Pose = struct {
    gun: Offset = .{},
    item: Vec3 = .{},
    hand: f32 = 0,
};

const tilt: Offset = .{ .x = -0.06, .y = 0.065, .rise = 0.24, .cant = -0.55 };
const slap: Offset = .{ .x = -0.06, .y = 0.078, .rise = 0.3, .cant = -0.5 };

const mag_swap = [_]Key{
    .{ .t = 0 },
    .{ .t = 0.14, .gun = tilt, .hand = 1 },
    .{ .t = 0.26, .gun = tilt, .item = .{ .y = -0.09 }, .hand = 1 },
    .{ .t = 0.4, .gun = tilt, .item = .{ .x = -0.05, .y = -0.4 }, .hand = 1 },
    .{ .t = 0.52, .gun = tilt, .item = .{ .x = -0.03, .y = -0.12 }, .hand = 1 },
    .{ .t = 0.68, .gun = tilt, .hand = 1 },
    .{ .t = 0.73, .gun = slap, .hand = 1 },
    .{ .t = 0.86, .gun = .{ .rise = 0.04, .cant = -0.1 } },
    .{ .t = 1 },
};

const charge = [_]Key{
    .{ .t = 0 },
    .{ .t = 0.4, .gun = .{ .z = 0.025, .rise = 0.08, .cant = -0.12 } },
    .{ .t = 1 },
};

const pistol_tilt: Offset = .{ .x = -0.05, .y = 0.06, .rise = 0.3, .cant = -0.45 };
const pistol_slap: Offset = .{ .x = -0.05, .y = 0.072, .rise = 0.4, .cant = -0.4 };

const pistol_swap = [_]Key{
    .{ .t = 0 },
    .{ .t = 0.14, .gun = pistol_tilt, .hand = 1 },
    .{ .t = 0.28, .gun = pistol_tilt, .item = .{ .y = -0.06 }, .hand = 1 },
    .{ .t = 0.42, .gun = pistol_tilt, .item = .{ .y = -0.4 }, .hand = 1 },
    .{ .t = 0.56, .gun = pistol_tilt, .item = .{ .y = -0.1 }, .hand = 1 },
    .{ .t = 0.7, .gun = pistol_tilt, .hand = 1 },
    .{ .t = 0.75, .gun = pistol_slap, .hand = 1 },
    .{ .t = 0.88, .gun = .{ .rise = 0.05 } },
    .{ .t = 1 },
};

const slide = [_]Key{
    .{ .t = 0 },
    .{ .t = 0.3, .gun = .{ .z = 0.02, .rise = 0.12 } },
    .{ .t = 1 },
};

const shell_tilt: Offset = .{ .x = -0.03, .y = 0.015, .rise = 0.08, .cant = -0.6 };

const shells_open = [_]Key{
    .{ .t = 0 },
    .{ .t = 1, .gun = shell_tilt },
};

const one_shell = [_]Key{
    .{ .t = 0, .gun = shell_tilt, .item = .{ .x = -0.02, .y = -0.16 }, .hand = 1 },
    .{ .t = 0.45, .gun = shell_tilt, .item = .{ .y = -0.025 }, .hand = 1 },
    .{ .t = 0.7, .gun = .{ .x = -0.03, .y = 0.022, .rise = 0.11, .cant = -0.58 }, .hand = 1 },
    .{ .t = 1, .gun = shell_tilt, .item = .{ .x = -0.02, .y = -0.16 }, .hand = 1 },
};

const shells_close = [_]Key{
    .{ .t = 0, .gun = shell_tilt },
    .{ .t = 0.5, .gun = .{ .z = 0.03, .rise = 0.06, .cant = -0.2 } },
    .{ .t = 1 },
};

const rocket_away: Vec3 = .{ .x = -0.12, .y = -0.32, .z = -0.25 };

const rocket_load = [_]Key{
    .{ .t = 0, .item = rocket_away },
    .{ .t = 0.16, .gun = .{ .x = -0.04, .y = 0.03, .rise = 0.18, .cant = 0.2 }, .item = rocket_away },
    .{ .t = 0.3, .gun = .{ .x = -0.04, .y = 0.03, .rise = 0.18, .cant = 0.2 }, .item = rocket_away, .hand = 1 },
    .{ .t = 0.52, .gun = .{ .x = -0.04, .y = 0.03, .rise = 0.18, .cant = 0.2 }, .item = .{ .z = -0.26 }, .hand = 1 },
    .{ .t = 0.72, .gun = .{ .x = -0.04, .y = 0.02, .z = 0.02, .rise = 0.16, .cant = 0.2 }, .item = .{ .z = 0.2 }, .hand = 1 },
    .{ .t = 0.8, .gun = .{ .x = -0.03, .y = 0.015, .rise = 0.1, .cant = 0.12 }, .item = .{ .z = 0.2 } },
    .{ .t = 0.9, .gun = .{ .x = -0.02, .y = 0.01, .rise = 0.06, .cant = 0.08 }, .item = .{ .z = 0.2 } },
    .{ .t = 1, .item = .{ .z = 0.2 } },
};

const bolt_cycle = [_]Key{
    .{ .t = 0 },
    .{ .t = 0.16, .gun = .{ .cant = 0.22, .rise = 0.05 }, .hand = 1 },
    .{ .t = 0.4, .gun = .{ .z = 0.015, .cant = 0.26, .rise = 0.06 }, .item = .{ .z = 0.08 }, .hand = 1 },
    .{ .t = 0.62, .gun = .{ .cant = 0.22, .rise = 0.05 }, .hand = 1 },
    .{ .t = 0.82, .gun = .{ .cant = 0.05 } },
    .{ .t = 1 },
};

const simple_dip = [_]Key{
    .{ .t = 0 },
    .{ .t = 0.25, .gun = .{ .y = -0.07, .rise = -0.6 } },
    .{ .t = 0.75, .gun = .{ .y = -0.07, .rise = -0.6 } },
    .{ .t = 1 },
};

pub fn kind(spec: weapons.Spec, has_mag: bool) Kind {
    return switch (spec.class) {
        .launcher => .rocket,
        .shotgun => if (has_mag) .mag else .shells,
        .pistol => .pistol,
        .melee => .simple,
        else => .mag,
    };
}

pub fn boltAction(spec: weapons.Spec) bool {
    return spec.class == .sniper and spec.interval >= 0.8;
}

pub fn sample(k: Kind, t: f32, empty: bool, shells: u16) Pose {
    return switch (k) {
        .mag => if (empty) split(&mag_swap, &charge, 0.84, t) else play(&mag_swap, t),
        .pistol => if (empty) split(&pistol_swap, &slide, 0.86, t) else play(&pistol_swap, t),
        .shells => shellLoop(t, @max(shells, 1)),
        .rocket => play(&rocket_load, t),
        .bolt => play(&bolt_cycle, t),
        .simple => play(&simple_dip, t),
    };
}

fn split(first: []const Key, last: []const Key, at: f32, t: f32) Pose {
    if (t < at) return play(first, t / at);

    return play(last, (t - at) / (1 - at));
}

fn shellLoop(t: f32, shells: u16) Pose {
    const n: f32 = @floatFromInt(@min(shells, 4));
    const open: f32 = 0.12;
    const close: f32 = 0.2;

    if (t < open) return play(&shells_open, t / open);

    if (t > 1 - close) return play(&shells_close, (t - (1 - close)) / close);

    const loop = (t - open) / (1 - open - close) * n;

    return play(&one_shell, loop - @floor(loop));
}

pub fn play(keys: []const Key, t: f32) Pose {
    const at = std.math.clamp(t, 0, 1);
    var i: usize = 0;

    while (i + 2 < keys.len and keys[i + 1].t <= at) i += 1;

    const a = keys[i];
    const b = keys[i + 1];
    const k = smooth((at - a.t) / @max(b.t - a.t, 1e-4));

    return .{
        .gun = Offset.mix(a.gun, b.gun, k),
        .item = a.item.lerp(b.item, k),
        .hand = a.hand + (b.hand - a.hand) * k,
    };
}

fn smooth(t: f32) f32 {
    const k = std.math.clamp(t, 0, 1);

    return k * k * (3 - 2 * k);
}
