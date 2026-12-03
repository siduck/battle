const std = @import("std");
const rl = @import("raylib");
const shared = @import("shared");
const theme = @import("theme.zig");

const vehicle = shared.vehicle;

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
    pace = std.math.clamp(@abs(v.speed) / fastest, 0, 1.2);
    show = smoothstep(lines_from, lines_full, @abs(v.speed));

    const fov_want = fov_speed * std.math.pow(f32, pace, 0.85) + fov_surge * @max(lag, 0) - fov_dive * @max(-lag, 0);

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
    return back_speed * pace + back_surge * @max(lag, 0) - back_dive * @max(-lag, 0);
}

pub fn low() f32 {
    return low_speed * pace;
}

pub fn rumble(v: vehicle.Vehicle) f32 {
    if (!v.grounded) return 0;

    return 0.012 + 0.07 * std.math.pow(f32, pace, 1.4) + 0.05 * @max(lag, 0) + landed * landed * 0.3;
}

pub fn lines(v: vehicle.Vehicle) void {
    if (show <= 0.01 or v.rush.wrecked()) return;

    const view = theme.view();
    const cx = view.w * 0.5;
    const cy = view.h * 0.46;
    const surge = @max(lag, 0);
    const boost: f32 = if (v.rush.tier != .off) 1 else 0;
    const count: usize = @min(line_cap, @as(usize, @intFromFloat(10 + 30 * @min(pace, 1))));
    const strength = @min(0.95, show * (0.2 + 0.5 * @min(pace, 1.1) + 0.3 * surge + 0.15 * boost));

    rl.BeginBlendMode(rl.BLEND_ADDITIVE);

    for (0..count) |i| {
        const fi: f32 = @floatFromInt(i);
        const seed = @sin(fi * 91.7 + 3.1) * 43758.5453;
        const r0 = seed - @floor(seed);
        const seed1 = @sin(fi * 37.3 + 1.7) * 24634.6345;
        const r1 = seed1 - @floor(seed1);
        const slot: f32 = @floatFromInt((i * 17) % line_cap);
        const ang = -0.3 + (slot + r0 * 0.9) / @as(f32, line_cap) * (std.math.pi + 0.6);
        const dx = @cos(ang);
        const dy = @sin(ang);

        const tx = if (dx > 0.001) (view.w - cx) / dx else if (dx < -0.001) -cx / dx else 1e9;
        const ty = if (dy > 0.001) (view.h - cy) / dy else if (dy < -0.001) -cy / dy else 1e9;
        const edge = @min(tx, ty);
        const phase = @mod(clock * (0.8 + r0 * 0.9) + r1 * 5, 1);
        const start = edge * (0.42 + phase * 0.6);
        const len = edge * (0.04 + 0.2 * @min(pace, 1.1) + 0.12 * surge) * (0.6 + r1 * 0.8);
        const wide = view.sp(1.3 + r0 * 1.5) * (0.7 + 0.6 * @min(pace, 1.1));
        const a = @min(1, (1 - phase) * phase * 4) * strength;
        const color: rl.Color = .{ .r = 255, .g = 252, .b = 246, .a = @intFromFloat(std.math.clamp(a, 0, 1) * 255) };
        const tip: rl.Vector2 = .{ .x = cx + dx * start, .y = cy + dy * start };
        const ex = cx + dx * (start + len);
        const ey = cy + dy * (start + len);
        const p1: rl.Vector2 = .{ .x = ex - dy * wide, .y = ey + dx * wide };
        const p2: rl.Vector2 = .{ .x = ex + dy * wide, .y = ey - dx * wide };

        rl.DrawTriangle(tip, p1, p2, color);
        rl.DrawTriangle(tip, p2, p1, color);
    }

    rl.EndBlendMode();
}

fn smoothstep(a: f32, b: f32, x: f32) f32 {
    const t = std.math.clamp((x - a) / (b - a), 0, 1);

    return t * t * (3 - 2 * t);
}
