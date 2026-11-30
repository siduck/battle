const std = @import("std");
const builtin = @import("builtin");
const rl = @import("raylib");
const shared = @import("shared");
const net = @import("net.zig");
const mapselect = @import("mapselect.zig");
const game_mod = @import("game.zig");
const audio = @import("audio.zig");
const theme = @import("theme.zig");
const backdrop = @import("backdrop.zig");
const menustage = @import("menustage.zig");
const homeview = @import("homeview.zig");
const leaderboard_data = @import("leaderboard.zig");
const menu_mod = @import("menu.zig");
const app = @import("main.zig");
const profile = @import("profile.zig");
const profileview = @import("profileview.zig");
const leaderboardview = @import("leaderboardview.zig");
const loadout_mod = @import("loadout.zig");
const icons_mod = @import("icons.zig");
const soldier = @import("soldier.zig");
const settings = @import("settings.zig");
const kit = @import("kit.zig");

const Map = shared.terrain.Map;
const net_shared = shared.net;
const View = theme.View;

const Screen = enum { home, difficulty, name, online, join, connecting, code, profile, leaderboard, loadout };

const Option = struct {
    name: [:0]const u8,
    note: [:0]const u8,
    art: Art,
};

const Art = union(enum) {
    bars: usize,
    icon: theme.Icon,
};

const difficulty_options = [_]Option{
    .{ .name = "EASY", .note = "Slow bots, loose aim", .art = .{ .bars = 1 } },
    .{ .name = "NORMAL", .note = "The usual fight", .art = .{ .bars = 2 } },
    .{ .name = "HARD", .note = "Fast, tough and accurate", .art = .{ .bars = 3 } },
};

const online_options = [_]Option{
    .{ .name = "CREATE ROOM", .note = "Pick a map, share the code", .art = .{ .icon = .flag } },
    .{ .name = "JOIN ROOM", .note = "Type a friend's 3 digit code", .art = .{ .icon = .join } },
};

const keypad = [_][:0]const u8{ "1", "2", "3", "4", "5", "6", "7", "8", "9", "DEL", "0", "JOIN" };

const KeyAction = enum { char, shift, space, erase, done };

const Key = struct {
    label: [:0]const u8,
    row: u8,
    col: u8,
    span: u8 = 1,
    action: KeyAction = .char,
};

const key_rows = [_][]const u8{ "1234567890", "QWERTYUIOP", "ASDFGHJKL-", "ZXCVBNM._!" };
const key_cols = 10;

const keyboard = blk: {
    var keys: [44]Key = undefined;
    var n: usize = 0;

    for (key_rows, 0..) |row, r| {
        for (row, 0..) |ch, col| {
            keys[n] = .{ .label = &[_:0]u8{ch}, .row = @intCast(r), .col = @intCast(col) };
            n += 1;
        }
    }

    keys[n] = .{ .label = "SHIFT", .row = 4, .col = 0, .span = 2, .action = .shift };
    keys[n + 1] = .{ .label = "SPACE", .row = 4, .col = 2, .span = 4, .action = .space };
    keys[n + 2] = .{ .label = "DEL", .row = 4, .col = 6, .span = 2, .action = .erase };
    keys[n + 3] = .{ .label = "DONE", .row = 4, .col = 8, .span = 2, .action = .done };

    break :blk keys;
};

const done_key = keyboard.len - 1;

const pass_cap = 32;

const NameEntry = struct {
    text: [net_shared.name_len]u8 = @splat(0),
    len: usize = 0,
    pass: [pass_cap]u8 = @splat(0),
    pass_len: usize = 0,
    field: u8 = 0,
    upper: bool = true,
    focus: usize = 0,
    age: f32 = 0,

    const Slot = struct { buf: []u8, len: *usize };

    fn slot(e: *NameEntry) Slot {
        return if (e.field == 0) .{ .buf = &e.text, .len = &e.len } else .{ .buf = &e.pass, .len = &e.pass_len };
    }

    fn load(e: *NameEntry) void {
        const n = net.defaultName();
        const p = net.passwordText();

        e.text = n;
        e.len = net_shared.nameSlice(&n).len;
        e.pass = @splat(0);
        e.pass_len = @min(p.len, pass_cap);
        @memcpy(e.pass[0..e.pass_len], p[0..e.pass_len]);
        e.focus = done_key;
        e.age = 0;
        e.select(if (e.len >= 2 and e.pass_len == 0) 1 else 0);
    }

    fn select(e: *NameEntry, field: u8) void {
        e.field = field;
        e.upper = false;
    }

    fn shift(e: *NameEntry) void {
        e.upper = e.field != 0 and !e.upper;
    }

    fn put(e: *NameEntry, ch: u8) void {
        const s = e.slot();

        if (s.len.* >= s.buf.len or ch < 32 or ch >= 127) return;

        if (e.field == 0 and ch == ' ' and e.len == 0) return;

        var c = ch;

        if (std.ascii.isAlphabetic(c)) c = if (e.upper and e.field != 0) std.ascii.toUpper(c) else std.ascii.toLower(c);

        s.buf[s.len.*] = c;
        s.len.* += 1;

        if (std.ascii.isAlphabetic(c)) e.upper = false;
    }

    fn typed(e: *NameEntry, ch: u8) void {
        const s = e.slot();

        if (s.len.* >= s.buf.len or ch < 32 or ch >= 127) return;

        if (e.field == 0 and ch == ' ' and e.len == 0) return;

        s.buf[s.len.*] = if (e.field == 0) std.ascii.toLower(ch) else ch;
        s.len.* += 1;
        e.upper = false;
    }

    fn erase(e: *NameEntry) void {
        const s = e.slot();

        if (s.len.* == 0) return;

        s.len.* -= 1;
        s.buf[s.len.*] = 0;
    }

    fn nameOk(e: NameEntry) bool {
        return std.mem.trim(u8, e.text[0..e.len], " ").len >= 2;
    }

    fn ready(e: NameEntry) bool {
        return e.nameOk() and e.pass_len >= shared.login.pass_min;
    }

    fn move(e: *NameEntry, dx: i32, dy: i32) void {
        const k = keyboard[e.focus];

        if (dx != 0) {
            var i: i32 = @intCast(e.focus);

            while (true) {
                i = @mod(i + dx, @as(i32, keyboard.len));

                if (keyboard[@intCast(i)].row == k.row) break;
            }

            e.focus = @intCast(i);
        }

        if (dy != 0) {
            const rows: i32 = key_rows.len + 1;
            const row: u8 = @intCast(@mod(@as(i32, k.row) + dy, rows));
            const center = @as(f32, @floatFromInt(k.col)) + @as(f32, @floatFromInt(k.span)) / 2;

            for (keyboard, 0..) |o, i| {
                if (o.row != row) continue;

                if (center >= @as(f32, @floatFromInt(o.col)) and center < @as(f32, @floatFromInt(o.col + o.span))) {
                    e.focus = i;

                    return;
                }
            }
        }
    }

    fn press(e: *NameEntry, i: usize) bool {
        const k = keyboard[i];

        switch (k.action) {
            .char => e.put(k.label[0]),
            .shift => e.shift(),
            .space => e.put(' '),
            .erase => e.erase(),
            .done => {
                if (e.ready()) return true;

                e.select(if (e.nameOk()) 1 else 0);
            },
        }

        return false;
    }
};

const Input = struct {
    dx: i32 = 0,
    dy: i32 = 0,
    ok: bool = false,
    back: bool = false,
    erase: bool = false,
    digit: ?u8 = null,
    enter: bool = false,
    start: bool = false,
    shift: bool = false,
};

var cool: f32 = 0;
var name_draw: [32]u8 = undefined;

fn padId() ?c_int {
    return @import("pads.zig").find();
}

fn stageNudge() f32 {
    var by: f32 = 0;

    if (rl.IsKeyDown(rl.KEY_Q)) by -= 1;
    if (rl.IsKeyDown(rl.KEY_E)) by += 1;

    if (padId()) |id| {
        if (rl.IsGamepadButtonDown(id, rl.GAMEPAD_BUTTON_LEFT_TRIGGER_1)) by -= 1;
        if (rl.IsGamepadButtonDown(id, rl.GAMEPAD_BUTTON_RIGHT_TRIGGER_1)) by += 1;
    }

    return by;
}

fn readInput(dt: f32, typing: bool) Input {
    var in: Input = .{};

    cool = @max(0, cool - dt);

    if (rl.IsKeyPressed(rl.KEY_RIGHT) or (!typing and rl.IsKeyPressed(rl.KEY_D))) in.dx = 1;
    if (rl.IsKeyPressed(rl.KEY_LEFT) or (!typing and rl.IsKeyPressed(rl.KEY_A))) in.dx = -1;
    if (rl.IsKeyPressed(rl.KEY_DOWN) or (!typing and rl.IsKeyPressed(rl.KEY_S))) in.dy = 1;
    if (rl.IsKeyPressed(rl.KEY_UP) or (!typing and rl.IsKeyPressed(rl.KEY_W))) in.dy = -1;
    if (rl.IsKeyPressed(rl.KEY_ENTER) or rl.IsKeyPressed(rl.KEY_KP_ENTER) or (!typing and rl.IsKeyPressed(rl.KEY_SPACE))) in.ok = true;
    if (rl.IsKeyPressed(rl.KEY_ENTER) or rl.IsKeyPressed(rl.KEY_KP_ENTER)) in.enter = true;
    if (rl.IsKeyPressed(rl.KEY_ESCAPE) or rl.IsKeyPressed(rl.KEY_BACK)) in.back = true;
    if (rl.IsKeyPressed(rl.KEY_BACKSPACE) or rl.IsKeyPressed(rl.KEY_DELETE)) in.erase = true;

    var k: u8 = 0;

    while (k < 10 and !typing) : (k += 1) {
        if (rl.IsKeyPressed(rl.KEY_ZERO + @as(c_int, k)) or rl.IsKeyPressed(rl.KEY_KP_0 + @as(c_int, k))) in.digit = k;
    }

    if (padId()) |id| {
        const ax = rl.GetGamepadAxisMovement(id, rl.GAMEPAD_AXIS_LEFT_X);
        const ay = rl.GetGamepadAxisMovement(id, rl.GAMEPAD_AXIS_LEFT_Y);

        if (rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_LEFT_FACE_RIGHT) or (ax > 0.6 and cool == 0)) in.dx = 1;
        if (rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_LEFT_FACE_LEFT) or (ax < -0.6 and cool == 0)) in.dx = -1;
        if (rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_LEFT_FACE_DOWN) or (ay > 0.6 and cool == 0)) in.dy = 1;
        if (rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_LEFT_FACE_UP) or (ay < -0.6 and cool == 0)) in.dy = -1;
        if (rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_RIGHT_FACE_DOWN) or rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_MIDDLE_RIGHT)) in.ok = true;
        if (rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_RIGHT_FACE_RIGHT)) in.back = true;
        if (rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_RIGHT_FACE_LEFT)) in.erase = true;
        if (rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_MIDDLE_RIGHT)) in.start = true;
        if (rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_RIGHT_FACE_UP)) in.shift = true;

        if ((@abs(ax) > 0.6 or @abs(ay) > 0.6) and cool == 0) cool = 0.22;
    }

    return in;
}

fn mapName(m: u8) [:0]const u8 {
    if (m >= std.enums.values(Map).len) return "unknown";

    return @tagName(@as(Map, @fromBackingInt(@intCast(m))));
}

fn reasonText(r: shared.net.Reason) [:0]const u8 {
    return switch (r) {
        .no_room => "No room with that code",
        .full => "That room is full",
        .bad_version => "Server runs a different game version",
        .bad_map => "Server does not know this map",
        .busy => "Server is busy, try again",
        .bad_login => "Wrong password for that name",
        .locked => "Too many tries, wait a few minutes",
        .bad_name => "Name needs 2 to 12 letters or digits",
        .bad_pass => "Password needs at least 6 characters",
        .no_login => "Sign in again",
        _ => "Server refused",
    };
}

fn centred(top: f32, bottom: f32, height: f32) f32 {
    return top + theme.view().down(@max(0, (bottom - top - height) / 2));
}

fn bars(count: usize, cx: f32, cy: f32, s: f32, a: f32) void {
    const bw = @round(s * 0.22);
    const step = @round(s * 0.34);

    for (0..3) |i| {
        const fi: f32 = @floatFromInt(i);
        const bh = @round(s * (0.4 + fi * 0.3));

        kit.fill(.{ .x = cx - step - bw / 2 + fi * step, .y = cy + s / 2 - bh, .width = bw, .height = bh }, if (i < count) kit.cream else kit.faint, if (i < count) a else 0.45 * a);
    }
}

fn art(which: Art, cx: f32, cy: f32, s: f32, a: f32) void {
    switch (which) {
        .icon => |i| theme.icon(i, cx, cy, s, theme.fade(kit.cream, a)),
        .bars => |count| bars(count, cx, cy, s, a),
    }
}

const Row = struct {
    x: f32,
    y: f32,
    width: f32,
    height: f32,
};

fn cardRow(v: View, count: usize, reserve: f32) Row {
    const gap = kit.gap(v);
    const n: f32 = @floatFromInt(count);
    const cw = v.down(@min(v.sp(if (count == 2) 456 else 400), (v.width() - gap * (n - 1)) / n));
    const width = cw * n + gap * (n - 1);
    const top = kit.bodyTop(v);
    const space = kit.bodyBottom(v) - top;
    const height = v.down(@min(v.sp(400), space - reserve));

    return .{ .x = @round(v.cx() - width / 2), .y = centred(top, top + space, height + reserve), .width = width, .height = height };
}

fn cards(v: View, options: []const Option, sel: *usize, row: Row) bool {
    const gap = kit.gap(v);
    const n: f32 = @floatFromInt(options.len);
    const cw = (row.width - gap * (n - 1)) / n;
    var chosen = false;

    for (options, 0..) |o, i| {
        const e = theme.reveal(1 + @as(f32, @floatFromInt(i)) * 0.5);
        const r = e.move(.{ .x = row.x + (cw + gap) * @as(f32, @floatFromInt(i)), .y = row.y, .width = cw, .height = row.height });
        const key = theme.tag("card", i + options.len * 8);
        const cx = r.x + r.width / 2;
        const room = r.width - kit.pad(v) * 2;
        const name_size = theme.fit(theme.heavy, o.name, @round(@min(v.fs(48), r.height * 0.14)), room);
        const note_size = theme.fit(theme.body, o.note, @round(@min(v.fs(26), r.height * 0.09)), room);
        const at = theme.lines(r.y + r.height * 0.76, name_size, note_size, v.sp(16));

        if (theme.pointer.moved and theme.pointer.over(r)) sel.* = i;

        if (theme.press(key, r)) {
            sel.* = i;
            chosen = true;
        }

        kit.row(r, if (i == sel.*) .selected else .normal, e.a);
        art(o.art, cx, r.y + @round(r.height * 0.36), @round(@min(r.height * 0.34, v.sp(144))), e.a);
        theme.center(theme.heavy, o.name, cx, at.title, name_size, theme.fade(kit.cream, e.a));
        theme.center(theme.body, o.note, cx, at.sub, note_size, theme.fade(kit.muted, e.a));
    }

    return chosen;
}

var who_buf: [64]u8 = undefined;

fn nameRow(r: rl.Rectangle, a: f32) bool {
    const v = theme.view();
    const click = theme.press(theme.tag("who", 0), r);
    const inset = v.sp(8);
    const playing_as = std.fmt.bufPrintSentinel(&who_buf, "Playing as {s}", .{net.nameText()}, 0) catch "";
    const change_size = v.fs(22);
    const bw = v.up(theme.measure(theme.heavy, "Change", change_size)) + v.sp(48);
    const button: rl.Rectangle = .{ .x = r.x + r.width - inset - bw, .y = r.y + inset, .width = bw, .height = r.height - inset * 2 };
    const x = r.x + kit.pad(v);
    const size = theme.fit(theme.heavy, playing_as, v.fs(26), button.x - x - kit.pad(v));

    kit.panel(r, a);
    theme.write(theme.heavy, playing_as, x, r.y + r.height / 2, size, theme.fade(kit.cream, a));
    kit.fill(button, if (kit.hovering(r)) kit.line else kit.raised, a);
    theme.center(theme.heavy, "Change", button.x + bw / 2, button.y + button.height / 2, change_size, theme.fade(kit.cream, a));

    return click;
}

fn drawField(f: rl.Rectangle, a: f32, focused: bool, hint: [:0]const u8, text: [:0]const u8, secret: bool, cap_text: [:0]const u8) void {
    const v = theme.view();
    const size = @min(v.fs(36), @round(f.height * 0.46));
    const mid = f.y + f.height / 2;
    const tx = f.x + v.sp(24);
    const cap = theme.capHeight(theme.heavy, size);
    const cap_size = v.fs(20);

    kit.row(f, if (focused) .selected else .normal, a);

    var end = tx;

    if (secret) {
        const d = v.up(size * 0.34);
        const step = d + v.sp(8);
        const shown = @min(text.len, 14);

        for (0..shown) |i| theme.dot(tx + @as(f32, @floatFromInt(i)) * step + d / 2, mid, d / 2, theme.fade(kit.cream, a));

        if (shown > 0) end = tx + @as(f32, @floatFromInt(shown)) * step - v.sp(8);
    } else if (text.len > 0) {
        theme.write(theme.heavy, text, tx, mid, size, theme.fade(kit.cream, a));
        end = tx + @round(theme.measure(theme.heavy, text, size));
    }

    const caret_w = v.sp(4);
    const caret_h = v.up(cap * 1.4);

    if (text.len == 0) theme.write(theme.body, hint, if (focused) tx + caret_w + v.sp(8) else tx, mid, @round(size * 0.9), theme.fade(kit.muted, a));

    if (focused and @mod(rl.GetTime(), 1.0) < 0.55) kit.fill(.{ .x = if (text.len == 0) tx else end + v.sp(4), .y = @round(mid - caret_h / 2), .width = caret_w, .height = caret_h }, kit.cream, a);

    if (focused) theme.writeRight(theme.body, cap_text, f.x + f.width - v.sp(24), mid, cap_size, theme.fade(kit.muted, a));
}

var pass_draw: [40]u8 = undefined;
var count_draw: [16]u8 = undefined;
var pass_draw_count: [8]u8 = undefined;

fn nameScreen(v: View, entry: *NameEntry, back: *bool, err: ?[:0]const u8) ?usize {
    const compact = v.cramped();
    const gap = kit.gap(v);
    const head = theme.headerHeight(v);
    const field_h = if (compact) head else v.up(v.tap(80));
    const rows: f32 = key_rows.len + 1;
    const keys_top = if (compact) v.top + head + v.sp(24) else kit.bodyTop(v) + field_h + gap;
    const fit_h = (kit.bodyBottom(v) - keys_top - gap * (rows - 1)) / rows;
    const kh = v.down(@min(@max(v.tap(72), v.sp(80)), fit_h));
    const spare = kit.bodyBottom(v) - keys_top - kh * rows - gap * (rows - 1);
    const lift = if (compact) 0 else v.down(spare / 2);
    const top = keys_top + lift;
    const widest = (v.width() - gap * (key_cols - 1)) / key_cols;
    const kw = if (compact) widest else v.down(@min(kh * 1.5, widest));
    const span = kw * key_cols + gap * (key_cols - 1);
    const kx = if (compact) v.left else @round(v.cx() - span / 2);
    const title_x = v.left + head + v.sp(24);
    const note: [:0]const u8 = err orelse (if (compact) "" else "A new name creates your account");
    const intro = theme.reveal(0);
    var press: ?usize = null;

    back.* = kit.back(v, intro);

    const note_size = if (compact) theme.fit(theme.body, note, theme.subSize(v), v.width() * 0.3) else theme.subSize(v);
    const words = if (note.len > 0) @max(theme.measure(theme.heavy, "ACCOUNT", theme.titleSize(v)), theme.measure(theme.body, note, note_size)) else theme.measure(theme.heavy, "ACCOUNT", theme.titleSize(v));
    const title_mid = v.top + head / 2 + intro.dy;

    if (note.len == 0) {
        theme.write(theme.heavy, "ACCOUNT", title_x, title_mid, theme.titleSize(v), theme.fade(kit.cream, intro.a));
    } else {
        const at = theme.lines(title_mid, theme.titleSize(v), note_size, v.sp(12));
        const tint = if (err != null) theme.mix(kit.red, kit.cream, 0.35) else theme.mix(kit.muted, kit.cream, 0.4);

        theme.write(theme.heavy, "ACCOUNT", title_x, at.title, theme.titleSize(v), theme.fade(kit.cream, intro.a));
        theme.write(theme.body, note, title_x, at.sub, note_size, theme.fade(tint, intro.a));
    }

    const field_x = if (compact) title_x + v.up(words) + v.sp(24) else kx;
    const field_w = if (compact) v.right - field_x else span;
    const field: rl.Rectangle = .{ .x = field_x, .y = if (compact) v.top else kit.bodyTop(v) + lift, .width = field_w, .height = field_h };
    const e = theme.reveal(1);
    const f = e.move(field);
    const name_w = v.down((f.width - gap) * 0.5);
    const name_box: rl.Rectangle = .{ .x = f.x, .y = f.y, .width = name_w, .height = f.height };
    const pass_box: rl.Rectangle = .{ .x = f.x + name_w + gap, .y = f.y, .width = f.width - name_w - gap, .height = f.height };
    const shown = std.fmt.bufPrintSentinel(&name_draw, "{s}", .{entry.text[0..entry.len]}, 0) catch "";
    const hidden = std.fmt.bufPrintSentinel(&pass_draw, "{s}", .{entry.pass[0..entry.pass_len]}, 0) catch "";
    const name_count = std.fmt.bufPrintSentinel(&count_draw, "{d} / {d}", .{ entry.len, entry.text.len }, 0) catch "";
    const pass_count = std.fmt.bufPrintSentinel(&pass_draw_count, "{d}+", .{shared.login.pass_min}, 0) catch "";

    if (theme.pointer.pressed and theme.settled()) {
        if (theme.pointer.over(name_box) and entry.field != 0) entry.select(0);

        if (theme.pointer.over(pass_box) and entry.field != 1) entry.select(1);
    }

    drawField(name_box, e.a, entry.field == 0, "Name", shown, false, name_count);
    drawField(pass_box, e.a, entry.field == 1, "Password", hidden, true, pass_count);

    for (keyboard, 0..) |k, i| {
        const in = theme.reveal(1.4 + @as(f32, @floatFromInt(k.row)) * 0.5 + @as(f32, @floatFromInt(k.col)) * 0.06);
        const r: rl.Rectangle = .{
            .x = kx + (kw + gap) * @as(f32, @floatFromInt(k.col)),
            .y = top + (kh + gap) * @as(f32, @floatFromInt(k.row)),
            .width = kw * @as(f32, @floatFromInt(k.span)) + gap * @as(f32, @floatFromInt(k.span - 1)),
            .height = kh,
        };

        if (theme.pointer.over(r)) {
            if (entry.age > 0.3 and theme.pointer.moved) entry.focus = i;

            if (theme.pointer.pressed and theme.settled()) {
                entry.focus = i;
                press = i;
            }
        }

        var one = [2:0]u8{ k.label[0], 0 };
        const label: [:0]const u8 = if (k.action != .char) k.label else if (entry.upper or !std.ascii.isAlphabetic(k.label[0])) k.label else blk: {
            one[0] = std.ascii.toLower(k.label[0]);

            break :blk one[0..1 :0];
        };
        const focused = i == entry.focus and v.keyed();
        const is_done = k.action == .done;
        const state: kit.State = if (is_done and !entry.ready()) .disabled else if (focused) .selected else .normal;
        const size = if (k.action != .char) v.fs(24) else v.fs(32);

        _ = kit.button(theme.tag("key", i), in.move(r), label, .{ .state = state, .primary = is_done, .size = size }, in.a);

        if (k.action == .shift and entry.upper) {
            const lit = theme.grow(in.move(r), -kit.stroke(v));

            kit.fill(lit, kit.cream, in.a);
            theme.center(theme.heavy, label, lit.x + lit.width / 2, lit.y + lit.height / 2, size, theme.fade(kit.navy, in.a));
        }

        if (is_done and focused and state == .disabled) kit.outline(in.move(r), kit.stroke(v), kit.yellow, in.a);
    }

    kit.footer(v, &.{ .{ .key = "ENTER", .label = "Done" }, .{ .key = "ESC", .label = "Back" } }, &.{ .{ .key = "A", .label = "Type" }, .{ .key = "X", .label = "Delete" }, .{ .key = "Y", .label = "Shift" }, .{ .key = "START", .label = "Done" }, .{ .key = "B", .label = "Back" } });

    return press;
}

fn joinScreen(v: View, digits: [3]u8, typed: usize, focus: *usize, err: ?[:0]const u8) ?usize {
    const gap = kit.gap(v);
    const top = kit.bodyTop(v);
    const space = kit.bodyBottom(v) - top;
    const kh = v.down(@min(@max(v.tap(88), v.sp(96)), (space - gap * 3) / 4));
    const kw = v.down(kh * 1.5);
    const grid_w = kw * 3 + gap * 2;
    const grid_h = kh * 4 + gap * 3;
    const bw = v.down(@min(v.sp(176), v.width() * 0.13));
    const bh = v.down(@min(bw * 1.28, grid_h * 0.5));
    const code_w = bw * 3 + gap * 2;
    const between = v.down(@min(v.sp(160), v.width() - grid_w - code_w));
    const bx = @round(v.cx() - (code_w + between + grid_w) / 2);
    const kx = bx + code_w + between;
    const ky = centred(top, top + space, grid_h);
    const by = ky + v.down((grid_h - bh) / 2);
    const label_size = v.fs(26);
    const label_cap = theme.capHeight(theme.heavy, label_size);
    var press: ?usize = null;

    const e = theme.reveal(1);

    theme.write(theme.heavy, "ROOM CODE", bx, by - gap - label_cap / 2 + e.dy, label_size, theme.fade(kit.muted, e.a));

    for (0..3) |i| {
        const in = theme.reveal(1.4 + @as(f32, @floatFromInt(i)) * 0.5);
        const r = in.move(.{ .x = bx + (bw + gap) * @as(f32, @floatFromInt(i)), .y = by, .width = bw, .height = bh });

        kit.row(r, if (i == typed) .selected else .normal, in.a);

        if (i < typed) {
            var one = [2:0]u8{ '0' + digits[i], 0 };

            theme.center(theme.heavy, one[0..1 :0], r.x + bw / 2, r.y + bh / 2, @round(bh * 0.5), theme.fade(kit.cream, in.a));
        }
    }

    if (err) |msg| kit.notice(.{ .x = bx, .y = by + bh + gap, .width = code_w, .height = v.up(v.tap(56)) }, msg, theme.reveal(0).a);

    for (keypad, 0..) |label, i| {
        const col: f32 = @floatFromInt(i % 3);
        const row: f32 = @floatFromInt(i / 3);
        const in = theme.reveal(1.6 + row * 0.6 + col * 0.15);
        const r: rl.Rectangle = .{ .x = kx + (kw + gap) * col, .y = ky + (kh + gap) * row, .width = kw, .height = kh };
        const focused = i == focus.* and v.keyed();
        const join = i == 11;
        const state: kit.State = if (join and typed < 3) .disabled else if (focused) .selected else .normal;

        if (theme.pointer.over(r)) {
            if (theme.pointer.moved) focus.* = i;

            if (theme.pointer.pressed and theme.settled()) {
                focus.* = i;
                press = i;
            }
        }

        _ = kit.button(theme.tag("pad", i), in.move(r), label, .{ .state = state, .primary = join, .size = if (label.len > 1) v.fs(28) else v.fs(40) }, in.a);

        if (focused and state == .disabled) kit.outline(in.move(r), kit.stroke(v), kit.yellow, in.a);
    }

    kit.footer(v, &.{ .{ .key = "0-9", .label = "Type" }, .{ .key = "BKSP", .label = "Delete" }, .{ .key = "ESC", .label = "Back" } }, &.{ .{ .key = "A", .label = "Type" }, .{ .key = "X", .label = "Delete" }, .{ .key = "B", .label = "Back" } });

    return press;
}

const Connect = enum { none, retry, cancel };

fn connecting(v: View, joining: bool) Connect {
    const e = theme.reveal(0);
    const failed = net.status == .timeout or net.status == .rejected;
    const label: [:0]const u8 = if (net.status == .timeout) "SERVER NOT REACHABLE" else if (net.status == .rejected) "COULD NOT JOIN" else if (joining) "JOINING ROOM" else "CREATING ROOM";
    const note: [:0]const u8 = if (net.status == .rejected) reasonText(net.reason) else if (net.status == .timeout) "Check the connection and try again" else "Talking to the server";
    const pw = v.down(@min(v.sp(640), v.width()));
    const inset = v.sp(32);
    const gap = kit.gap(v);
    const art_s = v.sp(72);
    const title_size = theme.fit(theme.heavy, label, v.fs(40), pw - inset * 2);
    const note_size = v.fs(26);
    const tcap = theme.capHeight(theme.heavy, title_size);
    const ncap = theme.capHeight(theme.body, note_size);
    const bh = v.up(v.tap(72));
    const bar_h = kit.hintBarHeight(v);
    const keys_h = if (v.keyed()) bar_h + gap else 0;
    const ph = inset + art_s + v.sp(24) + tcap + gap + ncap + inset + bh + keys_h + inset;
    const r = e.move(.{ .x = @round(v.cx() - pw / 2), .y = v.top + v.down((v.height() - ph) / 2), .width = pw, .height = ph });
    const art_cy = r.y + inset + art_s / 2;
    const title_cy = r.y + inset + art_s + v.sp(24) + tcap / 2;
    const note_cy = title_cy + tcap / 2 + gap + ncap / 2;
    const by = r.y + ph - inset - keys_h - bh;
    const x = r.x + inset;
    const wide = pw - inset * 2;
    const round = kit.soft(v);
    const keys: []const kit.Hint = if (failed) &.{ .{ .key = "ENTER", .label = "Retry" }, .{ .key = "ESC", .label = "Back" } } else &.{.{ .key = "ESC", .label = "Cancel" }};
    const buttons: []const kit.Hint = if (failed) &.{ .{ .key = "A", .label = "Retry" }, .{ .key = "B", .label = "Back" } } else &.{.{ .key = "B", .label = "Cancel" }};
    var out: Connect = .none;

    kit.shade(1);
    kit.dialog(r, e.a);

    if (failed) {
        theme.icon(.signal, v.cx(), art_cy, art_s, theme.fade(kit.red, e.a));
    } else {
        theme.spinner(v.cx(), art_cy, art_s / 2, theme.fade(kit.line, e.a), theme.fade(kit.cream, e.a));
    }

    theme.center(theme.heavy, label, v.cx(), title_cy, title_size, theme.fade(kit.cream, e.a));
    theme.center(theme.body, note, v.cx(), note_cy, note_size, theme.fade(kit.muted, e.a));

    if (failed) {
        const half = v.down((wide - gap) / 2);

        if (kit.button(theme.tag("connect", 0), .{ .x = x, .y = by, .width = half, .height = bh }, "RETRY", .{ .state = .selected, .primary = true, .size = v.fs(30), .radius = round }, e.a)) out = .retry;
        if (kit.button(theme.tag("connect", 1), .{ .x = x + wide - half, .y = by, .width = half, .height = bh }, "BACK", .{ .size = v.fs(30), .radius = round }, e.a)) out = .cancel;
    } else {
        if (kit.button(theme.tag("connect", 2), .{ .x = x, .y = by, .width = wide, .height = bh }, "CANCEL", .{ .size = v.fs(30), .radius = round }, e.a)) out = .cancel;
    }

    if (v.keyed()) kit.roundHintBar(.{ .x = x, .y = by + bh + gap, .width = wide, .height = bar_h }, if (theme.pad_live) buttons else keys, round, e.a);

    return out;
}

const Code = enum { none, start, close };

fn codeScreen(v: View) Code {
    var out: Code = .none;

    if (kit.header("ROOM READY", "Share this code with your friends")) out = .close;

    const head = theme.headerHeight(v);
    const back: rl.Rectangle = .{ .x = v.left, .y = v.top, .width = head, .height = head };
    const gap = kit.gap(v);
    const inset = kit.pad(v);
    const bh = v.up(v.tap(96));
    const top = kit.bodyTop(v);
    const space = kit.bodyBottom(v) - top;
    const pw = v.down(@min(v.sp(1120), v.width()));
    const ph = v.down(@min(v.sp(472), space));
    const y = centred(top, top + space, ph);
    const e = theme.reveal(1);
    const r = e.move(.{ .x = @round(v.cx() - pw / 2), .y = y, .width = pw, .height = ph });
    const left_w = v.down((pw - gap) * 0.5);
    const map_r: rl.Rectangle = .{ .x = r.x, .y = r.y, .width = left_w, .height = ph };
    const right = r.x + left_w + gap;
    const rw = pw - left_w - gap;
    const code_r: rl.Rectangle = .{ .x = right, .y = r.y, .width = rw, .height = ph - bh - gap };
    const name_size = v.fs(32);
    const name_cap = theme.capHeight(theme.heavy, name_size);
    const shot: rl.Rectangle = .{ .x = map_r.x, .y = map_r.y, .width = left_w, .height = ph - inset * 2 - name_cap };

    kit.panel(map_r, e.a);
    kit.panel(code_r, e.a);

    if (net.map < std.enums.values(Map).len) {
        const m: Map = @fromBackingInt(@intCast(net.map));

        mapselect.picture(m, shot, 0, kit.slab, rl.WHITE, e.a);

        if (shared.maps.get(m)) |d| theme.write(theme.heavy, d.name, map_r.x + inset, shot.y + shot.height + inset + name_cap / 2, theme.fit(theme.heavy, d.name, name_size, left_w - inset * 2), theme.fade(kit.cream, e.a));
    }

    const mid = right + rw / 2;
    const label_size = v.fs(26);
    const label_cap = theme.capHeight(theme.heavy, label_size);
    const tw = v.down(@min(v.sp(144), (rw - inset * 2 - gap * 2) / 3));
    const th = v.down(@min(tw * 1.3, code_r.height - inset * 3 - label_cap));
    const block_top = code_r.y + v.down((code_r.height - label_cap - inset - th) / 2);
    const tx = @round(mid - (tw * 3 + gap * 2) / 2);
    const ty = block_top + label_cap + inset;
    var buf: [8]u8 = undefined;
    const room = std.fmt.bufPrintSentinel(&buf, "{d:0>3}", .{net.code}, 0) catch "---";

    theme.center(theme.heavy, "ROOM CODE", mid, block_top + label_cap / 2, label_size, theme.fade(kit.muted, e.a));

    for (0..3) |i| {
        const in = theme.reveal(2 + @as(f32, @floatFromInt(i)));
        const tile = in.move(.{ .x = tx + (tw + gap) * @as(f32, @floatFromInt(i)), .y = ty, .width = tw, .height = th });
        var one = [2:0]u8{ room[@min(i, room.len - 1)], 0 };

        kit.fill(tile, kit.raised, in.a);
        theme.center(theme.heavy, one[0..1 :0], tile.x + tw / 2, tile.y + th / 2, @round(th * 0.62), theme.fade(kit.cream, in.a));
    }

    const start = theme.reveal(3);

    _ = kit.button(theme.tag("start", 0), start.move(.{ .x = right, .y = y + ph - bh, .width = rw, .height = bh }), "START MATCH", .{ .state = .selected, .primary = true, .icon = .play, .size = v.fs(40) }, start.a);

    if (!theme.pointer.over(back) and theme.press(theme.tag("anywhere", 0), .{ .x = 0, .y = 0, .width = v.w, .height = v.h })) out = .start;

    kit.footer(v, &.{ .{ .key = "ENTER", .label = "Start" }, .{ .key = "ESC", .label = "Close the room" } }, &.{ .{ .key = "A", .label = "Start" }, .{ .key = "B", .label = "Close the room" } });

    return out;
}

var gear: loadout_mod.Loadout = .{};
var test_gun = false;
var kit_icons: ?icons_mod.Icons = null;
var stand_in: game_mod.Game = undefined;

fn openLoadout() bool {
    menustage.loadArts();

    if (app.kept_arts == null) return false;

    if (kit_icons == null) kit_icons = icons_mod.Icons.build(&app.kept_arts.?, null);

    stand_in.arsenal = menustage.arsenal;
    gear.show(&stand_in, false);

    return true;
}

fn gunsTab(v: View, entered: bool) void {
    if (entered or kit_icons == null) {
        if (!openLoadout()) return;
    }

    const b = profileview.body(v);
    const area: rl.Rectangle = .{ .x = b.x, .y = v.top, .width = b.width, .height = b.y + b.height - v.top };

    loadout_mod.embedded = true;
    theme.region = area;

    defer {
        theme.region = null;
        loadout_mod.embedded = false;
    }

    if (!profileview.in_content and rl.IsMouseButtonPressed(rl.MOUSE_BUTTON_LEFT) and rl.CheckCollisionPointRec(rl.GetMousePosition(), b)) profileview.in_content = true;

    gear.open = true;
    gear.t = 1;

    if (profileview.in_content) {
        gear.update(rl.GetFrameTime(), padId(), &stand_in);

        if (!gear.open) profileview.in_content = false;

        gear.open = true;
        menustage.arsenal = stand_in.arsenal;
    }

    gear.draw(&(kit_icons orelse return), &stand_in, theme.pad_live);

    if (profileview.in_content) profileview.hintRow(theme.screenView(), &.{ .{ .key = "Q / E", .label = "Class" }, .{ .key = "ENTER", .label = "Equip" }, .{ .key = "ESC", .label = "Tabs" } }, &.{ .{ .key = "LB / RB", .label = "Class" }, .{ .key = "A", .label = "Equip" }, .{ .key = "B", .label = "Tabs" } });
}

fn leaveGuns() void {
    gear.open = false;
    gear.t = 0;
}

fn openTestLoadout() void {
    const name = std.mem.sliceTo(std.c.getenv("DF_GUN") orelse "", 0);

    for (shared.weapons.specs, 0..) |spec, i| {
        if (std.ascii.eqlIgnoreCase(spec.name, name)) menustage.arsenal.slots[0] = game_mod.Held.fresh(@intCast(i), .common);
    }

    menustage.arsenal.active = 0;
    _ = openLoadout();
}

fn dropLoadout() void {
    if (kit_icons) |i| i.unload();

    kit_icons = null;
    gear = .{};
}

pub fn run(ui_dir: []const u8, apply: *const fn () void) ?Map {
    defer dropLoadout();

    mapselect.setDir(ui_dir);

    if (std.c.getenv("DF_LOADSHOT") != null) {
        shared.terrain.current = .coast;

        while (!rl.WindowShouldClose()) mapselect.loading("Loading map", 0.5);
    }

    if (std.c.getenv("DF_ONLINE")) |spec| return auto(std.mem.sliceTo(spec, 0));

    var screen: Screen = .home;
    var sel: usize = 0;
    var diff_sel: usize = 1;
    var online_sel: usize = 0;
    var digits: [3]u8 = undefined;
    var typed: usize = 0;
    var focus: usize = 0;
    var err: ?[:0]const u8 = null;
    var joining = false;
    var entry: NameEntry = .{};
    var menu: menu_mod.Menu = .{};
    var maps_first = false;
    var name_return: Screen = .online;

    menu.touch_enabled = theme.view().touch;

    if (std.c.getenv("DF_LOBBY")) |start| {
        const want = std.mem.sliceTo(start, 0);

        screen = std.meta.stringToEnum(Screen, want) orelse .home;
        test_gun = screen == .loadout;
        maps_first = std.mem.eql(u8, want, "maps");
        entry.load();

        if (std.mem.startsWith(u8, want, "settings")) {
            menu.tab = std.fmt.parseInt(usize, want["settings".len..], 10) catch 0;
            menu.show();
        }

        if (screen == .code) net.map = @backingInt(Map.coast);

        if (screen == .profile) {
            profileview.open();
            profile.fetch();

            if (std.c.getenv("DF_PTAB")) |t| {
                profileview.select(@fromBackingInt(@as(u2, @intCast(@min(2, std.fmt.parseInt(u8, std.mem.sliceTo(t, 0), 10) catch 0)))));

                if (std.c.getenv("DF_PSCROLL")) |y| profileview.scroll = std.fmt.parseFloat(f32, std.mem.sliceTo(y, 0)) catch 0;
            }
        }

        if (screen == .leaderboard) leaderboardview.open();
    }

    if (std.c.getenv("DF_FAKESTATS") != null) shotFake();

    var shot_frame: u32 = 0;
    var came_from: ?Screen = null;

    backdrop.begin();

    while (!rl.WindowShouldClose()) {
        if (app.go_home) return null;

        if (test_gun and app.kept_arts != null) {
            test_gun = false;
            openTestLoadout();
            screen = .loadout;
        }

        const dt = rl.GetFrameTime();
        var in = readInput(dt, screen == .name);
        const was_open = menu.open;
        var next = screen;
        var pick = maps_first;
        var quit = false;

        maps_first = false;

        if (rl.IsCursorHidden()) rl.EnableCursor();

        net.pump();
        menu.update(dt, padId());
        apply();
        backdrop.open(dt);
        theme.enterScene(theme.tag("screen", @backingInt(screen)));

        const busy = was_open or menu.open;
        const live = theme.pointer;

        if (busy) {
            in = .{};
            theme.pointer = .{};
        }

        const v = theme.view();

        const staged = screen == .home or (screen == .profile and profileview.showsStage());

        menustage.visible = staged;
        menustage.scenic = screen == .home or (screen == .profile and profileview.tab == .character);
        menustage.spot = if (screen == .profile) profileview.stand(v) else null;
        menustage.turning = screen == .profile;
        menustage.control(dt, staged and !busy, stageNudge());
        const paged = switch (screen) {
            .difficulty, .online, .name, .join, .connecting, .code, .leaderboard => true,
            .home, .profile, .loadout => false,
        };

        theme.dim(if (staged or paged) 0 else 0.58);

        if (paged) kit.page(1);

        if (screen == .home and came_from != .home) profile.fetch();

        came_from = screen;

        switch (screen) {
            .home => {
                if (in.dx + in.dy != 0) sel = homeview.step(sel, in.dx + in.dy);

                var chosen = if (menu.t > 0.5) null else homeview.draw(v, &sel);

                if (in.ok) chosen = @fromBackingInt(@intCast(sel));

                if (!busy and (rl.IsKeyPressed(rl.KEY_TAB) or rl.IsKeyPressed(rl.KEY_O) or (if (padId()) |id| rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_RIGHT_FACE_UP) else false))) chosen = .settings;

                if (!busy and (rl.IsKeyPressed(rl.KEY_L) or (if (padId()) |id| rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_MIDDLE_LEFT) else false))) chosen = .loadout;

                if (chosen) |c| {
                    audio.ui(.toast);
                    err = null;

                    switch (c) {
                        .play => next = .difficulty,
                        .online => {
                            next = .name;
                            name_return = .online;
                            entry.load();
                        },
                        .settings => menu.show(),
                        .profile => {
                            next = .profile;
                            profileview.open();
                            profile.fetch();
                        },
                        .leaderboard => {
                            next = .leaderboard;
                            leaderboardview.open();
                        },
                        .exit => quit = true,
                        .loadout => if (openLoadout()) {
                            next = .loadout;
                        },
                    }
                }
            },
            .loadout => {
                gear.update(dt, padId(), &stand_in);

                if (kit_icons) |*icons| {
                    menustage.arsenal = stand_in.arsenal;
                    gear.draw(icons, &stand_in, theme.pad_live);
                }

                if (!gear.open and gear.t <= 0) next = .home;
            },
            .difficulty => {
                if (in.dx != 0) diff_sel = @intCast(@mod(@as(i32, @intCast(diff_sel)) + in.dx, @as(i32, difficulty_options.len)));

                const back = kit.header("DIFFICULTY", "Bots get faster, tougher and more accurate");
                const click = cards(v, &difficulty_options, &diff_sel, cardRow(v, difficulty_options.len, 0));

                kit.footer(v, &.{ .{ .key = "ARROWS", .label = "Choose" }, .{ .key = "ENTER", .label = "Select" }, .{ .key = "ESC", .label = "Back" } }, &.{ .{ .key = "D-PAD", .label = "Choose" }, .{ .key = "A", .label = "Select" }, .{ .key = "B", .label = "Back" } });

                if (in.back or back) {
                    next = .home;
                } else if (click or in.ok) {
                    game_mod.difficulty = @fromBackingInt(@intCast(diff_sel));
                    audio.ui(.toast);
                    pick = true;
                }
            },
            .online => {
                if (in.dx != 0) online_sel = @intCast(@mod(@as(i32, @intCast(online_sel)) + in.dx, @as(i32, online_options.len)));

                const back = kit.header("ONLINE", "One player creates a room, the others join with its code");
                const gap = kit.gap(v);
                const chip_h = v.up(v.tap(72));
                const notice_h = if (err != null) v.up(v.tap(56)) + gap else 0;
                const row = cardRow(v, online_options.len, notice_h + gap + chip_h);
                const click = cards(v, &online_options, &online_sel, row);
                const ce = theme.reveal(2);
                const chip_r: rl.Rectangle = .{ .x = row.x, .y = row.y + row.height + notice_h + gap, .width = row.width, .height = chip_h };

                if (err) |msg| kit.notice(.{ .x = row.x, .y = row.y + row.height + gap, .width = row.width, .height = notice_h - gap }, msg, theme.reveal(0).a);

                const change = nameRow(ce.move(chip_r), ce.a);

                kit.footer(v, &.{ .{ .key = "ARROWS", .label = "Choose" }, .{ .key = "ENTER", .label = "Select" }, .{ .key = "ESC", .label = "Back" } }, &.{ .{ .key = "D-PAD", .label = "Choose" }, .{ .key = "A", .label = "Select" }, .{ .key = "B", .label = "Back" } });

                if (in.back or back or change) {
                    next = .name;
                    name_return = .online;
                    entry.load();
                } else if (click or in.ok) {
                    audio.ui(.toast);
                    err = null;

                    if (online_sel == 1) {
                        next = .join;
                        typed = 0;
                        focus = 0;
                    } else {
                        pick = true;
                    }
                }
            },
            .name => {
                var leave = false;

                entry.age += dt;

                if (in.dx != 0 or in.dy != 0) entry.move(in.dx, in.dy);

                var press = nameScreen(v, &entry, &leave, err);

                if (in.back or leave) {
                    next = if (name_return == .profile) .profile else .home;
                } else {
                    var ch = rl.GetCharPressed();

                    while (ch > 0) : (ch = rl.GetCharPressed()) {
                        if (ch < 127) entry.typed(@intCast(ch));
                    }

                    if (in.erase) entry.erase();

                    if (in.shift) entry.shift();

                    if (rl.IsKeyPressed(rl.KEY_TAB)) entry.select(1 - entry.field);

                    if (in.enter and entry.field == 0 and entry.nameOk() and !entry.ready()) entry.select(1);

                    var finish = (in.enter or in.start) and entry.ready();

                    if (in.ok and !in.enter and !in.start) press = entry.focus;

                    if (press) |i| {
                        if (entry.press(i)) finish = true;

                        audio.ui(.toast);
                    }

                    if (finish) {
                        net.setName(entry.text[0..entry.len]);
                        net.setPassword(entry.pass[0..entry.pass_len]);
                        next = name_return;
                        err = null;

                        if (name_return == .profile) profile.retry();
                    }
                }
            },
            .join => {
                if (in.dx != 0) focus = focus - focus % 3 + @as(usize, @intCast(@mod(@as(i32, @intCast(focus % 3)) + in.dx, 3)));
                if (in.dy != 0) focus = @intCast(@mod(@as(i32, @intCast(focus)) + in.dy * 3, 12));

                const back = kit.header("JOIN ROOM", "Type the 3 digit code your friend sees");
                var press = joinScreen(v, digits, typed, &focus, err);

                if (in.ok) press = focus;

                if (in.back or back) {
                    next = .online;
                } else {
                    var add: ?u8 = in.digit;
                    var del = in.erase;
                    var go = in.ok and typed == 3 and in.digit == null and press == null;

                    if (press) |p| {
                        if (p < 9) add = @intCast(p + 1);
                        if (p == 10) add = 0;
                        if (p == 9) del = true;
                        if (p == 11) go = typed == 3;
                    }

                    if (add) |d| {
                        if (typed < 3) {
                            digits[typed] = d;
                            typed += 1;
                            err = null;
                            audio.ui(.toast);

                            if (typed == 3) focus = 11;
                        }
                    }

                    if (del and typed > 0) typed -= 1;

                    if (go) {
                        const room = @as(u16, digits[0]) * 100 + @as(u16, digits[1]) * 10 + digits[2];

                        net.join(room);
                        joining = true;
                        next = .connecting;
                    }
                }
            },
            .connecting => {
                const action = connecting(v, joining);
                const failed = net.status == .timeout or net.status == .rejected;

                if (in.back or action == .cancel) {
                    net.cancel();
                    next = if (joining) .join else .online;
                    err = null;
                } else if (net.status == .rejected and net.loginFailure(net.reason)) {
                    err = reasonText(net.reason);
                    net.status = .idle;
                    entry.load();
                    entry.select(1);
                    next = .name;
                } else if (net.status == .rejected and joining) {
                    err = reasonText(net.reason);
                    typed = 0;
                    focus = 0;
                    net.status = .idle;
                    next = .join;
                } else {
                    if (failed and (in.ok or action == .retry)) {
                        if (joining) net.join(net.code) else net.create(net.map);
                    }

                    if (net.status == .joined) {
                        if (joining) {
                            net.active = true;
                            backdrop.close(dt);

                            return @fromBackingInt(@intCast(net.map));
                        }

                        next = .code;
                    }
                }
            },
            .profile => {
                const gun_keys = profileview.tab == .guns and profileview.in_content;
                const nav: profileview.Nav = if (gun_keys) .{} else .{ .dx = in.dx, .dy = in.dy, .ok = in.ok, .back = in.back };
                const was_tab = profileview.tab;
                const was_content = profileview.in_content;
                var action = profileview.draw(v, nav);

                if (profileview.tab == .guns) gunsTab(v, was_tab != .guns);

                if (profileview.tab != .guns and was_tab == .guns) leaveGuns();

                if (in.ok and action == .none and profileview.tab == .overview and !was_content) action = profileview.primary();

                if (action == .back) leaveGuns();

                switch (action) {
                    .back => next = .home,
                    .login => {
                        audio.ui(.toast);
                        next = .name;
                        name_return = .profile;
                        entry.load();
                    },
                    .retry => {
                        audio.ui(.toast);
                        profile.retry();
                    },
                    .none => {},
                }
            },
            .leaderboard => {
                if (leaderboardview.draw(v, in.dx, in.dy) == .back or in.back) next = .home;
            },
            .code => {
                const action = codeScreen(v);

                if (in.back or action == .close) {
                    net.cancel();
                    next = .online;
                } else if (in.ok or action == .start) {
                    net.active = true;
                    rl.DisableCursor();
                    backdrop.close(dt);

                    return @fromBackingInt(@intCast(net.map));
                }
            },
        }

        theme.pointer = live;
        menu.draw(theme.pad_live);

        backdrop.close(dt);

        if (std.c.getenv("DF_UISHOT")) |shot_path| {
            shot_frame += 1;

            if (shot_frame == 300) {
                rl.TakeScreenshot(shot_path);

                return null;
            }
        }

        screen = next;

        if (quit) return null;

        if (pick) {
            menustage.visible = false;
            menustage.scenic = false;

            const chosen = mapselect.pick() orelse {
                if (rl.WindowShouldClose()) return null;

                continue;
            };

            if (screen != .online) return chosen;

            net.create(@backingInt(chosen));
            joining = false;
            screen = .connecting;
        }
    }

    return null;
}

fn shotFake() void {
    const c = &profile.card;
    const lb = &leaderboard_data.board;
    const names = [_][]const u8{ "Bolt", "Quinn", "Onyx", "Cruz", "Talon", "Kilo", "Ace", "Jett", "Nova", "Rook", "Vex", "Zane" };

    net.setPassword("hunter22");
    c.name = net_shared.nameOf(net.nameText());
    c.totals = .{ .kills = 1284, .deaths = 512, .headshots = 318, .matches = 63, .seconds = 41520, .best_streak = 23, .logins = 27, .joined = 1792000000, .last_login = 1795000000 };
    c.now = 1795080000;
    c.rank = 71;
    c.ranked = 71;
    profile.state = .ready;
    lb.sort = .xp;
    lb.total = 71;
    lb.you_rank = 71;
    lb.you = .{ .name = c.name, .value = 151220, .xp = 151220 };
    lb.len = names.len;

    for (names, 0..) |n, i| lb.rows[i] = .{ .name = net_shared.nameOf(n), .value = 448230 - @as(u32, @intCast(i)) * 3110, .xp = 448230 - @as(u32, @intCast(i)) * 3110 };

    leaderboard_data.state = .ready;
}

fn auto(spec: []const u8) ?Map {
    var it = std.mem.splitScalar(u8, spec, ':');
    const verb = it.next() orelse "";
    const arg = it.next() orelse "";

    if (std.mem.eql(u8, verb, "create")) {
        const m = std.meta.stringToEnum(Map, arg) orelse .facility;

        net.create(@backingInt(m));
    } else {
        net.join(std.fmt.parseInt(u16, arg, 10) catch 0);
    }

    while (!rl.WindowShouldClose()) {
        net.pump();
        mapselect.loading("Connecting", 0.05);

        if (net.status == .joined) {
            if (builtin.os.tag != .windows) {
                var buf: [512]u8 = undefined;
                const dir = std.mem.sliceTo(std.c.getenv("HOME") orelse return null, 0);
                const path = std.fmt.bufPrintSentinel(&buf, "{s}/.cache/mp/room-{d}.txt", .{ dir, std.c.getpid() }, 0) catch return null;
                var text: [16]u8 = undefined;
                const line = std.fmt.bufPrint(&text, "{d}\n", .{net.code}) catch "";
                const f = std.c.open(path.ptr, .{ .ACCMODE = .WRONLY, .CREAT = true, .TRUNC = true }, @as(c_uint, 0o644));

                if (f >= 0) {
                    _ = std.c.write(f, line.ptr, line.len);
                    _ = std.c.close(f);
                }
            }

            std.debug.print("joined room {d} slot {d} map {s}\n", .{ net.code, net.slot, mapName(net.map) });
            net.active = true;

            return @fromBackingInt(@intCast(net.map));
        }

        if (net.status == .timeout or net.status == .rejected) {
            std.debug.print("online failed: {s}\n", .{@tagName(net.status)});

            return null;
        }
    }

    return null;
}
