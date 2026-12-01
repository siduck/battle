const std = @import("std");
const rl = @import("raylib");
const shared = @import("shared");
const game_mod = @import("game.zig");
const theme = @import("theme.zig");
const render = @import("render.zig");
const brawl = @import("brawl.zig");
const touch = @import("touch.zig");
const nitroview = @import("nitroview.zig");
const icons_mod = @import("icons.zig");

const Game = game_mod.Game;
const Vec3 = shared.math.Vec3;
const rules = shared.brawl;
const race = shared.race;

fn health(v: theme.View, x: f32, y: f32, w: f32, h: f32, k: f32, color: rl.Color) void {
    theme.round(.{ .x = x, .y = y, .width = w, .height = h }, h / 2, theme.fade(theme.night, 0.7));

    if (k > 0.01) theme.round(.{ .x = x + v.sp(2), .y = y + v.sp(2), .width = @max(h - v.sp(4), (w - v.sp(4)) * k), .height = h - v.sp(4) }, (h - v.sp(4)) / 2, color);
}

fn tone(k: f32) rl.Color {
    return if (k > 0.5) theme.teal else if (k > 0.25) theme.sun else theme.coral;
}

pub fn drawHud(g: Game, icons: *const icons_mod.Icons, x: f32, y: f32, w: f32) void {
    if (!g.racing or g.race.phase == .results) return;

    const v = theme.view();
    const car = g.vehicles[race.player_slot];

    const box = weapon(v, car.twoWheeled(), x, y, w);

    wheels(v, car, x + box[0] + v.sp(8), y, box[1]);
    rack(v, icons, car.twoWheeled());

    if (!g.race.crashed(race.player_slot)) {
        marker(g, v);
        choke(g, v);
    }

    if (!car.twoWheeled() and brawl.lean_view > 0.5) reticle(v);

    if (!g.race.crashed(race.player_slot)) target(g, v);

    pops(g, v);
    banner(v);
    countdown(g, v);
}

pub var cells: [rules.category_count]rl.Rectangle = undefined;
pub var cell_count: usize = 0;

const Pen = struct {
    cx: f32,
    cy: f32,
    u: f32,
    color: rl.Color,

    fn line(p: Pen, ax: f32, ay: f32, bx: f32, by: f32, w: f32) void {
        rl.DrawLineEx(.{ .x = p.cx + ax * p.u, .y = p.cy + ay * p.u }, .{ .x = p.cx + bx * p.u, .y = p.cy + by * p.u }, w * p.u, p.color);
    }

    fn box(p: Pen, x: f32, y: f32, w: f32, h: f32) void {
        rl.DrawRectangleRec(.{ .x = p.cx + x * p.u, .y = p.cy + y * p.u, .width = w * p.u, .height = h * p.u }, p.color);
    }

    fn dot(p: Pen, x: f32, y: f32, r: f32) void {
        rl.DrawCircleV(.{ .x = p.cx + x * p.u, .y = p.cy + y * p.u }, r * p.u, p.color);
    }
};

fn picture(icons: *const icons_mod.Icons, tool: rules.Tool, r: rl.Rectangle, alpha: f32) void {
    const tex = icons.tex[tool.weapon()].texture;
    const wide = @min(r.width, r.height * 2);
    const dst: rl.Rectangle = .{ .x = r.x + (r.width - wide) / 2, .y = r.y + (r.height - wide / 2) / 2, .width = wide, .height = wide / 2 };
    const src: rl.Rectangle = .{ .x = 0, .y = 0, .width = @floatFromInt(tex.width), .height = -@as(f32, @floatFromInt(tex.height)) };

    rl.DrawTexturePro(tex, src, dst, .{ .x = 0, .y = 0 }, 0, theme.fade(.{ .r = 255, .g = 255, .b = 255, .a = 255 }, alpha));
}

fn ammo(buf: []u8, g: rules.Fighter, bike: bool) [:0]const u8 {
    if (!bike and g.tool == rules.pistol) return std.fmt.bufPrintSentinel(buf, "{d}", .{g.rounds()}, 0) catch "";

    return std.fmt.bufPrintSentinel(buf, "{d} / {d}", .{ g.rounds(), g.reserve() }, 0) catch "";
}

fn icon(tool: rules.Tool, r: rl.Rectangle, color: rl.Color) void {
    const p: Pen = .{ .cx = r.x + r.width / 2, .cy = r.y + r.height / 2, .u = @min(r.width, r.height) * 0.4, .color = color };

    switch (tool) {
        .bat => {
            p.line(-0.8, 0.8, -0.2, 0.2, 0.14);
            p.line(-0.25, 0.25, 0.72, -0.72, 0.34);
            p.dot(0.72, -0.72, 0.17);
            p.dot(-0.8, 0.8, 0.12);
        },
        .hammer => {
            p.line(-0.8, 0.8, 0.28, -0.28, 0.17);
            p.line(0.02, -0.82, 0.82, -0.02, 0.44);
        },
        .sword => {
            p.line(-0.42, 0.42, 0.78, -0.78, 0.2);
            p.line(-0.62, 0.12, -0.12, 0.62, 0.14);
            p.line(-0.78, 0.78, -0.4, 0.4, 0.15);
        },
        .axe => {
            p.line(-0.8, 0.8, 0.55, -0.55, 0.16);
            p.line(0.2, -0.78, 0.72, -0.62, 0.34);
            p.line(0.62, -0.74, 0.82, -0.24, 0.3);
        },
        .chain => {
            for (0..5) |k| {
                const at = -0.68 + @as(f32, @floatFromInt(k)) * 0.34;

                rl.DrawRing(.{ .x = p.cx + at * p.u, .y = p.cy - at * p.u }, 0.12 * p.u, 0.24 * p.u, 0, 360, 12, color);
            }
        },
        .fists => {
            for (0..4) |k| p.dot(-0.48 + @as(f32, @floatFromInt(k)) * 0.32, -0.28, 0.18);

            p.box(-0.66, -0.24, 1.32, 0.56);
            p.box(-0.36, 0.3, 0.74, 0.36);
        },
        else => {},
    }
}

fn weapon(v: theme.View, bike: bool, x: f32, y: f32, narrow: f32) [2]f32 {
    const me = brawl.fighter(race.player_slot);
    const pad = v.sp(16);
    const head = v.up(v.fs(32));
    const bar_h = v.sp(12);
    const gap = v.sp(8);
    const rows: f32 = if (bike) 2 else 1;
    const height = v.sp(8) + head + gap + rows * bar_h + (rows - 1) * v.sp(7) + v.sp(14);
    const mid = y + v.sp(8) + head / 2;
    var bar_y = y + v.sp(8) + head + gap;
    var buf: [24]u8 = undefined;
    const name = rules.spec(me.tool).name;
    var low_buf: [48]u8 = undefined;
    const low = me.tool.gun() and me.reload <= 0 and me.rounds() <= @max(1, rules.gunSpec(me.tool).mag / 4);
    const cue: [:0]const u8 = if (me.reserve() > 0 and !touch.shown and !theme.pad_live) "T RELOAD" else if (me.rounds() == 0) "EMPTY" else "LOW";
    const count: [:0]const u8 = if (!me.tool.gun()) "" else if (me.reload > 0) "RELOADING" else if (low) std.fmt.bufPrintSentinel(&low_buf, "{s}   {s}", .{ cue, ammo(&buf, me, bike) }, 0) catch "" else ammo(&buf, me, bike);
    const w = @max(narrow, theme.measure(theme.heavy, name, v.fs(24)) + theme.measure(theme.heavy, count, v.fs(24)) + pad * 2 + v.sp(20));

    theme.round(.{ .x = x, .y = y, .width = w, .height = height }, v.sp(12), theme.fade(theme.night, if (brawl.taken > 0) 0.74 + brawl.taken else 0.74));
    theme.write(theme.heavy, name, x + pad, mid, v.fs(24), theme.cream);

    if (me.tool.gun()) {
        if (me.reload > 0) {
            const total = rules.gunSpec(me.tool).reload;

            theme.writeRight(theme.heavy, count, x + w - pad, mid, v.fs(22), theme.sun);
            theme.round(.{ .x = x + pad, .y = y + height - v.sp(7), .width = (w - pad * 2) * shared.math.clamp01(1 - me.reload / total), .height = v.sp(4) }, v.sp(2), theme.sun);
        } else {
            theme.writeRight(theme.heavy, count, x + w - pad, mid, v.fs(24), if (me.rounds() == 0) theme.coral else theme.sun);
        }
    }

    const label = v.up(theme.measure(theme.body, "RIDER", v.fs(16))) + v.sp(10);

    if (bike) {
        const k = me.health / rules.max_health;

        theme.write(theme.body, "RIDER", x + pad, bar_y + bar_h / 2, v.fs(16), theme.mist);
        health(v, x + pad + label, bar_y, w - pad * 2 - label, bar_h, k, if (brawl.taken > 0) theme.cream else tone(k));
        bar_y += bar_h + v.sp(7);
    }

    theme.write(theme.body, if (bike) "BIKE" else "CAR", x + pad, bar_y + bar_h / 2, v.fs(16), theme.mist);
    health(v, x + pad + label, bar_y, w - pad * 2 - label, bar_h, me.hull, if (brawl.taken > 0) theme.cream else tone(me.hull));

    return .{ w, height };
}

fn wheels(v: theme.View, car: shared.vehicle.Vehicle, x: f32, y: f32, h: f32) void {
    var worst: f32 = 0;

    for (0..car.wheelCount()) |w| worst = @max(worst, car.flat[w]);

    if (worst <= 0) return;

    const bike = car.twoWheeled();
    const width = if (bike) h * 0.7 else h;

    theme.round(.{ .x = x, .y = y, .width = width, .height = h }, v.sp(12), theme.fade(theme.night, 0.74));

    if (!bike) theme.round(.{ .x = x + width * 0.37, .y = y + h * 0.2, .width = width * 0.26, .height = h * 0.6 }, v.sp(6), theme.fade(theme.mist, 0.22));

    for (0..car.wheelCount()) |w| {
        const left = car.flat[w];
        const cx = x + width * (if (bike) @as(f32, 0.5) else if (w % 2 == 0) @as(f32, 0.22) else 0.78);
        const cy = y + h * (if (bike) (if (w == 0) @as(f32, 0.27) else 0.73) else if (w < 2) @as(f32, 0.29) else 0.71);
        const r = h * 0.15;

        if (left <= 0) {
            rl.DrawRing(.{ .x = cx, .y = cy }, r * 0.55, r, 0, 360, 20, theme.fade(theme.mist, 0.45));

            continue;
        }

        rl.DrawRing(.{ .x = cx, .y = cy }, r * 0.55, r * 1.12, 0, 360, 24, theme.fade(theme.coral, 0.35));
        rl.DrawRing(.{ .x = cx, .y = cy }, r * 0.55, r * 1.12, -90, -90 + 360 * (1 - left / shared.vehicle.flat_time), 24, theme.coral);
    }
}

fn rack(v: theme.View, icons: *const icons_mod.Icons, bike: bool) void {
    cell_count = 0;
    cells = @splat(.{ .x = 0, .y = 0, .width = 0, .height = 0 });

    const me = brawl.fighter(race.player_slot);
    var buf: [48]u8 = undefined;
    var count: [24]u8 = undefined;
    const touching = touch.shown;
    const strip = touch.rack(v.w, v.h);
    const size = if (touching) strip.height else v.sp(68);
    const gap = if (touching) (strip.width - size * 4) / 3 else v.sp(6);
    const right = v.w - v.sp(28);
    const bottom = if (touching) strip.y + size else v.h - v.sp(96);
    const order = [_]rules.Category{ .blunt, .blade, .guns, .fists };

    for (order, 0..) |c, i| {
        if (!bike and c != .guns) continue;

        const fi: f32 = @floatFromInt(i);
        const r: rl.Rectangle = if (!bike)
            if (touching) .{ .x = strip.x + strip.width - size * 2.2, .y = strip.y, .width = size * 2.2, .height = size } else .{ .x = right - size * 2, .y = bottom - size, .width = size * 2, .height = size }
        else if (touching)
            .{ .x = strip.x + (size + gap) * fi, .y = strip.y, .width = size, .height = size }
        else switch (c) {
            .blunt => .{ .x = right - size * 2 - gap, .y = bottom - size * 2 - gap, .width = size, .height = size },
            .blade => .{ .x = right - size * 3 - gap * 2, .y = bottom - size * 1.5 - gap * 0.5, .width = size, .height = size },
            .guns => .{ .x = right - size, .y = bottom - size * 1.5 - gap * 0.5, .width = size, .height = size },
            .fists => .{ .x = right - size * 2 - gap, .y = bottom - size, .width = size, .height = size },
        };
        const on = rules.categoryOf(me.tool) == c;
        const tool = me.slot(c);
        const empty = if (tool) |t| t.gun() and !me.loaded(t) else true;

        theme.round(r, v.sp(10), theme.fade(theme.night, if (on) 0.92 else 0.58));

        if (on) rl.DrawRectangleRoundedLinesEx(r, 0.24, 6, v.sp(3), theme.sun);

        if (tool) |t| {
            if (t.gun()) picture(icons, t, .{ .x = r.x + v.sp(3), .y = r.y + v.sp(4), .width = r.width - v.sp(6), .height = r.height - v.sp(8) }, if (empty) 0.4 else 1) else icon(t, r, theme.fade(if (on) theme.cream else theme.mist, if (empty) 0.35 else if (on) 1 else 0.74));
        }

        const key = std.fmt.bufPrintSentinel(&buf, "{d}", .{@intFromEnum(c) + 1}, 0) catch "";

        if (!v.touch or !touching) theme.writeRight(theme.body, key, r.x + r.width - v.sp(6), r.y + r.height - v.sp(11), v.fs(15), theme.fade(theme.mist, if (on) 0.95 else 0.6));

        const owned: u32 = if (c == .guns) me.guns() else blk: {
            var n: u32 = 0;

            for (rules.members(c)) |t| n += @intFromBool(me.has(t));

            break :blk n;
        };

        if (c == .guns and owned > 1) {
            const at = std.fmt.bufPrintSentinel(&buf, "{d}/{d}", .{ gunPlace(me, tool.?), owned }, 0) catch "";

            theme.write(theme.body, at, r.x + v.sp(6), r.y + v.sp(11), v.fs(14), theme.fade(theme.mist, 0.9));
        } else if (owned > 1) {
            for (0..owned) |n| rl.DrawCircleV(.{ .x = r.x + v.sp(9) + v.sp(9) * @as(f32, @floatFromInt(n)), .y = r.y + v.sp(9) }, v.sp(2.5), theme.fade(theme.mist, 0.8));
        }

        cells[@intFromEnum(c)] = r;
        cell_count = rules.category_count;
    }

    if (!me.tool.gun()) return;

    const line = if (me.reload > 0)
        std.fmt.bufPrintSentinel(&buf, "{s}  RELOADING", .{rules.spec(me.tool).name}, 0) catch return
    else
        std.fmt.bufPrintSentinel(&buf, "{s}  {s}", .{ rules.spec(me.tool).name, ammo(&count, me, bike) }, 0) catch return;
    const at_x = if (touching or !bike) (if (touching) strip.x + strip.width else right) else right;
    const at_y = if (touching) strip.y - v.sp(18) else if (bike) bottom - size * 2 - gap - v.sp(22) else bottom - size - v.sp(22);

    theme.writeRight(theme.heavy, line, at_x, at_y, v.fs(26), if (me.rounds() == 0) theme.coral else theme.cream);
}

fn gunPlace(me: rules.Fighter, tool: rules.Tool) u32 {
    var n: u32 = 0;

    for (rules.gun_list) |t| {
        n += @intFromBool(me.has(t));

        if (t == tool) break;
    }

    return n;
}

fn countdown(g: Game, v: theme.View) void {
    const slot = race.player_slot;

    if (g.race.phase != .running or !g.vehicles[slot].rush.wrecked()) return;

    const left = g.race.racers[slot].out;

    if (left <= 0) return;

    var buf: [24]u8 = undefined;
    const text = std.fmt.bufPrintSentinel(&buf, "BACK IN {d}", .{@as(u32, @intFromFloat(@ceil(left)))}, 0) catch return;

    theme.center(theme.heavy, text, v.cx(), v.h * 0.66, v.fs(44), theme.cream);
}

fn marker(g: Game, v: theme.View) void {
    const me = brawl.fighter(race.player_slot);

    if (me.lock == rules.none or me.lock >= rules.slots or me.out or g.race.crashed(me.lock)) return;

    const view = g.view();
    const other = g.vehicles[me.lock];
    const aimed = if (me.wheel != rules.no_wheel) other.wheelAt(me.wheel).sub(other.pos) else rules.riderAt(other).sub(other.pos).add(.{ .y = -0.1 });
    const at = other.prev.lerp(other.pos, g.accumulator / shared.movement.dt).add(aimed);
    const away = at.sub(view.eye);

    if (away.dot(view.forward) < 0.5) return;

    const p = rl.GetWorldToScreen(.{ .x = at.x, .y = at.y, .z = at.z }, render.camera(g, view));
    const settle = shared.math.clamp01(me.lock_time / (rules.lock_settle * 2));
    const bike = g.vehicles[race.player_slot].twoWheeled();
    const r = v.sp(30) * std.math.clamp(9 / away.length(), 0.55, 1.3) * (1.7 - 0.7 * settle) * (if (me.wheel != rules.no_wheel) @as(f32, 0.65) else 1);
    const color = theme.fade(theme.coral, if (bike) 0.95 else 0.75);
    const line = @max(2, v.sp(3));

    rl.DrawRing(.{ .x = p.x, .y = p.y }, r - line, r, 0, 360, 32, color);
    rl.DrawCircleV(.{ .x = p.x, .y = p.y }, line * 0.8, color);

    for ([_][2]f32{ .{ 1, 0 }, .{ -1, 0 }, .{ 0, 1 }, .{ 0, -1 } }) |d| {
        rl.DrawLineEx(.{ .x = p.x + d[0] * r * 0.65, .y = p.y + d[1] * r * 0.65 }, .{ .x = p.x + d[0] * r * 1.4, .y = p.y + d[1] * r * 1.4 }, line, color);
    }
}

fn choke(g: Game, v: theme.View) void {
    const slot = race.player_slot;
    const me = brawl.fighter(slot);
    const held = me.held_by != rules.none;

    if (!held and !brawl.field.holding(slot)) return;

    const holder: usize = if (held) me.held_by else slot;
    const victim: usize = if (held) slot else me.target;
    const press = shared.math.clamp01(brawl.fighter(holder).timer / rules.grab_time);
    const view = g.view();
    const other = g.vehicles[victim];
    const at = other.prev.lerp(other.pos, g.accumulator / shared.movement.dt).add(rules.riderAt(other).sub(other.pos)).add(.{ .y = 0.75 });

    if (at.sub(view.eye).dot(view.forward) < 0.4) return;

    const p = rl.GetWorldToScreen(.{ .x = at.x, .y = at.y, .z = at.z }, render.camera(g, view));
    const w = v.sp(190);
    const h = v.sp(16);
    const x = std.math.clamp(p.x - w / 2, v.sp(16), v.w - w - v.sp(16));
    const y = std.math.clamp(p.y - h, v.sp(90), v.h - v.sp(160));
    const pulse = 0.8 + 0.2 * @sin(g.time * (8 + press * 14));

    theme.center(theme.heavy, if (held) "CHOKED" else "CHOKE", x + w / 2, y - v.sp(16), v.fs(24), theme.fade(theme.coral, pulse));
    health(v, x, y, w, h, press, theme.coral);

    if (!held) return;

    const tap: [:0]const u8 = if (touch.shown) "TAP ATTACK TO BREAK FREE" else "MASH ATTACK OR F TO BREAK FREE";

    theme.center(theme.heavy, tap, v.cx(), v.h * 0.68, v.fs(30), theme.fade(theme.cream, pulse));
    health(v, v.cx() - v.sp(170), v.h * 0.68 + v.sp(26), v.sp(340), v.sp(18), shared.math.clamp01(me.escape), theme.sun);
}

fn reticle(v: theme.View) void {
    const cx = v.cx();
    const cy = v.h / 2;
    const r = v.sp(10);
    const c = if (brawl.dealt > 0) theme.coral else theme.fade(theme.cream, 0.85);

    rl.DrawRing(.{ .x = cx, .y = cy }, r - v.sp(2), r, 0, 360, 24, c);
    rl.DrawCircleV(.{ .x = cx, .y = cy }, v.sp(2), c);
}

fn target(g: Game, v: theme.View) void {
    const slot = race.player_slot;
    const me = brawl.fighter(slot);
    var pick: u8 = if (me.lock != rules.none) me.lock else me.target;

    if (pick == rules.none or pick >= rules.slots) {
        var best: f32 = 6;

        for (g.vehicles[0..race.racer_count], 0..) |other, i| {
            if (i == slot or g.race.crashed(i)) continue;

            const d = other.pos.distance(g.vehicles[slot].pos);

            if (d < best) {
                best = d;
                pick = @intCast(i);
            }
        }
    }

    if (pick == rules.none or pick >= rules.slots) return;

    const f = brawl.fighter(pick);
    var buf: [24]u8 = undefined;
    var sign_buf: [shared.net.name_len]u8 = undefined;
    const name = std.fmt.bufPrintSentinel(&buf, "{s}", .{std.ascii.upperString(&sign_buf, shared.net.callsigns[pick % shared.net.callsigns.len])}, 0) catch "RIVAL";
    const tool = rules.spec(f.tool).name;
    const size = v.fs(22);
    const between = v.sp(16);
    const name_w = theme.measure(theme.heavy, name, size);
    const tool_w = theme.measure(theme.heavy, tool, size);
    const w = @max(v.sp(300), name_w + tool_w + between + v.sp(40));
    const head = v.up(size * 1.2);
    const bar_h = v.sp(11);
    const height = v.sp(8) + head + v.sp(4) + bar_h * 2 + v.sp(6) + v.sp(12);
    const x = @round(v.cx() - w / 2);
    const y = if (touch.shown) @max(v.top + v.up(v.fs(26) * 1.9), nitroview.gauge_bottom) + v.sp(12) else v.h - height - v.sp(96);
    const mid = y + v.sp(8) + head / 2;
    const start = @round(v.cx() - (name_w + between + tool_w) / 2);
    const k = f.health / rules.max_health;

    theme.round(.{ .x = x, .y = y, .width = w, .height = height }, v.sp(12), theme.fade(theme.night, 0.74));
    theme.write(theme.heavy, name, start, mid, size, theme.cream);
    theme.write(theme.heavy, tool, start + name_w + between, mid, size, theme.sun);
    const first = mid + head / 2 + v.sp(4);
    const label = v.up(theme.measure(theme.body, "RIDER", v.fs(15))) + v.sp(10);
    const second = first + bar_h + v.sp(6);

    theme.write(theme.body, "RIDER", x + v.sp(16), first + bar_h / 2, v.fs(15), theme.mist);
    health(v, x + v.sp(16) + label, first, w - v.sp(32) - label, bar_h, k, if (k > 0.25) theme.coral else theme.sun);
    theme.write(theme.body, if (g.vehicles[pick].twoWheeled()) "BIKE" else "CAR", x + v.sp(16), second + bar_h / 2, v.fs(15), theme.mist);
    health(v, x + v.sp(16) + label, second, w - v.sp(32) - label, bar_h, f.hull, if (f.hull > 0.25) theme.sun else theme.coral);
}

fn pops(g: Game, v: theme.View) void {
    const view = g.view();
    const cam = render.camera(g, view);
    var buf: [8]u8 = undefined;

    for (brawl.pops) |p| {
        if (p.life <= 0) continue;

        if (p.pos.sub(view.eye).dot(view.forward) < 0.3) continue;

        const at = rl.GetWorldToScreen(.{ .x = p.pos.x, .y = p.pos.y, .z = p.pos.z }, cam);
        const str = std.fmt.bufPrintSentinel(&buf, "{d}", .{p.value}, 0) catch continue;
        const size = v.fs(if (p.player) 30 else 20);
        const color = if (p.player) theme.sun else theme.cream;

        theme.center(theme.heavy, str, at.x, at.y, size, theme.fade(color, @min(1, p.life * 2)));
    }
}

fn banner(v: theme.View) void {
    if (brawl.banner <= 0) return;

    var buf: [32]u8 = undefined;
    const me_out = brawl.fighter(race.player_slot).out;
    const text: [:0]const u8 = switch (brawl.banner_kind) {
        .disarm => std.fmt.bufPrintSentinel(&buf, "TOOK THE {s}", .{rules.spec(brawl.banner_tool).name}, 0) catch "TOOK IT",
        .pickup => std.fmt.bufPrintSentinel(&buf, "PICKED UP {s}", .{rules.spec(brawl.banner_tool).name}, 0) catch "PICKED UP",
        else => if (me_out) "KNOCKED OFF" else "TAKEDOWN",
    };
    const a = @min(1, brawl.banner * 2);

    const size = v.fs(44);
    const w = theme.measure(theme.heavy, text, size) + v.sp(48);
    const h = v.up(size * 1.2) + v.sp(8);
    const y = v.h * 0.3;

    theme.round(.{ .x = @round(v.cx() - w / 2), .y = @round(y - h / 2), .width = w, .height = h }, v.sp(12), theme.fade(theme.night, 0.72 * a));
    theme.center(theme.heavy, text, v.cx(), y, size, theme.fade(if (me_out) theme.coral else theme.sun, a));
}
