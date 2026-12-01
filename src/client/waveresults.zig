const std = @import("std");
const rl = @import("raylib");
const shared = @import("shared");
const assets = @import("assets.zig");
const settings = @import("settings.zig");
const theme = @import("theme.zig");
const kit = @import("kit.zig");
const pads = @import("pads.zig");
const game_mod = @import("game.zig");

const Game = game_mod.Game;
const Map = shared.terrain.Map;
const print = std.fmt.bufPrintSentinel;

pub const Action = enum { none, again, menu };

pub const Record = struct { wave: u32 = 0, score: u32 = 0, kills: u32 = 0 };

const map_count = @typeInfo(Map).@"enum".field_names.len;

var records: [map_count]Record = @splat(.{});
var loaded = false;
var path_buf: [512]u8 = undefined;
var shown_for: f32 = -1;
var fresh_best = false;
var previous: Record = .{};
var since: f64 = 0;
var seen: f64 = 0;

fn path() ?[:0]const u8 {
    if (assets.mobile) return "waves.ini";

    const base = settings.configPath() orelse return null;
    const cut = std.mem.lastIndexOfAny(u8, base, "/\\") orelse return null;

    return std.fmt.bufPrintSentinel(&path_buf, "{s}waves.ini", .{base[0 .. cut + 1]}, 0) catch null;
}

fn readPath() ?[:0]const u8 {
    if (assets.mobile) return "/data/data/com.dronefire.game/files/waves.ini";

    return path();
}

fn load() void {
    loaded = true;

    const file = readPath() orelse return;

    if (!rl.FileExists(file.ptr)) return;

    const data = rl.LoadFileText(file.ptr);

    if (data == null) return;

    defer rl.UnloadFileText(data);

    const text: [*:0]const u8 = @ptrCast(data);
    var lines = std.mem.splitScalar(u8, std.mem.sliceTo(text, 0), '\n');

    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \r\t");
        const eq = std.mem.indexOfScalar(u8, line, '=') orelse continue;
        const m = std.meta.stringToEnum(Map, line[0..eq]) orelse continue;
        var parts = std.mem.splitScalar(u8, line[eq + 1 ..], ',');
        const r = &records[@intFromEnum(m)];

        r.wave = std.fmt.parseInt(u32, parts.next() orelse "0", 10) catch 0;
        r.score = std.fmt.parseInt(u32, parts.next() orelse "0", 10) catch 0;
        r.kills = std.fmt.parseInt(u32, parts.next() orelse "0", 10) catch 0;
    }
}

fn save() void {
    if (settings.frozen) return;

    const file = path() orelse return;
    var buf: [1024]u8 = undefined;
    var len: usize = 0;

    for (records, 0..) |r, i| {
        if (r.wave == 0 and r.score == 0) continue;

        const line = std.fmt.bufPrint(buf[len..], "{s}={d},{d},{d}\n", .{ @tagName(@as(Map, @enumFromInt(i))), r.wave, r.score, r.kills }) catch return;

        len += line.len;
    }

    if (len >= buf.len) return;

    buf[len] = 0;
    _ = rl.SaveFileText(file.ptr, @ptrCast(&buf));
}

pub fn best(m: Map) Record {
    if (!loaded) load();

    return records[@intFromEnum(m)];
}

fn submit(g: Game) void {
    if (!loaded) load();

    const r = &records[@intFromEnum(shared.terrain.current)];

    previous = r.*;
    fresh_best = g.score > r.score or (g.score == r.score and g.wave > r.wave);

    if (!fresh_best) return;

    r.* = .{ .wave = g.wave, .score = g.score, .kills = g.kills };
    save();
}

fn clock(buf: []u8, seconds: f32) [:0]const u8 {
    const s: u32 = @intFromFloat(@max(0, seconds));

    return print(buf, "{d}:{d:0>2}", .{ s / 60, s % 60 }, 0) catch "";
}

pub fn draw(g: Game, pad: bool) Action {
    if (shown_for != g.run_start) {
        shown_for = g.run_start;
        submit(g);
    }

    const v = theme.view();
    const now = rl.GetTime();

    if (now - seen > 0.25) since = now;

    seen = now;

    const ready = now - since > 0.6;
    const pad_px = kit.pad(v);
    const gap = kit.gap(v);
    const title_size = v.fs(40);
    const sub_size = v.fs(20);
    const score_size = v.fs(22);
    const title_cap = theme.capHeight(theme.heavy, title_size);
    const sub_cap = theme.capHeight(theme.body, sub_size);
    const card_h = kit.statHeight(v);
    const best_h = pad_px * 2 + theme.capHeight(theme.heavy, score_size);
    const buttons_h = v.up(v.tap(64));
    const card_w = @floor((v.down(@min(v.sp(860), v.width())) - pad_px * 2 - gap * 3) / 4);
    const inner = card_w * 4 + gap * 3;
    const width = inner + pad_px * 2;
    const height = pad_px + title_cap + gap + sub_cap + gap + card_h + gap + best_h + gap + buttons_h + pad_px;
    const r: rl.Rectangle = .{ .x = @round(v.cx() - width / 2), .y = @round((v.h - height) / 2), .width = width, .height = height };
    const left = r.x + pad_px;
    const right = left + inner;
    const record = if (fresh_best) previous else best(shared.terrain.current);
    const record_label: [:0]const u8 = if (fresh_best) "Previous best" else "Best here";
    var bufs: [6][48]u8 = undefined;

    kit.shade(1);
    kit.dialog(r, 0.97);

    const head = theme.reveal(0);
    const title_top = r.y + pad_px;
    const sub_top = title_top + title_cap + gap;

    theme.writeInk(theme.heavy, "RUN OVER", left, title_top + title_cap / 2, title_size, theme.fade(kit.cream, head.a));
    theme.writeInk(theme.body, print(&bufs[0], "All {d} lives lost", .{game_mod.run_lives}, 0) catch "", left, sub_top + sub_cap / 2, sub_size, theme.fade(kit.muted, head.a));

    if (fresh_best) theme.writeInkRight(theme.heavy, "NEW BEST", right, title_top + theme.capHeight(theme.heavy, v.fs(24)) / 2, v.fs(24), theme.fade(kit.yellow, head.a));

    const stats = [_]kit.Stat{
        .{ .label = "Wave reached", .value = print(&bufs[1], "{d}", .{g.wave}, 0) catch "", .icon = .flag },
        .{ .label = "Kills", .value = print(&bufs[2], "{d}", .{g.kills}, 0) catch "", .icon = .target },
        .{ .label = "Accuracy", .value = print(&bufs[3], "{d}%", .{g.accuracy()}, 0) catch "", .icon = .crosshair },
        .{ .label = "Time", .value = clock(&bufs[4], g.run_time), .icon = .clock },
    };
    const card_y = sub_top + sub_cap + gap;

    for (stats, 0..) |s, i| {
        const e = theme.reveal(@floatFromInt(i + 1));
        const at = e.move(.{ .x = left + (card_w + gap) * @as(f32, @floatFromInt(i)), .y = card_y, .width = card_w, .height = card_h });

        kit.stat(at, s, e.a);
    }

    const row: rl.Rectangle = .{ .x = left, .y = card_y + card_h + gap, .width = inner, .height = best_h };
    const mid = row.y + row.height / 2;
    const score_text = print(&bufs[5], "Score {d}", .{g.score}, 0) catch "";
    var best_buf: [64]u8 = undefined;
    const best_text = if (record.wave > 0) print(&best_buf, "{s}  wave {d}  /  {d} pts", .{ record_label, record.wave, record.score }, 0) catch "" else "";

    kit.panel(row, 1);

    if (best_text.len == 0) {
        theme.centerInk(theme.heavy, score_text, row.x + row.width / 2, mid, score_size, kit.cream);
    } else {
        theme.writeInk(theme.heavy, score_text, row.x + pad_px, mid, score_size, kit.cream);
        theme.writeInkRight(theme.body, best_text, row.x + row.width - pad_px, mid, v.fs(22), kit.muted);
    }

    const button_y = row.y + row.height + gap;
    const button_w = (inner - gap) / 2;
    const labels = [_][:0]const u8{ "PLAY AGAIN", "MAIN MENU" };
    const keys = [_][:0]const u8{ "ENTER", "ESC" };
    const pad_keys = [_][:0]const u8{ "A", "B" };
    const actions = [_]Action{ .again, .menu };
    var action: Action = .none;

    for (labels, actions, 0..) |label, act, i| {
        const e = theme.reveal(@floatFromInt(i + 5));
        const face = e.move(.{ .x = left + (button_w + gap) * @as(f32, @floatFromInt(i)), .y = button_y, .width = button_w, .height = buttons_h });
        const click = kit.button(theme.tag("waveresult", i), face, "", .{ .primary = i == 0 }, e.a);
        const keyed = v.keyed() or pad;
        const hint = if (pad) pad_keys[i] else keys[i];
        const ks = v.fs(16);
        const key_h = v.sp(28);
        const key_w = if (keyed) @max(key_h, @round(theme.inkWidth(theme.heavy, hint, ks)) + v.sp(16)) else 0;
        const between = if (keyed) gap else 0;
        const size = theme.fitInk(theme.heavy, label, v.fs(26), face.width - key_w - between - pad_px * 2);
        const text_w = theme.inkWidth(theme.heavy, label, size);
        const x = @round(face.x + (face.width - text_w - between - key_w) / 2);
        const cy = face.y + face.height / 2;

        theme.writeInk(theme.heavy, label, x, cy, size, theme.fade(kit.cream, e.a));

        if (keyed) {
            const key: rl.Rectangle = .{ .x = @round(x + text_w + between), .y = @round(cy - key_h / 2), .width = key_w, .height = key_h };

            kit.rounded(key, @round(kit.radius(v) * 0.75), kit.dusk, 0.4 * e.a);
            theme.centerInk(theme.heavy, hint, key.x + key_w / 2, cy, ks, theme.fade(kit.cream, e.a));
        }

        if (click and ready) action = act;
    }

    if (!ready) return .none;

    if (rl.IsKeyPressed(rl.KEY_ENTER) or rl.IsKeyPressed(rl.KEY_SPACE)) action = .again;

    if (rl.IsKeyPressed(rl.KEY_ESCAPE) or rl.IsKeyPressed(rl.KEY_BACK)) action = .menu;

    if (pads.find()) |id| {
        if (rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_RIGHT_FACE_DOWN)) action = .again;
        if (rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_RIGHT_FACE_RIGHT)) action = .menu;
    }

    return action;
}
