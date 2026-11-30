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

const Map = shared.terrain.Map;
const net_shared = shared.net;
const View = theme.View;
const tones = theme.tones;

const Screen = enum { home, difficulty, name, online, join, connecting, code, profile, leaderboard, loadout };

const Home = enum { play, online, settings, profile, leaderboard, exit, loadout };

const Option = struct {
    name: [:0]const u8,
    note: [:0]const u8,
    tint: rl.Color,
    edge: rl.Color,
    art: Art,
};

const Art = union(enum) {
    bars: usize,
    icon: theme.Icon,
};

const difficulty_options = [_]Option{
    .{ .name = "EASY", .note = "Slow bots, loose aim", .tint = theme.leaf, .edge = theme.moss, .art = .{ .bars = 1 } },
    .{ .name = "NORMAL", .note = "The usual fight", .tint = theme.sun, .edge = theme.amber, .art = .{ .bars = 2 } },
    .{ .name = "HARD", .note = "Fast, tough and accurate", .tint = theme.brick, .edge = theme.clay, .art = .{ .bars = 3 } },
};

const online_options = [_]Option{
    .{ .name = "CREATE ROOM", .note = "Pick a map, share the code", .tint = theme.teal, .edge = theme.deep, .art = .{ .icon = .flag } },
    .{ .name = "JOIN ROOM", .note = "Type a friend's 3 digit code", .tint = theme.cream, .edge = theme.raised, .art = .{ .icon = .join } },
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

fn footer(v: View, keys: []const theme.Hint, pad: []const theme.Hint) void {
    theme.footer(v, keys, pad);
}

fn bodyTop(v: View) f32 {
    return theme.bodyTop(v);
}

fn bodyBottom(v: View) f32 {
    return theme.bodyBottom(v);
}

fn wide(key: u32, r: rl.Rectangle, tone: theme.Tone, focused: bool, e: theme.Reveal, icon: theme.Icon, title: [:0]const u8, sub: [:0]const u8, title_size: f32) theme.Hit {
    return theme.action(key, r, tone, focused, e, icon, title, sub, title_size);
}

fn plain(key: u32, r: rl.Rectangle, tone: theme.Tone, focused: bool, e: theme.Reveal, title: [:0]const u8, size: f32) theme.Hit {
    const v = theme.view();
    const b = theme.button(key, r, v.sp(16), tone, focused, e);
    const f = b.face;

    theme.center(theme.heavy, title, f.x + f.width / 2, f.y + f.height / 2, theme.fit(theme.heavy, title, size, f.width - v.sp(24)), theme.fade(tone.ink, e.a));

    return b;
}

const home_order = [_]Home{ .profile, .leaderboard, .settings, .loadout, .online, .play, .exit };

fn homeStep(sel: usize, by: i32) usize {
    var order: [home_order.len]Home = undefined;
    var n: usize = 0;
    var at: usize = 0;

    for (home_order) |h| {
        if (h == .exit and builtin.abi.isAndroid()) continue;

        if (@backingInt(h) == sel) at = n;

        order[n] = h;
        n += 1;
    }

    return @backingInt(order[@intCast(@mod(@as(i32, @intCast(at)) + by, @as(i32, @intCast(n))))]);
}

const ghost_tone: theme.Tone = .{ .face = theme.fade(theme.night, 0), .edge = theme.night, .ink = theme.cream, .ring = theme.sun };

const Picker = struct {
    sel: *usize,
    chosen: ?Home = null,

    fn take(p: *Picker, which: Home, hit: theme.Hit) void {
        if (hit.hot) p.sel.* = @backingInt(which);

        if (hit.click) p.chosen = which;
    }

    fn on(p: Picker, which: Home) bool {
        return p.sel.* == @backingInt(which);
    }
};

var who_buf: [40]u8 = undefined;

const Who = struct {
    name: [:0]const u8,
    level: ?u32 = null,
    frac: f32 = 0,
    note: [:0]const u8 = "",
};

fn who() Who {
    const c = &profile.card;
    const name = std.fmt.bufPrintSentinel(&who_buf, "{s}", .{net.nameText()}, 0) catch "";

    if (!profile.signedIn()) return .{ .name = name, .note = "Log in for stats" };

    const known = profile.state == .ready and std.ascii.eqlIgnoreCase(net_shared.nameSlice(&c.name), net.nameText());

    if (!known) return .{ .name = name, .note = "Open profile for stats" };

    const prog = shared.profile.progress(c.totals.xp());

    return .{ .name = name, .level = prog.level, .frac = prog.fraction() };
}

fn hexInk(height: f32) [2]f32 {
    const size = @round(height / 0.94);

    return .{ size, @round(size * 0.86) };
}

fn emblem(cx: f32, cy: f32, height: f32, level: ?u32, a: f32) void {
    const size = hexInk(height)[0];

    if (level) |l| {
        profileview.levelChip(cx, cy, size, l, false, a);
    } else {
        theme.icon(.hexagon, cx, cy, size, theme.fade(theme.slate, a));
        theme.icon(.rank, cx, cy, @round(size * 0.46), theme.fade(theme.cream, 0.85 * a));
    }
}

fn playerChip(v: View, r: rl.Rectangle, focused: bool, e: theme.Reveal) theme.Hit {
    const b = theme.button(theme.tag("home", 4), r, v.sp(12), ghost_tone, focused, e);
    const f = b.face;
    const pad = v.sp(8);
    const hex = f.height - pad * 2;
    const ink = hexInk(hex);
    const mid = f.y + f.height / 2;
    const tx = f.x + pad + ink[1] + v.sp(12);
    const room = f.x + f.width - pad - tx;
    const w = who();
    const name_size = theme.fit(theme.heavy, w.name, v.fs(28), room);

    emblem(f.x + pad + ink[1] / 2, mid, hex, w.level, e.a);

    if (w.level != null) {
        const cap = theme.capHeight(theme.heavy, name_size);
        const bar_h = v.sp(8);
        const top = @round(mid - (cap + v.sp(8) + bar_h) / 2);
        const bar: rl.Rectangle = .{ .x = tx, .y = top + cap + v.sp(8), .width = room, .height = bar_h };

        theme.write(theme.heavy, w.name, tx, top + cap / 2, name_size, theme.fade(theme.cream, e.a));
        theme.round(bar, bar_h / 2, theme.fade(theme.cream, 0.16 * e.a));
        theme.round(.{ .x = bar.x, .y = bar.y, .width = @round(@max(bar_h, room * w.frac)), .height = bar_h }, bar_h / 2, theme.fade(theme.sun, e.a));
    } else {
        const note_size = v.fs(20);
        const at = theme.lines(mid, name_size, note_size, v.sp(8));

        theme.write(theme.heavy, w.name, tx, at.title, name_size, theme.fade(theme.cream, e.a));
        theme.write(theme.body, w.note, tx, at.sub, note_size, theme.fade(theme.sun, e.a));
    }

    return b;
}

fn navIcon(v: View) f32 {
    return v.up(theme.capHeight(theme.heavy, v.fs(30)) * 1.5);
}

fn navEntry(v: View, p: *Picker, which: Home, icon: theme.Icon, title: [:0]const u8, r: rl.Rectangle, e: theme.Reveal) void {
    const focused = p.on(which);
    const hit = theme.press(theme.tag("nav", @backingInt(which)), r);
    const hot = theme.pointer.over(r) and theme.pointer.moved;
    const mid = r.y + e.dy + r.height / 2;
    const size = v.fs(30);
    const icon_s = navIcon(v);
    const ink = if (focused) theme.cream else theme.fade(theme.cream, 0.6);
    const bar_h = icon_s + v.sp(8);

    if (focused) theme.round(.{ .x = r.x - v.sp(16), .y = @round(mid - bar_h / 2), .width = v.sp(4), .height = bar_h }, v.sp(4) / 2, theme.fade(theme.teal, e.a));

    theme.icon(icon, r.x + icon_s / 2, mid, icon_s, theme.fade(if (focused) theme.teal else ink, e.a));
    theme.write(theme.heavy, title, r.x + icon_s + v.sp(16), mid, size, theme.fade(ink, e.a));

    if (hot) p.sel.* = @backingInt(which);

    if (hit) p.chosen = which;
}

fn nameTag(v: View, at: rl.Vector2, a: f32) void {
    const w = who();
    const size = v.fs(22);
    const h = v.sp(32);
    const hex = h - v.sp(8);
    const ink = hexInk(hex);
    const tw = @round(theme.measure(theme.heavy, w.name, size));
    const width = v.sp(4) + ink[1] + v.sp(8) + tw + v.sp(12);
    const r: rl.Rectangle = .{ .x = @round(at.x - width / 2), .y = @round(at.y - h), .width = width, .height = h };

    theme.round(r, h / 2, theme.fade(theme.night, 0.72 * a));
    emblem(r.x + v.sp(4) + ink[1] / 2, r.y + h / 2, hex, w.level, a);
    theme.write(theme.heavy, w.name, r.x + v.sp(4) + ink[1] + v.sp(8), r.y + h / 2, size, theme.fade(theme.cream, a));
}

const chip_tone: theme.Tone = .{ .face = theme.fade(theme.night, 0.72), .edge = theme.night, .ink = theme.cream, .ring = theme.sun };

fn loadoutChip(v: View, p: *Picker, r: rl.Rectangle, e: theme.Reveal) void {
    const b = theme.button(theme.tag("home", 5), r, v.sp(12), chip_tone, p.on(.loadout), e);
    const f = b.face;
    const mid = f.y + f.height / 2;
    const icon = v.up(f.height * 0.5);
    const chevron = v.up(f.height * 0.4);
    const ix = f.x + v.sp(16);
    const label_size = v.fs(18);
    const name = menustage.weaponName();
    const tx = ix + icon + v.sp(12);
    const right = f.x + f.width - v.sp(16);
    const label_x = right - chevron - v.sp(8);
    const name_size = theme.fit(theme.heavy, name, v.fs(26), label_x - theme.measure(theme.body, "PRIMARY", label_size) - v.sp(12) - tx);

    theme.icon(.blaster, ix + icon / 2, mid, icon, theme.fade(theme.cream, e.a));
    theme.write(theme.heavy, name, tx, mid, name_size, theme.fade(theme.cream, e.a));
    theme.writeRight(theme.body, "PRIMARY", label_x, mid, label_size, theme.fade(theme.cream, 0.6 * e.a));
    theme.icon(.chevron, right - chevron / 2, mid, chevron, theme.fade(theme.cream, 0.6 * e.a));
    p.take(.loadout, b);
}

fn home(v: View, sel: *usize) ?Home {
    var p: Picker = .{ .sel = sel };
    const chip_h = v.up(@max(v.sp(56), v.tap(48)));
    const pad = v.sp(12);
    const bar_h = chip_h + pad * 2;
    const be = theme.reveal(0);

    rl.DrawRectangle(0, 0, @intFromFloat(v.w), @intFromFloat(bar_h), theme.fade(theme.night, 0.9 * be.a));

    const chip = playerChip(v, .{ .x = v.left - v.sp(8), .y = pad, .width = v.sp(320), .height = chip_h }, false, theme.reveal(0.5));

    if (chip.click) p.chosen = .profile;

    var right = v.right + @floor((chip_h - @round(chip_h * 0.5)) / 2);

    if (!builtin.abi.isAndroid()) {
        const r: rl.Rectangle = .{ .x = right - chip_h, .y = pad, .width = chip_h, .height = chip_h };

        p.take(.exit, theme.iconButton(theme.tag("home", 3), r, ghost_tone, p.on(.exit), theme.reveal(1), .exit));
        right = r.x;
    }

    const gear: rl.Rectangle = .{ .x = right - chip_h, .y = pad, .width = chip_h, .height = chip_h };

    if (theme.iconButton(theme.tag("home", 2), gear, ghost_tone, false, theme.reveal(1), .gear).click) p.chosen = .settings;

    const col_w = v.sp(288);
    const logo_y = bar_h + v.sp(32);

    theme.lockup(v.left, logo_y, col_w, theme.reveal(0.5), theme.reveal(1));

    const row_h = v.up(@max(v.sp(56), v.tap(48)));
    var y = logo_y + theme.lockupHeight(col_w) + v.sp(24) - @round((row_h - navIcon(v)) / 2);

    for ([_]Home{ .profile, .leaderboard, .settings }, [_]theme.Icon{ .rank, .trophy, .gear }, [_][:0]const u8{ "PROFILE", "LEADERBOARD", "SETTINGS" }, 0..) |which, icon, title, i| {
        navEntry(v, &p, which, icon, title, .{ .x = v.left, .y = y, .width = col_w, .height = row_h }, theme.reveal(1.5 + @as(f32, @floatFromInt(i)) * 0.5));
        y += row_h;
    }

    const cw = @min(v.sp(384), v.up(v.width() * 0.32));
    const x = v.right - cw;
    const play_h = v.up(v.tap(96));
    const online_h = v.up(v.tap(64));
    const loadout_h = v.up(v.tap(48));
    const mode_size = v.fs(20);
    const mode_cap = theme.capHeight(theme.body, mode_size);
    const play_y = v.bottom - play_h;
    const mode_cy = play_y - v.sp(12) - mode_cap / 2;
    const online_y = play_y - v.sp(12) - mode_cap - v.sp(24) - online_h;
    const loadout_y = online_y - v.sp(12) - loadout_h;
    const pe = theme.reveal(3);

    loadoutChip(v, &p, .{ .x = x, .y = loadout_y, .width = cw, .height = loadout_h }, theme.reveal(2.5));
    p.take(.online, theme.action(theme.tag("home", 1), .{ .x = x, .y = online_y, .width = cw, .height = online_h }, tones.navy_tone, p.on(.online), theme.reveal(2.8), .signal, "ONLINE", "", v.fs(30)));
    theme.write(theme.body, "OFFLINE VS BOTS", x, mode_cy + pe.dy, mode_size, theme.fade(theme.cream, 0.7 * pe.a));
    p.take(.play, theme.action(theme.tag("home", 0), .{ .x = x, .y = play_y, .width = cw, .height = play_h }, tones.coral_tone, p.on(.play), pe, .play, "PLAY", "", v.fs(60)));

    const free_l = v.left + col_w;
    const free_r = x;

    menustage.x_frac = ((free_l + free_r) / 2) / v.w;
    menustage.area = .{ .x = free_l, .y = bar_h, .width = free_r - free_l, .height = v.h - bar_h };
    menustage.bottom_px = v.sp(48);
    menustage.top_px = v.h - menustage.bottom_px - @round(v.h * 0.76);

    if (menustage.head) |at| {
        if (at.y > bar_h + v.sp(32)) nameTag(v, .{ .x = at.x, .y = at.y }, theme.reveal(2).a);
    }

    if (v.keyed()) {
        const items: []const theme.Hint = if (theme.pad_live) &.{ .{ .key = "D-PAD", .label = "Choose" }, .{ .key = "A", .label = "Select" }, .{ .key = "Y", .label = "Settings" } } else &.{ .{ .key = "ARROWS", .label = "Choose" }, .{ .key = "ENTER", .label = "Select" }, .{ .key = "L", .label = "Loadout" }, .{ .key = "TAB", .label = "Settings" } };

        theme.hints(items, v.left, v.bottom - theme.hintHeight(v) / 2, 0, theme.reveal(6).a);
    }

    return p.chosen;
}

fn art(a: Art, cx: f32, cy: f32, s: f32, ink: rl.Color, off: rl.Color) void {
    switch (a) {
        .icon => |i| theme.icon(i, cx, cy, s, ink),
        .bars => |count| {
            const bw = s * 0.22;
            const step = s * 0.3;

            for (0..3) |i| {
                const fi: f32 = @floatFromInt(i);
                const bh = s * (0.34 + fi * 0.28);

                theme.round(.{ .x = cx - step - bw / 2 + fi * step, .y = cy + s * 0.45 - bh, .width = bw, .height = bh }, bw * 0.34, if (i < count) ink else off);
            }
        },
    }
}

fn cards(v: View, options: []const Option, sel: *usize, reserve: f32) bool {
    const gap = v.sp(24);
    const n: f32 = @floatFromInt(options.len);
    const cw = v.down(@min(v.sp(if (options.len == 2) 440 else 368), (v.width() - gap * (n - 1)) / n));
    const space = bodyBottom(v) - bodyTop(v) - reserve;
    const ch = v.down(@min(v.sp(432), space - v.sp(16)));
    const gx = @round(v.cx() - (cw * n + gap * (n - 1)) / 2);
    const gy = bodyTop(v) + v.down((space - ch) / 2);
    const inset = v.sp(16);
    var chosen = false;

    for (options, 0..) |o, i| {
        const r: rl.Rectangle = .{ .x = gx + (cw + gap) * @as(f32, @floatFromInt(i)), .y = gy, .width = cw, .height = ch };
        const e = theme.reveal(1 + @as(f32, @floatFromInt(i)));
        const b = theme.button(theme.tag("card", i + options.len * 8), r, v.sp(24), tones.cream_tone, i == sel.*, e);
        const f = b.face;
        const tile: rl.Rectangle = .{ .x = f.x + inset, .y = f.y + inset, .width = f.width - inset * 2, .height = v.down(f.height * 0.56) };
        const room = f.y + f.height - (tile.y + tile.height);
        const name_size = theme.fit(theme.heavy, o.name, @min(v.fs(56), @round(room * 0.4)), tile.width);
        const note_size = theme.fit(theme.body, o.note, @min(v.fs(24), @round(room * 0.2)), tile.width);
        const at = theme.lines(tile.y + tile.height + room / 2, name_size, note_size, v.sp(16));
        const cx = f.x + f.width / 2;

        if (b.hot) sel.* = i;

        if (b.click) {
            sel.* = i;
            chosen = true;
        }

        theme.round(tile, v.sp(16), theme.fade(theme.surface, e.a));
        art(o.art, tile.x + tile.width / 2, tile.y + tile.height / 2, @round(@min(tile.height * 0.62, v.sp(152))), theme.fade(o.tint, e.a), theme.fade(theme.raised, e.a));
        theme.center(theme.heavy, o.name, cx, at.title, name_size, theme.fade(theme.cream, e.a));
        theme.center(theme.body, o.note, cx, at.sub, note_size, theme.fade(theme.mist, e.a));
    }

    return chosen;
}

fn pill(cx: f32, y: f32, text: [:0]const u8, face: rl.Color, ink: rl.Color, e: theme.Reveal) void {
    const v = theme.view();
    const size = v.fs(24);
    const h = v.sp(48);
    const w = v.up(theme.measure(theme.body, text, size)) + v.sp(48);
    const r: rl.Rectangle = .{ .x = @round(cx - w / 2), .y = @round(y + e.dy), .width = w, .height = h };

    theme.round(r, h / 2, theme.fade(face, e.a));
    theme.center(theme.body, text, cx, r.y + h / 2, size, theme.fade(ink, e.a));
}

fn drawField(f: rl.Rectangle, a: f32, focused: bool, hint: [:0]const u8, text: [:0]const u8, secret: bool, cap_text: [:0]const u8) void {
    const v = theme.view();
    const radius = v.sp(16);
    const size = @min(v.fs(40), @round(f.height * 0.5));
    const mid = f.y + f.height / 2;
    const tx = f.x + v.sp(24);
    const cap = theme.capHeight(theme.heavy, size);
    const cap_size = v.fs(20);

    if (focused) theme.round(theme.grow(f, v.unit), radius + v.unit, theme.fade(theme.teal, a));

    theme.panel(f, radius, theme.surface, a);

    if (text.len == 0) theme.write(theme.body, hint, tx, mid, @round(size * 0.8), theme.fade(theme.mist, a));

    var end = tx;

    if (secret) {
        const d = v.up(size * 0.34);
        const step = d + v.sp(8);
        const shown = @min(text.len, 14);

        for (0..shown) |i| theme.round(.{ .x = tx + @as(f32, @floatFromInt(i)) * step, .y = @round(mid - d / 2), .width = d, .height = d }, d / 2, theme.fade(theme.cream, a));

        end = tx + @as(f32, @floatFromInt(shown)) * step - v.sp(8);
    } else {
        theme.write(theme.heavy, text, tx, mid, size, theme.fade(theme.cream, a));

        end = tx + @round(theme.measure(theme.heavy, text, size));
    }

    const caret_h = v.up(cap * 1.4);

    if (focused and @mod(rl.GetTime(), 1.0) < 0.55) theme.round(.{ .x = end + v.sp(4), .y = @round(mid - caret_h / 2), .width = v.sp(4), .height = caret_h }, v.sp(4) / 2, theme.fade(theme.teal, a));

    if (focused) theme.writeRight(theme.body, cap_text, f.x + f.width - v.sp(24), mid, cap_size, theme.fade(theme.mist, a));
}

var pass_draw: [40]u8 = undefined;
var count_draw: [16]u8 = undefined;
var pass_draw_count: [8]u8 = undefined;

fn nameScreen(v: View, entry: *NameEntry, back: *bool, err: ?[:0]const u8) ?usize {
    const compact = v.cramped();
    const gap = v.sp(12);
    const head = theme.headerHeight(v);
    const field_h = if (compact) head else v.up(v.tap(88));
    const rows: f32 = key_rows.len + 1;
    const keys_top = if (compact) v.top + head + v.sp(24) else bodyTop(v) + field_h + v.sp(24);
    const fit_h = (bodyBottom(v) - keys_top - gap * (rows - 1)) / rows;
    const kh = v.down(@min(@max(v.tap(80), v.sp(80)), fit_h));
    const spare = bodyBottom(v) - keys_top - kh * rows - gap * (rows - 1);
    const lift = if (compact) 0 else v.down(spare / 2);
    const top = keys_top + lift;
    const kw = v.down(@min(kh * 1.5, (v.width() - gap * (key_cols - 1)) / key_cols));
    const span = kw * key_cols + gap * (key_cols - 1);
    const kx = @round(v.cx() - span / 2);
    const title_x = v.left + head + v.sp(24);
    const title_size = theme.titleSize(v);
    var press: ?usize = null;

    back.* = theme.header(if (compact) "" else "ACCOUNT", err orelse (if (compact) "" else "A new name creates your account"));

    const field_x = if (compact) title_x + v.up(theme.measure(theme.heavy, "ACCOUNT", title_size)) + v.sp(32) else kx;
    const field_w = if (compact) v.right - field_x else span;
    const field: rl.Rectangle = .{ .x = field_x, .y = if (compact) v.top else bodyTop(v) + lift, .width = field_w, .height = field_h };
    const e = theme.reveal(1);
    const f = e.move(field);
    const name_w = v.down((f.width - gap) * 0.52);
    const name_box: rl.Rectangle = .{ .x = f.x, .y = f.y, .width = name_w, .height = f.height };
    const pass_box: rl.Rectangle = .{ .x = f.x + name_w + gap, .y = f.y, .width = f.width - name_w - gap, .height = f.height };
    const shown = std.fmt.bufPrintSentinel(&name_draw, "{s}", .{entry.text[0..entry.len]}, 0) catch "";
    const hidden = std.fmt.bufPrintSentinel(&pass_draw, "{s}", .{entry.pass[0..entry.pass_len]}, 0) catch "";
    const name_count = std.fmt.bufPrintSentinel(&count_draw, "{d} / {d}", .{ entry.len, entry.text.len }, 0) catch "";
    const pass_count = std.fmt.bufPrintSentinel(&pass_draw_count, "{d}+", .{shared.login.pass_min}, 0) catch "";

    if (compact) theme.write(theme.heavy, "ACCOUNT", title_x, v.top + head / 2 + e.dy, title_size, theme.fade(theme.cream, e.a));

    if (theme.pointer.pressed and theme.settled()) {
        if (theme.pointer.over(name_box) and entry.field != 0) entry.select(0);

        if (theme.pointer.over(pass_box) and entry.field != 1) entry.select(1);
    }

    drawField(name_box, e.a, entry.field == 0, "Name", shown, false, name_count);
    drawField(pass_box, e.a, entry.field == 1, "Password", hidden, true, pass_count);

    for (keyboard, 0..) |k, i| {
        const r: rl.Rectangle = .{
            .x = kx + (kw + gap) * @as(f32, @floatFromInt(k.col)),
            .y = top + (kh + gap) * @as(f32, @floatFromInt(k.row)),
            .width = kw * @as(f32, @floatFromInt(k.span)) + gap * @as(f32, @floatFromInt(k.span - 1)),
            .height = kh,
        };
        const is_done = k.action == .done;
        const tone = if (is_done) (if (entry.ready()) tones.coral_tone else tones.dim_tone) else if (k.action == .shift and entry.upper) tones.teal_tone else if (k.action != .char) tones.sand_tone else tones.cream_tone;
        const in = theme.reveal(1.4 + @as(f32, @floatFromInt(k.row)) * 0.5 + @as(f32, @floatFromInt(k.col)) * 0.06);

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

        _ = plain(theme.tag("key", i), r, tone, i == entry.focus and v.keyed(), in, label, if (k.action != .char) v.fs(26) else v.fs(36));
    }

    footer(v, &.{ .{ .key = "ENTER", .label = "Done" }, .{ .key = "ESC", .label = "Back" } }, &.{ .{ .key = "A", .label = "Type" }, .{ .key = "X", .label = "Delete" }, .{ .key = "Y", .label = "Shift" }, .{ .key = "START", .label = "Done" }, .{ .key = "B", .label = "Back" } });

    return press;
}

fn joinScreen(v: View, digits: [3]u8, typed: usize, focus: *usize, err: ?[:0]const u8) ?usize {
    const gap = v.sp(16);
    const top = bodyTop(v);
    const space = bodyBottom(v) - top;
    const kh = v.down(@min(@max(v.tap(96), v.sp(96)), (space - gap * 3) / 4));
    const kw = v.down(kh * 1.5);
    const grid_w = kw * 3 + gap * 2;
    const grid_h = kh * 4 + gap * 3;
    const kx = @round(v.cx() + v.width() * 0.23 - grid_w / 2);
    const ky = top + v.down((space - grid_h) / 2);
    const left = @round(v.cx() - v.width() * 0.2);
    const bw = v.down(@min(v.sp(160), v.width() * 0.13));
    const bh = v.down(bw * 1.28);
    const bgap = v.sp(24);
    const bx = @round(left - (bw * 3 + bgap * 2) / 2);
    const by = @round(ky + grid_h / 2 - bh / 2);
    const label_size = v.fs(32);
    const label_cap = theme.capHeight(theme.heavy, label_size);
    const radius = v.sp(24);
    var press: ?usize = null;

    const e = theme.reveal(1);

    theme.center(theme.heavy, "ROOM CODE", left, by - v.sp(24) - label_cap / 2 + e.dy, label_size, theme.fade(theme.mist, e.a));

    for (0..3) |i| {
        const in = theme.reveal(1.4 + @as(f32, @floatFromInt(i)) * 0.5);
        const r = in.move(.{ .x = bx + (bw + bgap) * @as(f32, @floatFromInt(i)), .y = by, .width = bw, .height = bh });

        if (i == typed) theme.round(theme.grow(r, v.unit), radius + v.unit, theme.fade(theme.teal, in.a));

        theme.panel(r, radius, theme.surface, in.a);

        if (i < typed) {
            var one = [2:0]u8{ '0' + digits[i], 0 };

            theme.center(theme.heavy, one[0..1 :0], r.x + bw / 2, r.y + bh / 2, @round(bh * 0.6), theme.fade(theme.cream, in.a));
        }
    }

    if (err) |msg| pill(left, by + bh + v.sp(32), msg, theme.brick, theme.cream, theme.reveal(0));

    for (keypad, 0..) |label, i| {
        const col: f32 = @floatFromInt(i % 3);
        const row: f32 = @floatFromInt(i / 3);
        const r: rl.Rectangle = .{ .x = kx + (kw + gap) * col, .y = ky + (kh + gap) * row, .width = kw, .height = kh };
        const tone = if (i == 11) (if (typed == 3) tones.coral_tone else tones.dim_tone) else if (i == 9) tones.sand_tone else tones.cream_tone;

        if (theme.pointer.over(r)) {
            if (theme.pointer.moved) focus.* = i;

            if (theme.pointer.pressed and theme.settled()) {
                focus.* = i;
                press = i;
            }
        }

        _ = plain(theme.tag("pad", i), r, tone, i == focus.* and v.keyed(), theme.reveal(1.6 + row * 0.6 + col * 0.15), label, if (label.len > 1) v.fs(32) else v.fs(48));
    }

    footer(v, &.{ .{ .key = "0-9", .label = "Type" }, .{ .key = "BKSP", .label = "Delete" }, .{ .key = "ESC", .label = "Back" } }, &.{ .{ .key = "A", .label = "Type" }, .{ .key = "X", .label = "Delete" }, .{ .key = "B", .label = "Back" } });

    return press;
}

const Connect = enum { none, retry, cancel };

fn connecting(v: View, joining: bool) Connect {
    const e = theme.reveal(0);
    const failed = net.status == .timeout or net.status == .rejected;
    const label: [:0]const u8 = if (net.status == .timeout) "SERVER NOT REACHABLE" else if (net.status == .rejected) "COULD NOT JOIN" else if (joining) "JOINING ROOM" else "CREATING ROOM";
    const note: [:0]const u8 = if (net.status == .rejected) reasonText(net.reason) else if (net.status == .timeout) "Check the connection and try again" else "Talking to the server";
    const pw = v.down(@min(v.sp(704), v.width()));
    const pad = v.sp(32);
    const art_s = v.sp(96);
    const title_size = theme.fit(theme.heavy, label, v.fs(48), pw - pad * 2);
    const note_size = v.fs(24);
    const tcap = theme.capHeight(theme.heavy, title_size);
    const ncap = theme.capHeight(theme.body, note_size);
    const bh = v.up(v.tap(80));
    const bgap = v.sp(16);
    const bw = v.down(@min(v.sp(248), (pw - pad * 2 - bgap) / 2));
    const ph = pad + art_s + v.sp(24) + tcap + v.sp(12) + ncap + v.sp(32) + bh + pad;
    const r = e.move(.{ .x = @round(v.cx() - pw / 2), .y = v.top + v.down((v.height() - ph) / 2), .width = pw, .height = ph });
    const art_cy = r.y + pad + art_s / 2;
    const title_cy = r.y + pad + art_s + v.sp(24) + tcap / 2;
    const note_cy = title_cy + tcap / 2 + v.sp(12) + ncap / 2;
    const by = r.y + ph - pad - bh;
    var out: Connect = .none;

    theme.panel(r, v.sp(32), theme.surface, e.a);

    if (failed) {
        theme.dot(v.cx(), art_cy, art_s / 2, theme.fade(theme.brick, e.a));
        theme.icon(.signal, v.cx(), art_cy, @round(art_s * 0.62), theme.fade(theme.cream, e.a));
    } else {
        theme.spinner(v.cx(), art_cy, art_s / 2, theme.fade(theme.raised, e.a), theme.fade(theme.teal, e.a));
    }

    theme.center(theme.heavy, label, v.cx(), title_cy, title_size, theme.fade(theme.cream, e.a));
    theme.center(theme.body, note, v.cx(), note_cy, note_size, theme.fade(theme.mist, e.a));

    if (failed) {
        if (plain(theme.tag("connect", 0), .{ .x = v.cx() - bgap / 2 - bw, .y = by, .width = bw, .height = bh }, tones.coral_tone, true, e, "RETRY", v.fs(36)).click) out = .retry;
        if (plain(theme.tag("connect", 1), .{ .x = v.cx() + bgap / 2, .y = by, .width = bw, .height = bh }, tones.sand_tone, false, e, "BACK", v.fs(36)).click) out = .cancel;

        footer(v, &.{ .{ .key = "ENTER", .label = "Retry" }, .{ .key = "ESC", .label = "Back" } }, &.{ .{ .key = "A", .label = "Retry" }, .{ .key = "B", .label = "Back" } });
    } else {
        if (plain(theme.tag("connect", 2), .{ .x = @round(v.cx() - bw / 2), .y = by, .width = bw, .height = bh }, tones.sand_tone, false, e, "CANCEL", v.fs(36)).click) out = .cancel;

        footer(v, &.{.{ .key = "ESC", .label = "Cancel" }}, &.{.{ .key = "B", .label = "Cancel" }});
    }

    return out;
}

const Code = enum { none, start, close };

fn codeScreen(v: View) Code {
    var out: Code = .none;

    if (theme.header("ROOM READY", "Share this code with your friends")) out = .close;

    const head = theme.headerHeight(v);
    const back: rl.Rectangle = .{ .x = v.left, .y = v.top, .width = head, .height = head };
    const bh = v.up(v.tap(104));
    const top = bodyTop(v);
    const space = bodyBottom(v) - top;
    const pw = v.down(@min(v.sp(1120), v.width()));
    const ph = v.down(@min(v.sp(400), space - bh - v.sp(32)));
    const y = top + v.down(@max(0, (space - ph - bh - v.sp(32)) / 2));
    const e = theme.reveal(1);
    const r = e.move(.{ .x = @round(v.cx() - pw / 2), .y = y, .width = pw, .height = ph });
    const inset = v.sp(24);
    const name_size = v.fs(36);
    const name_cap = theme.capHeight(theme.heavy, name_size);
    const shot_w = v.down(pw * 0.4);
    const shot: rl.Rectangle = .{ .x = r.x + inset, .y = r.y + inset, .width = shot_w, .height = ph - inset * 2 - v.sp(16) - name_cap };

    theme.panel(r, v.sp(32), theme.surface, e.a);

    if (net.map < std.enums.values(Map).len) {
        const m: Map = @fromBackingInt(@intCast(net.map));

        mapselect.picture(m, shot, v.sp(16), theme.surface, rl.WHITE, e.a);

        if (shared.maps.get(m)) |d| theme.center(theme.heavy, d.name, shot.x + shot.width / 2, shot.y + shot.height + v.sp(16) + name_cap / 2, name_size, theme.fade(theme.cream, e.a));
    }

    const right = shot.x + shot_w + inset;
    const rw = r.x + pw - inset - right;
    const mid = right + rw / 2;
    const tgap = v.sp(16);
    const label_size = v.fs(32);
    const label_cap = theme.capHeight(theme.heavy, label_size);
    const tw = v.down(@min(v.sp(164), (rw - tgap * 2) / 3));
    const th = v.down(@min(tw * 1.34, ph - inset * 2 - label_cap - v.sp(24)));
    const block_top = r.y + v.down((ph - label_cap - v.sp(24) - th) / 2);
    const tx = @round(mid - (tw * 3 + tgap * 2) / 2);
    const ty = block_top + label_cap + v.sp(24);
    var buf: [8]u8 = undefined;
    const room = std.fmt.bufPrintSentinel(&buf, "{d:0>3}", .{net.code}, 0) catch "---";
    const font = theme.displayFont(th * 0.8);

    theme.center(theme.heavy, "ROOM CODE", mid, block_top + label_cap / 2, label_size, theme.fade(theme.teal, e.a));

    for (0..3) |i| {
        const in = theme.reveal(2 + @as(f32, @floatFromInt(i)));
        const tile = in.move(.{ .x = tx + (tw + tgap) * @as(f32, @floatFromInt(i)), .y = ty, .width = tw, .height = th });
        var one = [2:0]u8{ room[@min(i, room.len - 1)], 0 };

        theme.round(tile, v.sp(16), theme.fade(theme.raised, in.a));
        theme.center(font, one[0..1 :0], tile.x + tw / 2, tile.y + th / 2, @round(th * 0.8), theme.fade(theme.cream, in.a));
    }

    const bw = v.down(@min(v.sp(520), pw));

    _ = wide(theme.tag("start", 0), .{ .x = @round(v.cx() - bw / 2), .y = y + ph + v.sp(32), .width = bw, .height = bh }, tones.coral_tone, true, theme.reveal(5), .play, "START MATCH", "", v.fs(48));

    if (!theme.pointer.over(back) and theme.press(theme.tag("anywhere", 0), .{ .x = 0, .y = 0, .width = v.w, .height = v.h })) out = .start;

    footer(v, &.{ .{ .key = "ENTER", .label = "Start" }, .{ .key = "ESC", .label = "Close the room" } }, &.{ .{ .key = "A", .label = "Start" }, .{ .key = "B", .label = "Close the room" } });

    return out;
}

var kit: loadout_mod.Loadout = .{};
var test_gun = false;
var kit_icons: ?icons_mod.Icons = null;
var stand_in: game_mod.Game = undefined;

fn openLoadout() bool {
    menustage.loadArts();

    if (app.kept_arts == null) return false;

    if (kit_icons == null) kit_icons = icons_mod.Icons.build(&app.kept_arts.?, null);

    stand_in.arsenal = menustage.arsenal;
    kit.show(&stand_in, false);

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

    if (!profileview.in_content and rl.IsMouseButtonPressed(rl.MOUSE_BUTTON_LEFT) and rl.CheckCollisionPointRec(rl.GetMousePosition(), area)) profileview.in_content = true;

    kit.open = true;
    kit.t = 1;

    if (profileview.in_content) {
        kit.update(rl.GetFrameTime(), padId(), &stand_in);

        if (!kit.open) profileview.in_content = false;

        kit.open = true;
        menustage.arsenal = stand_in.arsenal;
    }

    kit.draw(&(kit_icons orelse return), &stand_in, theme.pad_live);

    if (profileview.in_content) footer(theme.screenView(), &.{ .{ .key = "Q / E", .label = "Class" }, .{ .key = "ENTER", .label = "Equip" }, .{ .key = "R", .label = "Rarity" }, .{ .key = "ESC", .label = "Tabs" } }, &.{ .{ .key = "LB / RB", .label = "Class" }, .{ .key = "A", .label = "Equip" }, .{ .key = "X", .label = "Rarity" }, .{ .key = "B", .label = "Tabs" } });
}

fn leaveGuns() void {
    kit.open = false;
    kit.t = 0;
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
    kit = .{};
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
        menustage.turning = screen == .profile;
        menustage.control(dt, staged and !busy, stageNudge());
        theme.dim(if (staged) 0 else 0.58);

        switch (screen) {
            .home => {
                if (in.dx + in.dy != 0) sel = homeStep(sel, in.dx + in.dy);

                var chosen = if (menu.t > 0.5) null else home(v, &sel);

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
                kit.update(dt, padId(), &stand_in);

                if (kit_icons) |*icons| {
                    menustage.arsenal = stand_in.arsenal;
                    kit.draw(icons, &stand_in, theme.pad_live);
                }

                if (!kit.open and kit.t <= 0) next = .home;
            },
            .difficulty => {
                if (in.dx != 0) diff_sel = @intCast(@mod(@as(i32, @intCast(diff_sel)) + in.dx, @as(i32, difficulty_options.len)));

                const back = theme.header("DIFFICULTY", "Bots get faster, tougher and more accurate");
                const click = cards(v, &difficulty_options, &diff_sel, 0);

                footer(v, &.{ .{ .key = "ARROWS", .label = "Choose" }, .{ .key = "ENTER", .label = "Select" }, .{ .key = "ESC", .label = "Back" } }, &.{ .{ .key = "D-PAD", .label = "Choose" }, .{ .key = "A", .label = "Select" }, .{ .key = "B", .label = "Back" } });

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

                const back = theme.header("ONLINE", "One player creates a room, the others join with its code");
                const chip_h = v.up(v.tap(64));
                const click = cards(v, &online_options, &online_sel, chip_h + v.sp(24));
                var label_buf: [64]u8 = undefined;
                const playing_as = std.fmt.bufPrintSentinel(&label_buf, "Playing as {s}", .{net.nameText()}, 0) catch "";
                const name_size = v.fs(28);
                const change_size = v.fs(24);
                const chip_pad = v.sp(32);
                const chip_w = v.up(@min(theme.measure(theme.heavy, playing_as, name_size) + v.sp(32) + theme.measure(theme.body, "Change", change_size) + chip_pad * 2, v.width()));
                const chip_r: rl.Rectangle = .{ .x = @round(v.cx() - chip_w / 2), .y = bodyBottom(v) - chip_h, .width = chip_w, .height = chip_h };
                const ce = theme.reveal(3);
                const chip = theme.button(theme.tag("who", 0), chip_r, chip_h / 2, tones.navy_tone, theme.pointer.over(chip_r), ce);
                const mid = chip.face.y + chip.face.height / 2;

                theme.write(theme.heavy, playing_as, chip.face.x + chip_pad, mid, name_size, theme.fade(theme.cream, ce.a));
                theme.writeRight(theme.body, "Change", chip.face.x + chip.face.width - chip_pad, mid, change_size, theme.fade(theme.teal, ce.a));

                if (err) |msg| pill(v.cx(), chip_r.y - v.sp(24) - v.sp(48), msg, theme.brick, theme.cream, theme.reveal(0));

                footer(v, &.{ .{ .key = "ARROWS", .label = "Choose" }, .{ .key = "ENTER", .label = "Select" }, .{ .key = "ESC", .label = "Back" } }, &.{ .{ .key = "D-PAD", .label = "Choose" }, .{ .key = "A", .label = "Select" }, .{ .key = "B", .label = "Back" } });

                if (in.back or back or chip.click) {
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

                const back = theme.header("JOIN ROOM", "Type the 3 digit code your friend sees");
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
