const std = @import("std");
const rl = @import("raylib");
const shared = @import("shared");
const theme = @import("theme.zig");
const profile = @import("profile.zig");
const net = @import("net.zig");
const settings = @import("settings.zig");
const soldier = @import("soldier.zig");
const menustage = @import("menustage.zig");
const kit = @import("kit.zig");
const slant = @import("slant.zig");
const homeview = @import("homeview.zig");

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
const theatres: [settings.character_count][:0]const u8 = .{ "Urban", "Cyber", "Stealth", "Marksman", "Street", "Gun for hire", "Rider", "Desert", "Hazard", "Recon" };
const operator_count = settings.character_count;
const operator_row = soldier.part_names.len;
const swatch_count = soldier.swatches.len + 1;
const default_span: f32 = 2.4;

pub var tab: Tab = .overview;
pub var in_content = false;
var entering = false;
var steering = false;
var cur_row: usize = 0;
var cur_col: usize = 0;
pub var scroll: f32 = 0;
var drag_from: ?f32 = null;
var drag_start: f32 = 0;
var follow = false;

pub fn open() void {
    select(.overview);
    scroll = 0;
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

pub fn hintRow(v: View, keys: []const kit.Hint, pad: []const kit.Hint) void {
    if (!v.keyed()) return;

    const items = if (theme.pad_live) pad else keys;
    const w = @min(kit.hintBarWidth(v, items), v.width());
    const h = kit.hintBarHeight(v);

    kit.hintBar(.{ .x = @round(v.cx() - w / 2), .y = v.bottom - h, .width = w, .height = h }, items, theme.reveal(4).a);
}

pub fn body(v: View) rl.Rectangle {
    const top = v.top + theme.headerHeight(v) + kit.pad(v);
    const bottom = if (v.keyed()) v.bottom - kit.hintBarHeight(v) - kit.gap(v) else v.bottom;

    return .{ .x = v.left, .y = top, .width = v.width(), .height = bottom - top };
}

pub fn showsStage() bool {
    return tab != .guns;
}

fn tabStrip(v: View) rl.Rectangle {
    const head = theme.headerHeight(v);
    const h = @min(head, v.up(v.tap(56)));
    const words = @max(theme.measure(theme.heavy, "PROFILE", theme.titleSize(v)), theme.measure(theme.body, "Stats from every online match", theme.subSize(v)));
    const free = v.width() - head - v.sp(24) - words - v.sp(32);
    const w = v.down(@min(v.sp(660), free));

    return .{ .x = v.right - w, .y = v.top + @round((head - h) / 2), .width = w, .height = h };
}

fn header(v: View, sub: [:0]const u8) bool {
    const e = theme.reveal(0);
    const side = theme.headerHeight(v);
    const back = kit.button(theme.tag("back", 0), e.move(.{ .x = v.left, .y = v.top, .width = side, .height = side }), "", .{ .icon = .back }, e.a);

    theme.headerTitle(v, v.left + side + v.sp(24), "PROFILE", sub, e);

    const strip = e.move(tabStrip(v));

    kit.panel(strip, e.a);

    if (kit.tabs(theme.tag("ptab", 0), strip, &tab_names, @backingInt(tab), .across, e.a)) |i| select(@fromBackingInt(@intCast(i)));

    return back;
}

pub fn select(which: Tab) void {
    tab = which;
    in_content = which != .overview;
    entering = false;
    steering = false;
    cur_row = 0;
    cur_col = chosenIn(0);
    follow = true;
}

pub fn draw(v: View, nav: Nav) Action {
    const showing = profile.state == .ready or (profile.state == .waiting and profile.card.totals.joined != 0 and std.ascii.eqlIgnoreCase(wire.nameSlice(&profile.card.name), net.nameText()));
    var keys = nav;

    if (entering) {
        entering = false;
        in_content = true;
        steering = true;
        cur_row = 0;
        cur_col = chosenIn(0);
        keys = .{};
    }

    if (!in_content) {
        if (keys.dx != 0) tab = @fromBackingInt(@intCast(@mod(@as(i32, @backingInt(tab)) + keys.dx, @as(i32, tab_names.len))));

        entering = (tab == .character and (keys.ok or keys.dy > 0)) or (tab == .guns and keys.ok);
    } else if (keys.back) {
        in_content = false;
        keys = .{};
    }

    if (tab == .guns) rl.DrawRectangle(0, 0, rl.GetScreenWidth(), rl.GetScreenHeight(), kit.navy);

    if (tab == .character) ground(v);

    const sub: [:0]const u8 = switch (tab) {
        .overview => if (showing) "Stats from every online match" else "",
        .character => "Operator and colours",
        .guns => "Weapons you start with",
    };
    var out: Action = if (header(v, sub) or (!in_content and keys.back)) .back else .none;

    switch (tab) {
        .overview => {
            const area = overview(v);

            if (showing) {
                card(v, area);
                hintRow(v, &.{ .{ .key = "LEFT / RIGHT", .label = "Tabs" }, .{ .key = "ESC", .label = "Back" } }, &.{ .{ .key = "D-PAD", .label = "Tabs" }, .{ .key = "B", .label = "Back" } });
            } else if (message(v, area)) |a| {
                out = a;
            }
        },
        .character => {
            if (in_content) steer(keys);

            character(v);

            if (in_content) {
                hintRow(v, &.{ .{ .key = "ARROWS", .label = "Choose" }, .{ .key = "ESC", .label = "Tabs" } }, &.{ .{ .key = "D-PAD", .label = "Choose" }, .{ .key = "B", .label = "Tabs" } });
            } else {
                openHint(v);
            }
        },
        .guns => if (!in_content) openHint(v),
    }

    return out;
}

fn openHint(v: View) void {
    hintRow(v, &.{ .{ .key = "ENTER", .label = "Open" }, .{ .key = "ESC", .label = "Back" } }, &.{ .{ .key = "A", .label = "Open" }, .{ .key = "B", .label = "Back" } });
}

fn chosenIn(row: usize) usize {
    if (row == operator_row) return settings.character;

    return @min(soldier.swatchOf(settings.outfit(), row), swatch_count - 1);
}

fn steer(nav: Nav) void {
    if (nav.dx != 0 or nav.dy != 0 or nav.ok) steering = true;

    if (nav.dy < 0 and cur_row == 0) {
        in_content = false;

        return;
    }

    if (nav.dy != 0) {
        cur_row = @intCast(std.math.clamp(@as(i32, @intCast(cur_row)) + nav.dy, 0, @as(i32, operator_row)));
        cur_col = chosenIn(cur_row);
        follow = true;

        return;
    }

    if (nav.dx == 0 and !nav.ok) return;

    const width: usize = if (cur_row == operator_row) operator_count else swatch_count;

    cur_col = @intCast(std.math.clamp(@as(i32, @intCast(cur_col)) + nav.dx, 0, @as(i32, @intCast(width - 1))));
    follow = true;

    if (cur_row == operator_row) {
        pickOperator(cur_col);
    } else {
        pickSwatch(cur_row, @intCast(cur_col));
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

fn rowFocused(v: View, row: usize) bool {
    return in_content and steering and cur_row == row and v.keyed();
}

fn operatorStrip(v: View) rl.Rectangle {
    const b = body(v);
    const h = v.up(@max(v.sp(76), v.tap(52)));

    return .{ .x = b.x, .y = b.y + b.height - h, .width = b.width, .height = h };
}

fn operatorLabel(v: View) rl.Rectangle {
    const strip = operatorStrip(v);
    const h = theme.capHeight(theme.heavy, v.fs(18));

    return .{ .x = strip.x, .y = strip.y - v.sp(12) - h, .width = strip.width, .height = h };
}

fn partsLeft(v: View) f32 {
    return v.left + v.down(v.width() * 0.44);
}

pub fn stand(v: View) ?homeview.Stand {
    if (tab != .character) return null;

    const feet = operatorStrip(v).y - v.sp(24);
    const x = (v.left + partsLeft(v)) / 2;

    return .{ .feet = .{ .x = @round(x), .y = feet }, .height = feet - body(v).y - v.sp(16) };
}

fn ground(v: View) void {
    const at = stand(v) orelse return;
    const w = rl.GetScreenWidth();
    const h: f32 = @floatFromInt(rl.GetScreenHeight());
    const plate_end = menustage.scene(v.w, h);
    const end = @floor(@min(h, plate_end.y + plate_end.height)) - 2;
    const start = @min(at.feet.y + v.sp(12), end - 1);

    rl.DrawRectangleGradientV(0, @intFromFloat(start), w, @intFromFloat(end - start), theme.fade(kit.navy, 0), kit.navy);
    rl.DrawRectangle(0, @intFromFloat(end), w, @intFromFloat(h - end), kit.navy);
}

fn character(v: View) void {
    const b = body(v);
    const gap = kit.gap(v);
    const label = operatorLabel(v);
    const x = partsLeft(v);
    const rows: f32 = soldier.part_names.len;
    const room = label.y - gap - b.y;
    const h = v.down(@min(v.sp(120), (room - gap * (rows - 1)) / rows));
    const top = b.y + v.down((room - h * rows - gap * (rows - 1)) / 2);

    for (0..soldier.part_names.len) |p| {
        const e = theme.reveal(1 + @as(f32, @floatFromInt(p)) * 0.4);

        partPanel(v, e.move(.{ .x = x, .y = top + (h + gap) * @as(f32, @floatFromInt(p)), .width = b.x + b.width - x, .height = h }), p, e.a);
    }

    operators(v);

    menustage.area = .{ .x = 0, .y = b.y, .width = x - gap, .height = label.y - b.y };
}

fn partPanel(v: View, r: rl.Rectangle, p: usize, a: f32) void {
    const inset = kit.pad(v);
    const space = v.sp(8);
    const between = v.sp(12);
    const title: [:0]const u8 = soldier.part_names[p];
    const title_size = @round(@min(v.fs(22), r.height * 0.2));
    const cap = theme.capHeight(theme.heavy, title_size);
    const chosen = soldier.swatchOf(settings.outfit(), p);
    const shade: [:0]const u8 = if (chosen == 0 or chosen > soldier.swatches.len) "Default" else soldier.swatches[chosen - 1].name;
    const count: f32 = swatch_count - 1;
    const by_width = @floor((r.width - inset * 2 - space * count) / (count + default_span));
    const side = @min(by_width, r.height - cap - between - v.sp(16), v.tap(48));
    const top = @round(r.y + (r.height - cap - between - side) / 2);
    const default_w = r.width - inset * 2 - (side + space) * count;
    var x = r.x + inset;

    kit.panel(r, a);

    if (rowFocused(v, p)) kit.outline(r, kit.stroke(v), kit.yellow, a);

    theme.write(theme.heavy, title, x, top + cap / 2, title_size, theme.fade(kit.cream, a));
    theme.write(theme.body, shade, x + theme.measure(theme.heavy, title, title_size) + between, top + cap / 2, title_size, theme.fade(kit.muted, a));

    for (0..swatch_count) |k| {
        const w = if (k == 0) default_w else side;
        const s: rl.Rectangle = .{ .x = x, .y = top + cap + between, .width = w, .height = side };
        const reach: rl.Rectangle = .{ .x = s.x - space / 2, .y = s.y - between / 2, .width = w + space, .height = r.y + r.height - s.y + between / 2 };

        if (theme.press(theme.tag("swatch", p * 16 + k), reach)) {
            cur_row = p;
            cur_col = k;
            in_content = true;
            steering = false;
            pickSwatch(p, @intCast(k));
        }

        if (k == 0) {
            kit.fill(s, kit.raised, a);
            theme.center(theme.heavy, "DEFAULT", s.x + w / 2, s.y + side / 2, theme.fit(theme.heavy, "DEFAULT", v.fs(18), w - v.sp(16)), theme.fade(kit.cream, a));
        } else {
            const c = soldier.swatches[k - 1].rgb;

            kit.fill(s, .{ .r = @intFromFloat(c[0] * 255), .g = @intFromFloat(c[1] * 255), .b = @intFromFloat(c[2] * 255), .a = 255 }, a);
            kit.outline(s, 1, kit.line, a);
        }

        if (chosen == k) kit.outline(theme.grow(s, kit.stroke(v) + 1), kit.stroke(v), kit.yellow, a);

        x += w + space;
    }
}

fn operators(v: View) void {
    const strip = operatorStrip(v);
    const label = operatorLabel(v);
    const gap = kit.gap(v);
    const count: f32 = operator_count;
    const least = v.up(@max(v.sp(184), v.tap(104)));
    const even = (strip.width - gap * (count - 1)) / count;
    const shown = @max(1, @floor(strip.width / (least + gap) - 0.5));
    const w = @floor(if (even < least) (strip.width - gap * shown) / (shown + 0.5) else @min(v.sp(248), even));
    const end = @max(0, w * count + gap * (count - 1) - strip.width);
    const e = theme.reveal(2.5);
    const inside = theme.pointer.over(strip);

    theme.write(theme.heavy, "OPERATOR", label.x, label.y + label.height / 2 + e.dy, v.fs(18), theme.fade(if (rowFocused(v, operator_row)) kit.yellow else kit.cream, e.a));

    if (follow) {
        const at = (w + gap) * @as(f32, @floatFromInt(settings.character));

        scroll = @max(@min(scroll, at - w * 0.5 - gap), at + w * 1.5 + gap - strip.width);
        follow = false;
    }

    if (inside) scroll -= (rl.GetMouseWheelMove() + rl.GetMouseWheelMoveV().x) * v.sp(96);

    if (theme.pointer.pressed and inside) {
        drag_from = theme.pointer.at.x;
        drag_start = scroll;
    }

    if (drag_from) |from| {
        const moved = theme.pointer.at.x - from;

        if (end > 0 and @abs(moved) > v.sp(12)) {
            theme.disarm();
            scroll = drag_start - moved;
        }

        if (!theme.pointer.down) drag_from = null;
    }

    scroll = std.math.clamp(scroll, 0, end);

    const edge = kit.stroke(v) * 2;

    rl.BeginScissorMode(@intFromFloat(strip.x - edge), @intFromFloat(strip.y - edge), @intFromFloat(strip.width + edge * 2), @intFromFloat(strip.height + edge * 2 + e.dy));
    defer rl.EndScissorMode();

    for (0..operator_count) |i| {
        const r: rl.Rectangle = .{ .x = @round(strip.x + (w + gap) * @as(f32, @floatFromInt(i)) - scroll), .y = strip.y + e.dy, .width = w, .height = strip.height };

        if (r.x > strip.x + strip.width or r.x + w < strip.x) continue;

        if (theme.press(theme.tag("operator", i), r) and inside) {
            cur_row = operator_row;
            cur_col = i;
            in_content = true;
            steering = false;
            pickOperator(i);
        }

        badgeButton(v, r, i, e.a);
    }
}

fn badgeButton(v: View, r: rl.Rectangle, i: usize, a: f32) void {
    const on = settings.character == i;
    const lean = @round(r.height * 0.24);
    const foot = r.y + r.height;
    const br = r.x + r.width - lean;
    const inset = v.sp(8);
    const face = slant.slab(r, lean, v.sp(8));
    const hover = kit.hovering(r);
    const color = if (on) kit.cream else if (hover) kit.raised else kit.slab;
    const ink = if (on) kit.navy else kit.cream;

    slant.fill(face, slant.Paint.solid(theme.fade(color, a)));
    slant.stroke(face, if (on) kit.stroke(v) * 1.5 else 1.5, slant.Paint.solid(theme.fade(if (on) kit.yellow else kit.muted, a)));
    slant.fill(slant.Path.from(&.{ .{ .x = br + lean * 0.34 - inset, .y = foot - r.height * 0.34 }, .{ .x = br - inset * 0.7, .y = foot - inset * 0.6 }, .{ .x = br - r.height * 0.22, .y = foot - inset * 0.6 } }), slant.Paint.solid(theme.fade(kit.red, a)));

    const name = soldier.look_names[i];
    const x = r.x + lean + v.sp(12);
    const room = r.width - lean * 2 - v.sp(24);
    const name_size = theme.fit(theme.heavy, name, v.fs(24), room);
    const sub_size = theme.fit(theme.body, theatres[i], v.fs(20), room);
    const at = theme.lines(r.y + r.height / 2, name_size, sub_size, v.sp(12));

    theme.write(theme.heavy, name, x, at.title, name_size, theme.fade(ink, a));
    theme.write(theme.body, theatres[i], x, at.sub, sub_size, theme.fade(ink, 0.8 * a));
}

fn overview(v: View) rl.Rectangle {
    const b = body(v);
    const gap = kit.gap(v);
    const w = v.down(@min(b.width * 0.3, b.height * 0.75));
    const fit = @min(b.height - v.sp(32), w * 1.42);
    const room_top = @round(b.y + (b.height - fit) / 2);

    menustage.x_frac = (b.x + w / 2) / v.w;
    menustage.top_px = room_top;
    menustage.bottom_px = v.h - room_top - fit;
    menustage.area = .{ .x = b.x, .y = b.y, .width = w, .height = b.height };

    return .{ .x = b.x + w + gap, .y = b.y, .width = b.width - w - gap, .height = b.height };
}

fn message(v: View, area: rl.Rectangle) ?Action {
    const e = theme.reveal(1);
    const gap = kit.gap(v);
    const inset = v.sp(24);
    const pw = v.down(@min(v.sp(640), area.width));
    const ph = v.down(@min(v.sp(420), area.height));
    const r = e.move(.{ .x = @round(area.x + (area.width - pw) / 2), .y = @round(area.y + (area.height - ph) / 2), .width = pw, .height = ph });
    const cx = r.x + pw / 2;
    const login = needsLogin();
    const failed = profile.state == .failed;
    const title: [:0]const u8 = if (login) "LOG IN TO SEE STATS" else if (failed and profile.reason == null) "SERVER NOT REACHABLE" else if (failed) "COULD NOT LOAD STATS" else "LOADING STATS";
    const note: [:0]const u8 = if (!profile.signedIn()) "Kills, levels and playtime live on your account" else if (failed) reasonText(profile.reason) else "Talking to the server";
    const bh = v.up(@max(v.sp(64), v.tap(52)));
    const by = r.y + ph - bh - inset;
    const art = @round(@min(v.sp(104), ph * 0.26));
    const title_size = theme.fit(theme.heavy, title, v.fs(40), pw - inset * 2);
    const note_size = theme.fit(theme.body, note, v.fs(26), pw - inset * 2);
    const title_cap = theme.capHeight(theme.heavy, title_size);
    const note_cap = theme.capHeight(theme.body, note_size);
    const spread = @min(v.sp(24), @floor((by - r.y - art - title_cap - note_cap) / 4));
    const under = @min(v.sp(20), spread);
    const top = @round(r.y + (by - r.y - art - spread - title_cap - under - note_cap) / 2);
    const title_y = top + art + spread + title_cap / 2;
    var out: ?Action = null;

    kit.panel(r, e.a);

    if (login or failed) {
        kit.fill(.{ .x = @round(cx - art / 2), .y = top, .width = art, .height = art }, if (login) kit.raised else kit.red, e.a);
        theme.icon(if (login) .rank else .signal, cx, top + art / 2, @round(art * 0.6), theme.fade(if (login) kit.yellow else kit.cream, e.a));
    } else {
        theme.spinner(cx, top + art / 2, art / 2, theme.fade(kit.line, e.a), theme.fade(kit.yellow, e.a));
    }

    theme.center(theme.heavy, title, cx, title_y, title_size, theme.fade(kit.cream, e.a));
    theme.center(theme.body, note, cx, title_y + title_cap / 2 + under + note_cap / 2, note_size, theme.fade(kit.muted, e.a));

    const bw = v.down(@min(v.sp(240), (pw - inset * 2 - gap) / 2));

    if (login or failed) {
        const label: [:0]const u8 = if (login) "LOG IN" else "RETRY";
        const back: rl.Rectangle = .{ .x = @round(cx + gap / 2), .y = by, .width = bw, .height = bh };

        if (kit.button(theme.tag("profile", 0), .{ .x = @round(cx - gap / 2) - bw, .y = by, .width = bw, .height = bh }, label, .{ .primary = true, .state = if (v.keyed()) .selected else .normal }, e.a)) out = if (login) .login else .retry;
        if (kit.button(theme.tag("profile", 1), back, "BACK", .{}, e.a)) out = .back;

        kit.outline(back, kit.stroke(v), kit.line, e.a);
        hintRow(v, &.{ .{ .key = "ENTER", .label = if (login) "Log in" else "Retry" }, .{ .key = "ESC", .label = "Back" } }, &.{ .{ .key = "A", .label = if (login) "Log in" else "Retry" }, .{ .key = "B", .label = "Back" } });
    } else {
        const back: rl.Rectangle = .{ .x = @round(cx - bw / 2), .y = by, .width = bw, .height = bh };

        if (kit.button(theme.tag("profile", 2), back, "BACK", .{}, e.a)) out = .back;

        kit.outline(back, kit.stroke(v), kit.line, e.a);
        hintRow(v, &.{.{ .key = "ESC", .label = "Back" }}, &.{.{ .key = "B", .label = "Back" }});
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

    if (level < 50) return kit.yellow;

    return kit.red;
}

pub fn levelChip(cx: f32, cy: f32, size: f32, level: u32, dark: bool, a: f32) void {
    const t = z(17, "{d}", .{level});

    theme.icon(.hexagon, cx, cy, size, theme.fade(if (dark) theme.night else tier(level), a));
    theme.center(theme.heavy, t, cx, cy, theme.fit(theme.heavy, t, size * 0.5, size * 0.66), theme.fade(if (dark) tier(level) else theme.navy, a));
}

fn headlines() [3]kit.Stat {
    const t = profile.card.totals;
    var g: [2][24]u8 = undefined;

    return .{
        .{ .label = "KILLS", .value = z(5, "{s}", .{stats.grouped(&g[0], t.kills)}), .icon = .crosshair, .color = kit.red },
        .{ .label = "K/D RATIO", .value = z(6, "{d:.2}", .{t.kdr()}), .icon = .ratio, .color = kit.cream },
        .{ .label = "HEADSHOTS", .value = z(7, "{s}", .{stats.grouped(&g[1], t.headshots)}), .icon = .target, .color = kit.yellow },
    };
}

fn details() [8]kit.Stat {
    const c = &profile.card;
    const t = c.totals;
    var g: [5][24]u8 = undefined;
    const rate = if (t.kills == 0) 0 else t.headshots * 100 / t.kills;

    return .{
        .{ .label = "Deaths", .value = z(8, "{s}", .{stats.grouped(&g[0], t.deaths)}), .icon = .heart, .color = kit.red },
        .{ .label = "Matches", .value = z(9, "{s}", .{stats.grouped(&g[1], t.matches)}), .icon = .flag, .color = kit.cream },
        .{ .label = "Playtime", .value = z(10, "{s}", .{stats.playtime(&g[2], t.seconds)}), .icon = .clock, .color = kit.yellow },
        .{ .label = "Best streak", .value = z(11, "{d}", .{t.best_streak}), .icon = .flame, .color = kit.red },
        .{ .label = "Headshot rate", .value = z(12, "{d}%", .{rate}), .icon = .target, .color = kit.red },
        .{ .label = "Total XP", .value = z(13, "{s}", .{stats.grouped(&g[3], t.xp())}), .icon = .star, .color = kit.yellow },
        .{ .label = "Logins", .value = z(14, "{s}", .{stats.grouped(&g[0], t.logins)}), .icon = .join, .color = kit.cream },
        .{ .label = "Last login", .value = z(15, "{s}", .{stats.ago(&g[4], c.now, t.last_login)}), .icon = .calendar, .color = kit.cream },
    };
}

var xp_buf: [48]u8 = undefined;

fn xpText() []const u8 {
    const p = stats.progress(profile.card.totals.xp());
    var into: [24]u8 = undefined;
    var span: [24]u8 = undefined;

    return std.fmt.bufPrint(&xp_buf, "{s} / {s} XP", .{ stats.grouped(&into, p.into), stats.grouped(&span, p.span) }) catch "";
}

fn badge(v: View, cx: f32, cy: f32, height: f32, level: u32, a: f32) void {
    const size = @round(height / 0.94);
    const t = z(0, "{d}", .{level});
    const color = tier(level);
    const num = theme.fit(theme.heavy, t, @round(height * 0.34), height * 0.5);
    const label = @round(@max(height * 0.13, v.fs(14)));
    const at = theme.lines(cy, num, label, v.sp(8));

    theme.icon(.hexagon, cx, cy, size, theme.fade(color, a));
    theme.icon(.hexagon, cx, cy, @round(size * 0.82), theme.fade(kit.navy, a));
    theme.center(theme.heavy, t, cx, at.title, num, theme.fade(color, a));
    theme.center(theme.body, "LEVEL", cx, at.sub, label, theme.fade(kit.cream, a));
}

fn banner(v: View, r: rl.Rectangle, a: f32) void {
    const inset = kit.pad(v);
    const c = &profile.card;
    const prog = stats.progress(c.totals.xp());
    const hex = @round(@min(r.height - inset * 2, r.width * 0.24));
    const hex_w = @round(@round(hex / 0.94) * 0.86);
    const tx = r.x + inset + hex_w + v.sp(24);
    const right = r.x + r.width - inset - v.sp(8);
    const room = right - tx;
    const name = z(3, "{s}", .{wire.nameSlice(&c.name)});
    const name_size = theme.fit(theme.heavy, name, @round(@min(v.fs(52), r.height * 0.26)), room);
    const name_cap = theme.capHeight(theme.heavy, name_size);
    const chip_h = @min(v.sp(32), @round(r.height * 0.22));
    const bar_h = v.sp(12);
    const spread = @min(v.sp(20), @floor((r.height - name_cap - chip_h - bar_h) / 4));
    const top = @round(r.y + (r.height - name_cap - chip_h - bar_h - spread * 2) / 2);
    const chip_y = top + name_cap + spread;
    const mid = chip_y + chip_h / 2;
    const meta = @min(v.fs(22), chip_h);
    var date_buf: [24]u8 = undefined;
    const joined = z(2, "Joined {s}", .{stats.date(&date_buf, c.totals.joined)});
    var jx = tx;

    kit.panel(r, a);
    badge(v, r.x + inset + hex_w / 2, r.y + r.height / 2, hex, prog.level, a);
    theme.write(theme.heavy, name, tx, top + name_cap / 2, name_size, theme.fade(kit.cream, a));

    if (c.rank > 0) {
        const rank = z(1, "RANK #{d}", .{c.rank});
        const size = @min(v.fs(18), @round(chip_h * 0.66));
        const w = @round(theme.measure(theme.heavy, rank, size)) + v.sp(12) * 2;

        kit.fill(.{ .x = tx, .y = chip_y, .width = w, .height = chip_h }, kit.red, a);
        theme.center(theme.heavy, rank, tx + w / 2, mid, size, theme.fade(kit.cream, a));
        jx += w + v.sp(16);
    }

    const xp_text = z(4, "{s}", .{xpText()});
    const joined_size = theme.fit(theme.body, joined, meta, (right - jx) * 0.55);
    const used = jx + theme.measure(theme.body, joined, joined_size) + v.sp(16);

    theme.write(theme.body, joined, jx, mid, joined_size, theme.fade(kit.muted, a));
    theme.writeRight(theme.body, xp_text, right, mid, theme.fit(theme.body, xp_text, meta, right - used), theme.fade(kit.cream, a));

    const bar: rl.Rectangle = .{ .x = tx, .y = chip_y + chip_h + spread, .width = room, .height = bar_h };

    kit.fill(bar, kit.line, a);
    kit.fill(.{ .x = bar.x, .y = bar.y, .width = @round(room * prog.fraction()), .height = bar_h }, kit.yellow, a);
}

fn card(v: View, r: rl.Rectangle) void {
    const gap = kit.gap(v);
    const headline_h = @round(r.height * 0.2);
    const row_h = @floor((r.height * 0.5 - gap * 3) / 4);
    const banner_h = r.height - headline_h - row_h * 4 - gap * 5;
    const e = theme.reveal(1);

    banner(v, e.move(.{ .x = r.x, .y = r.y, .width = r.width, .height = banner_h }), e.a);

    const headline_y = r.y + banner_h + gap;
    const third = @floor((r.width - gap * 2) / 3);

    for (headlines(), 0..) |item, i| {
        const fi: f32 = @floatFromInt(i);
        const se = theme.reveal(2 + fi * 0.4);
        const w = if (i == 2) r.width - (third + gap) * 2 else third;

        kit.stat(se.move(.{ .x = r.x + (third + gap) * fi, .y = headline_y, .width = w, .height = headline_h }), item, se.a);
    }

    const rows_y = headline_y + headline_h + gap;
    const half = @floor((r.width - gap) / 2);

    for (details(), 0..) |item, i| {
        const col: f32 = @floatFromInt(i % 2);
        const row: f32 = @floatFromInt(i / 2);
        const re = theme.reveal(3 + row * 0.35 + col * 0.1);
        const w = if (i % 2 == 1) r.width - half - gap else half;

        kit.statRow(re.move(.{ .x = r.x + (half + gap) * col, .y = rows_y + (row_h + gap) * row, .width = w, .height = row_h }), item, re.a);
    }
}
