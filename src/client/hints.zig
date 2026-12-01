const std = @import("std");
const rl = @import("raylib");
const shared = @import("shared");
const theme = @import("theme.zig");
const kit = @import("kit.zig");
const settings = @import("settings.zig");
const game_mod = @import("game.zig");
const driving = @import("driving.zig");
const air = @import("air.zig");
const bench = @import("bench.zig");
const touch = @import("touch.zig");
const art = @import("touchart.zig");

const Game = game_mod.Game;

pub const Set = enum(u3) { combat, car, bike };

const delay: f32 = 0.8;
const life: f32 = 18;

const Row = struct { key: [:0]const u8, action: [:0]const u8 };

const Press = union(enum) { stick, drag, word: [:0]const u8, button: struct { which: touch.Button, icon: art.Icon } };

const Tap = struct { press: Press, action: [:0]const u8 };

const Page = struct { keys: []const Row, pad: []const Row, taps: []const Tap };

fn tap(which: touch.Button, icon: art.Icon, action: [:0]const u8) Tap {
    return .{ .press = .{ .button = .{ .which = which, .icon = icon } }, .action = action };
}

const pages = std.EnumArray(Set, Page).init(.{
    .combat = .{
        .keys = &.{ .{ .key = "WASD", .action = "Move" }, .{ .key = "RMB", .action = "Aim" }, .{ .key = "LMB", .action = "Shoot" }, .{ .key = "R", .action = "Reload" } },
        .pad = &.{ .{ .key = "LS", .action = "Move" }, .{ .key = "LT", .action = "Aim" }, .{ .key = "RT", .action = "Shoot" }, .{ .key = "X", .action = "Reload" } },
        .taps = &.{ .{ .press = .stick, .action = "Move" }, .{ .press = .drag, .action = "Look" }, tap(.aim, .aim, "Aim"), tap(.fire, .fire, "Shoot"), tap(.reload, .reload, "Reload") },
    },
    .car = .{
        .keys = &.{ .{ .key = "WASD", .action = "Drive" }, .{ .key = "SHIFT", .action = "Nitro" }, .{ .key = "X", .action = "Spin" }, .{ .key = "LMB", .action = "Shoot" } },
        .pad = &.{ .{ .key = "RT", .action = "Gas" }, .{ .key = "LS", .action = "Steer" }, .{ .key = "B", .action = "Nitro" }, .{ .key = "X", .action = "Spin" }, .{ .key = "RB", .action = "Shoot" } },
        .taps = &.{ .{ .press = .stick, .action = "Steer" }, tap(.gas, .gas, "Gas"), tap(.boost, .boost, "Nitro"), .{ .press = .{ .word = "360" }, .action = "Spin" }, tap(.fire, .fire, "Shoot") },
    },
    .bike = .{
        .keys = &.{ .{ .key = "WASD", .action = "Drive" }, .{ .key = "SHIFT", .action = "Nitro" }, .{ .key = "LMB RMB", .action = "Attack" }, .{ .key = "E", .action = "Kick" }, .{ .key = "Q", .action = "Grab" } },
        .pad = &.{ .{ .key = "RT", .action = "Gas" }, .{ .key = "L3", .action = "Nitro" }, .{ .key = "X Y", .action = "Attack" }, .{ .key = "B", .action = "Kick" }, .{ .key = "RB", .action = "Grab" } },
        .taps = &.{ .{ .press = .stick, .action = "Steer" }, tap(.gas, .gas, "Gas"), tap(.boost, .boost, "Nitro"), tap(.fire, .hit_left, "Hit left"), tap(.right, .hit_right, "Hit right"), tap(.kick, .kick, "Kick") },
    },
});

var current: ?Set = null;
var age: f32 = 0;
var rect: ?rl.Rectangle = null;
var live = false;
var held: [10]i32 = @splat(-1);

fn seen(set: Set) bool {
    return settings.hints_seen & (@as(u8, 1) << @backingInt(set)) != 0;
}

fn wanted(g: *const Game) ?Set {
    if (bench.active or g.match_phase == .results) return null;

    if (g.racing) {
        if (g.race.phase != .running or g.race.go_timer > 0) return null;

        return if (g.vehicles[shared.race.player_slot].twoWheeled()) .bike else .car;
    }

    if (g.dead > 0 or driving.driving() or air.flying()) return null;

    return .combat;
}

fn tapped() bool {
    var now: [10]i32 = @splat(-1);
    var hit = false;
    const count: usize = @intCast(std.math.clamp(rl.GetTouchPointCount(), 0, 10));

    for (0..count) |i| {
        now[i] = rl.GetTouchPointId(@intCast(i));

        if (std.mem.indexOfScalar(i32, &held, now[i]) != null) continue;

        if (rect) |r| hit = hit or rl.CheckCollisionPointRec(rl.GetTouchPosition(@intCast(i)), r);
    }

    held = now;

    if (count == 0 and rl.IsMouseButtonPressed(rl.MOUSE_BUTTON_LEFT)) {
        if (rect) |r| hit = rl.CheckCollisionPointRec(rl.GetMousePosition(), r);
    }

    return hit;
}

pub fn update(g: *const Game, playing: bool, pad: ?c_int, dt: f32) bool {
    const next = wanted(g);

    if (next != current) {
        current = next;
        age = 0;
    }

    live = false;

    const set = current orelse return false;

    if (!playing or seen(set)) {
        rect = null;

        return false;
    }

    age += @min(dt, 0.1);

    if (age < delay) return false;

    live = true;

    var close = rl.IsKeyPressed(rl.KEY_ENTER) or rl.IsKeyPressed(rl.KEY_KP_ENTER);
    var by_pad = false;

    if (pad) |id| by_pad = rl.IsGamepadButtonReleased(id, rl.GAMEPAD_BUTTON_MIDDLE_LEFT);

    if (touch.shown) close = close or tapped();

    if (close or by_pad or age > delay + life) {
        settings.hints_seen |= @as(u8, 1) << @backingInt(set);
        settings.save();
        rect = null;
        live = false;
    }

    return by_pad;
}

fn keyWidth(v: theme.View, key: [:0]const u8) f32 {
    return @max(v.sp(36), @round(theme.measure(theme.heavy, key, v.fs(17))) + v.sp(20));
}

fn available(l: touch.Layout, press: Press) bool {
    return switch (press) {
        .button => |b| l.buttons[@backingInt(b.which)] != null,
        .word => l.buttons[@backingInt(touch.Button.spin)] != null,
        .stick, .drag => true,
    };
}

fn chipWidth(v: theme.View, press: Press) f32 {
    return switch (press) {
        .stick, .button => v.sp(44),
        .drag => keyWidth(v, "SWIPE"),
        .word => |w| keyWidth(v, w),
    };
}

fn chip(v: theme.View, press: Press, r: rl.Rectangle, k: f32, a: f32) void {
    const cx = r.x + r.width / 2;
    const cy = r.y + r.height / 2;
    const ink = theme.fade(kit.cream, a);

    kit.fill(r, kit.raised, a);

    switch (press) {
        .stick => {
            rl.DrawRing(.{ .x = cx, .y = cy }, r.height * 0.28, r.height * 0.28 + @max(1.5, v.sp(2) * k), 0, 360, 32, ink);
            rl.DrawCircleV(.{ .x = cx, .y = cy }, r.height * 0.11, ink);
        },
        .button => |b| art.icon(b.icon, cx, cy, @round(r.height * 0.74), 1, ink),
        .drag => theme.center(theme.heavy, "SWIPE", cx, cy, v.fs(17) * k, ink),
        .word => |w| theme.center(theme.heavy, w, cx, cy, v.fs(17) * k, ink),
    }
}

pub fn draw(g: *const Game, pad: bool) void {
    const set = current orelse return;

    if (!live) return;

    const v = theme.screenView();
    const l = touch.layout(v.w, v.h);
    const page = pages.get(set);
    const touching = touch.shown;
    const done: [:0]const u8 = if (touching) "OK" else if (pad) "BACK" else "ENTER";
    const text = v.fs(20);
    const inside = v.sp(8);
    const between = v.sp(24);
    const label: [:0]const u8 = if (touching) "Tap to close" else "Got it";
    var natural = inside * 2 + keyWidth(v, done) + v.sp(8) + theme.measure(theme.body, label, text);

    if (touching) {
        for (page.taps) |t| {
            if (available(l, t.press)) natural += chipWidth(v, t.press) + v.sp(8) + theme.measure(theme.body, t.action, text) + between;
        }
    } else {
        for (if (pad) page.pad else page.keys) |row| natural += keyWidth(v, row.key) + v.sp(8) + theme.measure(theme.body, row.action, text) + between;
    }

    const room = v.width() - (if (settings.minimap) v.sp(176 + 24) * 2 else 0);
    const k = @min(1, room / natural);
    const high = @round(v.sp(if (touching) 44 else 32) * k) + inside * 2;
    const wide = @round(natural * k);
    const top = @round(v.h * (if (g.racing) @as(f32, 0.16) else 0.12));
    const r: rl.Rectangle = .{ .x = @round(v.cx() - wide / 2), .y = top, .width = wide, .height = high };
    const mid = r.y + high / 2;
    const key_h = high - inside * 2;
    const a = shared.math.clamp01(@min(age - delay, delay + life - age) * 4);
    var x = r.x + inside * k;

    rect = r;

    if (touching) art.prepare(l.unit);

    kit.fill(r, kit.navy, 0.9 * a);

    if (touching) {
        for (page.taps) |t| {
            if (!available(l, t.press)) continue;

            const cw = @round(chipWidth(v, t.press) * k);

            chip(v, t.press, .{ .x = x, .y = r.y + inside, .width = cw, .height = key_h }, k, a);
            x += cw + v.sp(8) * k;
            theme.write(theme.body, t.action, x, mid, text * k, theme.fade(kit.cream, a));
            x += (theme.measure(theme.body, t.action, text) + between) * k;
        }
    } else {
        for (if (pad) page.pad else page.keys) |row| {
            const kw = @round(keyWidth(v, row.key) * k);

            kit.fill(.{ .x = x, .y = r.y + inside, .width = kw, .height = key_h }, kit.raised, a);
            theme.center(theme.heavy, row.key, x + kw / 2, mid, v.fs(17) * k, theme.fade(kit.cream, a));
            x += kw + v.sp(8) * k;
            theme.write(theme.body, row.action, x, mid, text * k, theme.fade(kit.cream, a));
            x += (theme.measure(theme.body, row.action, text) + between) * k;
        }
    }

    const dw = @round(keyWidth(v, done) * k);

    kit.fill(.{ .x = x, .y = r.y + inside, .width = dw, .height = key_h }, kit.red, a);
    theme.center(theme.heavy, done, x + dw / 2, mid, v.fs(17) * k, theme.fade(kit.cream, a));
    theme.write(theme.body, label, x + dw + v.sp(8) * k, mid, text * k, theme.fade(kit.muted, a));
}
