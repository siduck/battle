const std = @import("std");
const rl = @import("raylib");
const shared = @import("shared");
const theme = @import("theme.zig");
const vehicleart = @import("vehicleart.zig");

const vehicle = shared.vehicle;
const Vec3 = shared.math.Vec3;

const fastest: f32 = vehicle.racing_handling.top * 1.48;
const accel_full: f32 = 8;
const accel_smooth: f32 = 0.12;
const lag_time: f32 = 0.2;
const fov_in: f32 = 0.25;
const fov_out: f32 = 0.8;
const fov_speed: f32 = 13;
const fov_surge: f32 = 6;
const fov_dive: f32 = 2.5;
const back_speed: f32 = 0.9;
const back_surge: f32 = 1.3;
const back_dive: f32 = 0.6;
const low_speed: f32 = 0.35;
const lines_from: f32 = 7;
const lines_full: f32 = 16;
const line_cap = 40;
const kick_fall: f32 = 0.35;
const kick_fov: f32 = 4;
const kick_back: f32 = 0.7;
const launch_below: f32 = 20;
const puff_life: f32 = 0.9;
const puff_every: f32 = 0.045;
const puff_cap = 16;

pub const Puff = struct { pos: Vec3 = .{}, age: f32 = 9, size: f32 = 1 };

pub var puffs: [puff_cap]Puff = @splat(.{});
var puff_next: usize = 0;
var puff_clock: f32 = 0;
var kick: f32 = 0;
var armed = true;

var last_speed: f32 = 0;
var accel: f32 = 0;
var lag: f32 = 0;
var fov_now: f32 = 0;
var pace: f32 = 0;
var show: f32 = 0;
var clock: f32 = 0;
var flying = false;
var landed: f32 = 0;
var ready = false;

pub fn reset() void {
    ready = false;
    accel = 0;
    lag = 0;
    fov_now = 0;
    pace = 0;
    show = 0;
    landed = 0;
    kick = 0;
    armed = true;
    puffs = @splat(.{});
}

pub fn tick(v: vehicle.Vehicle, dt: f32) void {
    if (!ready) {
        last_speed = v.speed;
        flying = !v.grounded;
        ready = true;
    }

    const raw = if (v.grounded) (v.speed - last_speed) / dt else 0;

    last_speed = v.speed;
    accel += (raw - accel) * (1 - @exp(-dt / accel_smooth));

    const want = std.math.clamp(accel / accel_full, -1, 1);

    lag += (want - lag) * (1 - @exp(-dt / lag_time));

    if (@abs(v.speed) < 3 or accel < -4) armed = true;

    if (armed and accel > 3.5 and v.speed < launch_below and v.grounded) {
        kick = 1;
        armed = false;
    }

    kick *= @exp(-dt / kick_fall);
    smoke(v, dt);
    pace = std.math.clamp(@abs(v.speed) / fastest, 0, 1.2);
    show = smoothstep(lines_from, lines_full, @abs(v.speed));

    const fov_want = fov_speed * std.math.pow(f32, pace, 0.85) + fov_surge * @max(lag, 0) - fov_dive * @max(-lag, 0) + kick_fov * kick;

    fov_now += (fov_want - fov_now) * (1 - @exp(-dt / (if (fov_want > fov_now) fov_in else fov_out)));

    if (flying and v.grounded) landed = 1;

    flying = !v.grounded;
    landed = @max(0, landed - dt * 3);
    clock += dt * (1.2 + 3.6 * pace);
}

pub fn fov() f32 {
    return fov_now;
}

pub fn back() f32 {
    return back_speed * pace + back_surge * @max(lag, 0) - back_dive * @max(-lag, 0) + kick_back * kick;
}

pub fn low() f32 {
    return low_speed * pace;
}

pub fn rumble(v: vehicle.Vehicle) f32 {
    if (!v.grounded) return 0;

    return 0.012 + 0.07 * std.math.pow(f32, pace, 1.4) + 0.05 * @max(lag, 0) + 0.08 * kick + landed * landed * 0.3;
}

pub fn lines(v: vehicle.Vehicle) void {
    if (show <= 0.01 or v.rush.wrecked()) return;

    const view = theme.view();
    const cx = view.w * 0.5;
    const cy = view.h * 0.46;
    const surge = @max(lag, 0) + kick * 0.5;
    const boost: f32 = if (v.rush.tier != .off) 1 else 0;
    const p = @min(pace, 1.2);
    const count: usize = @min(line_cap, @as(usize, @intFromFloat(14 + 26 * @min(p, 1))));
    const strength = @min(0.85, show * (0.4 + 0.45 * p + 0.3 * surge + 0.2 * boost));

    rl.BeginBlendMode(rl.BLEND_ADDITIVE);

    for (0..count) |i| {
        const fi: f32 = @floatFromInt(i);
        const r0 = noise(fi * 91.7 + 3.1);
        const r1 = noise(fi * 37.3 + 1.7);
        const slot: f32 = @floatFromInt((i * 17) % line_cap);
        const turn = (slot + r0 * 0.9) / @as(f32, line_cap);
        const fan = @mod(turn * 2, 1);
        const ang = (if (turn < 0.5) -0.6 + fan * 1.55 else std.math.pi - 0.95 + fan * 1.55);
        const dx = @cos(ang);
        const dy = @sin(ang);
        const tx = if (dx > 0.001) (view.w - cx) / dx else if (dx < -0.001) -cx / dx else 1e9;
        const ty = if (dy > 0.001) (view.h - cy) / dy else if (dy < -0.001) -cy / dy else 1e9;
        const edge = @min(tx, ty);
        const phase = @mod(clock * (0.7 + r0 * 0.8) + r1 * 5, 1);
        const start = edge * (0.5 + phase * 0.62);
        const len = edge * (0.08 + 0.32 * @min(p, 1) + 0.18 * surge) * (0.6 + r1 * 0.8);
        const wide = view.h / 720 * (1.5 + r0 * 1.8) * (0.8 + 0.8 * @min(p, 1));
        const a = @min(1, (1 - phase) * phase * 4.5) * strength;
        const ex = cx + dx * (start + len);
        const ey = cy + dy * (start + len);
        const mid: rl.Vector2 = .{ .x = cx + dx * (start + len * 0.55), .y = cy + dy * (start + len * 0.55) };

        streak(.{ .x = cx + dx * start, .y = cy + dy * start }, ex, ey, dx, dy, wide, a * 0.7);
        streak(mid, ex, ey, dx, dy, wide * 0.8, a * 0.6);
    }

    rl.EndBlendMode();
}

fn streak(tail: rl.Vector2, ex: f32, ey: f32, dx: f32, dy: f32, wide: f32, alpha: f32) void {
    const color: rl.Color = .{ .r = 255, .g = 251, .b = 244, .a = @intFromFloat(std.math.clamp(alpha, 0, 1) * 255) };
    const p1: rl.Vector2 = .{ .x = ex - dy * wide, .y = ey + dx * wide };
    const p2: rl.Vector2 = .{ .x = ex + dy * wide, .y = ey - dx * wide };

    rl.DrawTriangle(tail, p1, p2, color);
    rl.DrawTriangle(tail, p2, p1, color);
}

fn noise(x: f32) f32 {
    const s = @sin(x) * 43758.5453;

    return s - @floor(s);
}

fn smoke(v: vehicle.Vehicle, dt: f32) void {
    for (&puffs) |*p| p.age += dt;

    if (kick < 0.25 or v.speed > launch_below or !v.grounded or v.rush.wrecked()) {
        puff_clock = 0;

        return;
    }

    puff_clock += dt;

    if (puff_clock < puff_every) return;

    puff_clock = 0;

    const s = v.spec();
    const basis = vehicleart.bodyBasis(v);
    const rear = basis.z.neg();

    for ([_]f32{ -1, 1 }) |side| {
        const at = v.pos.add(basis.x.scale(side * s.width * 0.42)).add(rear.scale(s.length * 0.36)).add(.{ .y = 0.18 });

        puffs[puff_next] = .{ .pos = at, .age = 0, .size = 0.7 + kick * 0.6 };
        puff_next = (puff_next + 1) % puff_cap;
    }
}

pub fn puffShape(p: Puff) ?struct { at: Vec3, size: f32, alpha: f32 } {
    if (p.age >= puff_life) return null;

    const u = p.age / puff_life;

    return .{ .at = p.pos.add(.{ .y = u * 0.5 }), .size = p.size * (0.5 + u * 1.6), .alpha = (1 - u) * (1 - u) * 0.42 };
}

fn smoothstep(a: f32, b: f32, x: f32) f32 {
    const t = std.math.clamp((x - a) / (b - a), 0, 1);

    return t * t * (3 - 2 * t);
}
