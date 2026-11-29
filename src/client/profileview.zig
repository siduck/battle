const std = @import("std");
const rl = @import("raylib");
const shared = @import("shared");
const theme = @import("theme.zig");
const profile = @import("profile.zig");
const net = @import("net.zig");

const stats = shared.profile;
const wire = shared.net;
const View = theme.View;
const tones = theme.tones;

pub const Action = enum { none, back, login, retry };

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
    if (!v.keyed()) return;

    const items = if (theme.pad_live) pad else keys;
    const size = 19 * v.u;

    theme.hints(items, v.cx() - theme.hintsWidth(items, size) / 2, v.bottom - 16 * v.u, size, theme.reveal(4).a);
}

pub fn plain(key: u32, r: rl.Rectangle, tone: theme.Tone, focused: bool, e: theme.Reveal, title: [:0]const u8, size: f32) bool {
    const b = theme.button(key, r, 20 * theme.view().u, tone, focused, e);
    const f = b.face;

    theme.center(theme.heavy, title, f.x + f.width / 2, f.y + f.height / 2, theme.fit(theme.heavy, title, size, f.width - 20 * theme.view().u), theme.fade(tone.ink, e.a));

    return b.click;
}

pub fn draw(v: View) Action {
    const showing = profile.state == .ready or (profile.state == .waiting and profile.card.totals.joined != 0 and std.ascii.eqlIgnoreCase(wire.nameSlice(&profile.card.name), net.nameText()));

    theme.scrim(0.38);

    const back = theme.header("PROFILE", if (showing) "Stats from every online match" else "");

    var out: Action = if (back) .back else .none;

    if (showing) {
        card(v);
        footer(v, &.{.{ .key = "ESC", .label = "Back" }}, &.{.{ .key = "B", .label = "Back" }});
    } else if (message(v)) |a| {
        out = a;
    }

    return out;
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

fn badge(cx: f32, cy: f32, size: f32, level: u32, a: f32) void {
    const t = z(0, "{d}", .{level});
    const color = tier(level);

    theme.icon(.hexagon, cx, cy, size, theme.fade(color, a));
    theme.icon(.hexagon, cx, cy, size * 0.78, theme.fade(theme.night, a));
    theme.center(theme.body, "LEVEL", cx, cy - size * 0.17, @max(size * 0.11, 15 * theme.view().u), muted(a));
    theme.center(theme.heavy, t, cx, cy + size * 0.07, theme.fit(theme.heavy, t, size * 0.34, size * 0.56), theme.fade(color, a));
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

fn xpBar(x: f32, y: f32, w: f32, h: f32, a: f32) void {
    const p = stats.progress(profile.card.totals.xp());
    const disc = h * 1.7;
    const bx = x + disc * 0.5;
    const bw = w - disc;
    const mid = y + h / 2;
    const next = z(16, "{d}", .{p.level + 1});

    theme.round(.{ .x = bx, .y = y, .width = bw, .height = h }, h / 2, theme.fade(theme.cream, 0.13 * a));
    theme.round(.{ .x = bx, .y = y, .width = @max(h, bw * p.fraction()), .height = h }, h / 2, theme.fade(theme.sun, a));
    levelChip(x + disc / 2, mid, disc * 1.15, p.level, false, a);
    theme.icon(.hexagon, x + w - disc / 2, mid, disc * 1.15, theme.fade(theme.slate, a));
    theme.center(theme.heavy, next, x + w - disc / 2, mid, theme.fit(theme.heavy, next, disc * 0.58, disc * 0.76), theme.fade(theme.cream, a));
}

fn inkOn(color: rl.Color) rl.Color {
    return if (color.r == theme.sun.r and color.g == theme.sun.g) theme.navy else theme.cream;
}

fn headCard(r: rl.Rectangle, item: Stat, radius: f32, pad: f32, a: f32) void {
    const u = theme.view().u;
    const tile = r.height - pad * 1.2;
    const tile_r: rl.Rectangle = .{ .x = r.x + pad * 0.6, .y = r.y + pad * 0.6, .width = tile, .height = tile };
    const vx = tile_r.x + tile + 24 * u;
    const value_size = @min(84 * u, r.height * 0.46);

    glass(r, radius, a);
    theme.round(tile_r, 22 * u, theme.fade(item.color, a));
    theme.icon(item.icon, tile_r.x + tile / 2, tile_r.y + tile / 2, tile * 0.58, theme.fade(inkOn(item.color), a));
    theme.write(theme.heavy, item.value, vx, r.y + r.height * 0.42, theme.fit(theme.heavy, item.value, value_size, r.x + r.width - pad - vx), theme.fade(theme.cream, a));
    theme.write(theme.heavy, item.label, vx, r.y + r.height * 0.42 + value_size * 0.66, @max(22 * u, value_size * 0.3), theme.fade(item.color, a));
}

fn headSmall(r: rl.Rectangle, item: Stat, a: f32) void {
    const u = theme.view().u;
    const tile = @min(r.height * 0.38, r.width * 0.4);
    const tile_r: rl.Rectangle = .{ .x = r.x + (r.width - tile) / 2, .y = r.y, .width = tile, .height = tile };
    const cx = r.x + r.width / 2;
    const value_size = @min(60 * u, r.height * 0.3);
    const vy = r.y + tile + value_size * 0.7;

    theme.round(tile_r, 18 * u, theme.fade(item.color, a));
    theme.icon(item.icon, cx, tile_r.y + tile / 2, tile * 0.6, theme.fade(inkOn(item.color), a));
    theme.center(theme.heavy, item.value, cx, vy, theme.fit(theme.heavy, item.value, value_size, r.width), theme.fade(theme.cream, a));
    theme.center(theme.heavy, item.label, cx, vy + value_size * 0.72, theme.fit(theme.heavy, item.label, 22 * u, r.width), theme.fade(item.color, a));
}

fn card(v: View) void {
    const u = v.u;
    const top = v.top + theme.headerHeight(v) + 22 * u;
    const bottom = v.bottom - (if (v.keyed()) 52 * u else 0);
    const h = bottom - top;
    const gap = 16 * u;
    const radius = 28 * u;
    const pad = 24 * u;
    const compact = h < 620 * u;
    const banner_h = if (compact) h * 0.38 else h * 0.34;
    const cards_h = if (compact) 0 else h * 0.23;
    const rows_y = top + banner_h + gap + (if (compact) 0 else cards_h + gap);
    const split = if (compact) v.width() * 0.52 else v.width();
    const e = theme.reveal(1);
    const band = e.move(.{ .x = v.left, .y = top, .width = v.width(), .height = banner_h });
    const c = &profile.card;
    const level = stats.progress(c.totals.xp()).level;
    const size = banner_h - pad * 1.1;
    const tx = band.x + pad + size + 30 * u;
    const room = band.x + split - pad - tx;
    const name = z(3, "{s}", .{wire.nameSlice(&c.name)});
    const name_size = @min(76 * u, banner_h * 0.3);
    const ny = band.y + pad + name_size * 0.5;
    var date_buf: [24]u8 = undefined;
    const joined = z(2, "Joined {s}", .{stats.date(&date_buf, c.totals.joined)});
    const chip_y = ny + name_size * 0.88;
    const chip_size = 26 * u;
    var jx = tx;

    glass(band, radius, e.a);
    badge(band.x + pad * 0.6 + size / 2, band.y + banner_h / 2, size, level, e.a);
    theme.write(theme.heavy, name, tx, ny, theme.fit(theme.heavy, name, name_size, room), theme.fade(theme.cream, e.a));

    if (c.rank > 0) {
        const rank = z(1, "RANK #{d}", .{c.rank});
        const rw = theme.measure(theme.heavy, rank, chip_size) + 28 * u;
        const ch = chip_size * 1.6;

        theme.round(.{ .x = tx, .y = chip_y - ch / 2, .width = rw, .height = ch }, ch / 2, theme.fade(theme.teal, e.a));
        theme.center(theme.heavy, rank, tx + rw / 2, chip_y, chip_size, theme.fade(theme.cream, e.a));
        jx = tx + rw + 18 * u;
    }

    theme.write(theme.body, joined, jx, chip_y, 26 * u, muted(e.a));

    const xp_text = z(4, "{s}", .{xpText()});

    if (!compact) theme.write(theme.heavy, xp_text, band.x + band.width - pad - theme.measure(theme.heavy, xp_text, 26 * u), chip_y, 26 * u, theme.fade(theme.cream, 0.8 * e.a));
    xpBar(tx, band.y + banner_h - pad - 30 * u, room, 30 * u, e.a);

    const list = headlines();

    if (compact) {
        const cx0 = band.x + split;
        const cw = (band.x + band.width - pad * 0.5 - cx0) / 3;

        for (list, 0..) |item, i| {
            const fi: f32 = @floatFromInt(i);

            headSmall(.{ .x = cx0 + cw * fi, .y = band.y + pad * 0.7, .width = cw - 10 * u, .height = banner_h - pad * 1.4 }, item, e.a);
        }
    } else {
        const cw = (v.width() - gap * 2) / 3;

        for (list, 0..) |item, i| {
            const fi: f32 = @floatFromInt(i);
            const ce = theme.reveal(2 + fi * 0.4);

            headCard(ce.move(.{ .x = v.left + (cw + gap) * fi, .y = top + banner_h + gap, .width = cw, .height = cards_h }), item, radius, pad, ce.a);
        }
    }

    const rows = details();
    const col_w = (v.width() - gap) / 2;
    const rh = (bottom - rows_y - gap * 3) / 4;

    for (rows, 0..) |item, i| {
        const col: f32 = @floatFromInt(i % 2);
        const row: f32 = @floatFromInt(i / 2);
        const re = theme.reveal(3 + row * 0.35 + col * 0.1);
        const r = re.move(.{ .x = v.left + (col_w + gap) * col, .y = rows_y + (rh + gap) * row, .width = col_w, .height = rh });
        const mid = r.y + r.height / 2;
        const text_size = @min(30 * u, rh * 0.5);
        const ix = r.x + rh * 0.62;

        glass(r, rh / 2, re.a);
        theme.icon(item.icon, ix, mid, rh * 0.5, theme.fade(item.color, re.a));
        theme.write(theme.body, item.label, ix + rh * 0.56, mid, text_size, theme.fade(theme.cream, 0.78 * re.a));
        theme.write(theme.heavy, item.value, r.x + r.width - rh * 0.5 - theme.measure(theme.heavy, item.value, text_size), mid, text_size, theme.fade(theme.cream, re.a));
    }
}
