const std = @import("std");
const rl = @import("raylib");
const shared = @import("shared");
const theme = @import("theme.zig");
const vehicleart = @import("vehicleart.zig");
const fx = @import("speedfx.zig");
const rlgl = @import("rlgl");

const vehicle = shared.vehicle;
const Vec3 = shared.math.Vec3;


const fastest: f32 = vehicle.racing_handling.top * 1.3;
const accel_full: f32 = 8;
const accel_smooth: f32 = 0.12;
const lag_time: f32 = 0.2;
const launch_arm: f32 = 3.5;

pub const Puff = struct { pos: Vec3 = .{}, age: f32 = 9, size: f32 = 1 };
pub const Gust = struct { pos: Vec3 = .{}, seed: f32 = 0, ready: bool = false };

pub var puffs: [fx.puff_cap]Puff = @splat(.{});
pub var gusts: [fx.wind_count]Gust = @splat(.{});
pub var gust_dir: Vec3 = .{};
pub var gust_origin: Vec3 = .{};
pub var gust_length: f32 = 0;
pub var gust_gain: f32 = 0;
var gust_seed: f32 = 1;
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
    gusts = @splat(.{});
    gust_gain = 0;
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

    if (armed and accel > launch_arm and v.speed < fx.launch_below and v.grounded) {
        kick = 1;
        armed = false;
    }

    kick *= @exp(-dt / fx.kick_fall);
    smoke(v, dt);
    blow(v);
    pace = std.math.clamp(@abs(v.speed) / fastest, 0, 1.2);
    show = fx.smoothstep(fx.lines_from, fx.lines_full, @abs(v.speed));

    const fov_want = fx.fov_speed * std.math.pow(f32, pace, fx.fov_exponent) + fx.fov_surge * @max(lag, 0) - fx.fov_dive * @max(-lag, 0) + fx.fov_kick * kick;

    fov_now += (fov_want - fov_now) * (1 - @exp(-dt / (if (fov_want > fov_now) fx.fov_in else fx.fov_out)));

    if (flying and v.grounded) landed = 1;

    flying = !v.grounded;
    landed = @max(0, landed - dt * 3);
    clock += dt * (1.2 + 3.6 * pace);
}

pub fn fov() f32 {
    return fov_now;
}

pub fn back() f32 {
    return fx.back_speed * pace + fx.back_surge * @max(lag, 0) - fx.back_dive * @max(-lag, 0) + fx.back_kick * kick;
}

pub fn low() f32 {
    return fx.low_speed * pace;
}

pub fn rumble(v: vehicle.Vehicle) f32 {
    if (!v.grounded) return 0;

    const boost: f32 = if (v.rush.tier != .off) fx.shake_nitro else 0;

    return fx.shake_base + fx.shake_speed * std.math.pow(f32, pace, fx.shake_exponent) + fx.shake_surge * @max(lag, 0) + fx.shake_kick * kick + landed * landed * fx.shake_land + boost;
}

pub fn lines(v: vehicle.Vehicle) void {
    if (show <= 0.01 or v.rush.wrecked()) return;

    const view = theme.view();
    const cx = view.w * 0.5;
    const cy = view.h * 0.5;
    const surge = @max(lag, 0) + kick * 0.5;
    const boost: f32 = if (v.rush.tier != .off) 1 else 0;
    const p = @min(pace, 1);
    const want = fx.lines_min + (fx.lines_max - fx.lines_min) * p + fx.lines_nitro * boost;
    const count: usize = @min(fx.lines_cap, @as(usize, @intFromFloat(want * @max(show, 0.35))));
    const strength = @min(fx.lines_alpha, show * (0.4 + 0.45 * p + 0.3 * surge + 0.2 * boost));

    rlgl.rlDrawRenderBatchActive();
    rlgl.rlDisableBackfaceCulling();
    rl.BeginBlendMode(rl.BLEND_ADDITIVE);
    rlgl.rlSetTexture(0);
    rlgl.rlBegin(rlgl.RL_QUADS);

    for (0..count) |i| {
        const fi: f32 = @floatFromInt(i);
        const r0 = noise(fi * 91.7 + 3.1);
        const r1 = noise(fi * 37.3 + 1.7);
        const r2 = noise(fi * 17.9 + 5.3);
        const side: f32 = if (r0 < 0.5) -1 else 1;
        const on_side = r2 < fx.lines_side_share;
        const ux = if (on_side) side else side * (fx.lines_corner + (1 - fx.lines_corner) * r1);
        const uy = if (on_side) r1 * 2 - 1 else (if (noise(fi * 7.7 + 0.3) < 0.5) @as(f32, -1) else 1);
        const inner = @max(fx.lines_inner, fx.lines_centre / @abs(ux));
        const phase = @mod(clock * (0.7 + r0 * 0.8) + r1 * 5, 1);
        const reach = (fx.lines_reach + fx.lines_reach_speed * p + fx.lines_reach_surge * surge) * (0.6 + r1 * 0.8);
        const from = inner + phase * (1.05 - inner);
        const to = from + reach;
        const wide = view.h / 720 * fx.lines_width * (1 + r0 * 1.2) * (0.8 + 0.8 * p);
        const a = @min(1, (1 - phase) * phase * 4.5 + 0.25 * (1 - phase)) * strength;
        const tail: rl.Vector2 = .{ .x = cx + ux * from * cx, .y = cy + uy * from * cy };
        const head: rl.Vector2 = .{ .x = cx + ux * to * cx, .y = cy + uy * to * cy };
        const dx = head.x - tail.x;
        const dy = head.y - tail.y;
        const len = @max(1, @sqrt(dx * dx + dy * dy));
        const nx = -dy / len * wide;
        const ny = dx / len * wide;
        const alpha: u8 = @intFromFloat(std.math.clamp(a, 0, 1) * 255);

        rlgl.rlColor4ub(255, 251, 244, 0);
        rlgl.rlVertex2f(tail.x, tail.y);
        rlgl.rlVertex2f(tail.x, tail.y);
        rlgl.rlColor4ub(255, 251, 244, alpha);
        rlgl.rlVertex2f(head.x + nx, head.y + ny);
        rlgl.rlVertex2f(head.x - nx, head.y - ny);
    }

    rlgl.rlEnd();
    rl.EndBlendMode();
    rlgl.rlEnableBackfaceCulling();
}

pub fn windStreak(g: Gust) ?struct { from: Vec3, to: Vec3, alpha: f32 } {
    if (gust_gain <= 0.01 or !g.ready) return null;

    const ahead = g.pos.sub(gust_origin).dot(gust_dir);
    const fade = fx.smoothstep(fx.wind_far, fx.wind_far - 14, ahead) * fx.smoothstep(-fx.wind_behind, 2, ahead);

    return .{ .from = g.pos, .to = g.pos.sub(gust_dir.scale(gust_length)), .alpha = gust_gain * fx.wind_alpha * fade };
}

fn blow(v: vehicle.Vehicle) void {
    const sign: f32 = if (v.speed < 0) -1 else 1;
    const boost: f32 = if (v.rush.tier != .off) fx.wind_nitro_stretch else 1;

    gust_dir = v.forward().scale(sign);
    gust_origin = v.pos;
    gust_gain = if (v.rush.wrecked() or !v.grounded) 0 else fx.smoothstep(fx.wind_from, fx.wind_full, @abs(v.speed));
    gust_length = @abs(v.speed) * fx.wind_shutter * boost;

    if (gust_gain <= 0.01) return;

    const right = v.right();

    for (&gusts) |*g| {
        const rel = g.pos.sub(v.pos);
        const ahead = rel.dot(gust_dir);
        const across = @abs(rel.dot(right));

        if (g.ready and ahead > -fx.wind_behind and ahead < fx.wind_far + 8 and across < fx.wind_side_max + 4) continue;

        gust_seed += 1;

        const h0 = noise(gust_seed * 12.9);
        const h1 = noise(gust_seed * 78.2 + 1.3);
        const h2 = noise(gust_seed * 39.7 + 2.9);
        const h3 = noise(gust_seed * 5.1 + 7.7);
        const lateral = (fx.wind_side_min + (fx.wind_side_max - fx.wind_side_min) * h1) * (if (h0 < 0.5) @as(f32, -1) else 1);

        g.pos = v.pos.add(gust_dir.scale(fx.wind_near + (fx.wind_far - fx.wind_near) * h2)).add(right.scale(lateral)).add(.{ .y = fx.wind_low + (fx.wind_high - fx.wind_low) * h3 });
        g.ready = true;
    }
}

fn noise(x: f32) f32 {
    const s = @sin(x) * 43758.5453;

    return s - @floor(s);
}

fn smoke(v: vehicle.Vehicle, dt: f32) void {
    for (&puffs) |*p| p.age += dt;

    if (kick < 0.25 or v.speed > fx.launch_below or !v.grounded or v.rush.wrecked()) {
        puff_clock = 0;

        return;
    }

    puff_clock += dt;

    if (puff_clock < fx.puff_every) return;

    puff_clock = 0;

    const s = v.spec();
    const basis = vehicleart.bodyBasis(v);
    const rear = basis.z.neg();

    for ([_]f32{ -1, 1 }) |side| {
        const at = v.pos.add(basis.x.scale(side * s.width * 0.42)).add(rear.scale(s.length * 0.36)).add(.{ .y = 0.18 });

        puffs[puff_next] = .{ .pos = at, .age = 0, .size = (0.7 + kick * 0.6) * fx.puff_size };
        puff_next = (puff_next + 1) % fx.puff_cap;
    }
}

pub fn puffShape(p: Puff) ?struct { at: Vec3, size: f32, alpha: f32 } {
    if (p.age >= fx.puff_life) return null;

    const u = p.age / fx.puff_life;

    return .{ .at = p.pos.add(.{ .y = u * 0.5 }), .size = p.size * (0.5 + u * 1.6), .alpha = (1 - u) * (1 - u) * fx.puff_alpha };
}
