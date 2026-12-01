const std = @import("std");
const nitro = @import("nitro.zig");
const rl = @import("raylib");
const shared = @import("shared");
const theme = @import("theme.zig");
const kit = @import("kit.zig");
const game_mod = @import("game.zig");

const Game = game_mod.Game;
const rush = shared.rush;
const race = shared.race;
const Tier = rush.Tier;

pub const Call = enum { knockdown, wrecked, near, air, roll, spin };

const Note = struct { kind: Call = .near, value: f32 = 0, age: f32 = 9 };

const note_cap = 4;
const note_life: f32 = 1.9;

var notes: [note_cap]Note = @splat(.{});
var flash_age: f32 = 9;
pub var gauge_bottom: f32 = 0;
var flash_tier: Tier = .off;
var fill_age: f32 = 9;
var knock_age: f32 = 9;
var clock: f32 = 0;

pub fn reset() void {
    notes = @splat(.{});
    flash_age = 9;
    fill_age = 9;
    knock_age = 9;
}

pub fn activated(t: Tier) void {
    flash_age = 0;
    flash_tier = t;
}

pub fn filled() void {
    fill_age = 0;
}

pub fn callout(kind: Call, value: f32) void {
    if (kind == .knockdown) knock_age = 0;

    for (&notes) |*n| {
        if (n.kind == kind and n.age < note_life) {
            n.value = if (kind == .knockdown) n.value + 1 else value;
            n.age = @min(n.age, 0.12);

            return;
        }
    }

    var oldest: usize = 0;

    for (notes, 0..) |n, i| {
        if (n.age > notes[oldest].age) oldest = i;
    }

    notes[oldest] = .{ .kind = kind, .value = if (kind == .knockdown) 1 else value, .age = 0 };
}

pub fn update(dt: f32) void {
    clock += dt;
    flash_age += dt;
    fill_age += dt;
    tap_age += dt;
    denied_age += dt;
    knock_age += dt;

    for (&notes) |*n| n.age += dt;
}

fn rgb(r: u8, g: u8, b: u8, a: f32) rl.Color {
    return .{ .r = r, .g = g, .b = b, .a = @intFromFloat(std.math.clamp(a, 0, 1) * 255) };
}

fn hue(t: Tier, a: f32) rl.Color {
    return switch (t) {
        .off, .yellow => rgb(255, 196, 36, a),
        .blue => rgb(40, 196, 255, a),
        .orange => rgb(255, 112, 22, a),
        .shock => rgb(232, 44, 240, a),
    };
}

fn pale(t: Tier, a: f32) rl.Color {
    return switch (t) {
        .off, .yellow => rgb(255, 238, 150, a),
        .blue => rgb(190, 244, 255, a),
        .orange => rgb(255, 206, 110, a),
        .shock => rgb(255, 176, 255, a),
    };
}

fn point(x: f32, y: f32) rl.Vector2 {
    return .{ .x = x, .y = y };
}

fn streaks(g: Game, v: theme.View) void {
    const car = g.vehicles[race.player_slot];
    const s = car.rush;
    const air = s.air != .none and !car.grounded;

    if (flash_age < 0.22 and flash_tier == .shock) {
        const k = 1 - flash_age / 0.22;

        rl.DrawRectangleRec(.{ .x = 0, .y = 0, .width = v.w, .height = v.h }, rgb(255, 214, 255, 0.3 * k * k));
    }

    const tint = nitro.shockPulse() * 0.42 + (if (s.tier == .shock and !s.wrecked()) @as(f32, 0.14) else 0);

    if (tint > 0.01) {
        const side = v.w * 0.2;
        const top = v.h * 0.16;
        const edge = rgb(236, 52, 214, tint);
        const clear = rgb(236, 52, 214, 0);

        rl.DrawRectangleGradientH(0, 0, @intFromFloat(side), @intFromFloat(v.h), edge, clear);
        rl.DrawRectangleGradientH(@intFromFloat(v.w - side), 0, @intFromFloat(side + 1), @intFromFloat(v.h), clear, edge);
        rl.DrawRectangleGradientV(0, 0, @intFromFloat(v.w), @intFromFloat(top), rgb(236, 52, 214, tint * 0.7), clear);
    }

    if (s.tier == .off or s.wrecked()) return;

    const count: usize = switch (s.tier) {
        .off => 0,
        .yellow => 18,
        .blue => 28,
        .orange => 34,
        .shock => 72,
    };
    const strength: f32 = switch (s.tier) {
        .off => 0,
        .yellow => 0.32,
        .blue => 0.45,
        .orange => 0.5,
        .shock => 0.95,
    };
    const surge = (1 + 1.4 * @exp(-s.since * 4)) * std.math.clamp(s.since / 0.12, 0, 1);
    const cx = v.w / 2;
    const cy = v.h * (if (air) @as(f32, 0.5) else 0.44);
    const reach = @sqrt(cx * cx + cy * cy);
    const total: f32 = @floatFromInt(count);

    for (0..count) |i| {
        const fi: f32 = @floatFromInt(i);
        const seed = @sin(fi * 12.9898) * 43758.5453;
        const r0 = seed - @floor(seed);
        const seed1 = @sin(fi * 78.233) * 24634.6345;
        const r1 = seed1 - @floor(seed1);
        const ang = (fi + r0) / total * std.math.tau;
        const phase = @mod(clock * (1.5 + r0 * 1.8) + r1 * 7, 1);
        const start = reach * (0.5 + phase * 0.46);
        const len = reach * (0.08 + 0.16 * r1) * @min(surge, 1.6);
        const wide = v.sp(2 + r0 * 4) * (if (s.tier == .shock) @as(f32, 1.5) else 1);
        const dx = @cos(ang);
        const dy = @sin(ang);
        const a = @min(1, (1 - phase) * phase * 3.4) * strength * @min(surge, 1.3);
        const color = if (r1 > 0.62) pale(s.tier, a) else if (s.tier == .shock and r1 < 0.26) rgb(90, 130, 255, a) else hue(s.tier, a);
        const tip = point(cx + dx * start, cy + dy * start);
        const end = cx + dx * (start + len);
        const end_y = cy + dy * (start + len);

        rl.DrawTriangle(tip, point(end - dy * wide, end_y + dx * wide), point(end + dy * wide, end_y - dx * wide), color);
        rl.DrawTriangle(tip, point(end + dy * wide, end_y - dx * wide), point(end - dy * wide, end_y + dx * wide), color);
    }
}

var sheet: ?rl.Texture2D = null;
var seen_taps: u8 = 0;
var seen_denied: u8 = 0;
var tap_age: f32 = 9;
var denied_age: f32 = 9;

const sheet_w = 160;
const sheet_h = 32;

fn texture() rl.Texture2D {
    if (sheet) |t| return t;

    var pixels: [sheet_w * sheet_h]rl.Color = undefined;

    for (0..sheet_h) |y| {
        for (0..sheet_w) |x| {
            const v = (@as(f32, @floatFromInt(y)) + 0.5) / sheet_h * 2 - 1;
            const a: f32 = if (x < 128) glow: {
                const u = (@as(f32, @floatFromInt(x)) + 0.5) / 128;
                const ends = std.math.clamp(@min(u, 1 - u) / 0.09, 0, 1);

                break :glow @exp(-v * v * 5.5) * ends * ends * (1 - v * v);
            } else blob: {
                const u = (@as(f32, @floatFromInt(x - 128)) + 0.5) / 32 * 2 - 1;

                break :blob std.math.clamp(1 - u * u, 0, 1) * std.math.clamp(1 - u * u, 0, 1) * (1 - v * v * 0.5);
            };

            pixels[y * sheet_w + x] = .{ .r = 255, .g = 255, .b = 255, .a = @intFromFloat(std.math.clamp(a, 0, 1) * 255) };
        }
    }

    const image: rl.Image = .{ .data = &pixels, .width = sheet_w, .height = sheet_h, .mipmaps = 1, .format = rl.PIXELFORMAT_UNCOMPRESSED_R8G8B8A8 };
    const t = rl.LoadTextureFromImage(image);

    rl.SetTextureFilter(t, rl.TEXTURE_FILTER_BILINEAR);
    rl.SetTextureWrap(t, rl.TEXTURE_WRAP_CLAMP);
    sheet = t;

    return t;
}

fn halo(x: f32, y: f32, w: f32, h: f32, color: rl.Color) void {
    rl.DrawTexturePro(texture(), .{ .x = 0, .y = 0, .width = 128, .height = sheet_h }, .{ .x = x, .y = y, .width = w, .height = h }, .{}, 0, color);
}

fn sweep(x0: f32, x1: f32, at: f32, wide: f32, y: f32, h: f32, color: rl.Color) void {
    const left = @max(x0, at - wide / 2);
    const right = @min(x1, at + wide / 2);

    if (right - left < 0.5) return;

    const k = 32 / wide;

    rl.DrawTexturePro(texture(), .{ .x = 128 + (left - (at - wide / 2)) * k, .y = 0, .width = (right - left) * k, .height = sheet_h }, .{ .x = left, .y = y, .width = right - left, .height = h }, .{}, 0, color);
}

fn bar(x: f32, y: f32, w: f32, h: f32, color: rl.Color) void {
    if (w <= 0) return;

    rl.DrawRectangleRec(.{ .x = x, .y = y, .width = w, .height = h }, color);
}

fn flicker(x0: f32, x1: f32, y: f32, amp: f32, thick: f32, color: rl.Color) void {
    if (x1 - x0 < 4) return;

    const step = @floor(clock * 22);
    const parts: usize = 22;
    var last = point(x0, y);

    for (1..parts + 1) |i| {
        const k = @as(f32, @floatFromInt(i)) / parts;
        const n = @sin((step * 13.1 + @as(f32, @floatFromInt(i))) * 91.7) * 4375.5;
        const jag = (n - @floor(n) - 0.5) * 2 * amp * @sin(k * std.math.pi);
        const next = point(x0 + (x1 - x0) * k, y + jag);

        rl.DrawLineEx(last, next, thick, color);
        last = next;
    }
}

pub fn gauge(g: Game, left: rl.Rectangle, right: rl.Rectangle) void {
    if (nitro.skip & 64 != 0) return;

    const v = theme.view();
    const car = g.vehicles[race.player_slot];
    const s = car.rush;
    const fill = std.math.clamp(car.nitro, 0, 1);
    const full = fill >= rush.shock_need and s.tier == .off;
    const lit = s.perfectReady(car.nitro);
    const active = s.tier != .off;
    const pulse = 0.5 + 0.5 * @sin(clock * 9);

    if (s.taps != seen_taps) tap_age = 0;
    if (s.denied != seen_denied) denied_age = 0;

    seen_taps = s.taps;
    seen_denied = s.denied;

    const lo = left.x + left.width + v.sp(14);
    const hi = right.x - v.sp(14);
    const fits = hi - lo >= v.sp(290);
    const w = @round(if (fits) @min(v.sp(430), hi - lo) else v.sp(430));
    const h = left.height;
    const x = @round(if (fits) std.math.clamp(v.cx() - w / 2, lo, hi - w) else v.cx() - w / 2);
    const y = @round(if (fits) left.y else @max(left.y + left.height, right.y + right.height) + v.sp(10));

    gauge_bottom = y + h;
    const tone: Tier = if (active) s.tier else if (full) .shock else .yellow;
    const pad = v.sp(16);
    const tx = x + pad;
    const tw = w - pad * 2;
    const th = @max(4, @round(v.sp(8)));
    const ty = @round(y + h * 0.65 - th / 2);
    const end = tx + tw * fill;
    const px = @max(1, @round(v.sp(1.2)));

    theme.round(.{ .x = x, .y = y, .width = w, .height = h }, v.sp(12), theme.fade(kit.navy, 0.66));

    if (active or full) {
        const strength: f32 = if (s.tier == .shock or full) 0.5 + 0.28 * pulse else 0.46;

        halo(tx - th, ty - th * 1.5, @max(th * 3, end - tx + th * 2), th * 4, hue(tone, strength));
    }

    bar(tx, ty, tw, th, theme.fade(kit.dusk, 0.72));
    bar(tx, ty + th, tw, px, rgb(255, 255, 255, 0.1));

    const body = if (lit) rgb(46, 176, 245, 1) else if (active or full) hue(tone, 1) else rgb(214, 166, 74, 1);

    if (fill > 0.002) {
        rl.DrawRectangleGradientH(@intFromFloat(tx), @intFromFloat(ty), @intFromFloat(@round(end - tx)), @intFromFloat(th), theme.mix(body, kit.navy, 0.42), body);
        bar(tx, ty, end - tx, px, theme.fade(pale(if (lit) .blue else tone, 1), 0.6));
    }

    if (fill > 0.03 and (active or full or s.idle < 0.2)) {
        const speed: f32 = switch (s.tier) {
            .off => 0.55,
            .yellow => 0.9,
            .blue => 1.25,
            .orange => 1.6,
            .shock => 2.1,
        };

        for (0..2) |k| {
            const at = tx + @mod(clock * speed + @as(f32, @floatFromInt(k)) * 0.5, 1) * (end - tx);

            sweep(tx, end, at, v.sp(58), ty, th, theme.fade(pale(tone, 1), if (active) 0.75 else 0.4));
        }
    }

    var tick: usize = 1;

    while (tick < 20) : (tick += 1) {
        const at = @round(tx + tw * @as(f32, @floatFromInt(tick)) / 20);

        bar(at, ty, px, th, theme.fade(kit.navy, 0.78));
    }

    for (0..5) |k| {
        const at = @round(tx + (tw - px) * @as(f32, @floatFromInt(k)) / 4);

        bar(at, ty + th + v.sp(3), px, v.sp(3), theme.fade(kit.muted, 0.55));
    }

    if (s.tier == .yellow and s.zone_hi > 0) {
        const a = @round(tx + tw * @max(0, s.zone_lo));
        const b = @round(tx + tw * s.zone_hi);
        const blue = rgb(90, 214, 255, if (lit) 0.75 + 0.25 * pulse else 0.95);

        bar(a, ty, b - a, th, rgb(60, 190, 255, if (lit) 0.18 else 0.34));

        for ([_]f32{ a, b }) |at| bar(at - px / 2, ty - v.sp(5), px * 1.5, th + v.sp(10), blue);

        bar(a, ty - v.sp(5), b - a, px, blue);

        if (lit) halo(a - th, ty - th, b - a + th * 2, th * 3, rgb(70, 200, 255, 0.35 + 0.3 * pulse));
    }

    if (active and fill > 0.01) bar(end - px, ty - v.sp(3), px * 2, th + v.sp(6), rgb(255, 255, 255, 0.95));

    bar(tx + tw, ty - v.sp(4), px * 1.5, th + v.sp(8), if (full or s.tier == .shock) pale(.shock, 1) else theme.fade(kit.muted, 0.8));

    if (full or s.tier == .shock) {
        flicker(tx, @max(end, tx + v.sp(30)), ty + th / 2, th * 0.85, px, pale(.shock, 0.8));
    } else if (active and s.tier != .yellow) {
        flicker(@max(tx, end - v.sp(70)), end, ty + th / 2, th * 0.6, px, pale(tone, 0.7));
    }

    if (fill_age < 0.4) bar(tx, ty, end - tx, th, rgb(170, 232, 255, 0.8 * (1 - fill_age / 0.4)));
    if (tap_age < 0.16) bar(x + v.sp(12), y + h - px * 2, w - v.sp(24), px * 2, theme.fade(pale(tone, 1), 1 - tap_age / 0.16));
    if (denied_age < 0.35) {
        const red = theme.fade(kit.red, 1 - denied_age / 0.35);

        bar(tx, ty - px * 2, tw, px, red);
        bar(tx, ty + th + px, tw, px, red);
        bar(tx - px * 2, ty - px * 2, px, th + px * 4, red);
        bar(tx + tw + px, ty - px * 2, px, th + px * 4, red);
    }

    var buf: [16]u8 = undefined;
    const text: [:0]const u8 = switch (s.tier) {
        .off => if (full) "DOUBLE TAP" else std.fmt.bufPrintSentinel(&buf, "{d}%", .{@as(u32, @intFromFloat(fill * 100))}, 0) catch "",
        .yellow => if (lit) "TAP NOW" else "BOOST",
        .blue => "PERFECT",
        .orange => "SUPER",
        .shock => "SHOCKWAVE",
    };
    const label: [:0]const u8 = if (full) "SHOCKWAVE" else "NITRO";
    const ink = if (lit) rgb(150, 232, 255, 0.7 + 0.3 * pulse) else if (full) pale(.shock, 0.72 + 0.28 * pulse) else if (active) pale(s.tier, 1) else kit.cream;
    const mid = y + h * 0.31;
    const beat: f32 = if (active and s.since < 0.2) 1 + (1 - s.since / 0.2) * 0.22 else 1;

    theme.write(theme.body, label, tx, mid, v.fs(17), theme.fade(kit.muted, 0.95));
    theme.writeRight(theme.heavy, text, tx + tw, mid, v.fs(20) * beat, ink);
}

fn calls(v: theme.View) void {
    var row: f32 = 0;
    var buf: [48]u8 = undefined;

    for (notes) |n| {
        if (n.age >= note_life) continue;

        const text: [:0]const u8 = switch (n.kind) {
            .knockdown => if (n.value > 1) (std.fmt.bufPrintSentinel(&buf, "KNOCKDOWN  x{d}", .{@as(u32, @intFromFloat(n.value))}, 0) catch "KNOCKDOWN") else "KNOCKDOWN",
            .wrecked => "WRECKED",
            .near => "NEAR MISS",
            .air => std.fmt.bufPrintSentinel(&buf, "AIR TIME  {d:.1} s", .{n.value}, 0) catch "AIR TIME",
            .roll => if (n.value > 1) (std.fmt.bufPrintSentinel(&buf, "BARREL ROLL  x{d}", .{@as(u32, @intFromFloat(n.value))}, 0) catch "BARREL ROLL") else "BARREL ROLL",
            .spin => "360 SPIN",
        };
        const accent = switch (n.kind) {
            .knockdown => hue(.shock, 1),
            .wrecked => kit.red,
            .near => kit.yellow,
            .air => hue(.blue, 1),
            .roll => hue(.orange, 1),
            .spin => kit.yellow,
        };
        const in = std.math.clamp(n.age / 0.14, 0, 1);
        const out = std.math.clamp((note_life - n.age) / 0.3, 0, 1);
        const size = v.fs(22);
        const wide = theme.measure(theme.heavy, text, size) + v.sp(36);
        const height = v.sp(38);
        const x = v.right - wide + (1 - in * (2 - in)) * v.sp(90);
        const y = @round(v.h * 0.3 + row * (height + v.sp(8)));

        theme.round(.{ .x = x, .y = y, .width = wide, .height = height }, v.sp(10), theme.fade(kit.navy, 0.66 * out * in));
        bar(x + wide - v.sp(7), y + v.sp(8), v.sp(3), height - v.sp(16), theme.fade(accent, out * in));
        theme.writeRight(theme.heavy, text, x + wide - v.sp(18), y + height / 2, size, theme.fade(kit.cream, out * in));

        if (n.age < 0.25) halo(x - v.sp(6), y - v.sp(6), wide + v.sp(12), height + v.sp(12), theme.fade(accent, 0.55 * (1 - n.age / 0.25)));

        row += 1;
    }

    if (knock_age < 1.1) {
        const grow = 1 + 0.7 * @exp(-knock_age * 14);
        const a = std.math.clamp((1.1 - knock_age) / 0.3, 0, 1);
        const y = v.h * 0.27;
        const half = v.sp(230) * std.math.clamp(knock_age / 0.12, 0, 1);

        halo(v.cx() - half, y - v.sp(6), half * 2, v.sp(12), hue(.shock, a));
        bar(v.cx() - half * 0.7, y, half * 1.4, v.sp(2), theme.fade(pale(.shock, 1), a));
        halo(v.cx() - half, y + v.sp(44), half * 2, v.sp(12), hue(.shock, a));
        bar(v.cx() - half * 0.7, y + v.sp(50), half * 1.4, v.sp(2), theme.fade(pale(.shock, 1), a));
        theme.center(theme.heavy, "KNOCKDOWN", v.cx() + v.sp(3), y + v.sp(26), v.fs(46) * grow, theme.fade(hue(.shock, 1), a));
        theme.center(theme.heavy, "KNOCKDOWN", v.cx(), y + v.sp(23), v.fs(46) * grow, theme.fade(kit.cream, a));
    }
}

pub fn under(g: Game) void {
    const v = theme.view();

    if (g.race.phase == .results or nitro.skip & 64 != 0) return;

    streaks(g, v);
    calls(v);
}
