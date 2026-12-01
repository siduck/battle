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
    .{ .name = "Easy", .note = "Slow bots, loose aim", .art = .{ .bars = 1 } },
    .{ .name = "Normal", .note = "The usual fight", .art = .{ .bars = 2 } },
    .{ .name = "Hard", .note = "Fast, tough and accurate", .art = .{ .bars = 3 } },
};

const online_options = [_]Option{
    .{ .name = "Create room", .note = "Pick a map, share the code", .art = .{ .icon = .flag } },
    .{ .name = "Join room", .note = "Type a friend's 3 digit code", .art = .{ .icon = .join } },
};

const length_options = [_]Option{
    .{ .name = "Quick", .note = "10 minute rounds", .art = .{ .digits = "10" } },
    .{ .name = "Standard", .note = "15 minute rounds", .art = .{ .digits = "15" } },
    .{ .name = "Long", .note = "20 minute rounds", .art = .{ .digits = "20" } },
};

const mode_options = [_]Option{
    .{ .name = "Combat", .note = "The current game", .art = .{ .icon = .crosshair } },
    .{ .name = "Racing", .note = "You against 10 bots", .art = .{ .icon = .flag } },
};

const keypad = [_][:0]const u8{ "1", "2", "3", "4", "5", "6", "7", "8", "9", "Del", "0", "Join" };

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

    keys[n] = .{ .label = "Shift", .row = 4, .col = 0, .span = 2, .action = .shift };
    keys[n + 1] = .{ .label = "Space", .row = 4, .col = 2, .span = 4, .action = .space };
    keys[n + 2] = .{ .label = "Del", .row = 4, .col = 6, .span = 2, .action = .erase };
    keys[n + 3] = .{ .label = "Done", .row = 4, .col = 8, .span = 2, .action = .done };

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
    reveal: bool = false,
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
        e.reveal = false;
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
        .digits => |text| kit.writeCenter(.title, text, cx, cy, s * 3, kit.cream, a),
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
    const cw = v.down(@min(v.sp(if (count == 2) 400 else 360), (v.width() - gap * (n - 1)) / n));
    const width = cw * n + gap * (n - 1);
    const top = kit.bodyTop(v);
    const space = kit.bodyBottom(v) - top;
    const height = v.down(@min(v.sp(320), space - reserve));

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
        const text_h = kit.pairHeight(v, .section, .body);
        const art_s = @round(@min(r.height * 0.3, v.sp(64)));
        const top = @round(r.y + (r.height - art_s - kit.pad(v) - text_h) / 2);

        if (theme.pointer.moved and theme.pointer.over(r)) sel.* = i;

        if (theme.press(key, r)) {
            sel.* = i;
            chosen = true;
        }

        kit.row(r, if (i == sel.*) .selected else .normal, e.a);
        art(o.art, cx, top + art_s / 2, art_s, e.a);
        kit.headingCenter(cx, top + art_s + kit.pad(v) + text_h / 2, room, .section, o.name, .body, o.note, e.a);
    }

    return chosen;
}

fn plain(key: u32, r: rl.Rectangle, primary: bool, focused: bool, e: theme.Reveal, title: [:0]const u8, text: kit.Type) bool {
    return kit.button(key, e.move(r), title, .{ .state = if (focused) .selected else .normal, .primary = primary, .text = text }, e.a);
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
    const difficulty_names = [_][:0]const u8{ "Easy", "Normal", "Hard" };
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
    const back = kit.header("Race setup", route);

    if (back or in.back) return .back;

    routePreview(v, race_map);

    const class_names = [_][:0]const u8{ "Cars", "Bikes" };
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
    const action_h = kit.control(v, .lg);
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

        const name_size = theme.fitInk(theme.heavy, spec.name, kit.size(v, .label), card_w - gap * 2);
        const name_cap = kit.cap(v, .label);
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
    const small_cap = kit.cap(v, .label);
    const info_h = kit.pad(v) * 2 + small_cap + kit.lead(v, .body);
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
        const value_w = kit.width(.label, "00:00.000");

        for (rows, 0..) |row, i| {
            const mid = info_y + kit.pad(v) + small_cap / 2 + kit.lead(v, .body) * @as(f32, @floatFromInt(i));
            const right = left_x + inner;

            kit.writeRight(.label, row[1], right, mid, value_w * 1.2, kit.cream, 1);
            kit.writeRight(.body, row[0], right - value_w - kit.group(v), mid, inner, kit.muted, 1);
            taken = @max(taken, value_w + kit.group(v) + kit.section(v) + kit.width(.body, row[0]));
        }
    }

    kit.write(.section, picked.name, left_x, name_mid, inner - taken, kit.cream, 1);

    const action_y = top + area_h + gap;
    const option_w = (grid_w - gap) / 2;
    var lap_buf: [48]u8 = undefined;
    var diff_buf: [64]u8 = undefined;
    const lap_text = std.fmt.bufPrintSentinel(&lap_buf, "Laps  {d}", .{lap_values[laps.*]}, 0) catch "";
    const diff_text = std.fmt.bufPrintSentinel(&diff_buf, "Bots  {s}", .{difficulty_names[difficulty.*]}, 0) catch "";
    const lap_hit = plain(theme.tag("raceopt", 0), .{ .x = x, .y = action_y, .width = option_w, .height = action_h }, false, focus.* == 1, theme.reveal(2.5), lap_text, .label);
    const diff_hit = plain(theme.tag("raceopt", 1), .{ .x = x + option_w + gap, .y = action_y, .width = option_w, .height = action_h }, false, focus.* == 2, theme.reveal(3), diff_text, .label);
    const start_x = x + (option_w + gap) * 2;
    const go = plain(theme.tag("racestart", 0), .{ .x = start_x, .y = action_y, .width = x + width - start_x, .height = action_h }, true, focus.* == 3, theme.reveal(3.5), "Start race", .section);

    if (lap_hit) {
        laps.* = (laps.* + 1) % lap_values.len;
        focus.* = 1;
    }

    if (diff_hit) {
        difficulty.* = (difficulty.* + 1) % difficulty_names.len;
        focus.* = 2;
    }

    kit.footer(v, &.{ .{ .key = "Arrows", .label = "Choose" }, .{ .key = "Q E", .label = "Cars or bikes" }, .{ .key = "Enter", .label = "Select" }, .{ .key = "Esc", .label = "Back" } }, &.{ .{ .key = "D-pad", .label = "Choose" }, .{ .key = "LB RB", .label = "Cars or bikes" }, .{ .key = "A", .label = "Select" }, .{ .key = "B", .label = "Back" } });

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
    const inset = kit.tight(v);
    const playing_as = std.fmt.bufPrintSentinel(&who_buf, "Playing as {s}", .{net.nameText()}, 0) catch "";
    const bw = v.up(kit.width(.label, "Change")) + kit.pad(v) * 2;
    const button: rl.Rectangle = .{ .x = r.x + r.width - inset - bw, .y = r.y + inset, .width = bw, .height = r.height - inset * 2 };
    const x = r.x + kit.pad(v);
    const mid = r.y + r.height / 2;

    kit.panel(r, a);
    kit.write(.label, playing_as, x, mid, button.x - x - kit.pad(v), kit.cream, a);
    kit.card(button, if (kit.hovering(r)) kit.line else kit.raised, a);
    kit.writeCenter(.label, "Change", button.x + bw / 2, mid, bw, kit.cream, a);

    return click;
}

fn drawField(f: rl.Rectangle, a: f32, focused: bool, hint: [:0]const u8, text: [:0]const u8, secret: bool, cap_text: [:0]const u8, trail: f32) void {
    const v = theme.view();
    const size = kit.size(v, .section);
    const mid = f.y + f.height / 2;
    const tx = f.x + kit.pad(v);
    const cap = kit.cap(v, .section);
    const right = f.x + f.width - kit.pad(v) - trail;
    const room = right - tx - (if (focused) kit.width(.caption, cap_text) + kit.group(v) else 0);

    kit.row(f, if (focused) .selected else .normal, a);

    var end = tx;

    if (secret) {
        const d = v.up(size * 0.34);
        const step = d + kit.tight(v);
        const fits: usize = @intFromFloat(@max(0, room / step));
        const shown = @min(text.len, @min(14, fits));

        for (0..shown) |i| theme.dot(tx + @as(f32, @floatFromInt(i)) * step + d / 2, mid, d / 2, theme.fade(kit.cream, a));

        if (shown > 0) end = tx + @as(f32, @floatFromInt(shown)) * step - kit.tight(v);
    } else if (text.len > 0) {
        const fitted = theme.fitInk(theme.heavy, text, size, room - kit.tight(v));

        theme.writeInk(theme.heavy, text, tx, mid, fitted, theme.fade(kit.cream, a));
        end = tx + @round(theme.inkWidth(theme.heavy, text, fitted));
    }

    const caret_w = kit.hair(v);
    const caret_h = v.up(cap * 1.4);

    if (text.len == 0) kit.write(.body, hint, if (focused) tx + caret_w + kit.tight(v) else tx, mid, right - tx - kit.tight(v), kit.muted, a);

    if (focused and @mod(rl.GetTime(), 1.0) < 0.55) kit.rounded(.{ .x = if (text.len == 0) tx else end + kit.hair(v), .y = @round(mid - caret_h / 2), .width = caret_w, .height = caret_h }, caret_w / 2, kit.cream, a);

    if (focused) kit.writeRight(.caption, cap_text, right, mid, f.width * 0.3, kit.muted, a);
}

var pass_draw: [40]u8 = undefined;
var count_draw: [16]u8 = undefined;
var pass_draw_count: [8]u8 = undefined;

fn nameScreen(v: View, entry: *NameEntry, back: *bool, err: ?[:0]const u8) ?usize {
    const compact = v.cramped();
    const gap = kit.gap(v);
    const head = theme.headerHeight(v);
    const field_h = if (compact) head else kit.control(v, .lg);
    const rows: f32 = key_rows.len + 1;
    const keys_top = if (compact) v.top + head + gap else kit.bodyTop(v) + field_h + gap;
    const fit_h = (kit.bodyBottom(v) - keys_top - gap * (rows - 1)) / rows;
    const kh = v.down(@min(@max(kit.control(v, .lg), kit.reach(v)), fit_h));
    const spare = kit.bodyBottom(v) - keys_top - kh * rows - gap * (rows - 1);
    const lift = if (compact) 0 else v.down(spare / 2);
    const top = keys_top + lift;
    const widest = (v.width() - gap * (key_cols - 1)) / key_cols;
    const kw = if (compact) widest else v.down(@min(kh * 1.5, widest));
    const span = kw * key_cols + gap * (key_cols - 1);
    const kx = if (compact) v.left else @round(v.cx() - span / 2);
    const title_x = v.left + head + kit.group(v);
    const note: [:0]const u8 = err orelse (if (compact) "" else "A new name creates your account");
    const intro = theme.reveal(0);
    var press: ?usize = null;

    back.* = kit.back(v, intro);

    const note_size = if (compact) theme.fitInk(theme.body, note, kit.size(v, .body), v.width() * 0.3) else kit.size(v, .body);
    const words = @max(kit.width(.title, "Account"), if (note.len > 0) theme.inkWidth(theme.body, note, note_size) else 0);
    const title_mid = v.top + head / 2 + intro.dy;

    if (note.len == 0) {
        kit.write(.title, "Account", title_x, title_mid, words, kit.cream, intro.a);
    } else {
        const at = kit.pairAt(v, title_mid, .title, .body);
        const tint = if (err != null) theme.mix(kit.red, kit.cream, 0.35) else kit.muted;

        kit.write(.title, "Account", title_x, at.upper, words, kit.cream, intro.a);
        theme.writeInk(theme.body, note, title_x, at.lower, note_size, theme.fade(tint, intro.a));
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

    const eye_size = kit.iconSize(v);
    const eye_x = pass_box.x + pass_box.width - kit.pad(v) - eye_size / 2;
    const eye_y = pass_box.y + pass_box.height / 2;
    const eye_side = @max(kit.reach(v), eye_size + kit.group(v));
    const eye_hit: rl.Rectangle = .{ .x = eye_x - eye_side / 2, .y = @min(eye_y - eye_side / 2, top - eye_side), .width = eye_side, .height = eye_side };

    if (theme.pointer.pressed and theme.settled()) {
        if (theme.pointer.over(eye_hit)) {
            entry.reveal = !entry.reveal;
        } else if (theme.pointer.over(name_box) and entry.field != 0) {
            entry.select(0);
        } else if (theme.pointer.over(pass_box) and entry.field != 1) {
            entry.select(1);
        }
    }

    drawField(name_box, e.a, entry.field == 0, "Name", shown, false, name_count, 0);
    drawField(pass_box, e.a, entry.field == 1, "Password", hidden, !entry.reveal, pass_count, eye_size + kit.gap(v));
    theme.icon(if (entry.reveal) .eye_off else .eye, eye_x, eye_y, eye_size, theme.fade(if (kit.hovering(eye_hit)) kit.cream else kit.muted, e.a));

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
        const text: kit.Type = if (k.action != .char) .label else .section;

        if (is_done and focused and state == .disabled) kit.halo(in.move(r), kit.navy, in.a);

        _ = kit.button(theme.tag("key", i), in.move(r), label, .{ .state = state, .primary = is_done, .text = text }, in.a);

        if (k.action == .shift and entry.upper) {
            const lit = theme.grow(in.move(r), -kit.stroke(v));

            kit.rounded(lit, kit.radius(v) - kit.stroke(v), kit.cream, in.a);
            theme.centerInk(theme.heavy, label, lit.x + lit.width / 2, lit.y + lit.height / 2, kit.size(v, text), theme.fade(kit.navy, in.a));
        }
    }

    const peek: [:0]const u8 = if (entry.reveal) "Hide password" else "Show password";

    kit.footer(v, &.{ .{ .key = "Enter", .label = "Done" }, .{ .key = "F2", .label = peek }, .{ .key = "Esc", .label = "Back" } }, &.{ .{ .key = "A", .label = "Type" }, .{ .key = "X", .label = "Delete" }, .{ .key = "Y", .label = "Shift" }, .{ .key = "RB", .label = peek }, .{ .key = "Start", .label = "Done" }, .{ .key = "B", .label = "Back" } });

    return press;
}

fn joinScreen(v: View, digits: [3]u8, typed: usize, focus: *usize, err: ?[:0]const u8) ?usize {
    const gap = kit.gap(v);
    const top = kit.bodyTop(v);
    const space = kit.bodyBottom(v) - top;
    const kh = v.down(@min(@max(kit.control(v, .lg), kit.reach(v)), (space - gap * 3) / 4));
    const kw = v.down(kh * 1.5);
    const grid_w = kw * 3 + gap * 2;
    const grid_h = kh * 4 + gap * 3;
    const bw = v.down(@min(v.sp(120), v.width() * 0.1));
    const bh = v.down(@min(bw * 1.25, grid_h * 0.5));
    const code_w = bw * 3 + gap * 2;
    const between = v.down(@min(v.sp(128), v.width() - grid_w - code_w));
    const bx = @round(v.cx() - (code_w + between + grid_w) / 2);
    const kx = bx + code_w + between;
    const ky = centred(top, top + space, grid_h);
    const by = ky + v.down((grid_h - bh) / 2);
    const label_cap = kit.cap(v, .caption);
    var press: ?usize = null;

    const e = theme.reveal(1);

    kit.columnLabel("Room code", bx, by - kit.group(v) - label_cap / 2 + e.dy, e.a);

    for (0..3) |i| {
        const in = theme.reveal(1.4 + @as(f32, @floatFromInt(i)) * 0.5);
        const r = in.move(.{ .x = bx + (bw + gap) * @as(f32, @floatFromInt(i)), .y = by, .width = bw, .height = bh });

        kit.row(r, if (i == typed) .selected else .normal, in.a);

        if (i < typed) {
            var one = [2:0]u8{ '0' + digits[i], 0 };

            kit.writeCenter(.title, one[0..1 :0], r.x + bw / 2, r.y + bh / 2, bw, kit.cream, in.a);
        }
    }

    if (err) |msg| kit.notice(.{ .x = bx, .y = by + bh + kit.group(v), .width = code_w, .height = kit.control(v, .md) }, msg, theme.reveal(0).a);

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

        _ = kit.button(theme.tag("pad", i), in.move(r), label, .{ .state = state, .primary = join, .text = if (label.len > 1) .label else .section }, in.a);
    }

    kit.footer(v, &.{ .{ .key = "0-9", .label = "Type" }, .{ .key = "Bksp", .label = "Delete" }, .{ .key = "Esc", .label = "Back" } }, &.{ .{ .key = "A", .label = "Type" }, .{ .key = "X", .label = "Delete" }, .{ .key = "B", .label = "Back" } });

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
    const ph = inset + art_s + inset + tcap + theme.pairGap(v) + ncap + inset + bh + keys_h + inset;
    const r = e.move(.{ .x = @round(v.cx() - pw / 2), .y = @round(v.top + (v.height() - ph) / 2), .width = pw, .height = ph });
    const art_cy = r.y + inset + art_s / 2;
    const title_cy = r.y + inset * 2 + art_s + tcap / 2;
    const note_cy = title_cy + tcap / 2 + theme.pairGap(v) + ncap / 2;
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
        if (kit.button(theme.tag("connect", 0), .{ .x = x, .y = by, .width = half, .height = bh }, "RETRY", .{ .state = .selected, .primary = true }, e.a)) out = .retry;
        if (kit.button(theme.tag("connect", 1), .{ .x = x + wide - half, .y = by, .width = half, .height = bh }, "BACK", .{}, e.a)) out = .cancel;
    } else {
        if (kit.button(theme.tag("connect", 2), .{ .x = x, .y = by, .width = wide, .height = bh }, "CANCEL", .{}, e.a)) out = .cancel;
    }

    if (v.keyed()) kit.hintBar(.{ .x = x, .y = by + bh + gap, .width = wide, .height = bar_h }, if (theme.pad_live) buttons else keys, e.a);

    return out;
}

const Code = enum { none, start, close };

fn roomClock(buf: []u8) [:0]const u8 {
    var time: [16]u8 = undefined;

    if (!net.clockKnown()) return std.fmt.bufPrintSentinel(buf, "{d} min rounds", .{net_shared.matchMinutes(net.length)}, 0) catch "";

    return switch (net.clock.phase) {
        .live => std.fmt.bufPrintSentinel(buf, "{s} left in this round", .{net.clockText(&time, net.timeLeft())}, 0) catch "",
        .results => std.fmt.bufPrintSentinel(buf, "Next round in {s}", .{net.clockText(&time, net.timeLeft())}, 0) catch "",
        else => std.fmt.bufPrintSentinel(buf, "{d} min rounds, clock starts on spawn", .{net.clock.minutes}, 0) catch "",
    };
}

fn codeScreen(v: View, joining: bool) Code {
    var out: Code = .none;

    if (kit.header(if (joining) "Room found" else "Room ready", if (joining) "The match is already running, jump in" else "Share this code with your friends")) out = .close;

    const head = theme.headerHeight(v);
    const back: rl.Rectangle = .{ .x = v.left, .y = v.top, .width = head, .height = head };
    const gap = kit.gap(v);
    const inset = kit.pad(v);
    const bh = kit.control(v, .lg);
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
    const name_cap = kit.cap(v, .section);
    const shot: rl.Rectangle = .{ .x = map_r.x, .y = map_r.y, .width = left_w, .height = @round(ph - inset * 2 - name_cap) };

    kit.panel(map_r, e.a);
    kit.panel(code_r, e.a);

    if (net.map < std.enums.values(Map).len) {
        const m: Map = @fromBackingInt(@intCast(net.map));

        mapselect.picture(m, shot, 0, kit.slab, rl.WHITE, e.a);
        theme.notchTop(shot, kit.radius(v), theme.fade(kit.navy, e.a));

        if (shared.maps.get(m)) |d| kit.write(.section, d.name, map_r.x + inset, shot.y + shot.height + inset + name_cap / 2, left_w - inset * 2, kit.cream, e.a);
    }

    const mid = right + rw / 2;
    const label_cap = kit.cap(v, .caption);
    const info_cap = kit.cap(v, .body);
    const tw = v.down(@min(v.sp(120), (rw - inset * 2 - gap * 2) / 3));
    const th = v.down(@min(tw * 1.25, code_r.height - inset * 2 - kit.group(v) * 2 - label_cap - info_cap));
    const block_top = @round(code_r.y + (code_r.height - label_cap - kit.group(v) * 2 - th - info_cap) / 2);
    const tx = @round(mid - (tw * 3 + gap * 2) / 2);
    const ty = block_top + label_cap + kit.group(v);
    var buf: [8]u8 = undefined;
    const room = std.fmt.bufPrintSentinel(&buf, "{d:0>3}", .{net.code}, 0) catch "---";

    theme.centerInk(kit.face(.caption), "Room code", mid, block_top + label_cap / 2, kit.size(v, .caption), theme.fade(kit.muted, e.a));

    for (0..3) |i| {
        const in = theme.reveal(2 + @as(f32, @floatFromInt(i)));
        const tile = in.move(.{ .x = tx + (tw + gap) * @as(f32, @floatFromInt(i)), .y = ty, .width = tw, .height = th });
        var one = [2:0]u8{ room[@min(i, room.len - 1)], 0 };

        kit.card(tile, kit.raised, in.a);
        kit.writeCenter(.title, one[0..1 :0], tile.x + tw / 2, tile.y + th / 2, tw, kit.cream, in.a);
    }

    var info_buf: [48]u8 = undefined;
    const info = roomClock(&info_buf);
    const info_in = theme.reveal(2.5);
    const urgent = net.clockKnown() and net.clock.phase == .live and net.timeLeft() <= 30;

    kit.writeCenter(.body, info, mid, ty + th + kit.group(v) + info_cap / 2 + info_in.dy, rw - inset * 2, if (urgent) kit.red else kit.muted, info_in.a);

    const start = theme.reveal(3);

    _ = kit.button(theme.tag("start", 0), start.move(.{ .x = right, .y = y + ph - bh, .width = rw, .height = bh }), if (joining) "Join match" else "Start match", .{ .state = .selected, .primary = true, .icon = .play, .text = .section }, start.a);

    if (!theme.pointer.over(back) and theme.press(theme.tag("anywhere", 0), .{ .x = 0, .y = 0, .width = v.w, .height = v.h })) out = .start;

    if (joining) {
        kit.footer(v, &.{ .{ .key = "Enter", .label = "Join" }, .{ .key = "Esc", .label = "Leave the room" } }, &.{ .{ .key = "A", .label = "Join" }, .{ .key = "B", .label = "Leave the room" } });
    } else {
        kit.footer(v, &.{ .{ .key = "Enter", .label = "Start" }, .{ .key = "Esc", .label = "Close the room" } }, &.{ .{ .key = "A", .label = "Start" }, .{ .key = "B", .label = "Close the room" } });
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

    if (profileview.in_content) profileview.hintRow(theme.screenView(), &.{ .{ .key = "Q / E", .label = "Class" }, .{ .key = "Enter", .label = "Equip" }, .{ .key = "Esc", .label = "Tabs" } }, &.{ .{ .key = "LB / RB", .label = "Class" }, .{ .key = "A", .label = "Equip" }, .{ .key = "B", .label = "Tabs" } });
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

        if (!backdrop.ready()) {
            backdrop.hold();
            backdrop.step();

            continue;
        }

        if (test_gun and app.kept_arts != null) {
            test_gun = false;
            openTestLoadout();
            screen = .loadout;
        }

        const dt = @min(rl.GetFrameTime(), 0.05);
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

                const back = kit.header("Choose a mode", "");
                const click = cards(v, &mode_options, &mode_sel, cardRow(v, mode_options.len, 0));

                kit.footer(v, &.{ .{ .key = "Arrows", .label = "Choose" }, .{ .key = "Enter", .label = "Select" }, .{ .key = "Esc", .label = "Back" } }, &.{ .{ .key = "D-pad", .label = "Choose" }, .{ .key = "A", .label = "Select" }, .{ .key = "B", .label = "Back" } });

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

                const back = kit.header("Difficulty", "Bots get faster, tougher and more accurate");
                const click = cards(v, &difficulty_options, &diff_sel, cardRow(v, difficulty_options.len, 0));

                kit.footer(v, &.{ .{ .key = "Arrows", .label = "Choose" }, .{ .key = "Enter", .label = "Select" }, .{ .key = "Esc", .label = "Back" } }, &.{ .{ .key = "D-pad", .label = "Choose" }, .{ .key = "A", .label = "Select" }, .{ .key = "B", .label = "Back" } });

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

                const back = kit.header("Online", "One player creates a room, the others join with its code");
                const gap = kit.gap(v);
                const chip_h = kit.control(v, .md);
                const notice_h = if (err != null) kit.control(v, .md) + gap else 0;
                const row = cardRow(v, online_options.len, notice_h + gap + chip_h);
                const click = cards(v, &online_options, &online_sel, row);
                const ce = theme.reveal(2);
                const chip_r: rl.Rectangle = .{ .x = row.x, .y = row.y + row.height + notice_h + gap, .width = row.width, .height = chip_h };

                if (err) |msg| kit.notice(.{ .x = row.x, .y = row.y + row.height + gap, .width = row.width, .height = notice_h - gap }, msg, theme.reveal(0).a);

                const change = nameRow(ce.move(chip_r), ce.a);

                kit.footer(v, &.{ .{ .key = "Arrows", .label = "Choose" }, .{ .key = "Enter", .label = "Select" }, .{ .key = "Esc", .label = "Back" } }, &.{ .{ .key = "D-pad", .label = "Choose" }, .{ .key = "A", .label = "Select" }, .{ .key = "B", .label = "Back" } });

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

                const back = kit.header("Match length", "When the clock runs out, a new round starts in the same room");
                const click = cards(v, &length_options, &length_sel, cardRow(v, length_options.len, 0));

                kit.footer(v, &.{ .{ .key = "Arrows", .label = "Choose" }, .{ .key = "Enter", .label = "Select" }, .{ .key = "Esc", .label = "Back" } }, &.{ .{ .key = "D-pad", .label = "Choose" }, .{ .key = "A", .label = "Select" }, .{ .key = "B", .label = "Back" } });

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

                    if (rl.IsKeyPressed(rl.KEY_F2) or (if (padId()) |id| rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_RIGHT_TRIGGER_1) else false)) entry.reveal = !entry.reveal;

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

                const back = kit.header("Join room", "Type the 3 digit code your friend sees");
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
                        err = profileview.loginError();
                        entry.load();
                    },
                    .retry => {
                        audio.ui(.toast);
                        profile.retry();
                    },
                    .logout => {
                        audio.ui(.toast);
                        net.logout();
                        profile.forget();
                        profileview.select(.overview);

                        entry = .{};
                        err = null;

                        std.crypto.secureZero(u8, &pass_draw);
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
