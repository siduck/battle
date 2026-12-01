const std = @import("std");
const brawlview = @import("brawlview.zig");
const nitroview = @import("nitroview.zig");
const rl = @import("raylib");
const shared = @import("shared");
const ui = @import("ui.zig");
const touch = @import("touch.zig");
const theme = @import("theme.zig");
const menu = @import("menu.zig");
const settings = @import("settings.zig");
const game_mod = @import("game.zig");
const icons_mod = @import("icons.zig");
const kit = @import("kit.zig");
const minimap = @import("minimap.zig");
const records = @import("records.zig");

const weapons = shared.weapons;
const race_rules = shared.race;
const Game = game_mod.Game;
const v2 = ui.v2;

fn print(buf: []u8, comptime fmt: []const u8, args: anytype) [:0]const u8 {
    return std.mem.printSentinel(buf, fmt, args, 0) catch "";
}

fn shadowLine(a: rl.Vector2, b: rl.Vector2, thick: f32, color: rl.Color) void {
    rl.DrawLineEx(a, b, thick + 2.5, ui.fade(ui.ink, 0.6));
    rl.DrawLineEx(a, b, thick, color);
}

pub var asking = false;
pub var left_edge: ?f32 = null;

pub fn draw(g: Game, font: rl.Font, icons: *const icons_mod.Icons, playing: bool, pad: bool) void {
    if (g.racing) {
        raceHud(g, icons, playing, pad);

        return;
    }

    const w: f32 = @floatFromInt(rl.GetScreenWidth());
    const h: f32 = @floatFromInt(rl.GetScreenHeight());
    const u = @min(h / 900, w / 1500);
    const cx = w / 2;
    const cy = h / 2;
    var buf: [96]u8 = undefined;

    if (g.hurt_flash > 0) hurt(g, w, h, u, cx, cy);

    font_ref = font;
    left_edge = null;

    const in_air = @import("air.zig").flying();
    const at_wheel = @import("driving.zig").driver();

    if (!in_air and !at_wheel) crosshair(g, cx, cy, u);

    if (playing and !in_air and !at_wheel) ammoCue(g, cx, cy, u, pad);

    if (!playing) {} else if (touch.shown) {
        dock(g, font, icons, u, w, h, &buf);
    } else {
        vitals(g, font, u, 36 * u, h - 36 * u, &buf, null);

        if (!in_air and !at_wheel) inventory(g, font, icons, u, w, h, &buf);
    }

    const map = if (playing) minimap.combat(&g) else null;

    feed(g, font, u, w, if (map) |r| r.y + r.height + 12 * u else 76 * u, &buf);
    eliminated(g, u, cx, cy, &buf);
    banner(g, font, u, cx, h, &buf);
    prompt(g, font, u, cx, cy, pad, &buf);

    if (!playing) pause(pad, .none);
    if (!game_mod.online and !menu.showing) topBar(g, u, w, &buf);

    if (settings.show_fps) {
        const n = rl.GetFPS();
        const dot: rl.Color = if (n >= 55) ui.rgba(96, 214, 120, 255) else if (n >= 30) ui.rgba(255, 196, 90, 255) else ui.red;
        const cells = [_]kit.Cell{.{ .text = print(&buf, "{d} FPS", .{n}), .dot = dot }};
        const anchor = touch.besidePause(w, h);
        const aside = if (theme.view().touch) left_edge else null;
        const px = aside orelse if (touch.shown) anchor.x else 20 * u;
        const py = if (aside != null) theme.view().top else if (touch.shown) anchor.y - 17 * u else 22 * u;

        kit.infoBar(@round(px), @round(py), u, &cells);
    }
}

pub fn raceTime(buf: []u8, value: f32) [:0]const u8 {
    if (value <= 0) return "--:--.---";

    const millis: u32 = @intFromFloat(@max(0, value) * 1000);
    const minutes = millis / 60000;
    const seconds = millis / 1000 % 60;
    const rest = millis % 1000;

    return print(buf, "{d:0>2}:{d:0>2}.{d:0>3}", .{ minutes, seconds, rest });
}

fn raceStat(v: theme.View, x: f32, mid: f32, label: [:0]const u8, value: [:0]const u8, label_w: f32, size: f32, color: rl.Color) void {
    theme.write(theme.body, label, x, mid, v.fs(17), theme.fade(theme.mist, 0.9));
    theme.write(theme.heavy, value, x + label_w, mid, size, color);
}

const Ride = enum { none, car, bike };

const race_keys = [_]Key{
    .{ .k = "W", .a = "Gas" },           .{ .k = "S", .a = "Brake" },     .{ .k = "A / D", .a = "Steer" },
    .{ .k = "Space", .a = "Handbrake" }, .{ .k = "Shift", .a = "Boost" }, .{ .k = "C", .a = "Camera" },
    .{ .k = "R", .a = "Reset" },         .{ .k = "Esc", .a = "Pause" },
};

const car_keys = race_keys ++ [_]Key{ .{ .k = "RMB", .a = "Lean out" }, .{ .k = "LMB", .a = "Shoot" }, .{ .k = "Wheel", .a = "Gun" }, .{ .k = "X", .a = "360 / Roll" } };

const bike_keys = [_]Key{
    .{ .k = "Space", .a = "Handbrake" }, .{ .k = "Shift", .a = "Boost" }, .{ .k = "LMB", .a = "Hit left" },
    .{ .k = "RMB", .a = "Hit right" },   .{ .k = "E", .a = "Kick" },      .{ .k = "Q", .a = "Grab" },
    .{ .k = "F", .a = "Deflect" },       .{ .k = "1-4", .a = "Weapon" },  .{ .k = "Tab", .a = "Target" },
    .{ .k = "Esc", .a = "Pause" },
};

const race_pad = [_]Key{
    .{ .k = "RT", .a = "Gas" },       .{ .k = "LT", .a = "Brake" },    .{ .k = "LS", .a = "Steer" },
    .{ .k = "A", .a = "Handbrake" },  .{ .k = "B", .a = "Boost" },     .{ .k = "Up", .a = "Camera" },
    .{ .k = "Hold Y", .a = "Reset" }, .{ .k = "Start", .a = "Pause" },
};

const car_pad = race_pad ++ [_]Key{ .{ .k = "LB", .a = "Lean out" }, .{ .k = "RB", .a = "Shoot" }, .{ .k = "D-pad", .a = "Gun" }, .{ .k = "X", .a = "360 / Roll" } };

const bike_pad = [_]Key{
    .{ .k = "A", .a = "Handbrake" }, .{ .k = "L3", .a = "Boost" },      .{ .k = "X", .a = "Hit left" },
    .{ .k = "Y", .a = "Hit right" }, .{ .k = "B", .a = "Kick" },        .{ .k = "RB", .a = "Shoot / grab" },
    .{ .k = "LB", .a = "Deflect" },  .{ .k = "D-pad", .a = "Weapon" },  .{ .k = "R3", .a = "Target" },
    .{ .k = "Start", .a = "Pause" },
};

const bike_list = race_keys ++ [_]Key{
    .{ .k = "LMB", .a = "Hit left" },  .{ .k = "RMB", .a = "Hit right" },  .{ .k = "Hold", .a = "Charged hit" },
    .{ .k = "LMB", .a = "Fire gun" },  .{ .k = "E", .a = "Kick" },         .{ .k = "Q", .a = "Grab" },
    .{ .k = "F", .a = "Deflect" },     .{ .k = "1-4", .a = "Weapon type" }, .{ .k = "Wheel", .a = "All weapons" },
    .{ .k = "Tab", .a = "Next target" }, .{ .k = "T", .a = "Reload" },     .{ .k = "W W", .a = "Boost" },
};

const bike_pad_list = [_]Key{
    .{ .k = "RT", .a = "Gas" },         .{ .k = "LT", .a = "Brake" },      .{ .k = "LS", .a = "Steer" },
    .{ .k = "A", .a = "Handbrake" },    .{ .k = "L3", .a = "Boost" },      .{ .k = "RT RT", .a = "Boost" },
    .{ .k = "X", .a = "Hit left" },     .{ .k = "Y", .a = "Hit right" },   .{ .k = "Hold", .a = "Charged hit" },
    .{ .k = "B", .a = "Kick" },         .{ .k = "RB", .a = "Shoot / grab" }, .{ .k = "LB", .a = "Deflect" },
    .{ .k = "D-pad", .a = "Weapon type" }, .{ .k = "R3", .a = "Next target" }, .{ .k = "Back", .a = "Camera" },
    .{ .k = "Hold Back", .a = "Reset" }, .{ .k = "Start", .a = "Pause" },
};

fn raceKeys(pad: bool, ride: Ride) []const Key {
    if (ride == .bike) return if (pad) &bike_pad else &bike_keys;

    return if (pad) &car_pad else &car_keys;
}

fn rideOf(g: Game) Ride {
    if (!g.racing) return .none;

    return if (g.vehicles[shared.race.player_slot].twoWheeled()) .bike else .car;
}

fn raceHud(g: Game, icons: *const icons_mod.Icons, playing: bool, pad: bool) void {
    const v = theme.view();
    const state = &g.race;

    nitroview.under(g);

    if (state.phase != .results) {
        const player = shared.race.player_slot;
        var lap_buf: [32]u8 = undefined;
        var pos_buf: [32]u8 = undefined;
        var current_buf: [32]u8 = undefined;
        var total_buf: [32]u8 = undefined;
        var last_buf: [32]u8 = undefined;
        var best_buf: [32]u8 = undefined;
        const lap = print(&lap_buf, "{d}/{d}", .{ state.currentLap(player), state.config.laps });
        const pos = print(&pos_buf, "{d}/{d}", .{ state.position(player), race_rules.racer_count });
        const current = raceTime(&current_buf, state.racers[player].current_lap);
        const total = raceTime(&total_buf, state.racers[player].total);
        const last = raceTime(&last_buf, state.racers[player].last_lap);
        const saved = if (records.kept(shared.terrain.current)) records.lap(g.vehicles[player].kind) else 0;
        const best = raceTime(&best_buf, if (saved > 0) saved else state.racers[player].best_lap);
        const pad_x = v.sp(16);
        const big = v.fs(26);
        const small = v.fs(19);
        const label_w = v.up(theme.measure(theme.body, "TOTAL", v.fs(17))) + v.sp(12);
        const pos_w = label_w + v.up(theme.measure(theme.heavy, "11/11", big)) + v.sp(16);
        const lap_h = v.up(big * 1.9);
        const beside = touch.besidePause(v.w, v.h);
        const left = if (touch.shown) @max(v.left, @round(beside.x)) else v.left;
        const top = if (touch.shown) @max(v.sp(8), @round(beside.y - lap_h / 2)) else v.top;
        const place: rl.Rectangle = .{ .x = left, .y = top, .width = pos_w * 2 + pad_x * 2 - v.sp(16), .height = lap_h };

        theme.round(place, v.sp(12), theme.fade(theme.night, 0.66));
        raceStat(v, place.x + pad_x, place.y + lap_h / 2, "POS", pos, label_w, big, theme.sun);
        raceStat(v, place.x + pad_x + pos_w, place.y + lap_h / 2, "LAP", lap, label_w, big, theme.cream);

        const time_w = label_w + v.up(theme.measure(theme.heavy, "00:00.000", big)) + v.sp(20);
        const clock_w = time_w * 2 + pad_x * 2 - v.sp(20);
        const clock: rl.Rectangle = .{ .x = v.right - clock_w, .y = top, .width = clock_w, .height = lap_h + v.up(small * 1.3) };
        const first = clock.y + lap_h / 2;
        const second = clock.y + clock.height - v.up(small * 1.3) / 2 - v.sp(8);

        theme.round(clock, v.sp(12), theme.fade(theme.night, 0.66));
        raceStat(v, clock.x + pad_x, first, "LAP", current, label_w, big, theme.cream);
        raceStat(v, clock.x + pad_x + time_w, first, "TOTAL", total, label_w, big, theme.cream);
        raceStat(v, clock.x + pad_x, second, "LAST", last, label_w, small, theme.fade(theme.cream, 0.82));
        raceStat(v, clock.x + pad_x + time_w, second, "BEST", best, label_w, small, if (records.lap_beaten) theme.sun else theme.fade(theme.cream, 0.82));
        nitroview.gauge(g, place, clock);

        if (playing) minimap.racing(&g, clock.y + clock.height + v.sp(12));

        if (state.racers[player].wrong_way) {
            const w = v.sp(300);
            const r: rl.Rectangle = .{ .x = @round(v.cx() - w / 2), .y = v.h / 2 - v.sp(180), .width = w, .height = v.sp(52) };

            theme.round(r, v.sp(12), theme.fade(theme.brick, 0.92));
            theme.center(theme.heavy, "WRONG WAY", v.cx(), r.y + r.height / 2, v.fs(30), theme.cream);
        }

        if (state.phase == .countdown) {
            var count_buf: [8]u8 = undefined;
            const count = print(&count_buf, "{d}", .{@max(1, @as(u32, @intFromFloat(@ceil(state.countdown))))});

            theme.center(theme.heavy, count, v.cx(), v.h * 0.27, v.fs(150), theme.cream);
            theme.center(theme.body, "GET READY", v.cx(), v.h * 0.27 + v.fs(96), v.fs(26), theme.cream);
        } else if (state.go_timer > 0) {
            theme.center(theme.heavy, "GO", v.cx(), v.h * 0.27, v.fs(150), theme.cream);
        }

        brawlview.drawHud(g, icons, place.x, place.y + place.height + v.sp(8), place.width);
    }

    if (!playing) pause(pad, rideOf(g));
}

fn raceBefore(a: race_rules.Racer, b: race_rules.Racer) bool {
    if (a.finish_place > 0 and b.finish_place > 0) return a.finish_place < b.finish_place;
    if (a.finish_place > 0) return true;
    if (b.finish_place > 0) return false;

    return a.progress > b.progress;
}

pub const RaceAction = enum { none, restart, setup, menu };

var results_seen: f64 = 0;
var results_since: f64 = 0;

pub fn raceResults(g: Game, font: rl.Font, pad: bool) RaceAction {
    _ = font;

    const v = theme.view();
    const state = &g.race;
    const width = v.down(@min(v.sp(920), v.width()));
    const row_h = v.sp(34);
    const recorded = records.kept(shared.terrain.current);
    const head_h = v.sp(if (recorded) 148 else 112);
    const buttons_h = v.up(v.tap(64));
    const gap = v.sp(20);
    const table_h = row_h * 11;
    const height = head_h + table_h + gap + buttons_h + v.sp(24);
    const r: rl.Rectangle = .{ .x = @round(v.cx() - width / 2), .y = @round(v.h / 2 - height / 2), .width = width, .height = height };
    var action: RaceAction = .none;
    var total_buf: [32]u8 = undefined;

    kit.fill(.{ .x = 0, .y = 0, .width = v.w, .height = v.h }, kit.navy, 0.66);
    kit.fill(r, kit.navy, 0.96);
    kit.fill(.{ .x = r.x, .y = r.y, .width = kit.stroke(v) * 3, .height = r.height }, kit.red, 1);

    const player = shared.race.player_slot;
    const place = state.position(player);
    const now = rl.GetTime();

    if (now - results_seen > 0.25) results_since = now;

    results_seen = now;
    const ready = now - results_since > 0.6;
    const title = print(&total_buf, "FINISHED  {d} / 11", .{place});

    theme.write(theme.heavy, "RACE RESULTS", r.x + v.sp(28), r.y + v.sp(38), v.fs(40), kit.cream);
    theme.writeRight(theme.body, title, r.x + r.width - v.sp(28), r.y + v.sp(38), v.fs(28), kit.yellow);

    if (recorded) {
        const kind = g.vehicles[player].kind;
        var saved_lap: [32]u8 = undefined;
        var saved_time: [32]u8 = undefined;
        var race_label: [32]u8 = undefined;
        const entries = [_]struct { label: [:0]const u8, value: [:0]const u8, beaten: bool }{
            .{ .label = "BEST LAP", .value = raceTime(&saved_lap, records.lap(kind)), .beaten = records.lap_beaten },
            .{ .label = print(&race_label, "BEST {d} LAP RACE", .{state.config.laps}), .value = raceTime(&saved_time, records.time(kind, state.config.laps)), .beaten = records.time_beaten },
        };

        for (entries, 0..) |entry, i| {
            const x = r.x + v.sp(28) + (width - v.sp(56)) / 2 * @as(f32, @floatFromInt(i));
            const mid = r.y + v.sp(80);
            const after = x + theme.measure(theme.body, entry.label, v.fs(19)) + v.sp(12);

            theme.write(theme.body, entry.label, x, mid, v.fs(19), kit.muted);
            theme.write(theme.heavy, entry.value, after, mid, v.fs(23), if (entry.beaten) kit.yellow else kit.cream);

            if (entry.beaten) theme.write(theme.heavy, "NEW", after + theme.measure(theme.heavy, entry.value, v.fs(23)) + v.sp(12), mid, v.fs(19), kit.yellow);
        }
    }

    const tx = r.x + v.sp(28);
    const col_pos = tx;
    const col_name = tx + v.sp(82);
    const col_best = tx + width * 0.52;
    const col_total = tx + width * 0.72;
    const rows_y = r.y + head_h;

    theme.write(theme.body, "POS", col_pos, rows_y - v.sp(18), v.fs(17), kit.muted);
    theme.write(theme.body, "RACER", col_name, rows_y - v.sp(18), v.fs(17), kit.muted);
    theme.write(theme.body, "BEST LAP", col_best, rows_y - v.sp(18), v.fs(17), kit.muted);
    theme.write(theme.body, "TOTAL", col_total, rows_y - v.sp(18), v.fs(17), kit.muted);

    var order: [race_rules.racer_count]usize = undefined;

    for (&order, 0..) |*slot, i| slot.* = i;

    for (1..order.len) |i| {
        var j = i;

        while (j > 0 and raceBefore(state.racers[order[j]], state.racers[order[j - 1]])) : (j -= 1) {
            std.mem.swap(usize, &order[j], &order[j - 1]);
        }
    }

    for (order, 0..) |slot, rank| {
        const racer = state.racers[slot];
        const y = rows_y + row_h * @as(f32, @floatFromInt(rank));
        const mid = y + row_h / 2;
        var pos_buf: [8]u8 = undefined;
        var name_buf: [32]u8 = undefined;
        var best_buf: [32]u8 = undefined;
        const pos_text = print(&pos_buf, "{d}", .{rank + 1});
        var sign_buf: [shared.net.name_len]u8 = undefined;
        const name = if (slot == player) "YOU" else print(&name_buf, "{s}", .{std.ascii.upperString(&sign_buf, shared.net.callsigns[slot % shared.net.callsigns.len])});
        const best = raceTime(&best_buf, racer.best_lap);
        const total = if (racer.finish_place > 0) raceTime(&total_buf, racer.finish_time) else "RACING";

        if (slot == player) kit.fill(.{ .x = tx - v.sp(10), .y = y + v.sp(2), .width = width - v.sp(36), .height = row_h - v.sp(4) }, kit.raised, 1);

        theme.write(theme.heavy, pos_text, col_pos, mid, v.fs(21), if (slot == player) kit.yellow else kit.cream);
        theme.write(theme.heavy, name, col_name, mid, v.fs(22), if (slot == player) kit.yellow else kit.cream);
        theme.write(theme.body, best, col_best, mid, v.fs(22), kit.cream);
        theme.write(theme.body, total, col_total, mid, v.fs(22), if (racer.finish_place > 0) kit.cream else kit.muted);
    }

    const button_y = r.y + height - v.sp(24) - buttons_h;
    const button_w = (width - v.sp(56) - gap * 2) / 3;
    const labels = [_][:0]const u8{ "RESTART", "CHANGE RIDE", "MAIN MENU" };
    const actions = [_]RaceAction{ .restart, .setup, .menu };

    for (labels, actions, 0..) |label, act, i| {
        const rect: rl.Rectangle = .{ .x = r.x + v.sp(28) + (button_w + gap) * @as(f32, @floatFromInt(i)), .y = button_y, .width = button_w, .height = buttons_h };
        const e = theme.reveal(@floatFromInt(i));
        const face = e.move(rect);
        const click = kit.button(theme.tag("raceresult", i), face, "", .{ .primary = i == 0 }, e.a);
        const b: theme.Hit = .{ .click = click, .face = face };

        const keyed = v.keyed() or pad;
        const hint: [:0]const u8 = if (pad) ([_][:0]const u8{ "A", "Y", "B" })[i] else ([_][:0]const u8{ "ENTER", "C", "ESC" })[i];
        const ks = v.fs(17);
        const key_h = v.sp(28);
        const key_w = if (keyed) @max(key_h, v.up(theme.measure(theme.heavy, hint, ks)) + v.sp(16)) else 0;
        const gap_w = if (keyed) v.sp(12) else 0;
        const size = theme.fit(theme.heavy, label, v.fs(26), b.face.width - key_w - gap_w - v.sp(24));
        const text_w = theme.measure(theme.heavy, label, size);
        const x = @round(b.face.x + (b.face.width - text_w - gap_w - key_w) / 2);
        const mid = b.face.y + b.face.height / 2;

        theme.write(theme.heavy, label, x, mid, size, kit.cream);

        if (keyed) {
            const key: rl.Rectangle = .{ .x = x + text_w + gap_w, .y = mid - key_h / 2, .width = key_w, .height = key_h };

            kit.fill(key, kit.dusk, 0.4);
            theme.center(theme.heavy, hint, key.x + key_w / 2, mid, ks, kit.cream);
        }

        if (b.click and ready) action = act;
    }

    if (!ready) return .none;

    if (rl.IsKeyPressed(rl.KEY_ENTER)) action = .restart;
    if (rl.IsKeyPressed(rl.KEY_C)) action = .setup;
    if (rl.IsKeyPressed(rl.KEY_ESCAPE) or rl.IsKeyPressed(rl.KEY_BACK)) action = .menu;

    if (@import("pads.zig").find()) |id| {
        if (rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_RIGHT_FACE_DOWN)) action = .restart;
        if (rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_RIGHT_FACE_UP)) action = .setup;
        if (rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_RIGHT_FACE_RIGHT)) action = .menu;
    }

    return action;
}

fn hurt(g: Game, w: f32, h: f32, u: f32, cx: f32, cy: f32) void {
    const a = g.hurt_flash / 0.45;
    const red = ui.fade(ui.red, a * 0.35);
    const clear = ui.fade(ui.red, 0);
    const edge: c_int = @intFromFloat(90 * u);
    const wi: c_int = @intFromFloat(w);
    const hi: c_int = @intFromFloat(h);

    rl.DrawRectangleGradientV(0, 0, wi, edge, red, clear);
    rl.DrawRectangleGradientV(0, hi - edge, wi, edge, clear, red);
    rl.DrawRectangleGradientH(0, 0, edge, hi, red, clear);
    rl.DrawRectangleGradientH(wi - edge, 0, edge, hi, clear, red);

    const ang = -90 - g.hurt_dir * 180 / std.math.pi;

    rl.DrawRing(v2(cx, cy), 78 * u, 90 * u, ang - 24, ang + 24, 24, ui.fade(ui.red, a));
}

fn sightReticle(g: Game, cx: f32, cy: f32, u: f32, h: f32, k: f32) void {
    const zoom = if (g.hasScope()) g.currentZoom() else 2;

    if (g.fullScope()) return scopeMask(g, cx, cy, u, h, zoom);

    const red = ui.fade(ui.rgba(255, 52, 40, 255), k);
    const ink = ui.fade(ui.rgba(10, 11, 13, 255), 0.9 * k);

    if (zoom < 3) {
        rl.DrawRing(v2(cx, cy), 7 * u, 11.5 * u, 0, 360, 48, ui.fade(ui.ink, 0.35 * k));
        rl.DrawRing(v2(cx, cy), 8.3 * u, 10.2 * u, 0, 360, 48, ui.fade(ui.rgba(150, 255, 214, 255), k));
        rl.DrawCircleV(v2(cx, cy), 1.4 * u, red);

        return;
    }

    const far = zoom >= 5;
    const lens = h * @as(f32, if (far) 0.265 else 0.178);
    const thin = @max(1, 1.4 * u);
    const gap = 9 * u;

    rl.DrawRing(v2(cx, cy), lens * 0.93, lens * 1.01, 0, 360, 72, ui.fade(ink, 0.22));
    rl.DrawLineEx(v2(cx - lens, cy), v2(cx - gap, cy), thin, ink);
    rl.DrawLineEx(v2(cx + gap, cy), v2(cx + lens, cy), thin, ink);
    rl.DrawLineEx(v2(cx, cy + gap), v2(cx, cy + lens), thin, ink);

    if (!far) {
        rl.DrawLineEx(v2(cx, cy - lens), v2(cx, cy - gap), thin, ink);
        rl.DrawLineEx(v2(cx - 8 * u, cy + 9 * u), v2(cx, cy), 2.6 * u, red);
        rl.DrawLineEx(v2(cx + 8 * u, cy + 9 * u), v2(cx, cy), 2.6 * u, red);
    } else {
        rl.DrawLineEx(v2(cx, cy - lens), v2(cx, cy - gap), thin, ink);
        rl.DrawLineEx(v2(cx - gap, cy), v2(cx + gap, cy), @max(1, 0.8 * u), ink);
        rl.DrawLineEx(v2(cx, cy - gap), v2(cx, cy + gap), @max(1, 0.8 * u), ink);
        rl.DrawCircleV(v2(cx, cy), 1.9 * u, red);
        rl.DrawRectangleRec(.{ .x = cx - lens, .y = cy - 2 * u, .width = lens * 0.42, .height = 4 * u }, ink);
        rl.DrawRectangleRec(.{ .x = cx + lens * 0.58, .y = cy - 2 * u, .width = lens * 0.42, .height = 4 * u }, ink);
        rl.DrawRectangleRec(.{ .x = cx - 2 * u, .y = cy + lens * 0.62, .width = 4 * u, .height = lens * 0.38 }, ink);

        var i: f32 = 1;

        while (i <= 4) : (i += 1) {
            const step = lens * 0.12 * i;
            const wide = (13 - i * 2) * u;

            rl.DrawLineEx(v2(cx - wide, cy + step), v2(cx + wide, cy + step), thin, ink);
            rl.DrawLineEx(v2(cx - step, cy - 4 * u), v2(cx - step, cy + 4 * u), thin, ink);
            rl.DrawLineEx(v2(cx + step, cy - 4 * u), v2(cx + step, cy + 4 * u), thin, ink);
        }
    }

    var low: [24]u8 = undefined;
    const level = print(&low, "{d:.0}x", .{zoom});

    ui.outlined(font_ref, level, cx + lens * 0.45, cy + lens * 0.5, 22 * u, ui.fade(ui.white, 0.85 * k));

    if (g.scoped()) breathBar(g, cx, cy, u, h, lens);
}

fn scopeMask(g: Game, cx: f32, cy: f32, u: f32, h: f32, zoom: f32) void {
    const w: f32 = @floatFromInt(rl.GetScreenWidth());
    const k = std.math.clamp((g.ads - 0.85) / 0.12, 0, 1);
    const lens = h * 0.47;
    const far = @sqrt(w * w + h * h);
    const black = ui.rgba(4, 5, 6, 255);
    const ink = ui.fade(ui.rgba(6, 7, 8, 255), 0.95);
    const red = ui.rgba(255, 52, 40, 255);
    const thin = @max(1, 1.2 * u);
    const thick = @max(2, 4.5 * u);
    const dot = @max(1.5, 2.2 * u);
    const post = lens * 0.55;

    rl.DrawRing(v2(cx, cy), lens, far, 0, 360, 96, ui.fade(black, k));
    rl.DrawRing(v2(cx, cy), lens * 0.9, lens, 0, 360, 96, ui.fade(black, 0.35 * k));
    rl.DrawRing(v2(cx, cy), lens * 0.965, lens, 0, 360, 96, ui.fade(black, 0.55 * k));

    if (k < 0.5) return;

    rl.DrawLineEx(v2(cx - lens, cy), v2(cx + lens, cy), thin, ink);
    rl.DrawLineEx(v2(cx, cy - lens), v2(cx, cy + lens), thin, ink);
    rl.DrawLineEx(v2(cx - lens, cy), v2(cx - post, cy), thick, ink);
    rl.DrawLineEx(v2(cx + post, cy), v2(cx + lens, cy), thick, ink);
    rl.DrawLineEx(v2(cx, cy + post), v2(cx, cy + lens), thick, ink);

    var i: f32 = 1;

    while (i <= 5) : (i += 1) {
        const step = post / 6 * i;

        rl.DrawCircleV(v2(cx - step, cy), dot, ink);
        rl.DrawCircleV(v2(cx + step, cy), dot, ink);
        rl.DrawCircleV(v2(cx, cy - step), dot, ink);
        rl.DrawCircleV(v2(cx, cy + step), dot, ink);
    }

    rl.DrawCircleV(v2(cx, cy), 1.8 * u, red);

    var low: [24]u8 = undefined;
    const level = print(&low, "{d:.0}x", .{zoom});

    ui.outlined(font_ref, level, cx + lens * 0.62, cy + lens * 0.62, 22 * u, ui.fade(ui.white, 0.85));

    if (g.scoped()) breathBar(g, cx, cy, u, h, lens);
}

fn breathBar(g: Game, cx: f32, cy: f32, u: f32, h: f32, lens: f32) void {
    const breath_w = 150 * u;
    const bx = cx - breath_w / 2;
    const by = @min(cy + lens + 14 * u, h - 150 * u);

    rl.DrawRectangleRec(.{ .x = bx, .y = by, .width = breath_w, .height = 4 * u }, ui.fade(ui.white, 0.25));
    rl.DrawRectangleRec(.{ .x = bx, .y = by, .width = breath_w * g.breath / 4, .height = 4 * u }, if (g.steadying) ui.yellow else ui.fade(ui.white, 0.8));

    if (touch.shown) return;

    const hint: [:0]const u8 = "Wheel zoom    Shift hold breath";

    ui.outlined(font_ref, hint, cx - ui.width(font_ref, hint, 15 * u) / 2, by + 12 * u, 15 * u, ui.fade(ui.white, 0.7));
}

var font_ref: rl.Font = undefined;

fn meleeReticle(g: Game, cx: f32, cy: f32, u: f32) void {
    const m = g.melee_state;
    const charge = m.charging();

    rl.DrawCircleV(v2(cx, cy), 4.5 * u, ui.fade(ui.ink, 0.6));
    rl.DrawCircleV(v2(cx, cy), 3 * u, ui.white);

    if (m.holding and m.hold > 0.12) {
        const full = charge >= 1;

        rl.DrawRing(v2(cx, cy), 13 * u, 16.5 * u, 0, 360, 48, ui.fade(ui.ink, 0.45));
        rl.DrawRing(v2(cx, cy), 13.6 * u, 15.9 * u, -90, -90 + 360 * charge, 48, if (full) ui.rgba(255, 196, 64, 255) else ui.white);
    }

    if (m.block >= 0) {
        const fresh = m.block < 0.2;
        const col = if (fresh) ui.rgba(255, 220, 120, 255) else ui.white;

        shadowLine(v2(cx - 18 * u, cy - 10 * u), v2(cx - 18 * u, cy + 10 * u), 3 * u, col);
        shadowLine(v2(cx + 18 * u, cy - 10 * u), v2(cx + 18 * u, cy + 10 * u), 3 * u, col);
    }

    if (m.cue_t <= 0 or m.cue == .none) return;

    const label: [:0]const u8 = switch (m.cue) {
        .parry => "PARRY",
        .blocked => "BLOCKED",
        .clash => "CLASH",
        .counter => "COUNTER",
        .staggered => "STAGGERED",
        .none => "",
    };
    const tint = switch (m.cue) {
        .parry, .counter => ui.rgba(255, 206, 84, 255),
        .clash => ui.rgba(255, 240, 220, 255),
        .staggered => ui.rgba(255, 92, 80, 255),
        else => ui.white,
    };
    const alpha = @min(1, m.cue_t / 0.3);
    const pop = 1 + @max(0, m.cue_t - 0.6) * 1.5;
    const size = 26 * u * pop;

    ui.outlined(font_ref, label, cx - ui.width(font_ref, label, size) / 2, cy + 34 * u, size, ui.fade(tint, alpha));
}

fn crosshair(g: Game, cx: f32, cy: f32, u: f32) void {
    if (g.dead > 0) return;

    const a = g.arsenal;
    const spec = a.spec();
    const size = settings.crosshair_size;
    const gap = (6 + g.aimSpread() * 500) * u * size;
    const len = 9 * u * size;
    const t = 2.5 * u * @sqrt(size);
    const sighted = g.ads < 0.6 and g.enemyInSights();

    if (spec.class == .melee) {
        meleeReticle(g, cx, cy, u);
    } else if (spec.class == .shotgun and spec.pellets > 1 and g.ads < 0.6) {
        const ink = if (sighted) ui.red else ui.white;

        rl.DrawRing(v2(cx, cy), gap + 2 * u * size, gap + 5.5 * u * size, 0, 360, 48, ui.fade(ui.ink, 0.6));
        rl.DrawRing(v2(cx, cy), gap + 2.8 * u * size, gap + 4.7 * u * size, 0, 360, 48, ink);
        rl.DrawCircleV(v2(cx, cy), 2 * u * size, ink);
    } else if (g.ads < 0.6) {
        const col = if (sighted) ui.red else settings.crosshairColor();

        switch (settings.crosshair_style) {
            1 => {
                rl.DrawCircleV(v2(cx, cy), 4 * u * size, ui.fade(ui.ink, 0.6));
                rl.DrawCircleV(v2(cx, cy), 2.6 * u * size, col);
            },
            2 => {
                rl.DrawRing(v2(cx, cy), gap + 3 * u * size, gap + 6.5 * u * size, 0, 360, 48, ui.fade(ui.ink, 0.6));
                rl.DrawRing(v2(cx, cy), gap + 3.8 * u * size, gap + 5.7 * u * size, 0, 360, 48, col);
                rl.DrawCircleV(v2(cx, cy), 1.8 * u * size, col);
            },
            3 => {
                shadowLine(v2(cx - len * 1.2, cy), v2(cx + len * 1.2, cy), t, col);
                shadowLine(v2(cx, cy - len * 1.2), v2(cx, cy + len * 1.2), t, col);
            },
            else => {
                shadowLine(v2(cx - gap - len, cy), v2(cx - gap, cy), t, col);
                shadowLine(v2(cx + gap, cy), v2(cx + gap + len, cy), t, col);
                shadowLine(v2(cx, cy - gap - len), v2(cx, cy - gap), t, col);
                shadowLine(v2(cx, cy + gap), v2(cx, cy + gap + len), t, col);
                rl.DrawCircleV(v2(cx, cy), 1.6 * u * size, col);
            },
        }
    } else {
        const glow = ui.rgba(255, 60, 50, 255);
        const k = std.math.clamp((g.ads - 0.6) / 0.4, 0, 1);
        const h: f32 = @floatFromInt(rl.GetScreenHeight());

        if (spec.look.irons) {
            if (g.scoped()) breathBar(g, cx, cy, u, h, h * 0.178);
        } else switch (spec.look.optic) {
            .holo => {
                rl.DrawRing(v2(cx, cy), 13 * u, 14.6 * u, 0, 360, 48, ui.fade(glow, 0.85 * k));
                rl.DrawCircleV(v2(cx, cy), 2 * u, ui.fade(glow, k));
            },
            .scope2, .scope4, .scope8, .scope12 => sightReticle(g, cx, cy, u, h, k),
            else => {
                rl.DrawCircleV(v2(cx, cy), 4.5 * u, ui.fade(glow, 0.25 * k));
                rl.DrawCircleV(v2(cx, cy), 2.3 * u, ui.fade(glow, k));
            },
        }
    }

    if (spec.spinup > 0 and a.spin > 0 and a.spin < spec.spinup) {
        rl.DrawRing(v2(cx, cy), 24 * u, 28 * u, -90, -90 + 360 * a.spin / spec.spinup, 48, ui.orange);
    }

    if (a.reloading > 0) {
        const total = spec.reload * weapons.rarity_reload[@backingInt(a.current().rarity)];
        const f = 1 - a.reloading / total;

        rl.DrawRing(v2(cx, cy), 30 * u, 35 * u, 0, 360, 48, ui.fade(ui.ink, 0.45));
        rl.DrawRing(v2(cx, cy), 30 * u, 35 * u, -90, -90 + 360 * f, 48, ui.white);
    }

    if (g.hit_marker > 0) {
        const c = if (g.hit_kill) ui.red else ui.white;
        const s0 = 9 * u;
        const s1 = 17 * u;

        shadowLine(v2(cx - s0, cy - s0), v2(cx - s1, cy - s1), 3 * u, c);
        shadowLine(v2(cx + s0, cy - s0), v2(cx + s1, cy - s1), 3 * u, c);
        shadowLine(v2(cx - s0, cy + s0), v2(cx - s1, cy + s1), 3 * u, c);
        shadowLine(v2(cx + s0, cy + s0), v2(cx + s1, cy + s1), 3 * u, c);
    }
}

pub fn dockBase(w: f32, h: f32, u: f32) f32 {
    const l = touch.layout(w, h);

    return l.dock - (if (l.bar != null) l.slot_gap else 1.2 * l.unit) - 10 * u;
}

fn dock(g: Game, font: rl.Font, icons: *const icons_mod.Icons, u: f32, w: f32, h: f32, buf: []u8) void {
    const l = touch.layout(w, h);
    const hp = print(buf, "{d}", .{@as(u32, @intFromFloat(@ceil(g.hp)))});
    const ammo_w = if (l.armed) compactWidth(g, font, u, buf) + 28 * u else 0;
    const space = if (l.bar != null) l.slot_gap else if (l.armed) 8 * u else 0;
    const natural = ui.width(theme.heavy, hp, 44 * u) + 222 * u;
    const health = if (l.bar) |bar| @max(natural, bar.width - space - ammo_w) else natural;
    const left = if (l.bar) |bar| bar.x + bar.width / 2 - (health + space + ammo_w) / 2 else w / 2 - (health + space + ammo_w) / 2;
    const base = dockBase(w, h, u);

    vitals(g, font, u, left + 14 * u, base, buf, health);

    if (l.armed) ammoCompact(g, font, u, left + health + space + ammo_w - 14 * u, base, buf);

    if (l.bar == null) return;

    var i: u8 = 0;

    while (i < touch.slots) : (i += 1) slotCard(g, icons, u, i, l.slot(i), true);
}

fn vitals(g: Game, font: rl.Font, u: f32, x: f32, base: f32, buf: []u8, wide: ?f32) void {
    const frac = math01(g.hp / game_mod.max_hp);
    const low = frac < 0.3;
    const hp = print(buf, "{d}", .{@as(u32, @intFromFloat(@ceil(g.hp)))});
    const size = 44 * u;
    const nw = ui.width(theme.heavy, hp, size);
    const bar_x = x + nw + 14 * u;
    const bar_w = if (wide) |card| card - nw - 42 * u else 180 * u;
    const bar_h = 5 * u;
    const bar_y = base - 12 * u;
    const segs: f32 = 4;
    const gap = 3 * u;
    const seg_w = (bar_w - gap * (segs - 1)) / segs;
    const fill_color = if (low) ui.red else ui.white;
    var i: f32 = 0;

    ui.card(x - 14 * u, base - size - 8 * u, nw + bar_w + 42 * u, size + 18 * u, 0.85);
    ui.text(theme.heavy, hp, x, base - size + 2 * u, size, fill_color);

    while (i < segs) : (i += 1) {
        const sx = bar_x + i * (seg_w + gap);
        const fill = math01(frac * segs - i);

        rl.DrawRectangleRec(.{ .x = sx, .y = bar_y, .width = seg_w, .height = bar_h }, ui.fade(ui.white, 0.16));

        if (fill > 0) rl.DrawRectangleRec(.{ .x = sx, .y = bar_y, .width = seg_w * fill, .height = bar_h }, fill_color);
    }

    ui.caps(font, "HEALTH", bar_x, bar_y - 20 * u, 12 * u, ui.fade(ui.white, 0.55));

    const icon_y = bar_y - 14 * u;
    var f: f32 = 0;

    while (f < game_mod.fire_max) : (f += 1) {
        const fx = bar_x + 84 * u + f * 13 * u;
        const fill = math01(g.fire_charges - f);
        const at = v2(fx, icon_y);

        rl.DrawCircleV(at, 4 * u, ui.fade(ui.white, 0.16));

        if (fill >= 1) rl.DrawCircleV(at, 4 * u, ui.orange) else if (fill > 0) rl.DrawCircleSector(at, 4 * u, -90, -90 + 360 * fill, 16, ui.fade(ui.orange, 0.6));
    }

    if (g.fire_held) rl.DrawRing(v2(bar_x + 97 * u, icon_y), 22 * u, 24 * u, -90, -90 + 360 * (g.fire_hold / game_mod.fire_charge_time), 32, ui.fade(ui.orange, 0.9));

    var k: u8 = 0;

    while (k < g.arsenal.grenades) : (k += 1) {
        const gx = bar_x + bar_w - @as(f32, @floatFromInt(k)) * 13 * u - 4 * u;

        rl.DrawCircleV(v2(gx, icon_y), 4 * u, ui.fade(ui.white, 0.85));
    }
}

fn math01(v: f32) f32 {
    return @min(1, @max(0, v));
}

fn inventory(g: Game, font: rl.Font, icons: *const icons_mod.Icons, u: f32, w: f32, h: f32, buf: []u8) void {
    const right = w - 36 * u;
    const slot_w = 84 * u;
    const slot_h = 42 * u;
    const gap = 4 * u;
    const row_y = h - 36 * u - slot_h;
    const row_x = right - slot_w * 5 - gap * 4;
    var i: u8 = 0;

    while (i <= game_mod.knife_slot) : (i += 1) {
        const x = row_x + @as(f32, @floatFromInt(i)) * (slot_w + gap);
        const key = print(buf, "{d}", .{i + 1});

        slotCard(g, icons, u, i, .{ .x = x, .y = row_y, .width = slot_w, .height = slot_h }, false);
        if (!theme.pad_live) ui.caps(font, key, x + 6 * u, row_y + 3 * u, 11 * u, ui.fade(ui.white, if (i == g.arsenal.active) @as(f32, 0.85) else @as(f32, 0.4)));
    }

    ammo(g, font, u, right, row_y - 10 * u, buf);
}

fn slotCard(g: Game, icons: *const icons_mod.Icons, u: f32, i: u8, rect: rl.Rectangle, touching: bool) void {
    const a = g.arsenal;
    const maybe: ?game_mod.Held = if (i == game_mod.knife_slot) a.blade else a.slots[i];
    const active = i == a.active;
    const round = if (touching) @min(1, 10 / @max(1, @min(rect.width, rect.height))) else 0.18;

    rl.DrawRectangleRounded(rect, round, 6, ui.fade(ui.panel, if (active) @as(f32, 0.95) else @as(f32, 0.55)));
    rl.DrawRectangleRoundedLinesEx(rect, round, 6, 1, if (active) ui.fade(ui.white, 0.55) else ui.edge);

    const held = maybe orelse return;
    const tex = icons.tex[held.weapon].texture;
    const pad = 6 * u;
    const fit_w = @min(rect.width - pad * 2, (rect.height - pad * 2) * 2.4);
    const fit_h = fit_w / 2.4;
    const dst: rl.Rectangle = .{ .x = rect.x + (rect.width - fit_w) / 2, .y = rect.y + (rect.height - fit_h) / 2, .width = fit_w, .height = fit_h };
    const src: rl.Rectangle = .{ .x = 0, .y = 0, .width = @floatFromInt(tex.width), .height = -@as(f32, @floatFromInt(tex.height)) };

    rl.DrawTexturePro(tex, src, dst, v2(0, 0), 0, ui.fade(ui.white, if (active) @as(f32, 1) else @as(f32, 0.45)));

    if (active) rl.DrawRectangleRec(.{ .x = rect.x + 8 * u, .y = rect.y + rect.height - 3 * u, .width = rect.width - 16 * u, .height = 2 * u }, ui.accent);
}

fn compactWidth(g: Game, font: rl.Font, u: f32, buf: []u8) f32 {
    const cur = g.arsenal.current();
    const spec = cur.spec();

    if (spec.mag == 0) return ui.capsWidth(font, print(buf, "{s}", .{spec.name}), 14 * u) + 12 * u;

    const reserve = ui.width(font, print(buf, "{d}", .{cur.reserve}), 22 * u);
    const mag = ui.width(theme.heavy, print(buf, "{d}", .{cur.mag}), 48 * u);

    return reserve + mag + 20 * u;
}

fn ammoCompact(g: Game, font: rl.Font, u: f32, right: f32, base: f32, buf: []u8) void {
    const cur = g.arsenal.current();
    const spec = cur.spec();
    const card_w = compactWidth(g, font, u, buf);
    const middle = base - 21 * u;

    ui.card(right - card_w - 14 * u, base - 52 * u, card_w + 28 * u, 62 * u, 0.85);

    if (spec.mag == 0) {
        ui.caps(font, print(buf, "{s}", .{spec.name}), right - card_w + 6 * u, middle - 7 * u, 14 * u, ui.fade(ui.white, 0.8));

        return;
    }

    const reserve = print(buf, "{d}", .{cur.reserve});
    const rw = ui.width(font, reserve, 22 * u);

    ui.text(font, reserve, right - rw, middle - 6 * u, 22 * u, ui.fade(ui.white, 0.55));

    const sep_x = right - rw - 10 * u;

    rl.DrawRectangleRec(.{ .x = sep_x, .y = middle - 13 * u, .width = 1.5 * u, .height = 26 * u }, ui.fade(ui.white, 0.3));

    const mag = print(buf, "{d}", .{cur.mag});
    const mw = ui.width(theme.heavy, mag, 48 * u);

    ui.text(theme.heavy, mag, sep_x - 10 * u - mw, middle - 25 * u, 48 * u, magColor(cur));
}

fn ammoWidth(g: Game, font: rl.Font, u: f32, buf: []u8) f32 {
    const cur = g.arsenal.current();
    const spec = cur.spec();
    const nm = print(buf, "{s}", .{spec.name});
    const name_w = ui.capsWidth(font, nm, 14 * u) + 12 * u;

    if (spec.mag == 0) return name_w;

    const rv = print(buf, "{d}", .{cur.reserve});
    const rvw = ui.width(font, rv, 22 * u);
    const mg = print(buf, "{d}", .{cur.mag});
    const mgw = ui.width(font, mg, 48 * u);

    return @max(name_w, rvw + mgw + 20 * u);
}

fn ammo(g: Game, font: rl.Font, u: f32, right: f32, base: f32, buf: []u8) void {
    const cur = g.arsenal.current();
    const spec = cur.spec();
    const card_w = ammoWidth(g, font, u, buf);
    const card_h: f32 = if (spec.mag > 0) 78 * u else 30 * u;

    ui.card(right - card_w - 14 * u, base - 84 * u, card_w + 28 * u, card_h, 0.85);

    if (spec.mag > 0) {
        const reserve = print(buf, "{d}", .{cur.reserve});
        const rsize = 22 * u;
        const rw = ui.width(font, reserve, rsize);

        ui.text(font, reserve, right - rw, base - rsize - 6 * u, rsize, ui.fade(ui.white, 0.55));

        const sep_x = right - rw - 10 * u;

        rl.DrawRectangleRec(.{ .x = sep_x, .y = base - 36 * u, .width = 1.5 * u, .height = 26 * u }, ui.fade(ui.white, 0.3));

        const mag = print(buf, "{d}", .{cur.mag});
        const msize = 48 * u;
        const mw = ui.width(theme.heavy, mag, msize);

        ui.text(theme.heavy, mag, sep_x - 10 * u - mw, base - msize - 2 * u, msize, magColor(cur));
    }

    const name = print(buf, "{s}", .{spec.name});
    const nsize = 14 * u;
    const nw = ui.capsWidth(font, name, nsize);
    const rc = ui.rarity[@backingInt(cur.rarity)];

    ui.caps(font, name, right - nw, base - 74 * u, nsize, ui.fade(ui.white, 0.8));
    rl.DrawCircleV(v2(right - nw - 9 * u, base - 74 * u + nsize * 0.55), 3.5 * u, rc);
}

fn topBar(g: Game, u: f32, w: f32, buf: []u8) void {
    const left = g.to_spawn + @as(u32, @intCast(g.bots.countActive()));
    const y = @round(22 * u);

    if (g.wave == 0) {
        const cells = [_]kit.Cell{.{ .text = "GET READY" }};

        kit.infoBar(@round(w / 2 - kit.infoWidth(u, &cells) / 2), y, u, &cells);

        return;
    }

    const cells = [_]kit.Cell{
        .{ .text = print(buf[0..32], "WAVE {d}", .{g.wave}) },
        .{ .text = print(buf[32..64], "{d} LEFT", .{left}) },
        .{ .text = switch (g.lives) {
            0 => "0 LIVES",
            1 => "1 LIFE",
            2 => "2 LIVES",
            else => "3 LIVES",
        }, .color = if (g.lives <= 1) kit.red else kit.cream },
        .{ .text = print(buf[64..96], "{d} PTS", .{g.score}), .color = kit.muted },
    };

    kit.infoBar(@round(w / 2 - kit.infoWidth(u, &cells) / 2), y, u, &cells);
}

fn lowAmmo(held: game_mod.Held) bool {
    const full = held.spec().mag;

    return full > 0 and held.mag <= (if (full > 1) @max(1, full / 4) else 0);
}

fn magColor(held: game_mod.Held) rl.Color {
    if (held.mag == 0) return ui.red;

    return if (lowAmmo(held)) kit.yellow else ui.white;
}

fn ammoCue(g: Game, cx: f32, cy: f32, u: f32, pad: bool) void {
    const a = g.arsenal;
    const held = a.current();

    if (g.dead > 0 or a.reloading > 0 or g.scoped() or !lowAmmo(held)) return;

    const v = theme.screenView();
    const can = held.reserve > 0;
    const key: [:0]const u8 = if (!can or touch.shown) "" else if (pad) "X" else "R";
    const label: [:0]const u8 = if (!can) (if (held.mag == 0) "NO AMMO" else "LOW AMMO") else if (touch.shown) "TAP RELOAD" else "RELOAD";
    const note: [:0]const u8 = if (can and held.mag > 0) "low ammo" else "";
    const size = v.fs(18);
    const high = v.sp(32);
    const inset = v.sp(8);
    const key_w = if (key.len > 0) high - inset else 0;
    const label_w = theme.measure(theme.heavy, label, size);
    const note_w = if (note.len > 0) theme.measure(theme.body, note, size) + v.sp(12) else 0;
    const wide = @round(inset * 3 + key_w + (if (key.len > 0) inset else 0) + label_w + note_w);
    const r: rl.Rectangle = .{ .x = @round(cx - wide / 2), .y = @round(cy + 48 * u), .width = wide, .height = high };
    const mid = r.y + high / 2;
    var x = r.x + inset * 1.5;

    kit.fill(r, kit.navy, 0.74);

    if (key.len > 0) {
        kit.fill(.{ .x = r.x + inset / 2, .y = r.y + inset / 2, .width = key_w, .height = key_w }, kit.raised, 1);
        theme.center(theme.heavy, key, r.x + inset / 2 + key_w / 2, mid, size, kit.cream);
        x = r.x + inset / 2 + key_w + inset;
    }

    theme.write(theme.heavy, label, x, mid, size, if (held.mag == 0 and !can) kit.red else kit.yellow);

    if (note.len > 0) theme.write(theme.body, note, x + label_w + v.sp(12), mid, size, kit.muted);
}

fn feed(g: Game, font: rl.Font, u: f32, w: f32, top: f32, buf: []u8) void {
    var row: f32 = 0;

    for (g.feed.items) |f| {
        if (!f.active or f.kind == .eliminated) continue;

        const line = switch (f.kind) {
            .bot_down => print(buf, "Enemy down  +{d}", .{f.value}),
            .wave_clear => print(buf, "Wave cleared  +{d}", .{f.value}),
            .ammo => print(buf, "Ammo restocked", .{}),
            .health => print(buf, "Healed  +{d}", .{f.value}),
            .weapon => print(buf, "{s} {s}", .{ weapons.rarity_names[@backingInt(f.rarity)], weapons.specs[f.weapon].name }),
            .eliminated => continue,
        };
        const size = 16 * u;
        const color = switch (f.kind) {
            .weapon => ui.rarity[@backingInt(f.rarity)],
            .bot_down, .wave_clear, .eliminated => ui.accent,
            .ammo, .health => ui.green,
        };
        const tw = ui.width(font, line, size);
        const alpha = @min(1, f.life * 2);
        const slide = (1 - math01(f.life * 4)) * 0;
        const y = top + row * 34 * u;
        const bw = tw + 30 * u;
        const clear = if (touch.shown) touch.feedRight(w, @floatFromInt(rl.GetScreenHeight())) else null;
        const bx = (clear orelse w - 36 * u) - bw + slide;

        ui.card(bx, y, bw, 28 * u, alpha);
        rl.DrawRectangleRec(.{ .x = bx, .y = y + 6 * u, .width = 2 * u, .height = 16 * u }, ui.fade(color, alpha));
        ui.text(font, line, bx + 16 * u, y + 6 * u, size, ui.fade(ui.white, alpha * 0.92));
        row += 1;
    }
}

fn eliminated(g: Game, u: f32, cx: f32, cy: f32, buf: []u8) void {
    const v = theme.screenView();
    const word: [:0]const u8 = "ELIMINATED";
    const size = @round(v.fs(24));
    const cap = theme.capHeight(theme.heavy, size);
    const tall = cap + v.sp(24);
    var y = @round(cy + 150 * u);

    for (g.feed.items) |f| {
        if (!f.active or f.kind != .eliminated) continue;

        const name = print(buf, "{s}", .{shared.net.nameSlice(&f.name)});
        const lead = theme.measure(theme.heavy, word, size);
        const gap = v.sp(12);
        const wide = @round(lead + gap + theme.measure(theme.heavy, name, size) + v.sp(48));
        const age = game_mod.eliminated_life - f.life;
        const alpha = math01(f.life * 3) * math01(age * 12);
        const pop = 1 - math01(age * 7);
        const r: rl.Rectangle = .{ .x = @round(cx - wide / 2), .y = y + @round(pop * pop * v.sp(16)), .width = wide, .height = tall };
        const x = r.x + v.sp(24);
        const mid = r.y + tall / 2;

        theme.round(r, v.sp(12), theme.fade(theme.night, 0.84 * alpha));
        theme.write(theme.heavy, word, x, mid, size, theme.fade(theme.coral, alpha));
        theme.write(theme.heavy, name, x + lead + gap, mid, size, theme.fade(theme.cream, alpha));
        y += tall + v.sp(8);
    }
}

fn banner(g: Game, font: rl.Font, u: f32, cx: f32, h: f32, buf: []u8) void {
    if (g.banner <= 0) return;

    const line = switch (g.banner_kind) {
        .none => return,
        .wave_start => print(buf, "WAVE {d}", .{g.wave}),
        .wave_clear => print(buf, "WAVE {d} CLEARED", .{g.wave}),
        .erased => print(buf, "DOWN  BACK IN {d:.1}", .{@max(0, g.dead)}),
    };
    const sub: [:0]const u8 = switch (g.banner_kind) {
        .wave_start => "INCOMING",
        .wave_clear => "WELL DONE",
        else => "",
    };
    const color = switch (g.banner_kind) {
        .erased => ui.red,
        .wave_clear => ui.green,
        else => ui.accent,
    };
    const alpha = @min(1, g.banner * 2);
    const rise = (1 - alpha) * 10 * u;
    const size = 46 * u;
    const tw = ui.capsWidth(font, line, size);
    const y = h * 0.22 + rise;

    if (sub.len > 0) {
        const ss = 13 * u;
        const sw = ui.capsWidth(font, sub, ss);

        ui.caps(font, sub, cx - sw / 2, y - 22 * u, ss, ui.fade(color, alpha));
    }

    rl.DrawTextEx(font, line.ptr, v2(cx - tw / 2, y + 2 * u), size, size * 0.14, ui.fade(ui.ink, alpha * 0.35));
    ui.caps(font, line, cx - tw / 2, y, size, ui.fade(ui.white, alpha));

    const lw = 60 * u;
    const ly = y + size * 0.55;

    rl.DrawRectangleRec(.{ .x = cx - tw / 2 - lw - 18 * u, .y = ly, .width = lw, .height = 2 * u }, ui.fade(color, alpha * 0.8));
    rl.DrawRectangleRec(.{ .x = cx + tw / 2 + 18 * u, .y = ly, .width = lw, .height = 2 * u }, ui.fade(color, alpha * 0.8));
}

fn prompt(g: Game, font: rl.Font, u: f32, cx: f32, cy: f32, pad: bool, buf: []u8) void {
    const index = g.near_drop orelse return;
    const d = g.drops.items[index];

    if (!d.active or g.dead > 0) return;

    const spec = d.held.spec();
    const color = ui.rarity[@backingInt(d.held.rarity)];
    const key: [:0]const u8 = if (pad) "X" else "E";
    const verb: [:0]const u8 = if (pad) "HOLD" else "PICK UP";

    interact(font, u, cx, cy + 90 * u, key, verb, print(buf, "{s}", .{spec.name}), color);
}

const Key = struct { k: [:0]const u8, a: [:0]const u8 };

const wheel_keys = [_]Key{
    .{ .k = "W", .a = "Gas" },       .{ .k = "S", .a = "Brake" },       .{ .k = "Space", .a = "Handbrake" },
    .{ .k = "Shift", .a = "Boost" }, .{ .k = "H", .a = "Horn" },        .{ .k = "C", .a = "Camera" },
    .{ .k = "R", .a = "Reset" },     .{ .k = "Ctrl 1-4", .a = "Seat" }, .{ .k = "F", .a = "Exit" },
};

const wheel_pad = [_]Key{
    .{ .k = "RT", .a = "Gas" },       .{ .k = "LT", .a = "Brake" },  .{ .k = "A", .a = "Handbrake" },
    .{ .k = "B", .a = "Boost" },      .{ .k = "Down", .a = "Horn" }, .{ .k = "Up", .a = "Camera" },
    .{ .k = "Hold Y", .a = "Reset" }, .{ .k = "R3", .a = "Seat" },   .{ .k = "Y", .a = "Exit" },
};

const ride_keys = [_]Key{ .{ .k = "Ctrl 1-4", .a = "Seat" }, .{ .k = "F", .a = "Exit" } };

const ride_pad = [_]Key{ .{ .k = "R3", .a = "Seat" }, .{ .k = "Y", .a = "Exit" } };

fn driveKeys(font: rl.Font, u: f32, w: f32, h: f32, pad: bool, wheel: bool, ride: Ride) void {
    const keys: []const Key = if (ride != .none) raceKeys(pad, ride) else if (wheel) (if (pad) &wheel_pad else &wheel_keys) else if (pad) &ride_pad else &ride_keys;
    const ks = 13 * u;
    const ls = 12 * u;
    const gap = 18 * u;
    const pad_x = 14 * u;
    const ph = 34 * u;
    var total: f32 = pad_x * 2 - gap;

    for (keys) |key| total += @max(ks * 1.4, ui.width(font, key.k, ks) + ks * 0.8) + 8 * u + ui.capsWidth(font, key.a, ls) + gap;

    const right = w - 36 * u;
    const x0 = if (wheel) right - total else w / 2 - total / 2;
    const y = h - 36 * u - ph;
    var x = x0 + pad_x;

    ui.card(x0, y, total, ph, 0.85);

    for (keys) |key| {
        const kw = ui.keycap(font, key.k, x, y + (ph - ks * 1.4) / 2, ks, 1);

        x += kw + 8 * u;
        ui.caps(font, key.a, x, y + (ph - ls) / 2 - 1 * u, ls, ui.fade(ui.white, 0.6));
        x += ui.capsWidth(font, key.a, ls) + gap;
    }
}

pub fn interact(font: rl.Font, u: f32, cx: f32, y: f32, key: [:0]const u8, verb: [:0]const u8, name: [:0]const u8, color: rl.Color) void {
    const label: [:0]const u8 = if (touch.shown) "TAP" else key;
    const ks = 14 * u;
    const vs = 12 * u;
    const ns = 18 * u;
    const kw = @max(ks * 1.4, ui.width(font, label, ks) + ks * 0.8);
    const vw = ui.capsWidth(font, verb, vs);
    const nw = ui.width(font, name, ns);
    const pw = 14 * u + kw + 12 * u + vw + 10 * u + nw + 18 * u;
    const ph = 40 * u;
    const x = cx - pw / 2;

    ui.card(x, y, pw, ph, 1);
    _ = ui.keycap(font, label, x + 14 * u, y + (ph - ks * 1.4) / 2, ks, 1);
    ui.caps(font, verb, x + 14 * u + kw + 12 * u, y + (ph - vs) / 2 - 1 * u, vs, ui.fade(ui.white, 0.6));
    ui.text(font, name, x + 14 * u + kw + 12 * u + vw + 10 * u, y + (ph - ns) / 2 - 1 * u, ns, ui.white);
    rl.DrawRectangleRec(.{ .x = x + 12 * u, .y = y + ph - 2 * u, .width = pw - 24 * u, .height = 2 * u }, color);
}

fn pause(pad: bool, ride: Ride) void {
    if (menu.showing) return;

    const v = theme.view();
    const l = menu.pauseLayout();
    const touching = v.touch and !pad;

    left_edge = l.panel.x + l.panel.width + v.sp(32);
    kit.fill(.{ .x = 0, .y = 0, .width = v.w, .height = v.h }, kit.navy, 0.66);

    if (asking) return;

    const Bind = Key;
    const keyboard = [_]Bind{
        .{ .k = "WASD", .a = "Move" },      .{ .k = "Space", .a = "Jump" },
        .{ .k = "LMB", .a = "Shoot" },      .{ .k = "RMB", .a = "Aim" },
        .{ .k = "1-4", .a = "Guns" },       .{ .k = "5", .a = "Knife" },
        .{ .k = "R", .a = "Reload" },       .{ .k = "G", .a = "Grenade" },
        .{ .k = "E", .a = "Pick up" },      .{ .k = "T", .a = "Throw gun" },
        .{ .k = "Esc", .a = "Free mouse" },
    };
    const controller = [_]Bind{
        .{ .k = "LS", .a = "Move" },        .{ .k = "RS", .a = "Look" },
        .{ .k = "RT", .a = "Shoot" },       .{ .k = "LT", .a = "Aim" },
        .{ .k = "A", .a = "Jump" },         .{ .k = "X", .a = "Reload" },
        .{ .k = "RB", .a = "Grenade" },     .{ .k = "LB", .a = "Last weapon" },
        .{ .k = "B", .a = "Knife" },        .{ .k = "Hold X", .a = "Pick up" },
        .{ .k = "Start", .a = "Pause" },    .{ .k = "D-pad", .a = "Guns" },
        .{ .k = "Down", .a = "Throw gun" }, .{ .k = "L3", .a = "Sprint" },
        .{ .k = "Back", .a = "Scores" },
    };
    const how: [:0]const u8 = if (pad) "Press Start to play" else if (touching) "Tap anywhere to play" else "Click anywhere to play";
    const x = l.play.x;

    kit.edged(l.panel, kit.dialogRadius(v), l.edge, kit.red, kit.navy, 0.96);
    theme.writeInk(theme.heavy, "PAUSED", x, l.title, theme.fitInk(theme.heavy, "PAUSED", l.title_size, l.play.width), kit.cream);
    theme.writeInk(theme.body, how, x, l.how, theme.fitInk(theme.body, how, l.how_size, l.play.width), kit.muted);
    menu.drawResume();

    if (touching) return;

    const binds: []const Bind = if (ride == .bike) (if (pad) &bike_pad_list else &bike_list) else if (ride != .none) raceKeys(pad, ride) else if (pad) &controller else &keyboard;
    const cols: usize = if (binds.len > 15) 4 else 3;
    const rows: f32 = @floatFromInt((binds.len + cols - 1) / cols);
    const inset = kit.pad(v);
    const gap = kit.gap(v);
    const key_h = v.sp(40);
    const from = left_edge.?;
    const ks = v.fs(22);
    const label_size = v.fs(26);
    var kw = v.sp(72);
    var longest: [4]f32 = @splat(0);

    for (binds, 0..) |b, i| {
        kw = @max(kw, v.up(theme.inkWidth(theme.heavy, b.k, ks)) + v.sp(24));
        longest[i % cols] = @max(longest[i % cols], @ceil(theme.inkWidth(theme.body, b.a, label_size)));
    }

    const across: f32 = @floatFromInt(cols);
    var natural = inset * 2 + inset * (across - 1);

    for (longest[0..cols]) |w| natural += kw + gap + w;

    const excess = @ceil(@max(0, natural - (v.right - from)) / across);
    const wide = natural - excess * across;
    const high = inset * 2 + rows * key_h + (rows - 1) * gap;
    const card: rl.Rectangle = .{ .x = @round(from + (v.right - from - wide) / 2), .y = @round(v.top + (v.height() - high) / 2), .width = wide, .height = high };

    kit.rounded(card, kit.dialogRadius(v), kit.navy, 0.96);

    var bx = card.x + inset;

    for (0..cols) |col| {
        const room = longest[col] - excess;
        var at = col;
        var by = card.y + inset;

        while (at < binds.len) : (at += cols) {
            const b = binds[at];
            const mid = by + key_h / 2;

            kit.rounded(.{ .x = bx, .y = by, .width = kw, .height = key_h }, kit.radius(v), kit.raised, 1);
            theme.centerInk(theme.heavy, b.k, bx + kw / 2, mid, ks, kit.cream);
            theme.writeInk(theme.body, b.a, bx + kw + gap, mid, theme.fitInk(theme.body, b.a, label_size, room), kit.cream);
            by += key_h + gap;
        }

        bx += kw + gap + room + inset;
    }
}

fn speedLines(w: f32, h: f32, u: f32, k: f32) void {
    const t: f32 = @floatCast(rl.GetTime());
    const cx = w / 2;
    const cy = h / 2;
    const reach = @sqrt(cx * cx + cy * cy);
    var i: f32 = 0;

    while (i < 42) : (i += 1) {
        const seed = @sin(i * 12.9898) * 43758.5453;
        const r0 = seed - @floor(seed);
        const ang = i / 42 * std.math.tau + r0 * 0.3;
        const phase = @mod(t * (1.6 + r0 * 1.8) + r0 * 7, 1);
        const start = reach * (0.52 + phase * 0.42);
        const len = reach * (0.06 + 0.1 * math01(k)) * (0.6 + r0);
        const dx = @cos(ang);
        const dy = @sin(ang);
        const a = (1 - phase) * 0.55 * math01(k * 1.3);

        rl.DrawLineEx(.{ .x = cx + dx * start, .y = cy + dy * start }, .{ .x = cx + dx * (start + len), .y = cy + dy * (start + len) }, (1.5 + r0 * 2) * u, ui.fade(ui.rgba(210, 235, 255, 255), a));
    }
}

pub fn vehicleStatus(g: Game, font: rl.Font, pad: bool) void {
    const driving = @import("driving.zig");
    const vehicle = shared.vehicle;
    const w: f32 = @floatFromInt(rl.GetScreenWidth());
    const h: f32 = @floatFromInt(rl.GetScreenHeight());
    const u = @min(h / 900, w / 1500);
    var buf: [64]u8 = undefined;

    if (driving.current(&g)) |v| {
        const s = v.spec();
        const x = if (touch.shown) w / 2 - 160 * u else if (g.racing) 54 * u else 40 * u;
        const floor = h - theme.bottomInset();
        const base = if (!touch.shown) h - 118 * u else if (g.racing) floor - 36 * u else dockBase(w, h, u) - 74 * u;
        const kmh = print(&buf, "{d}", .{@as(u32, @intFromFloat(@abs(v.speed) * 3.6))});
        const size = 40 * u;
        const nw = ui.width(font, kmh, size);
        const bar_x = x + @max(nw, 60 * u) + 16 * u;
        const bar_w = 200 * u;
        const bar_h = 7 * u;
        const bar_y = base - 14 * u;
        const frac = math01(v.hp / s.hp);
        const low = frac < 0.3;
        const segs: f32 = 4;
        const gap = 3 * u;
        const seg_w = (bar_w - gap * (segs - 1)) / segs;
        var i: f32 = 0;

        if (touch.shown or g.racing) ui.card(x - 14 * u, base - 44 * u, @max(nw, 60 * u) + bar_w + 82 * u, 68 * u, 0.85);

        ui.text(font, kmh, x, base - size, size, ui.white);
        ui.text(font, "KM/H", x, base + 2 * u, 13 * u, ui.fade(ui.white, 0.6));

        if (!g.racing) {
            while (i < segs) : (i += 1) {
                const sx = bar_x + i * (seg_w + gap);
                const fill = math01(frac * segs - i);

                rl.DrawRectangleRec(.{ .x = sx, .y = bar_y, .width = seg_w, .height = bar_h }, ui.fade(ui.ink, 0.45));

                if (fill > 0) rl.DrawRectangleRec(.{ .x = sx, .y = bar_y, .width = seg_w * fill, .height = bar_h }, if (low) ui.red else ui.rgba(255, 196, 90, 255));
            }
        }

        ui.text(font, s.name, bar_x, bar_y - 22 * u, 15 * u, ui.fade(ui.white, 0.6));

        const ny = bar_y + 13 * u;
        const nh = 6 * u;
        const glow = if (v.boosting) 0.5 + 0.5 * @sin(@as(f32, @floatCast(rl.GetTime())) * 30) else 0;
        const blue = ui.rgba(90, 190, 255, 255);

        if (g.racing) {
            if (!touch.shown) driveKeys(font, u, w, h, pad, driving.driver(), rideOf(g));

            return;
        }

        rl.DrawRectangleRounded(.{ .x = bar_x, .y = ny, .width = bar_w, .height = nh }, 1, 6, ui.fade(ui.ink, 0.45));

        if (v.nitro > 0.01) rl.DrawRectangleRounded(.{ .x = bar_x, .y = ny, .width = bar_w * math01(v.nitro), .height = nh }, 1, 6, if (v.nitro >= 0.999) ui.rgba(150, 220, 255, 255) else blue);

        if (v.boosting) rl.DrawRectangleRounded(.{ .x = bar_x - 2 * u, .y = ny - 2 * u, .width = bar_w * math01(v.nitro) + 4 * u, .height = nh + 4 * u }, 1, 6, ui.fade(blue, 0.25 * glow));

        ui.text(font, "NITRO", bar_x + bar_w + 8 * u, ny - 3 * u, 12 * u, ui.fade(blue, if (v.nitro >= 0.999) 1 else 0.7));

        if (v.boosting) speedLines(w, h, u, @abs(v.speed) / @max(v.topSpeed(), 1));

        if (!touch.shown) driveKeys(font, u, w, h, pad, driving.driver(), rideOf(g));

        return;
    }

    if (g.dead > 0) return;

    const at = g.player.center();

    for (g.vehicles) |v| {
        if (!v.alive() or !vehicle.usableBy(at, v) or !vehicle.inView(at, g.yaw, v)) continue;

        interact(font, u, w / 2, h / 2 + 90 * u, if (pad) "Y" else "F", "ENTER", print(&buf, "{s}", .{v.spec().name}), ui.accent);

        return;
    }
}
