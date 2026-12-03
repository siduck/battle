const std = @import("std");
const rl = @import("raylib");
const theme = @import("theme.zig");
const kit = @import("kit.zig");
const frame = @import("frame.zig");
const slant = @import("slant.zig");
const mapselect = @import("mapselect.zig");

pub const Row = struct {
    name: [:0]const u8,
    kills: u32,
    deaths: u32,
    you: bool,
};

pub const Result = struct {
    winner: [:0]const u8,
    score: [:0]const u8,
    next: [:0]const u8,
    room: [:0]const u8,
    key: ?[:0]const u8,
};

const Table = struct {
    columns: usize,
    per: usize,
    row: f32,

    fn fit(count: usize, room: f32, s: f32) Table {
        const single = @min(42 * s, room / @as(f32, @floatFromInt(@max(1, count))));

        if (count <= 8 or single >= 34 * s) return .{ .columns = 1, .per = count, .row = single };

        const per = (count + 1) / 2;

        return .{ .columns = 2, .per = per, .row = @min(46 * s, room / @as(f32, @floatFromInt(per))) };
    }

    fn width(t: Table, s: f32) f32 {
        return (if (t.columns == 1) @as(f32, 760) else 1280) * s;
    }

    fn height(t: Table) f32 {
        return t.row * @as(f32, @floatFromInt(t.per));
    }
};

fn rows(t: Table, list: []const Row, r: rl.Rectangle, top: f32, s: f32) void {
    const between = 28 * s;
    const left = r.x + 36 * s;
    const across: f32 = @floatFromInt(t.columns);
    const w = (r.width - 72 * s - between * (across - 1)) / across;
    const cap = @min(17 * s, t.row * 0.46);

    for (0..t.columns) |col| {
        const x = left + (w + between) * @as(f32, @floatFromInt(col));

        frame.text(theme.bold, "PLAYER", x + 24 * s, top - 2 * frame.unit() - 6.5 * s, 13 * s, w / 2, kit.muted);
        frame.centred(theme.bold, "KILLS", x + w - 150 * s, top - 2 * frame.unit() - 6.5 * s, 13 * s, 80 * s, kit.muted);
        frame.centred(theme.bold, "DEATHS", x + w - 58 * s, top - 2 * frame.unit() - 6.5 * s, 13 * s, 80 * s, kit.muted);
    }

    for (list, 0..) |entry, i| {
        const col = i / t.per;
        const at = i % t.per;
        const row: rl.Rectangle = .{ .x = left + (w + between) * @as(f32, @floatFromInt(col)), .y = top + t.row * @as(f32, @floatFromInt(at)), .width = w, .height = t.row };
        const cy = row.y + row.height / 2;
        var buf: [8]u8 = undefined;
        var kills: [12]u8 = undefined;
        var deaths: [12]u8 = undefined;

        if (at % 2 == 0) frame.stripe(row, s, 1);

        if (entry.you) frame.selected(.{ .x = row.x, .y = row.y + s, .width = row.width, .height = row.height - 2 * s }, @min(s, row.height / 70), 1);

        frame.text(theme.bold, print(&buf, "{d}", .{i + 1}), row.x + 24 * s, cy, cap, 36 * s, kit.muted);
        frame.text(theme.bold, entry.name, row.x + 66 * s, cy, cap, w - 280 * s, kit.cream);
        frame.centred(theme.bold, print(&kills, "{d}", .{entry.kills}), row.x + w - 150 * s, cy, cap, 80 * s, kit.cream);
        frame.centred(theme.bold, print(&deaths, "{d}", .{entry.deaths}), row.x + w - 58 * s, cy, cap, 80 * s, kit.muted);
    }
}

fn print(buf: []u8, comptime fmt: []const u8, args: anytype) [:0]const u8 {
    return std.fmt.bufPrintSentinel(buf, fmt, args, 0) catch "";
}

pub fn board(list: []const Row, under: f32) rl.Rectangle {
    const v = theme.screenView();
    const s = frame.scale();
    const top = @max(under + 8 * s, 14 * s);
    const bottom = v.h - theme.bottomInset() - 10 * s;
    const head = 128 * s;
    const foot = 62 * s;
    const t = Table.fit(list.len, bottom - top - head - foot, s);
    const high = head + t.height() + foot;
    var r = frame.middle(t.width(s), high);

    r.y = @round(@max(top, r.y));

    frame.dialog(r, s, 0.97);
    _ = frame.title(r.x + 47 * s, r.y + 52 * s, s, "SCOREBOARD", 1);
    frame.rule(r.x + 39 * s, r.x + r.width - 34 * s, r.y + 86 * s, s, 1);
    rows(t, list, r, r.y + head, s);

    return r;
}

pub fn roundOver(list: []const Row, o: Result) void {
    const inset = theme.safeInsets();
    const v = theme.screenView();
    const s = frame.scale();
    const u = frame.unit();
    const title = 34 * s;
    const banner_h = 60 * s;
    const chip = 36 * s;
    const head = frame.padY() + title + frame.headGap() + banner_h + 3 * u + 13 * s + 2 * u;
    const foot = if (o.key != null) frame.footGap() + chip + frame.footPad(s, true) else frame.footPad(s, true);
    const t = Table.fit(list.len, v.h - inset[1] - inset[3] - 20 * s - head - foot, s);
    const r = frame.middle(t.width(s), head + t.height() + foot);
    const left = r.x + 5 * u;
    const right = r.x + r.width - 5 * u;
    const title_cy = r.y + frame.padY() + title / 2;

    frame.dim(0.9);
    frame.dialog(r, s, 1);

    const title_end = frame.title(left + u, title_cy, s, "ROUND OVER", 1);
    const next_w = @min(frame.width(theme.bold, o.next, 19 * s), right - title_end);

    if (o.room.len > 0) {
        const room_w = @min(frame.width(theme.body, o.room, 14 * s), right - title_end);
        const top = title_cy - (33 * s + u) / 2 + @max(0, 27 * s + u - (title_cy - (33 * s + u) / 2 - r.y));

        frame.text(theme.bold, o.next, right - next_w, top + 9.5 * s, 19 * s, next_w + s, kit.cream);
        frame.text(theme.body, o.room, right - room_w, top + 19 * s + u + 7 * s, 14 * s, room_w + s, kit.muted);
    } else {
        frame.text(theme.bold, o.next, right - next_w, title_cy, 19 * s, next_w + s, kit.cream);
    }

    const banner: rl.Rectangle = .{ .x = left, .y = r.y + frame.padY() + title + frame.headGap(), .width = right - left, .height = banner_h };
    const path = frame.chamfer(frame.leaning(banner, 16 * s), @splat(8 * s));
    const cy = banner.y + banner.height / 2;

    slant.fill(path, .solid(theme.mix(kit.navy, kit.red, 0.14)));
    frame.outline(path, 2.5 * s, kit.red);
    theme.iconWeighted(.trophy, banner.x + 48 * s, cy, @round(34 * s), 3.2 * s, kit.yellow);
    frame.slanted(theme.bold, o.winner, banner.x + 82 * s, cy, 22 * s, banner.width * 0.55, kit.cream);

    const score_w = frame.width(theme.bold, o.score, 18 * s);

    frame.text(theme.bold, o.score, banner.x + banner.width - 36 * s - score_w, cy, 18 * s, score_w + s, kit.cream);
    rows(t, list, r, r.y + head, s);

    if (o.key) |key| frame.hints(r.x + r.width / 2, r.y + r.height - frame.footPad(s, true) - chip / 2, r.width - 260 * s, s, &.{.{ .key = key, .label = "Menu" }}, 1);
}

pub fn lost(note: [:0]const u8, resuming: bool) void {
    const s = frame.scale();
    const u = frame.unit();
    const ring = 40 * s;
    const head = 38 * s;
    const line = 17 * s;
    const air = frame.padY() + u;
    const title: [:0]const u8 = if (resuming) "RECONNECTING" else "CONNECTION LOST";
    const r = frame.middle(700 * s, air + 2 * ring + frame.headGap() + head + theme.gapAfter(title, head / theme.capRatio(theme.body)) + line + air);
    const cx = r.x + r.width / 2;
    const room = r.width - 10 * u;
    const wide = @min(frame.slantedWidth(theme.body, title, head), room);

    frame.dim(1);
    frame.dialog(r, s, 1);
    mapselect.spinner(cx, r.y + air + ring, ring, 1);
    frame.slanted(theme.body, title, cx - wide / 2, r.y + air + 2 * ring + frame.headGap() + head / 2, head, room, kit.cream);
    frame.centred(theme.body, note, cx, r.y + air + 2 * ring + frame.headGap() + head + theme.gapAfter(title, head / theme.capRatio(theme.body)) + line / 2, line, room, theme.mix(kit.cream, kit.muted, 0.5));
}
