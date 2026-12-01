const std = @import("std");
const builtin = @import("builtin");
const rl = @import("raylib");
const shared = @import("shared");
const net = @import("net.zig");
const mapselect = @import("mapselect.zig");
const garage = @import("garage.zig");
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
const race = @import("race.zig");
const rumble = @import("rumble.zig");
const kit = @import("kit.zig");
const records = @import("records.zig");
const hud = @import("hud.zig");

const Map = shared.terrain.Map;
const net_shared = shared.net;
const View = theme.View;

const Screen = enum { home, mode, difficulty, race_setup, name, online, length, join, connecting, code, profile, leaderboard, loadout };

const Option = struct {
    name: [:0]const u8,
    note: [:0]const u8,
    art: Art,
};

const Art = union(enum) {
    bars: usize,
    icon: theme.Icon,
    digits: [:0]const u8,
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

const length_options = [_]Option{
    .{ .name = "QUICK", .note = "10 minute rounds", .art = .{ .digits = "10" } },
    .{ .name = "STANDARD", .note = "15 minute rounds", .art = .{ .digits = "15" } },
    .{ .name = "LONG", .note = "20 minute rounds", .art = .{ .digits = "20" } },
};

const mode_options = [_]Option{
    .{ .name = "COMBAT", .note = "The current game", .art = .{ .icon = .crosshair } },
    .{ .name = "RACING", .note = "You against 10 bots", .art = .{ .icon = .flag } },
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

fn previewRumble(dt: f32) void {
    const pads = @import("pads.zig");
    const found = padId();

    rumble.attach(if (found) |id| pads.name(id) else "");
    rumble.drive(dt, .{ .pad = found != null, .phone = builtin.abi.isAndroid(), .live = false, .on = settings.vibration, .strength = settings.vibration_strength });
}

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
    const bw = @round(s * 0.18);
    const between = @round(s * 0.12);
    const left = @round(cx - (bw * 3 + between * 2) / 2);
    const foot = @round(cy + s * 0.4);

    for (0..3) |i| {
        const fi: f32 = @floatFromInt(i);
        const bh = @round(s * (0.36 + fi * 0.22));

        kit.rounded(.{ .x = left + fi * (bw + between), .y = foot - bh, .width = bw, .height = bh }, @round(bw * 0.3), if (i < count) kit.cream else kit.faint, if (i < count) a else 0.45 * a);
    }
}

fn art(which: Art, cx: f32, cy: f32, s: f32, a: f32) void {
    switch (which) {
        .icon => |i| theme.icon(i, cx, cy, s, theme.fade(kit.cream, a)),
        .bars => |count| bars(count, cx, cy, s, a),
        .digits => |text| theme.centerInk(theme.heavy, text, cx, cy, @round(s * 1.1), theme.fade(kit.cream, a)),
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
        const name_size = theme.fitInk(theme.heavy, o.name, @round(@min(v.fs(48), r.height * 0.14)), room);
        const note_size = theme.fitInk(theme.body, o.note, @round(@min(v.fs(26), r.height * 0.09)), room);
        const name_cap = theme.capHeight(theme.heavy, name_size);
        const note_cap = theme.capHeight(theme.body, note_size);
        const art_s = @round(@min(r.height * 0.32, v.sp(96)));
        const top = @round(r.y + (r.height - art_s - kit.pad(v) - name_cap - gap - note_cap) / 2);
        const name_cy = top + art_s + kit.pad(v) + name_cap / 2;

        if (theme.pointer.moved and theme.pointer.over(r)) sel.* = i;

        if (theme.press(key, r)) {
            sel.* = i;
            chosen = true;
        }

        kit.row(r, if (i == sel.*) .selected else .normal, e.a);
        art(o.art, cx, top + art_s / 2, art_s, e.a);
        theme.centerInk(theme.heavy, o.name, cx, name_cy, name_size, theme.fade(kit.cream, e.a));
        theme.centerInk(theme.body, o.note, cx, name_cy + name_cap / 2 + gap + note_cap / 2, note_size, theme.fade(kit.muted, e.a));
    }

    return chosen;
}

fn plain(key: u32, r: rl.Rectangle, primary: bool, focused: bool, e: theme.Reveal, title: [:0]const u8, size: f32) bool {
    return kit.button(key, e.move(r), title, .{ .state = if (focused) .selected else .normal, .primary = primary, .size = size }, e.a);
}

const SetupResult = enum { none, back, start };

var race_map: Map = .racing;

const Class = @FieldType(shared.vehicle.Spec, "class");

var other_ride: usize = 3;

fn rosterCount(class: Class) usize {
    var n: usize = 0;

    for (shared.vehicle.specs) |spec| {
        if (spec.class == class) n += 1;
    }

    return n;
}

fn rosterKind(class: Class, index: usize) usize {
    var seen: usize = 0;

    for (shared.vehicle.specs, 0..) |spec, kind| {
        if (spec.class != class) continue;
        if (seen == index) return kind;

        seen += 1;
    }

    return 0;
}

fn rosterIndex(kind: usize) usize {
    var seen: usize = 0;

    for (shared.vehicle.specs[0..kind]) |spec| {
        if (spec.class == shared.vehicle.specs[kind].class) seen += 1;
    }

    return seen;
}

fn switchRide(ride: *usize, class: Class) void {
    if (shared.vehicle.specs[ride.*].class == class) return;

    const next = other_ride;

    other_ride = ride.*;
    ride.* = if (shared.vehicle.specs[next].class == class) next else rosterKind(class, 0);
}

const car_cols = 5;
const grid_rows = (@as(usize, @max(rosterCount(.car), rosterCount(.bike))) + car_cols - 1) / car_cols;

fn raceSetup(v: View, in: Input, focus: *usize, ride: *usize, laps: *usize, difficulty: *usize) SetupResult {
    const lap_values = [_]u8{ 1, 3, 5 };
    const difficulty_names = [_][:0]const u8{ "EASY", "NORMAL", "HARD" };
    const pad = @import("pads.zig").find();
    var swap = rl.IsKeyPressed(rl.KEY_Q) or rl.IsKeyPressed(rl.KEY_E);

    if (pad) |id| swap = swap or rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_LEFT_TRIGGER_1) or rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_RIGHT_TRIGGER_1);

    if (focus.* == 4) {
        if (in.dx != 0) switchRide(ride, if (in.dx > 0) .bike else .car);
        if (in.dy > 0) focus.* = 0;
    } else if (focus.* == 0) {
        const total: i32 = @intCast(rosterCount(shared.vehicle.specs[ride.*].class));
        var at: i32 = @intCast(rosterIndex(ride.*));

        if (in.dx != 0) at = @mod(at + in.dx, total);

        if (in.dy < 0) {
            if (at >= car_cols) at -= car_cols else focus.* = 4;
        }

        if (in.dy > 0) {
            if (at + car_cols < total) {
                at += car_cols;
            } else if (@divTrunc(at, car_cols) < @divTrunc(total - 1, car_cols)) {
                at = total - 1;
            } else {
                focus.* = 3;
            }
        }

        ride.* = rosterKind(shared.vehicle.specs[ride.*].class, @intCast(at));
    } else {
        if (in.dx != 0) focus.* = @intCast(std.math.clamp(@as(i32, @intCast(focus.*)) + in.dx, 1, 3));
        if (in.dy < 0) focus.* = 0;
    }

    if (swap) switchRide(ride, if (shared.vehicle.specs[ride.*].class == .car) .bike else .car);

    var start = false;

    if (in.ok) {
        switch (focus.*) {
            0 => focus.* = 3,
            1 => laps.* = (laps.* + 1) % lap_values.len,
            2 => difficulty.* = (difficulty.* + 1) % difficulty_names.len,
            4 => focus.* = 0,
            else => start = true,
        }
    }

    const route: [:0]const u8 = if (race_map == .racing) "Highway development route" else if (shared.maps.get(race_map)) |d| d.name else "";
    const back = kit.header("RACE SETUP", route);

    if (back or in.back) return .back;

    routePreview(v, race_map);

    const class_names = [_][:0]const u8{ "CARS", "BIKES" };
    const classes = [_]Class{ .car, .bike };
    const head_h = theme.headerHeight(v);
    const tab_w = v.sp(176);
    const strip: rl.Rectangle = .{ .x = v.right - head_h * 2 - kit.gap(v) - tab_w * 2, .y = v.top, .width = tab_w * 2, .height = head_h };
    const active: usize = if (shared.vehicle.specs[ride.*].class == .car) 0 else 1;

    if (focus.* == 4) kit.halo(strip, kit.navy, theme.reveal(0.5).a);

    kit.panel(strip, theme.reveal(0.5).a);

    if (kit.tabs(theme.tag("raceclass", 0), strip, &class_names, active, .across, theme.reveal(0.5).a)) |i| {
        switchRide(ride, classes[i]);
        focus.* = 0;
    }

    const gap = kit.gap(v);
    const width = v.down(@min(v.sp(1536), v.width()));
    const x = @round(v.cx() - width / 2);
    const top = kit.bodyTop(v);
    const action_h = v.up(v.tap(72));
    const row_h = @floor((kit.bodyBottom(v) - top - action_h - gap * grid_rows) / grid_rows);
    const area_h = row_h * grid_rows + gap * (grid_rows - 1);
    const rough = @floor((width * 0.58 - gap * (car_cols - 1)) / car_cols);
    const card_w = rough - @mod(rough * car_cols + gap * (car_cols - 2), 2);
    const grid_w = card_w * car_cols + gap * (car_cols - 1);
    const class = shared.vehicle.specs[ride.*].class;
    const count = rosterCount(class);

    garage.frame();

    for (0..count) |i| {
        const row = i / car_cols;
        const r: rl.Rectangle = .{
            .x = x + (card_w + gap) * @as(f32, @floatFromInt(i % car_cols)),
            .y = top + (row_h + gap) * @as(f32, @floatFromInt(row)),
            .width = card_w,
            .height = row_h,
        };
        const kind = rosterKind(class, i);
        const spec = shared.vehicle.specs[kind];
        const chosen = kind == ride.*;
        const e = theme.reveal(0.5 + @as(f32, @floatFromInt(row + i % car_cols)) * 0.3);
        const f = e.move(r);
        const click = theme.press(theme.tag("racecar", kind), f);

        if (chosen and focus.* == 0) kit.row(f, .selected, e.a) else kit.card(f, if (chosen) kit.raised else if (kit.hovering(f)) kit.line else kit.slab, e.a);

        if (chosen and focus.* != 0) kit.under(f, kit.stroke(v) * 2, kit.red, e.a);

        const name_size = theme.fitInk(theme.heavy, spec.name, v.fs(21), card_w - gap * 2);
        const name_cap = theme.capHeight(theme.heavy, v.fs(21));
        const shot_w = f.width - gap * 2;
        const shot_h = @round(@min(shot_w * 0.75, f.height - name_cap - gap * 3));
        const block_y = @round(f.y + (f.height - shot_h - gap - name_cap) / 2);

        garage.picture(kind, .{ .x = f.x + gap, .y = block_y, .width = shot_w, .height = shot_h }, e.a);
        theme.centerInk(theme.heavy, spec.name, f.x + f.width / 2, block_y + shot_h + gap + name_cap / 2, name_size, theme.fade(if (chosen) kit.cream else kit.muted, e.a));

        if (click) {
            ride.* = kind;
            focus.* = 0;
        }
    }

    const picked = shared.vehicle.specs[ride.*];
    const stage: rl.Rectangle = .{ .x = x + grid_w + gap, .y = top, .width = width - grid_w - gap, .height = area_h };
    const small_cap = theme.capHeight(theme.heavy, v.fs(19));
    const info_h = kit.pad(v) * 2 + small_cap * 2 + gap;
    const view_box: rl.Rectangle = .{ .x = stage.x + gap, .y = stage.y + gap, .width = stage.width - gap * 2, .height = stage.height - info_h - gap };
    var turn: f32 = 0;

    if (pad) |id| {
        const axis = rl.GetGamepadAxisMovement(id, rl.GAMEPAD_AXIS_RIGHT_X);

        if (@abs(axis) > 0.2) turn = axis;
    }

    kit.panel(stage, theme.reveal(1).a);
    garage.preview(ride.*, view_box, rl.GetFrameTime(), turn, theme.reveal(1.5).a);

    const info_y = view_box.y + view_box.height;
    const left_x = stage.x + kit.pad(v);
    const inner = stage.width - kit.pad(v) * 2;
    const name_mid = @round(info_y + info_h / 2);

    var taken: f32 = 0;

    if (records.kept(race_map)) {
        const count_laps = lap_values[laps.*];
        var lap_time: [32]u8 = undefined;
        var run_time: [32]u8 = undefined;
        var run_label: [32]u8 = undefined;
        const rows = [_][2][:0]const u8{
            .{ "Best lap", hud.raceTime(&lap_time, records.lap(@intCast(ride.*))) },
            .{ std.fmt.bufPrintSentinel(&run_label, "Best {d} lap race", .{count_laps}, 0) catch "", hud.raceTime(&run_time, records.time(@intCast(ride.*), count_laps)) },
        };
        const size = v.fs(19);
        const value_w = theme.inkWidth(theme.heavy, "00:00.000", size);

        for (rows, 0..) |row, i| {
            const mid = info_y + kit.pad(v) + small_cap / 2 + (small_cap + gap) * @as(f32, @floatFromInt(i));
            const right = left_x + inner;

            theme.writeInkRight(theme.heavy, row[1], right, mid, size, kit.cream);
            theme.writeInkRight(theme.body, row[0], right - value_w - gap, mid, size, kit.muted);
            taken = @max(taken, value_w + gap * 3 + theme.inkWidth(theme.body, row[0], size));
        }
    }

    theme.writeInk(theme.heavy, picked.name, left_x, name_mid, theme.fitInk(theme.heavy, picked.name, v.fs(32), inner - taken), kit.cream);

    const action_y = top + area_h + gap;
    const option_w = (grid_w - gap) / 2;
    var lap_buf: [48]u8 = undefined;
    var diff_buf: [64]u8 = undefined;
    const lap_text = std.fmt.bufPrintSentinel(&lap_buf, "LAPS   {d}", .{lap_values[laps.*]}, 0) catch "";
    const diff_text = std.fmt.bufPrintSentinel(&diff_buf, "BOTS   {s}", .{difficulty_names[difficulty.*]}, 0) catch "";
    const lap_hit = plain(theme.tag("raceopt", 0), .{ .x = x, .y = action_y, .width = option_w, .height = action_h }, false, focus.* == 1, theme.reveal(2.5), lap_text, v.fs(30));
    const diff_hit = plain(theme.tag("raceopt", 1), .{ .x = x + option_w + gap, .y = action_y, .width = option_w, .height = action_h }, false, focus.* == 2, theme.reveal(3), diff_text, v.fs(30));
    const start_x = x + (option_w + gap) * 2;
    const go = plain(theme.tag("racestart", 0), .{ .x = start_x, .y = action_y, .width = x + width - start_x, .height = action_h }, true, focus.* == 3, theme.reveal(3.5), "START RACE", v.fs(38));

    if (lap_hit) {
        laps.* = (laps.* + 1) % lap_values.len;
        focus.* = 1;
    }

    if (diff_hit) {
        difficulty.* = (difficulty.* + 1) % difficulty_names.len;
        focus.* = 2;
    }

    kit.footer(v, &.{ .{ .key = "ARROWS", .label = "Choose" }, .{ .key = "Q E", .label = "Cars or bikes" }, .{ .key = "ENTER", .label = "Select" }, .{ .key = "ESC", .label = "Back" } }, &.{ .{ .key = "D-PAD", .label = "Choose" }, .{ .key = "LB RB", .label = "Cars or bikes" }, .{ .key = "A", .label = "Select" }, .{ .key = "B", .label = "Back" } });

    if (start or go) {
        race.config.player_car = @intCast(ride.*);
        race.config.laps = lap_values[laps.*];
        race.config.difficulty = @fromBackingInt(@intCast(difficulty.*));

        return .start;
    }

    return .none;
}

fn routePreview(v: View, map: Map) void {
    const h = theme.headerHeight(v);
    const r: rl.Rectangle = .{ .x = v.right - h * 2, .y = v.top, .width = h * 2, .height = h };

    if (mapselect.thumb(map) == null) return;

    mapselect.picture(map, r, kit.radius(v), kit.navy, rl.WHITE, theme.reveal(1).a);
}

var who_buf: [64]u8 = undefined;

fn nameRow(r: rl.Rectangle, a: f32) bool {
    const v = theme.view();
    const click = theme.press(theme.tag("who", 0), r);
    const inset = kit.gap(v);
    const playing_as = std.fmt.bufPrintSentinel(&who_buf, "Playing as {s}", .{net.nameText()}, 0) catch "";
    const change_size = v.fs(22);
    const bw = v.up(theme.inkWidth(theme.heavy, "Change", change_size)) + kit.pad(v) * 2;
    const button: rl.Rectangle = .{ .x = r.x + r.width - inset - bw, .y = r.y + inset, .width = bw, .height = r.height - inset * 2 };
    const x = r.x + kit.pad(v);
    const size = theme.fitInk(theme.heavy, playing_as, v.fs(26), button.x - x - kit.pad(v));

    kit.panel(r, a);
    theme.writeInk(theme.heavy, playing_as, x, r.y + r.height / 2, size, theme.fade(kit.cream, a));
    kit.card(button, if (kit.hovering(r)) kit.line else kit.raised, a);
    theme.centerInk(theme.heavy, "Change", button.x + bw / 2, button.y + button.height / 2, change_size, theme.fade(kit.cream, a));

    return click;
}

fn drawField(f: rl.Rectangle, a: f32, focused: bool, hint: [:0]const u8, text: [:0]const u8, secret: bool, cap_text: [:0]const u8) void {
    const v = theme.view();
    const size = @min(v.fs(36), @round(f.height * 0.46));
    const mid = f.y + f.height / 2;
    const tx = f.x + kit.pad(v);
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
        theme.writeInk(theme.heavy, text, tx, mid, size, theme.fade(kit.cream, a));
        end = tx + @round(theme.inkWidth(theme.heavy, text, size));
    }

    const caret_w = v.sp(4);
    const caret_h = v.up(cap * 1.4);

    if (text.len == 0) theme.writeInk(theme.body, hint, if (focused) tx + caret_w + v.sp(8) else tx, mid, @round(size * 0.9), theme.fade(kit.muted, a));

    if (focused and @mod(rl.GetTime(), 1.0) < 0.55) kit.rounded(.{ .x = if (text.len == 0) tx else end + v.sp(4), .y = @round(mid - caret_h / 2), .width = caret_w, .height = caret_h }, caret_w / 2, kit.cream, a);

    if (focused) theme.writeInkRight(theme.body, cap_text, f.x + f.width - kit.pad(v), mid, cap_size, theme.fade(kit.muted, a));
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
    const keys_top = if (compact) v.top + head + gap else kit.bodyTop(v) + field_h + gap;
    const fit_h = (kit.bodyBottom(v) - keys_top - gap * (rows - 1)) / rows;
    const kh = v.down(@min(@max(v.tap(72), v.sp(80)), fit_h));
    const spare = kit.bodyBottom(v) - keys_top - kh * rows - gap * (rows - 1);
    const lift = if (compact) 0 else v.down(spare / 2);
    const top = keys_top + lift;
    const widest = (v.width() - gap * (key_cols - 1)) / key_cols;
    const kw = if (compact) widest else v.down(@min(kh * 1.5, widest));
    const span = kw * key_cols + gap * (key_cols - 1);
    const kx = if (compact) v.left else @round(v.cx() - span / 2);
    const title_x = v.left + head + gap;
    const note: [:0]const u8 = err orelse (if (compact) "" else "A new name creates your account");
    const intro = theme.reveal(0);
    var press: ?usize = null;

    back.* = kit.back(v, intro);

    const note_size = if (compact) theme.fit(theme.body, note, theme.subSize(v), v.width() * 0.3) else theme.subSize(v);
    const words = if (note.len > 0) @max(theme.measure(theme.heavy, "ACCOUNT", theme.titleSize(v)), theme.measure(theme.body, note, note_size)) else theme.measure(theme.heavy, "ACCOUNT", theme.titleSize(v));
    const title_mid = v.top + head / 2 + intro.dy;

    if (note.len == 0) {
        theme.writeInk(theme.heavy, "ACCOUNT", title_x, title_mid, theme.titleSize(v), theme.fade(kit.cream, intro.a));
    } else {
        const at = theme.lines(title_mid, theme.titleSize(v), note_size, v.sp(12));
        const tint = if (err != null) theme.mix(kit.red, kit.cream, 0.35) else theme.mix(kit.muted, kit.cream, 0.4);

        theme.writeInk(theme.heavy, "ACCOUNT", title_x, at.title, theme.titleSize(v), theme.fade(kit.cream, intro.a));
        theme.writeInk(theme.body, note, title_x, at.sub, note_size, theme.fade(tint, intro.a));
    }

    const field_x = if (compact) title_x + v.up(words) + gap else kx;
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

        if (is_done and focused and state == .disabled) kit.halo(in.move(r), kit.navy, in.a);

        _ = kit.button(theme.tag("key", i), in.move(r), label, .{ .state = state, .primary = is_done, .size = size }, in.a);

        if (k.action == .shift and entry.upper) {
            const lit = theme.grow(in.move(r), -kit.stroke(v));

            kit.rounded(lit, kit.radius(v) - kit.stroke(v), kit.cream, in.a);
            theme.centerInk(theme.heavy, label, lit.x + lit.width / 2, lit.y + lit.height / 2, size, theme.fade(kit.navy, in.a));
        }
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

    theme.writeInk(theme.heavy, "ROOM CODE", bx, by - gap - label_cap / 2 + e.dy, label_size, theme.fade(kit.muted, e.a));

    for (0..3) |i| {
        const in = theme.reveal(1.4 + @as(f32, @floatFromInt(i)) * 0.5);
        const r = in.move(.{ .x = bx + (bw + gap) * @as(f32, @floatFromInt(i)), .y = by, .width = bw, .height = bh });

        kit.row(r, if (i == typed) .selected else .normal, in.a);

        if (i < typed) {
            var one = [2:0]u8{ '0' + digits[i], 0 };

            theme.centerInk(theme.heavy, one[0..1 :0], r.x + bw / 2, r.y + bh / 2, @round(bh * 0.5), theme.fade(kit.cream, in.a));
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

        if (focused and state == .disabled) kit.halo(in.move(r), kit.navy, in.a);

        _ = kit.button(theme.tag("pad", i), in.move(r), label, .{ .state = state, .primary = join, .size = if (label.len > 1) v.fs(28) else v.fs(40) }, in.a);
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
    const inset = kit.pad(v);
    const gap = kit.gap(v);
    const half = @floor((v.down(@min(v.sp(640), v.width())) - inset * 2 - gap) / 2);
    const pw = half * 2 + gap + inset * 2;
    const art_s = v.sp(48);
    const title_size = theme.fitInk(theme.heavy, label, v.fs(40), pw - inset * 2);
    const note_size = v.fs(26);
    const tcap = theme.capHeight(theme.heavy, title_size);
    const ncap = theme.capHeight(theme.body, note_size);
    const bh = v.up(v.tap(72));
    const bar_h = kit.hintBarHeight(v);
    const keys_h = if (v.keyed()) bar_h + gap else 0;
    const ph = inset + art_s + gap + tcap + gap + ncap + gap + bh + keys_h + inset;
    const r = e.move(.{ .x = @round(v.cx() - pw / 2), .y = @round(v.top + (v.height() - ph) / 2), .width = pw, .height = ph });
    const art_cy = r.y + inset + art_s / 2;
    const title_cy = r.y + inset + art_s + gap + tcap / 2;
    const note_cy = title_cy + tcap / 2 + gap + ncap / 2;
    const by = r.y + ph - inset - keys_h - bh;
    const x = r.x + inset;
    const wide = pw - inset * 2;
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

    theme.centerInk(theme.heavy, label, v.cx(), title_cy, title_size, theme.fade(kit.cream, e.a));
    theme.centerInk(theme.body, note, v.cx(), note_cy, note_size, theme.fade(kit.muted, e.a));

    if (failed) {
        if (kit.button(theme.tag("connect", 0), .{ .x = x, .y = by, .width = half, .height = bh }, "RETRY", .{ .state = .selected, .primary = true, .size = v.fs(30) }, e.a)) out = .retry;
        if (kit.button(theme.tag("connect", 1), .{ .x = x + wide - half, .y = by, .width = half, .height = bh }, "BACK", .{ .size = v.fs(30) }, e.a)) out = .cancel;
    } else {
        if (kit.button(theme.tag("connect", 2), .{ .x = x, .y = by, .width = wide, .height = bh }, "CANCEL", .{ .size = v.fs(30) }, e.a)) out = .cancel;
    }

    if (v.keyed()) kit.hintBar(.{ .x = x, .y = by + bh + gap, .width = wide, .height = bar_h }, if (theme.pad_live) buttons else keys, e.a);

    return out;
}

const Code = enum { none, start, close };

fn roomClock(buf: []u8) [:0]const u8 {
    var time: [16]u8 = undefined;

    if (!net.clockKnown()) return std.fmt.bufPrintSentinel(buf, "{d} MIN ROUNDS", .{net_shared.matchMinutes(net.length)}, 0) catch "";

    return switch (net.clock.phase) {
        .live => std.fmt.bufPrintSentinel(buf, "{s} LEFT IN THIS ROUND", .{net.clockText(&time, net.timeLeft())}, 0) catch "",
        .results => std.fmt.bufPrintSentinel(buf, "NEXT ROUND IN {s}", .{net.clockText(&time, net.timeLeft())}, 0) catch "",
        else => std.fmt.bufPrintSentinel(buf, "{d} MIN ROUNDS, CLOCK STARTS ON SPAWN", .{net.clock.minutes}, 0) catch "",
    };
}

fn codeScreen(v: View, joining: bool) Code {
    var out: Code = .none;

    if (kit.header(if (joining) "ROOM FOUND" else "ROOM READY", if (joining) "The match is already running, jump in" else "Share this code with your friends")) out = .close;

    const head = theme.headerHeight(v);
    const back: rl.Rectangle = .{ .x = v.left, .y = v.top, .width = head, .height = head };
    const gap = kit.gap(v);
    const inset = kit.pad(v);
    const bh = v.up(v.tap(96));
    const top = kit.bodyTop(v);
    const space = kit.bodyBottom(v) - top;
    const left_w = @floor((v.down(@min(v.sp(1120), v.width())) - gap) / 2);
    const pw = left_w * 2 + gap;
    const ph = v.down(@min(v.sp(472), space));
    const y = centred(top, top + space, ph);
    const e = theme.reveal(1);
    const r = e.move(.{ .x = @round(v.cx() - pw / 2), .y = y, .width = pw, .height = ph });
    const map_r: rl.Rectangle = .{ .x = r.x, .y = r.y, .width = left_w, .height = ph };
    const right = r.x + left_w + gap;
    const rw = pw - left_w - gap;
    const code_r: rl.Rectangle = .{ .x = right, .y = r.y, .width = rw, .height = ph - bh - gap };
    const name_size = v.fs(32);
    const name_cap = theme.capHeight(theme.heavy, name_size);
    const shot: rl.Rectangle = .{ .x = map_r.x, .y = map_r.y, .width = left_w, .height = @round(ph - inset * 2 - name_cap) };

    kit.panel(map_r, e.a);
    kit.panel(code_r, e.a);

    if (net.map < std.enums.values(Map).len) {
        const m: Map = @fromBackingInt(@intCast(net.map));

        mapselect.picture(m, shot, 0, kit.slab, rl.WHITE, e.a);
        theme.notchTop(shot, kit.radius(v), theme.fade(kit.navy, e.a));

        if (shared.maps.get(m)) |d| theme.writeInk(theme.heavy, d.name, map_r.x + inset, shot.y + shot.height + inset + name_cap / 2, theme.fitInk(theme.heavy, d.name, name_size, left_w - inset * 2), theme.fade(kit.cream, e.a));
    }

    const mid = right + rw / 2;
    const label_size = v.fs(26);
    const label_cap = theme.capHeight(theme.heavy, label_size);
    const info_size = v.fs(24);
    const info_cap = theme.capHeight(theme.heavy, info_size);
    const tw = v.down(@min(v.sp(144), (rw - inset * 2 - gap * 2) / 3));
    const th = v.down(@min(tw * 1.3, code_r.height - inset * 2 - gap * 2 - label_cap - info_cap));
    const block_top = @round(code_r.y + (code_r.height - label_cap - gap - th - gap - info_cap) / 2);
    const tx = @round(mid - (tw * 3 + gap * 2) / 2);
    const ty = block_top + label_cap + gap;
    var buf: [8]u8 = undefined;
    const room = std.fmt.bufPrintSentinel(&buf, "{d:0>3}", .{net.code}, 0) catch "---";

    theme.centerInk(theme.heavy, "ROOM CODE", mid, block_top + label_cap / 2, label_size, theme.fade(kit.muted, e.a));

    for (0..3) |i| {
        const in = theme.reveal(2 + @as(f32, @floatFromInt(i)));
        const tile = in.move(.{ .x = tx + (tw + gap) * @as(f32, @floatFromInt(i)), .y = ty, .width = tw, .height = th });
        var one = [2:0]u8{ room[@min(i, room.len - 1)], 0 };

        kit.card(tile, kit.raised, in.a);
        theme.centerInk(theme.heavy, one[0..1 :0], tile.x + tw / 2, tile.y + th / 2, @round(th * 0.62), theme.fade(kit.cream, in.a));
    }

    var info_buf: [48]u8 = undefined;
    const info = roomClock(&info_buf);
    const info_in = theme.reveal(2.5);
    const urgent = net.clockKnown() and net.clock.phase == .live and net.timeLeft() <= 30;

    theme.centerInk(theme.heavy, info, mid, ty + th + gap + info_cap / 2 + info_in.dy, theme.fitInk(theme.heavy, info, info_size, rw - inset * 2), theme.fade(if (urgent) kit.red else kit.muted, info_in.a));

    const start = theme.reveal(3);

    _ = kit.button(theme.tag("start", 0), start.move(.{ .x = right, .y = y + ph - bh, .width = rw, .height = bh }), if (joining) "JOIN MATCH" else "START MATCH", .{ .state = .selected, .primary = true, .icon = .play, .size = v.fs(40) }, start.a);

    if (!theme.pointer.over(back) and theme.press(theme.tag("anywhere", 0), .{ .x = 0, .y = 0, .width = v.w, .height = v.h })) out = .start;

    if (joining) {
        kit.footer(v, &.{ .{ .key = "ENTER", .label = "Join" }, .{ .key = "ESC", .label = "Leave the room" } }, &.{ .{ .key = "A", .label = "Join" }, .{ .key = "B", .label = "Leave the room" } });
    } else {
        kit.footer(v, &.{ .{ .key = "ENTER", .label = "Start" }, .{ .key = "ESC", .label = "Close the room" } }, &.{ .{ .key = "A", .label = "Start" }, .{ .key = "B", .label = "Close the room" } });
    }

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
    defer garage.release();

    mapselect.setDir(ui_dir);

    if (std.c.getenv("DF_THUMBS")) |out| {
        garage.bake(std.mem.sliceTo(out, 0));
        std.c.exit(0);
    }

    if (std.c.getenv("DF_LOADSHOT") != null) {
        shared.terrain.current = .coast;

        while (!rl.WindowShouldClose()) mapselect.loading("Loading map", 0.5);
    }

    if (std.c.getenv("DF_ONLINE")) |spec| return auto(std.mem.sliceTo(spec, 0));

    var screen: Screen = if (race.reopen_setup) .race_setup else .home;

    if (race.reopen_setup and race.isRaceMap(shared.terrain.current)) race_map = shared.terrain.current;

    race.reopen_setup = false;

    var sel: usize = 0;
    var diff_sel: usize = 1;
    var mode_sel: usize = 0;
    var race_focus: usize = 0;
    var ride_sel: usize = if (race.config.player_car < shared.vehicle.count) race.config.player_car else 0;

    if (std.c.getenv("DF_RACE_CAR")) |pick| ride_sel = @min(shared.vehicle.count - 1, std.fmt.parseInt(usize, std.mem.sliceTo(pick, 0), 10) catch ride_sel);

    var lap_sel: usize = switch (race.config.laps) {
        1 => 0,
        5 => 2,
        else => 1,
    };
    var race_diff_sel: usize = @backingInt(race.config.difficulty);
    var online_sel: usize = 0;
    var length_sel: usize = 0;
    var digits: [3]u8 = undefined;
    var typed: usize = 0;
    var focus: usize = 0;
    var err: ?[:0]const u8 = null;
    var joining = false;
    var entry: NameEntry = .{};
    var menu: menu_mod.Menu = .{};
    var maps_first = false;
    var races_first = false;
    var name_return: Screen = .online;

    menu.touch_enabled = theme.view().touch;

    if (std.c.getenv("DF_LOBBY")) |start| {
        const want = std.mem.sliceTo(start, 0);

        screen = std.meta.stringToEnum(Screen, want) orelse .home;
        test_gun = screen == .loadout;
        maps_first = std.mem.eql(u8, want, "maps");
        races_first = std.mem.eql(u8, want, "racemaps");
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
        var pick_race = races_first;
        var quit = false;

        maps_first = false;

        if (rl.IsCursorHidden()) rl.EnableCursor();

        net.pump();
        menu.update(dt, padId());
        apply();
        previewRumble(dt);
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
            .mode, .race_setup, .difficulty, .online, .length, .name, .join, .connecting, .code, .leaderboard => true,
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
                        .play => next = .mode,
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
            .mode => {
                if (in.dx != 0) mode_sel = @intCast(@mod(@as(i32, @intCast(mode_sel)) + in.dx, @as(i32, @intCast(mode_options.len))));

                const back = kit.header("CHOOSE A MODE", "");
                const click = cards(v, &mode_options, &mode_sel, cardRow(v, mode_options.len, 0));

                kit.footer(v, &.{ .{ .key = "ARROWS", .label = "Choose" }, .{ .key = "ENTER", .label = "Select" }, .{ .key = "ESC", .label = "Back" } }, &.{ .{ .key = "D-PAD", .label = "Choose" }, .{ .key = "A", .label = "Select" }, .{ .key = "B", .label = "Back" } });

                if (in.back or back) {
                    next = .home;
                } else if (click or in.ok) {
                    if (mode_sel == 0) {
                        next = .difficulty;
                    } else if (mapselect.has(.racing)) {
                        pick_race = true;
                    } else {
                        race_map = .racing;
                        next = .race_setup;
                    }
                }
            },
            .race_setup => {
                switch (raceSetup(v, in, &race_focus, &ride_sel, &lap_sel, &race_diff_sel)) {
                    .none => {},
                    .back => next = .mode,
                    .start => {
                        race.pending = true;
                        backdrop.close(dt);

                        return race_map;
                    },
                }
            },
            .difficulty => {
                if (in.dx != 0) diff_sel = @intCast(@mod(@as(i32, @intCast(diff_sel)) + in.dx, @as(i32, difficulty_options.len)));

                const back = kit.header("DIFFICULTY", "Bots get faster, tougher and more accurate");
                const click = cards(v, &difficulty_options, &diff_sel, cardRow(v, difficulty_options.len, 0));

                kit.footer(v, &.{ .{ .key = "ARROWS", .label = "Choose" }, .{ .key = "ENTER", .label = "Select" }, .{ .key = "ESC", .label = "Back" } }, &.{ .{ .key = "D-PAD", .label = "Choose" }, .{ .key = "A", .label = "Select" }, .{ .key = "B", .label = "Back" } });

                if (in.back or back) {
                    next = .mode;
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
                        next = .length;
                    }
                }
            },
            .length => {
                if (in.dx != 0) length_sel = @intCast(@mod(@as(i32, @intCast(length_sel)) + in.dx, @as(i32, length_options.len)));

                const back = kit.header("MATCH LENGTH", "When the clock runs out, a new round starts in the same room");
                const click = cards(v, &length_options, &length_sel, cardRow(v, length_options.len, 0));

                kit.footer(v, &.{ .{ .key = "ARROWS", .label = "Choose" }, .{ .key = "ENTER", .label = "Select" }, .{ .key = "ESC", .label = "Back" } }, &.{ .{ .key = "D-PAD", .label = "Choose" }, .{ .key = "A", .label = "Select" }, .{ .key = "B", .label = "Back" } });

                if (in.back or back) {
                    next = .online;
                } else if (click or in.ok) {
                    audio.ui(.toast);
                    net.length = net_shared.round_lengths[length_sel];
                    pick = true;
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

                    if (net.status == .joined) next = .code;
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
                const action = codeScreen(v, joining);

                if (in.back or action == .close) {
                    net.cancel();
                    next = if (joining) .join else .online;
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

        if (pick_race) {
            menustage.visible = false;

            const chosen = mapselect.pick(.racing);

            races_first = false;
            rl.EnableCursor();

            if (chosen) |m| {
                race_map = m;
                race_focus = 0;
                screen = .race_setup;
            } else if (rl.WindowShouldClose()) {
                return null;
            }

            continue;
        }

        if (pick) {
            menustage.visible = false;
            menustage.scenic = false;

            const chosen = mapselect.pick(.combat) orelse {
                if (rl.WindowShouldClose()) return null;

                continue;
            };

            if (screen != .online and screen != .length) return chosen;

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

        if (it.next()) |mins| net.length = net_shared.matchMinutes(std.fmt.parseInt(u8, mins, 10) catch net_shared.default_minutes);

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

            var time: [16]u8 = undefined;

            std.debug.print("joined room {d} slot {d} map {s}, {d} min rounds, {s} {s}\n", .{ net.code, net.slot, mapName(net.map), net.clock.minutes, @tagName(net.clock.phase), net.clockText(&time, net.timeLeft()) });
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
