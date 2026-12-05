const std = @import("std");
const shared = @import("shared");
const Clip = @import("soldier.zig").Clip;

const Vec3 = shared.math.Vec3;

const walk_stride: f32 = 1.05;
const jog_stride: f32 = 5.4;
const sprint_stride: f32 = 7.8;
const smoothing: f32 = 0.05;
const start_speed: f32 = 0.6;
const stop_speed: f32 = 0.35;
const stop_after: f32 = 0.08;
const walk_below: f32 = 1.9;
const jog_above: f32 = 2.4;
const sprint_above: f32 = 7;
const sprint_below: f32 = 6.4;
const shift_after: f32 = 0.12;
const back_enter: f32 = std.math.degreesToRadians(105);
const back_leave: f32 = std.math.degreesToRadians(75);
const snap_turn: f32 = std.math.degreesToRadians(65);
const ready_angle: f32 = std.math.degreesToRadians(45);
const ready_hold: f32 = 1.2;
const teleport: f32 = 2.5;
const carry_start: f32 = 0.8;
const carry_full: f32 = 1.6;
const carry_rate: f32 = 7;
const legs_blend_time: f32 = 0.15;
const top_blend_time: f32 = 0.12;

pub const Move = enum(u8) { stand, walk, jog, sprint };

pub const Layer = struct {
    clip: Clip = .idle,
    time: f32 = 0,
    rate: f32 = 1,
    yaw: f32 = 0,
    back: bool = false,
};

pub const Sight = struct {
    pos: Vec3,
    yaw: f32,
    dead: bool,
    reloading: bool,
    shooting: bool,
    alert: bool,
    gun: bool,
};

pub const Lengths = [std.enums.values(Clip).len]f32;

pub const Gait = struct {
    live: bool = false,
    pos: Vec3 = .{},
    vx: f32 = 0,
    vz: f32 = 0,
    move: Move = .stand,
    back: bool = false,
    rest: f32 = 0,
    shift: f32 = 0,
    ready: f32 = 0,
    carry: f32 = 0,
    legs: Layer = .{},
    old_legs: Layer = .{},
    legs_blend: f32 = 1,
    top: Layer = .{},
    old_top: Layer = .{},
    top_blend: f32 = 1,

    fn speed(g: Gait) f32 {
        return @sqrt(g.vx * g.vx + g.vz * g.vz);
    }

    pub fn update(g: *Gait, s: Sight, lengths: *const Lengths, dt: f32) void {
        if (dt <= 0) return;

        const moved = s.pos.sub(g.pos);

        if (!g.live or moved.flatLength() > teleport) {
            const clip: Clip = if (s.dead) .death else .idle;

            g.* = .{ .live = true, .pos = s.pos, .legs = .{ .clip = clip }, .old_legs = .{ .clip = clip }, .top = .{ .clip = clip }, .old_top = .{ .clip = clip } };

            return;
        }

        const k = 1 - @exp(-dt / smoothing);

        g.pos = s.pos;
        g.vx += (moved.x / dt - g.vx) * k;
        g.vz += (moved.z / dt - g.vz) * k;

        const pace = g.speed();

        g.settle(pace, s.dead, dt);

        var heading: f32 = 0;

        if (g.move != .stand) {
            const rel = wrap(std.math.atan2(g.vx, g.vz) - s.yaw);
            const edge: f32 = if (strideOf(g.legs.clip) == null) std.math.pi / 2.0 else if (g.back) back_leave else back_enter;

            g.back = @abs(rel) > edge;
            heading = if (g.back) wrap(rel - std.math.pi) else rel;
        } else g.back = false;

        if (s.shooting or s.alert) g.ready = ready_hold else g.ready = @max(0, g.ready - dt);

        const sideways = g.move != .stand and (g.back or @abs(heading) > ready_angle);
        const raised = s.gun and g.move != .sprint and (g.ready > 0 or sideways);
        const act: ?Clip = if (s.dead) .death else if (s.reloading) .reload else if (s.shooting) .shoot else if (raised) .aim else if (s.gun) .idle else null;
        const legs: Clip = if (s.dead) .death else if (g.move != .stand) loco(g.move) else act orelse .idle;

        const hold: f32 = if (act == null or act.? == .idle) std.math.clamp((pace - carry_start) / carry_full, 0, 1) else 0;

        g.carry += (hold - g.carry) * (1 - @exp(-dt * carry_rate));

        g.stepLegs(legs, heading, pace, lengths, dt);
        g.stepTop(act orelse legs, lengths, dt);
    }

    fn settle(g: *Gait, pace: f32, dead: bool, dt: f32) void {
        if (dead) {
            g.move = .stand;

            return;
        }

        if (g.move == .stand) {
            if (pace > start_speed) g.move = if (pace > sprint_above) .sprint else .jog;

            g.rest = 0;
            g.shift = 0;

            return;
        }

        g.rest = if (pace < stop_speed) g.rest + dt else 0;

        if (g.rest > stop_after) {
            g.move = .stand;

            return;
        }

        const want: Move = switch (g.move) {
            .walk => if (pace > jog_above) .jog else .walk,
            .jog => if (pace < walk_below) .walk else if (pace > sprint_above) .sprint else .jog,
            .sprint => if (pace < sprint_below) .jog else .sprint,
            .stand => .stand,
        };

        g.shift = if (want != g.move) g.shift + dt else 0;

        if (g.shift > shift_after) {
            g.move = want;
            g.shift = 0;
        }
    }

    fn stepLegs(g: *Gait, clip: Clip, heading: f32, pace: f32, lengths: *const Lengths, dt: f32) void {
        const moving = strideOf(clip) != null;
        const back = moving and g.back;
        const yaw: f32 = if (moving) heading else 0;
        const changed = clip != g.legs.clip or back != g.legs.back or @abs(yaw - g.legs.yaw) > snap_turn;

        if (changed) {
            var next: Layer = .{ .clip = clip, .yaw = yaw, .back = back };

            if (moving) {
                const cycle = if (strideOf(g.legs.clip) != null) g.legs.time / lengths[@intFromEnum(g.legs.clip)] - leftForward(g.legs.clip) else 0;

                next.time = @mod(cycle + leftForward(clip), 1) * lengths[@intFromEnum(clip)];
            } else if (clip == g.top.clip) next.time = g.top.time;

            if (g.legs_blend >= 0.5) {
                g.old_legs = g.legs;
                g.legs_blend = 0;
            }

            g.legs = next;
        } else {
            const ease = (yaw - g.legs.yaw) * (1 - @exp(-dt * 20));

            g.legs.yaw += std.math.clamp(ease, -dt * 14, dt * 14);
        }

        if (strideOf(clip)) |stride| {
            const rate = std.math.clamp(pace / stride, 0.35, 2.4);

            g.legs.rate = if (back) -rate else rate;
        } else g.legs.rate = 1;

        advance(&g.legs, lengths, dt);
        advance(&g.old_legs, lengths, dt);
        g.legs_blend = @min(1, g.legs_blend + dt / legs_blend_time);
    }

    fn stepTop(g: *Gait, clip: Clip, lengths: *const Lengths, dt: f32) void {
        if (clip != g.top.clip) {
            if (g.top_blend >= 0.5) {
                g.old_top = g.top;
                g.top_blend = 0;
            }

            g.top = .{ .clip = clip };
        }

        if (clip == g.legs.clip) {
            g.top.time = g.legs.time;
            g.top.rate = g.legs.rate;
        } else {
            g.top.rate = 1;
            advance(&g.top, lengths, dt);
        }

        advance(&g.old_top, lengths, dt);
        g.top_blend = @min(1, g.top_blend + dt / top_blend_time);
    }
};

fn loco(move: Move) Clip {
    return switch (move) {
        .stand => .idle,
        .walk => .walk,
        .jog => .run,
        .sprint => .sprint,
    };
}

pub fn strideOf(clip: Clip) ?f32 {
    return switch (clip) {
        .walk => walk_stride,
        .run => jog_stride,
        .sprint => sprint_stride,
        else => null,
    };
}

fn leftForward(clip: Clip) f32 {
    return switch (clip) {
        .walk => 0.015,
        .run => 0.889,
        .sprint => 0.898,
        else => 0,
    };
}

fn advance(layer: *Layer, lengths: *const Lengths, dt: f32) void {
    layer.time += dt * layer.rate;

    if (strideOf(layer.clip) != null) layer.time = @mod(layer.time, lengths[@intFromEnum(layer.clip)]);
}

fn wrap(a: f32) f32 {
    const tau = std.math.pi * 2.0;

    return @mod(a + std.math.pi, tau) - std.math.pi;
}
