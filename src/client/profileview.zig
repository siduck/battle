const std = @import("std");
const rl = @import("raylib");
const shared = @import("shared");
const theme = @import("theme.zig");
const profile = @import("profile.zig");
const net = @import("net.zig");
const settings = @import("settings.zig");
const soldier = @import("soldier.zig");
const menustage = @import("menustage.zig");

const stats = shared.profile;
const wire = shared.net;
const View = theme.View;
const tones = theme.tones;

pub const Action = enum { none, back, login, retry };

pub const Tab = enum { overview, character, guns };

pub const Nav = struct {
    dx: i32 = 0,
    dy: i32 = 0,
    ok: bool = false,
    back: bool = false,
};

const tab_names = [_][:0]const u8{ "OVERVIEW", "CHARACTER", "GUNS" };
const tab_icons = [_]theme.Icon{ .rank, .shield, .blaster };
const theatres = [_][:0]const u8{ "Urban", "Assault", "Desert", "Arctic", "Jungle", "Night" };
const grid_cols = 3;
const grid_rows = (settings.character_count + grid_cols - 1) / grid_cols;
const swatch_count = soldier.swatches.len + 1;

pub var tab: Tab = .overview;
pub var in_content = false;
var cur_row: usize = 0;
var cur_col: usize = 0;
pub var scroll: f32 = 0;
var drag_from: ?f32 = null;
var drag_start: f32 = 0;
var follow = false;

pub fn open() void {
    tab = .overview;
    in_content = false;
    cur_row = 0;
    cur_col = 0;
    menustage.drag_yaw = 0;
}

var text: [20][48]u8 = undefined;

fn z(slot: usize, comptime fmt: []const u8, args: anytype) [:0]const u8 {
    return std.fmt.bufPrintSentinel(&text[slot], fmt, args, 0) catch "";
}

fn reasonText(r: ?wire.Reason) [:0]const u8 {
    const why = r orelse return "Check the connection and try again";

    return switch (why) {
        .bad_login => "Wrong password for that name",
        .locked => "Too many tries, wait a few minutes",
        .bad_name => "Name needs 2 to 12 letters or digits",
        .bad_pass => "Password needs at least 6 characters",
        .bad_version => "Server runs a different game version",
        .busy => "Server is busy, try again",
        else => "Server refused",
    };
}

fn needsLogin() bool {
    if (!profile.signedIn()) return true;

    const why = profile.reason orelse return false;

    return profile.state == .failed and (why == .bad_login or why == .bad_name or why == .bad_pass or why == .no_login);
}

pub fn primary() Action {
    if (needsLogin()) return .login;

    if (profile.state == .failed) return .retry;

    return .none;
}

pub fn footer(v: View, keys: []const theme.Hint, pad: []const theme.Hint) void {
    theme.footer(v, keys, pad);
}

pub fn plain(key: u32, r: rl.Rectangle, tone: theme.Tone, focused: bool, e: theme.Reveal, title: [:0]const u8, size: f32) bool {
    const v = theme.view();
    const b = theme.button(key, r, v.sp(16), tone, focused, e);
    const f = b.face;

    theme.center(theme.heavy, title, f.x + f.width / 2, f.y + f.height / 2, theme.fit(theme.heavy, title, size, f.width - v.sp(24)), theme.fade(tone.ink, e.a));

    return b.click;
}

fn sideWidth(v: View) f32 {
    return v.down(@min(v.sp(288), v.width() * 0.22));
}

fn rowHeight(v: View) f32 {
    return v.up(@max(v.sp(56), v.tap(48)));
}

pub fn body(v: View) rl.Rectangle {
    const x = v.left + sideWidth(v) + v.sp(32);
    const top = theme.bodyTop(v);

    return .{ .x = x, .y = top, .width = v.right - x, .height = theme.bodyBottom(v) - top };
}

fn column(v: View) rl.Rectangle {
    const b = body(v);

    return .{ .x = b.x, .y = v.top, .width = b.width, .height = v.height() };
}

pub fn showsStage() bool {
    return tab == .character;
}

fn sidebar(v: View) void {
    const h = rowHeight(v);
    const size = v.fs(26);
    const icon_s = v.up(theme.capHeight(theme.heavy, size) * 1.5);
    const x = v.left + v.sp(16);
    var y = theme.bodyTop(v);

    for (tab_names, tab_icons, 0..) |title, icon, i| {
        const which: Tab = @fromBackingInt(@intCast(i));
        const r: rl.Rectangle = .{ .x = v.left, .y = y, .width = sideWidth(v), .height = h };
        const e = theme.reveal(0.5 + @as(f32, @floatFromInt(i)) * 0.3);
        const on = which == tab;
        const focused = on and !in_content;
        const mid = r.y + e.dy + h / 2;
        const ink = if (on) theme.cream else theme.fade(theme.cream, 0.6);

        if (theme.press(theme.tag("ptab", i), r)) select(which);

        if (on) theme.round(e.move(r), v.sp(12), theme.fade(theme.night, (if (focused) @as(f32, 0.85) else 0.55) * e.a));

        if (on) theme.round(.{ .x = r.x, .y = @round(mid - (icon_s + v.sp(8)) / 2), .width = v.sp(4), .height = icon_s + v.sp(8) }, v.sp(2), theme.fade(theme.teal, e.a));

        theme.icon(icon, x + v.sp(8) + icon_s / 2, mid, icon_s, theme.fade(if (on) theme.teal else ink, e.a));
        theme.write(theme.heavy, title, x + v.sp(8) + icon_s + v.sp(16), mid, theme.fit(theme.heavy, title, size, r.width - icon_s - v.sp(48)), theme.fade(ink, e.a));
        y += h + v.sp(8);
    }
}

pub fn select(which: Tab) void {
    tab = which;
    in_content = which != .overview;
    cur_row = settings.character / grid_cols;
    cur_col = settings.character % grid_cols;
}

pub fn draw(v: View, nav: Nav) Action {
    const showing = profile.state == .ready or (profile.state == .waiting and profile.card.totals.joined != 0 and std.ascii.eqlIgnoreCase(wire.nameSlice(&profile.card.name), net.nameText()));

    if (!showsStage()) theme.scrim(0.38);

    const sub: [:0]const u8 = switch (tab) {
        .overview => if (showing) "Stats from every online match" else "",
        .character => "Operator and colours",
        .guns => "Weapons you start with",
    };
    const back = theme.header("PROFILE", sub);
    var out: Action = if (back) .back else .none;

    if (!in_content) {
        if (nav.dy != 0) tab = @fromBackingInt(@intCast(@mod(@as(i32, @backingInt(tab)) + nav.dy, @as(i32, tab_names.len))));

        if ((nav.dx > 0 or nav.ok) and tab != .overview) select(tab);

        if (nav.back) out = .back;
    } else if (nav.back) {
        in_content = false;
    }

    sidebar(v);

    switch (tab) {
        .overview => {
            theme.region = column(v);

            if (showing) {
                card(theme.view());
            } else if (message(theme.view())) |a| {
                out = a;
            }

            theme.region = null;

            if (showing) footer(v, &.{ .{ .key = "UP / DOWN", .label = "Tabs" }, .{ .key = "ESC", .label = "Back" } }, &.{ .{ .key = "D-PAD", .label = "Tabs" }, .{ .key = "B", .label = "Back" } });
        },
        .character => {
            if (in_content) steer(nav);

            character(v);
            footer(v, &.{ .{ .key = "ARROWS", .label = "Choose" }, .{ .key = "ESC", .label = "Tabs" } }, &.{ .{ .key = "D-PAD", .label = "Choose" }, .{ .key = "B", .label = "Tabs" } });
        },
        .guns => if (!in_content) footer(v, &.{ .{ .key = "ENTER", .label = "Open" }, .{ .key = "ESC", .label = "Back" } }, &.{ .{ .key = "A", .label = "Open" }, .{ .key = "B", .label = "Back" } }),
    }

    return out;
}

fn steer(nav: Nav) void {
    const rows = grid_rows + soldier.part_names.len;

    if (nav.dy != 0) {
        cur_row = @intCast(std.math.clamp(@as(i32, @intCast(cur_row)) + nav.dy, 0, @as(i32, @intCast(rows - 1))));

        if (cur_row < grid_rows) cur_col = @min(cur_col, grid_cols - 1);
    }

    const width: usize = if (cur_row < grid_rows) grid_cols else swatch_count;

    if (nav.dx < 0 and cur_col == 0) {
        in_content = false;

        return;
    }

    if (nav.dx != 0) cur_col = @intCast(std.math.clamp(@as(i32, @intCast(cur_col)) + nav.dx, 0, @as(i32, @intCast(width - 1))));

    cur_col = @min(cur_col, width - 1);

    if (nav.dx == 0 and nav.dy == 0 and !nav.ok) return;

    follow = true;

    if (cur_row < grid_rows) {
        pickOperator(@min(cur_row * grid_cols + cur_col, settings.character_count - 1));
    } else {
        pickSwatch(cur_row - grid_rows, @intCast(cur_col));
    }
}

fn pickOperator(i: usize) void {
    if (settings.character == i) return;

    settings.character = @intCast(i);
    settings.save();
}

fn pickSwatch(part: usize, swatch: u8) void {
    const c = &settings.colors[settings.character];
    const next = soldier.withSwatch(c.*, part, swatch);

    if (next == c.*) return;

    c.* = next;
    settings.save();
}

fn character(v: View) void {
    const b = body(v);
    const gap = v.sp(16);
    const left_w = v.down(@min(b.width * 0.56, v.sp(760)));
    const label_size = v.fs(20);
    const label_cap = theme.capHeight(theme.body, label_size);
    const card_h = v.up(@max(v.sp(80), v.tap(56)));
    const card_w = v.down((left_w - gap * (grid_cols - 1)) / grid_cols);
    const wide = (v.tap(40) + v.sp(8)) * swatch_count + v.sp(96) <= left_w;
    const per_row: usize = if (wide) swatch_count else (swatch_count + 1) / 2;
    const sw = if (wide) v.tap(40) else v.down(@min(v.tap(40), (left_w - v.sp(8) * @as(f32, @floatFromInt(per_row - 1))) / @as(f32, @floatFromInt(per_row))));
    const def_w = if (wide) left_w - (sw + v.sp(8)) * (swatch_count - 1) else sw;
    const clip: rl.Rectangle = .{ .x = b.x - v.sp(8), .y = b.y, .width = left_w + v.sp(16), .height = b.height };
    const inside = theme.pointer.over(clip);
    const e = theme.reveal(1);
    const top = b.y - scroll;
    var y = top;
    var focus_rect: ?rl.Rectangle = null;

    rl.BeginScissorMode(@intFromFloat(clip.x), @intFromFloat(clip.y), @intFromFloat(clip.width), @intFromFloat(clip.height));

    theme.write(theme.body, "OPERATOR", b.x, y + label_cap / 2, label_size, theme.fade(theme.cream, 0.6 * e.a));
    y += label_cap + v.sp(16);

    for (0..settings.character_count) |i| {
        const cr = i / grid_cols;
        const cc = i % grid_cols;
        const r: rl.Rectangle = .{ .x = b.x + (card_w + gap) * @as(f32, @floatFromInt(cc)), .y = y + (card_h + gap) * @as(f32, @floatFromInt(cr)), .width = card_w, .height = card_h };
        const on = settings.character == i;
        const ce = theme.reveal(1.2 + @as(f32, @floatFromInt(i)) * 0.15);
        const focus = in_content and cur_row == cr and cur_col == cc;
        const hit = theme.button(theme.tag("operator", i), r, v.sp(16), if (on) tones.teal_tone else tones.navy_tone, focus, ce);
        const f = hit.face;
        const name = soldier.look_names[i];
        const name_size = theme.fit(theme.heavy, name, v.fs(26), f.width - v.sp(32));
        const at = theme.lines(f.y + f.height / 2, name_size, v.fs(18), v.sp(8));

        theme.write(theme.heavy, name, f.x + v.sp(16), at.title, name_size, theme.fade(theme.cream, ce.a));
        theme.write(theme.body, theatres[i], f.x + v.sp(16), at.sub, v.fs(18), theme.fade(theme.cream, 0.72 * ce.a));

        if (focus) focus_rect = r;

        if (hit.click and inside) {
            cur_row = cr;
            cur_col = cc;
            in_content = true;
            pickOperator(i);
        }
    }

    y += (card_h + gap) * grid_rows - gap + v.sp(32);

    const colors = settings.outfit();

    for (soldier.part_names, 0..) |part, p| {
        const pe = theme.reveal(2 + @as(f32, @floatFromInt(p)) * 0.3);
        const chosen = soldier.swatchOf(colors, p);
        const shade: [:0]const u8 = if (chosen == 0 or chosen > soldier.swatches.len) "Default" else soldier.swatches[chosen - 1].name;

        theme.write(theme.heavy, part, b.x, y + label_cap / 2, label_size, theme.fade(theme.cream, pe.a));
        theme.write(theme.body, shade, b.x + theme.measure(theme.heavy, part, label_size) + v.sp(12), y + label_cap / 2, label_size, theme.fade(theme.cream, 0.6 * pe.a));
        y += label_cap + v.sp(12);

        var x = b.x;

        for (0..swatch_count) |k| {
            if (k > 0 and k % per_row == 0) {
                x = b.x;
                y += sw + v.sp(8);
            }

            const w = if (k == 0) def_w else sw;
            const r: rl.Rectangle = .{ .x = x, .y = y, .width = w, .height = sw };
            const focus = in_content and cur_row == grid_rows + p and cur_col == k;
            const on = chosen == k;

            if (on) theme.round(theme.grow(r, v.unit * 2), v.sp(10) + v.unit * 2, theme.fade(theme.teal, pe.a));

            const hit = theme.button(theme.tag("swatch", p * 16 + k), r, v.sp(10), tones.navy_tone, focus, pe);
            const f = hit.face;

            if (k == 0) {
                theme.center(theme.heavy, "DEFAULT", f.x + f.width / 2, f.y + f.height / 2, theme.fit(theme.heavy, "DEFAULT", v.fs(18), f.width - v.sp(12)), theme.fade(theme.cream, pe.a));
            } else {
                const c = soldier.swatches[k - 1].rgb;

                theme.round(theme.grow(f, -v.unit), v.sp(10) - v.unit, theme.fade(.{ .r = @intFromFloat(c[0] * 255), .g = @intFromFloat(c[1] * 255), .b = @intFromFloat(c[2] * 255), .a = 255 }, pe.a));
            }

            if (focus) focus_rect = r;

            if (hit.click and inside) {
                cur_row = grid_rows + p;
                cur_col = k;
                in_content = true;
                pickSwatch(p, @intCast(k));
            }

            x += w + v.sp(8);
        }

        y += sw + v.sp(24);
    }

    rl.EndScissorMode();

    const room = @max(0, y - v.sp(24) - top - b.height);

    if (follow) {
        follow = false;

        if (focus_rect) |r| {
            if (r.y < b.y) scroll -= b.y - r.y + v.sp(8);
            if (r.y + r.height > b.y + b.height) scroll += r.y + r.height - b.y - b.height + v.sp(8);
        }
    }

    if (inside) scroll -= rl.GetMouseWheelMove() * v.sp(64);

    if (theme.pointer.pressed and inside) {
        drag_from = theme.pointer.at.y;
        drag_start = scroll;
    }

    if (drag_from) |from| {
        const moved = theme.pointer.at.y - from;

        if (@abs(moved) > v.sp(12)) {
            theme.disarm();
            scroll = drag_start - moved;
        }

        if (!theme.pointer.down) drag_from = null;
    }

    scroll = std.math.clamp(scroll, 0, room);

    const stage_x = b.x + left_w + v.sp(32);
    const stage: rl.Rectangle = .{ .x = stage_x, .y = b.y, .width = b.x + b.width - stage_x, .height = b.height };
    const fit = @min(stage.height - v.sp(16), stage.width - v.sp(48));
    const room_top = @round(stage.y + (stage.height - fit) / 2);

    menustage.x_frac = (stage.x + stage.width / 2) / v.w;
    menustage.top_px = room_top;
    menustage.bottom_px = v.h - room_top - fit;

    menustage.area = stage;
}
fn message(v: View) ?Action {
    const u = v.u;
    const e = theme.reveal(1);
    const pw = @min(700 * u, v.width());
    const ph = 440 * u;
    const r = e.move(.{ .x = v.cx() - pw / 2, .y = v.top + (v.height() - ph) * 0.45, .width = pw, .height = ph });
    const login = needsLogin();
    const failed = profile.state == .failed;
    const title: [:0]const u8 = if (login) "LOG IN TO SEE STATS" else if (failed and profile.reason == null) "SERVER NOT REACHABLE" else if (failed) "COULD NOT LOAD STATS" else "LOADING STATS";
    const note: [:0]const u8 = if (!profile.signedIn()) "Kills, levels and playtime live on your account" else if (failed) reasonText(profile.reason) else "Talking to the server";
    var out: ?Action = null;

    glass(r, 34 * u, e.a);

    if (login or failed) {
        theme.dot(v.cx(), r.y + 108 * u, 54 * u, theme.fade(if (login) theme.teal else theme.brick, e.a));
        theme.icon(if (login) .rank else .signal, v.cx(), r.y + 108 * u, 62 * u, theme.fade(theme.cream, e.a));
    } else {
        theme.spinner(v.cx(), r.y + 112 * u, 56 * u, theme.fade(theme.cream, 0.12 * e.a), theme.fade(theme.sun, e.a));
    }

    theme.center(theme.heavy, title, v.cx(), r.y + 220 * u, theme.fit(theme.heavy, title, 52 * u, pw - 60 * u), theme.fade(theme.cream, e.a));
    theme.center(theme.body, note, v.cx(), r.y + 270 * u, theme.fit(theme.body, note, 28 * u, pw - 60 * u), muted(e.a));

    const bh = v.tap(88);
    const bw = @min(250 * u, (pw - 90 * u) / 2);
    const by = r.y + ph - bh - 36 * u;

    if (login or failed) {
        const label: [:0]const u8 = if (login) "LOG IN" else "RETRY";

        if (plain(theme.tag("profile", 0), .{ .x = v.cx() - bw - 12 * u, .y = by, .width = bw, .height = bh }, tones.coral_tone, true, e, label, 42 * u)) out = if (login) .login else .retry;
        if (plain(theme.tag("profile", 1), .{ .x = v.cx() + 12 * u, .y = by, .width = bw, .height = bh }, tones.navy_tone, false, e, "BACK", 42 * u)) out = .back;

        footer(v, &.{ .{ .key = "ENTER", .label = if (login) "Log in" else "Retry" }, .{ .key = "ESC", .label = "Back" } }, &.{ .{ .key = "A", .label = if (login) "Log in" else "Retry" }, .{ .key = "B", .label = "Back" } });
    } else {
        if (plain(theme.tag("profile", 2), .{ .x = v.cx() - bw / 2, .y = by, .width = bw, .height = bh }, tones.navy_tone, false, e, "BACK", 42 * u)) out = .back;

        footer(v, &.{.{ .key = "ESC", .label = "Back" }}, &.{.{ .key = "B", .label = "Back" }});
    }

    return out;
}

pub fn glass(r: rl.Rectangle, radius: f32, a: f32) void {
    theme.round(r, radius, theme.fade(theme.navy, 0.9 * a));
}

pub fn muted(a: f32) rl.Color {
    return theme.fade(theme.cream, 0.62 * a);
}

pub fn tier(level: u32) rl.Color {
    if (level < 10) return theme.bronze;

    if (level < 25) return theme.silver;

    if (level < 50) return theme.sun;

    return theme.teal;
}

pub fn levelChip(cx: f32, cy: f32, size: f32, level: u32, dark: bool, a: f32) void {
    const t = z(17, "{d}", .{level});

    theme.icon(.hexagon, cx, cy, size, theme.fade(if (dark) theme.night else tier(level), a));
    theme.center(theme.heavy, t, cx, cy, theme.fit(theme.heavy, t, size * 0.5, size * 0.66), theme.fade(if (dark) tier(level) else theme.navy, a));
}

const Stat = struct {
    label: [:0]const u8,
    value: [:0]const u8,
    icon: theme.Icon,
    color: rl.Color,
};

fn headlines() [3]Stat {
    const t = profile.card.totals;
    var g: [2][24]u8 = undefined;

    return .{
        .{ .label = "KILLS", .value = z(5, "{s}", .{stats.grouped(&g[0], t.kills)}), .icon = .crosshair, .color = theme.coral },
        .{ .label = "K/D RATIO", .value = z(6, "{d:.2}", .{t.kdr()}), .icon = .ratio, .color = theme.teal },
        .{ .label = "HEADSHOTS", .value = z(7, "{s}", .{stats.grouped(&g[1], t.headshots)}), .icon = .target, .color = theme.sun },
    };
}

fn details() [8]Stat {
    const c = &profile.card;
    const t = c.totals;
    var g: [5][24]u8 = undefined;
    const rate = if (t.kills == 0) 0 else t.headshots * 100 / t.kills;

    return .{
        .{ .label = "Deaths", .value = z(8, "{s}", .{stats.grouped(&g[0], t.deaths)}), .icon = .heart, .color = theme.brick },
        .{ .label = "Matches", .value = z(9, "{s}", .{stats.grouped(&g[1], t.matches)}), .icon = .flag, .color = theme.teal },
        .{ .label = "Playtime", .value = z(10, "{s}", .{stats.playtime(&g[2], t.seconds)}), .icon = .clock, .color = theme.sun },
        .{ .label = "Best streak", .value = z(11, "{d}", .{t.best_streak}), .icon = .flame, .color = theme.coral },
        .{ .label = "Headshot rate", .value = z(12, "{d}%", .{rate}), .icon = .target, .color = theme.coral },
        .{ .label = "Total XP", .value = z(13, "{s}", .{stats.grouped(&g[3], t.xp())}), .icon = .star, .color = theme.sun },
        .{ .label = "Logins", .value = z(14, "{s}", .{stats.grouped(&g[0], t.logins)}), .icon = .join, .color = theme.teal },
        .{ .label = "Last login", .value = z(15, "{s}", .{stats.ago(&g[4], c.now, t.last_login)}), .icon = .calendar, .color = theme.sand },
    };
}

var xp_buf: [48]u8 = undefined;

fn xpText() []const u8 {
    const p = stats.progress(profile.card.totals.xp());
    var into: [24]u8 = undefined;
    var span: [24]u8 = undefined;

    return std.fmt.bufPrint(&xp_buf, "{s} / {s} XP", .{ stats.grouped(&into, p.into), stats.grouped(&span, p.span) }) catch "";
}

fn headCard(v: View, r: rl.Rectangle, item: Stat, a: f32) void {
    const inset = v.sp(12);
    const side = r.height - inset * 2;
    const tile: rl.Rectangle = .{ .x = r.x + inset, .y = r.y + inset, .width = side, .height = side };
    const vx = tile.x + side + v.sp(24);
    const room = r.x + r.width - inset - vx;
    const value_size = theme.fit(theme.heavy, item.value, @round(@min(64 * v.u, r.height * 0.42)), room);
    const label_size = v.fs(22);
    const at = theme.lines(r.y + r.height / 2, value_size, label_size, v.sp(12));

    glass(r, v.sp(16), a);
    theme.round(tile, v.sp(16) - inset, theme.fade(theme.raised, a));
    theme.icon(item.icon, tile.x + side / 2, tile.y + side / 2, @round(side * 0.56), theme.fade(item.color, a));
    theme.write(theme.heavy, item.value, vx, at.title, value_size, theme.fade(theme.cream, a));
    theme.write(theme.body, item.label, vx, at.sub, label_size, theme.fade(item.color, a));
}

fn headSmall(v: View, r: rl.Rectangle, item: Stat, a: f32) void {
    const side = @round(@min(r.height * 0.4, r.width * 0.42));
    const value_size = theme.fit(theme.heavy, item.value, @round(@min(40 * v.u, r.height * 0.22)), r.width);
    const label_size = v.fs(18);
    const vcap = theme.capHeight(theme.heavy, value_size);
    const lcap = theme.capHeight(theme.body, label_size);
    const total = side + v.sp(12) + vcap + v.sp(8) + lcap;
    const top = @round(r.y + (r.height - total) / 2);
    const cx = r.x + r.width / 2;
    const tile: rl.Rectangle = .{ .x = @round(cx - side / 2), .y = top, .width = side, .height = side };

    theme.round(tile, v.sp(8), theme.fade(theme.raised, a));
    theme.icon(item.icon, tile.x + side / 2, tile.y + side / 2, @round(side * 0.58), theme.fade(item.color, a));
    theme.center(theme.heavy, item.value, cx, top + side + v.sp(12) + vcap / 2, value_size, theme.fade(theme.cream, a));
    theme.center(theme.body, item.label, cx, top + side + v.sp(12) + vcap + v.sp(8) + lcap / 2, label_size, theme.fade(item.color, a));
}

fn badge(v: View, cx: f32, cy: f32, height: f32, level: u32, a: f32) void {
    const size = @round(height / 0.94);
    const t = z(0, "{d}", .{level});
    const color = tier(level);
    const num = theme.fit(theme.heavy, t, @round(height * 0.36), height * 0.5);
    const label = @max(@round(height * 0.11), v.fs(16));
    const at = theme.lines(cy, num, label, v.sp(8));

    theme.icon(.hexagon, cx, cy, size, theme.fade(color, a));
    theme.icon(.hexagon, cx, cy, @round(size * 0.8), theme.fade(theme.night, a));
    theme.center(theme.heavy, t, cx, at.title, num, theme.fade(color, a));
    theme.center(theme.body, "LEVEL", cx, at.sub, label, muted(a));
}

fn card(v: View) void {
    const gap = v.sp(16);
    const pad = v.sp(24);
    const radius = v.sp(16);
    const top = theme.bodyTop(v);
    const bottom = theme.bodyBottom(v);
    const h = bottom - top;
    const compact = h < 620 * v.u;
    const cards_h: f32 = if (compact) 0 else @round(h * 0.2);
    const rh = @floor((h * (if (compact) @as(f32, 0.6) else 0.48) - gap * 4) / 4);
    const banner_h = h - rh * 4 - gap * 4 - (if (compact) 0 else cards_h + gap);
    const e = theme.reveal(1);
    const band = e.move(.{ .x = v.left, .y = top, .width = v.width(), .height = banner_h });
    const c = &profile.card;
    const prog = stats.progress(c.totals.xp());
    const hex = banner_h - pad * 2;
    const hex_w = @round(@round(hex / 0.94) * 0.86);
    const tx = band.x + pad + hex_w + v.sp(24);
    const split = if (compact) @round(v.width() * 0.5) else v.width();
    const room = band.x + split - pad - tx;
    const name = z(3, "{s}", .{wire.nameSlice(&c.name)});
    const name_size = theme.fit(theme.heavy, name, @round(@min(56 * v.u, banner_h * 0.26)), room);
    const name_cap = theme.capHeight(theme.heavy, name_size);
    const chip_h = v.sp(32);
    const bar_h = v.sp(12);
    const block = name_cap + v.sp(16) + chip_h + v.sp(16) + bar_h;
    const by = @round(band.y + (banner_h - block) / 2);
    const chip_y = by + name_cap + v.sp(16);
    const bar_y = chip_y + chip_h + v.sp(16);
    const meta = v.fs(20);
    var date_buf: [24]u8 = undefined;
    const joined = z(2, "Joined {s}", .{stats.date(&date_buf, c.totals.joined)});
    var jx = tx;

    glass(band, radius, e.a);
    badge(v, band.x + pad + hex_w / 2, band.y + banner_h / 2, hex, prog.level, e.a);
    theme.write(theme.heavy, name, tx, by + name_cap / 2, name_size, theme.fade(theme.cream, e.a));

    if (c.rank > 0) {
        const rank = z(1, "RANK #{d}", .{c.rank});
        const rank_size = v.fs(20);
        const rw = @round(theme.measure(theme.heavy, rank, rank_size)) + v.sp(16) * 2;

        theme.round(.{ .x = tx, .y = chip_y, .width = rw, .height = chip_h }, chip_h / 2, theme.fade(theme.teal, e.a));
        theme.center(theme.heavy, rank, tx + rw / 2, chip_y + chip_h / 2, rank_size, theme.fade(theme.cream, e.a));
        jx = tx + rw + v.sp(16);
    }

    theme.write(theme.body, joined, jx, chip_y + chip_h / 2, meta, muted(e.a));

    const xp_text = z(4, "{s}", .{xpText()});

    if (!compact) theme.writeRight(theme.body, xp_text, band.x + band.width - pad, chip_y + chip_h / 2, meta, muted(e.a));

    const bar: rl.Rectangle = .{ .x = tx, .y = bar_y, .width = room, .height = bar_h };

    theme.round(bar, bar_h / 2, theme.fade(theme.cream, 0.13 * e.a));
    theme.round(.{ .x = tx, .y = bar_y, .width = @round(@max(bar_h, room * prog.fraction())), .height = bar_h }, bar_h / 2, theme.fade(theme.sun, e.a));

    const list = headlines();

    if (compact) {
        const x0 = band.x + split;
        const cw = @floor((band.x + band.width - pad - x0) / 3);

        for (list, 0..) |item, i| {
            const fi: f32 = @floatFromInt(i);

            headSmall(v, .{ .x = x0 + cw * fi, .y = band.y + pad, .width = cw, .height = banner_h - pad * 2 }, item, e.a);
        }
    } else {
        const cw = @floor((v.width() - gap * 2) / 3);
        const last = v.width() - (cw + gap) * 2;

        for (list, 0..) |item, i| {
            const fi: f32 = @floatFromInt(i);
            const ce = theme.reveal(2 + fi * 0.4);

            headCard(v, ce.move(.{ .x = v.left + (cw + gap) * fi, .y = top + banner_h + gap, .width = if (i == 2) last else cw, .height = cards_h }), item, ce.a);
        }
    }

    const rows = details();
    const rows_y = top + banner_h + gap + (if (compact) 0 else cards_h + gap);
    const col_w = @floor((v.width() - gap) / 2);

    for (rows, 0..) |item, i| {
        const col: f32 = @floatFromInt(i % 2);
        const row: f32 = @floatFromInt(i / 2);
        const re = theme.reveal(3 + row * 0.35 + col * 0.1);
        const w = if (i % 2 == 1) v.width() - col_w - gap else col_w;
        const r = re.move(.{ .x = v.left + (col_w + gap) * col, .y = rows_y + (rh + gap) * row, .width = w, .height = rh });
        const mid = r.y + r.height / 2;
        const text_size = @round(@min(24 * v.u, rh * 0.5));
        const icon = @round(rh * 0.5);
        const ix = r.x + v.sp(16);

        glass(r, v.sp(12), re.a);
        theme.icon(item.icon, ix + icon / 2, mid, icon, theme.fade(item.color, re.a));
        theme.write(theme.body, item.label, ix + icon + v.sp(12), mid, text_size, theme.fade(theme.cream, 0.78 * re.a));
        theme.writeRight(theme.heavy, item.value, r.x + r.width - v.sp(16), mid, text_size, theme.fade(theme.cream, re.a));
    }
}
