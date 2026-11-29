const std = @import("std");
const rl = @import("raylib");
const shared = @import("shared");
const theme = @import("theme.zig");
const leaderboard = @import("leaderboard.zig");
const profileview = @import("profileview.zig");

const stats = shared.profile;
const wire = shared.net;
const View = theme.View;
const tones = theme.tones;
const glass = profileview.glass;
const muted = profileview.muted;

pub const Action = enum { none, back };

const sorts = std.enums.values(stats.Sort);

var scroll: f32 = 0;
var drag_y: ?f32 = null;
var dragged: f32 = 0;
var menu_open = false;
var text: [8][48]u8 = undefined;

fn z(slot: usize, comptime fmt: []const u8, args: anytype) [:0]const u8 {
    return std.fmt.bufPrintSentinel(&text[slot], fmt, args, 0) catch "";
}

pub fn open() void {
    scroll = 0;
    menu_open = false;
    leaderboard.fetch(leaderboard.sort, false);
}

fn pick(s: stats.Sort) void {
    menu_open = false;

    if (s == leaderboard.sort and leaderboard.state != .failed) return;

    scroll = 0;
    leaderboard.fetch(s, false);
}

fn medal(place: u32) ?rl.Color {
    return switch (place) {
        1 => theme.sun,
        2 => theme.silver,
        3 => theme.bronze,
        else => null,
    };
}

fn row(r: rl.Rectangle, place: u32, e: stats.Entry, mine: bool, a: f32) void {
    const u = theme.view().u;
    const h = r.height;
    const mid = r.y + h / 2;
    const ink = if (mine) theme.fade(theme.navy, a) else theme.fade(theme.cream, a);
    const rank_w = h * 1.25;
    const rank = if (place == 0) z(0, "-", .{}) else if (place < 1000) z(0, "{d}", .{place}) else z(0, "{d}k", .{place / 1000});
    var vbuf: [24]u8 = undefined;
    const value = z(1, "{s}", .{leaderboard.board.sort.format(&vbuf, e.value)});
    const name = z(2, "{s}", .{wire.nameSlice(&e.name)});
    const name_size = @min(36 * u, h * 0.5);
    const value_size = @min(42 * u, h * 0.56);
    const value_w = theme.measure(theme.heavy, value, value_size);
    const level = stats.progress(e.xp).level;
    const nx = r.x + rank_w + 10 * u;
    const name_room = r.x + r.width - h * 0.5 - value_w - 24 * u - h * 0.9 - nx;
    const shown_size = theme.fit(theme.heavy, name, name_size, name_room);

    theme.round(r, h / 2, if (mine) theme.fade(theme.sun, a) else theme.fade(theme.navy, 0.9 * a));

    if (medal(place)) |m| {
        theme.dot(r.x + rank_w / 2 + 4 * u, mid, h * 0.34, theme.fade(if (mine) theme.navy else m, a));
        theme.center(theme.heavy, rank, r.x + rank_w / 2 + 4 * u, mid, h * 0.36, if (mine) theme.fade(m, a) else theme.fade(theme.navy, a));
    } else {
        theme.center(theme.heavy, rank, r.x + rank_w / 2 + 4 * u, mid, theme.fit(theme.heavy, rank, h * 0.4, rank_w - 8 * u), if (mine) ink else muted(a));
    }

    theme.write(theme.heavy, name, nx, mid, shown_size, ink);
    profileview.levelChip(nx + theme.measure(theme.heavy, name, shown_size) + h * 0.45, mid, h * 0.62, level, mine, a);
    theme.write(theme.heavy, value, r.x + r.width - h * 0.5 - value_w, mid, value_size, ink);
}

fn header(v: View) Action {
    const u = v.u;
    const e = theme.reveal(0);
    const s = v.tap(72);
    const h = theme.headerHeight(v);
    const y = v.top + (h - s) / 2;
    const back_r: rl.Rectangle = .{ .x = v.left, .y = y, .width = s, .height = s };
    const b = theme.button(theme.tag("back", 0), back_r, 20 * u, tones.cream_tone, theme.pointer.over(back_r), e);
    var out: Action = .none;

    theme.icon(.back, b.face.x + b.face.width * 0.47, b.face.y + b.face.height / 2, s * 0.52, theme.fade(theme.navy, e.a));

    if (b.click) out = .back;

    const tile: rl.Rectangle = e.move(.{ .x = back_r.x + s + 22 * u, .y = y, .width = s, .height = s });

    theme.round(tile, 20 * u, theme.fade(theme.sun, e.a));
    theme.icon(.trophy, tile.x + s / 2, tile.y + s / 2, s * 0.62, theme.fade(theme.navy, e.a));

    const tx = tile.x + s + 22 * u;
    const mid = v.top + h / 2 + e.dy;
    const sub = if (leaderboard.state == .ready) z(3, "Top {d} of {d} players by {s}", .{ leaderboard.board.len, leaderboard.board.total, leaderboard.board.sort.label() }) else z(3, "Best players on the server", .{});
    const compact = v.cramped();

    theme.write(theme.heavy, "LEADERBOARD", tx, if (compact) mid else mid - 14 * u, if (compact) 54 * u else 60 * u, theme.fade(theme.cream, e.a));

    if (!compact) theme.write(theme.body, sub, tx + 2 * u, mid + 32 * u, 26 * u, muted(e.a));

    const refresh_r: rl.Rectangle = .{ .x = v.right - s, .y = y, .width = s, .height = s };
    const rb = theme.button(theme.tag("lb-refresh", 0), refresh_r, 20 * u, tones.navy_tone, theme.pointer.over(refresh_r), e);

    if (leaderboard.state == .waiting) {
        theme.spinner(rb.face.x + s / 2, rb.face.y + s / 2, s * 0.3, theme.fade(theme.cream, 0.15 * e.a), theme.fade(theme.sun, e.a));
    } else {
        theme.icon(.refresh, rb.face.x + s / 2, rb.face.y + s / 2, s * 0.52, theme.fade(theme.cream, e.a));
    }

    if (rb.click) leaderboard.fetch(leaderboard.sort, true);

    const sort_w = @min(330 * u, v.width() * 0.3);
    const sort_r: rl.Rectangle = .{ .x = refresh_r.x - 16 * u - sort_w, .y = y, .width = sort_w, .height = s };
    const sb = theme.button(theme.tag("lb-sort", 0), sort_r, 20 * u, tones.navy_tone, menu_open or theme.pointer.over(sort_r), e);
    const label = leaderboard.sort.label();
    const sf = sb.face;
    const smid = sf.y + sf.height / 2;

    theme.write(theme.body, "Sort", sf.x + 22 * u, smid, 24 * u, muted(e.a));
    theme.write(theme.heavy, label, sf.x + 22 * u + theme.measure(theme.body, "Sort", 24 * u) + 14 * u, smid, theme.fit(theme.heavy, label, 34 * u, sf.width - 130 * u), theme.fade(theme.sun, e.a));
    caret(sf.x + sf.width - 32 * u, smid, 11 * u, theme.fade(theme.cream, e.a));

    if (sb.click) menu_open = !menu_open;

    return out;
}

fn caret(cx: f32, cy: f32, r: f32, color: rl.Color) void {
    rl.DrawTriangle(.{ .x = cx - r, .y = cy - r * 0.5 }, .{ .x = cx, .y = cy + r * 0.6 }, .{ .x = cx + r, .y = cy - r * 0.5 }, color);
}

fn dropdown(v: View) void {
    const u = v.u;
    const s = v.tap(72);
    const sort_w = @min(330 * u, v.width() * 0.3);
    const x = v.right - s - 16 * u - sort_w;
    const top = v.top + (theme.headerHeight(v) + s) / 2 + 10 * u;
    const ih = v.tap(60);
    const pad = 10 * u;
    const panel: rl.Rectangle = .{ .x = x, .y = top, .width = sort_w, .height = pad * 2 + ih * @as(f32, @floatFromInt(sorts.len)) };
    var inside = theme.pointer.over(panel);

    theme.round(panel, 24 * u, theme.fade(theme.night, 0.97));

    for (sorts, 0..) |srt, i| {
        const r: rl.Rectangle = .{ .x = x + pad, .y = top + pad + ih * @as(f32, @floatFromInt(i)), .width = sort_w - pad * 2, .height = ih - 4 * u };
        const on = srt == leaderboard.sort;
        const label = srt.label();

        if (on) theme.round(r, r.height / 2, theme.sun);

        theme.write(theme.heavy, label, r.x + 20 * u, r.y + r.height / 2, 32 * u, if (on) theme.navy else theme.cream);

        if (theme.press(theme.tag("lb-pick", i), r)) {
            pick(srt);
            inside = true;
        }
    }

    if (theme.pointer.released and !inside and !theme.pointer.over(.{ .x = x, .y = v.top, .width = sort_w, .height = top - v.top })) menu_open = false;
}

pub fn draw(v: View, dx: i32, dy: i32) Action {
    const u = v.u;

    theme.scrim(0.38);

    const out = header(v);

    if (dx != 0) {
        const at: i32 = @intCast(@backingInt(leaderboard.sort));

        pick(sorts[@intCast(@mod(at + dx, @as(i32, sorts.len)))]);
    }

    const list_w = @min(1180 * u, v.width());
    const x = v.cx() - list_w / 2;
    const top = v.top + theme.headerHeight(v) + 18 * u;
    const bottom = v.bottom - (if (v.keyed()) 52 * u else 0);
    const rh = @max(v.tap(64), 64 * u);
    const gap = 10 * u;
    const step = rh + gap;
    const board = &leaderboard.board;
    const ready = leaderboard.state == .ready or (leaderboard.state == .waiting and board.sort == leaderboard.sort and board.len > 0);

    if (!ready) {
        state(v, x, top, list_w, bottom - top);
    } else {
        const you_y = bottom - rh;
        const area: rl.Rectangle = .{ .x = x, .y = top, .width = list_w, .height = you_y - gap * 1.6 - top };
        const content = @as(f32, @floatFromInt(board.len)) * step - gap;
        const max_scroll = @max(0, content - area.height);
        const e = theme.reveal(1);

        scrolling(area, dy, step);
        scroll = std.math.clamp(scroll, 0, max_scroll);

        if (board.len == 0) {
            theme.center(theme.heavy, "NO RANKED PLAYERS YET", v.cx(), top + 80 * u, 44 * u, theme.fade(theme.cream, e.a));
            theme.center(theme.body, "Play an online match to get on the board", v.cx(), top + 130 * u, 26 * u, muted(e.a));
        } else {
            rl.BeginScissorMode(@intFromFloat(area.x - 4 * u), @intFromFloat(area.y), @intFromFloat(area.width + 8 * u), @intFromFloat(area.height));

            const first: usize = @intFromFloat(@max(0, @floor(scroll / step)));
            const last = @min(board.len, first + @as(usize, @intFromFloat(@ceil(area.height / step))) + 1);
            const me = leaderboard.me();

            for (first..last) |i| {
                const y = area.y + @as(f32, @floatFromInt(i)) * step - scroll;
                const re = theme.reveal(1 + @as(f32, @floatFromInt(@min(i, 12))) * 0.12);
                const entry = board.rows[i];
                const mine = me[0] != 0 and std.ascii.eqlIgnoreCase(wire.nameSlice(&entry.name), wire.nameSlice(&me));

                row(.{ .x = x, .y = y + re.dy, .width = list_w, .height = rh }, @intCast(i + 1), entry, mine, re.a);
            }

            rl.EndScissorMode();

            if (max_scroll > 0) {
                const track_h = area.height;
                const knob_h = @max(40 * u, track_h * area.height / content);
                const knob_y = area.y + (track_h - knob_h) * (scroll / max_scroll);

                theme.round(.{ .x = x + list_w + 6 * u, .y = knob_y, .width = 6 * u, .height = knob_h }, 3 * u, theme.fade(theme.cream, 0.35));
            }
        }

        you(v, .{ .x = x, .y = you_y, .width = list_w, .height = rh });
    }

    if (menu_open) dropdown(v);

    if (!menu_open and v.keyed()) profileview.footer(v, &.{ .{ .key = "ARROWS", .label = "Sort and scroll" }, .{ .key = "ESC", .label = "Back" } }, &.{ .{ .key = "D-PAD", .label = "Sort and scroll" }, .{ .key = "B", .label = "Back" } });

    if (out == .none and menu_open and rl.IsKeyPressed(rl.KEY_ESCAPE)) menu_open = false;

    return out;
}

fn scrolling(area: rl.Rectangle, dy: i32, step: f32) void {
    scroll -= rl.GetMouseWheelMove() * step * 1.5;
    scroll += @as(f32, @floatFromInt(dy)) * step;

    const p = theme.pointer;

    if (menu_open) {
        drag_y = null;

        return;
    }

    if (p.pressed and p.over(area)) {
        drag_y = p.at.y;
        dragged = 0;
    }

    if (drag_y) |last| {
        if (!p.down) {
            drag_y = null;

            return;
        }

        scroll -= p.at.y - last;
        dragged += @abs(p.at.y - last);
        drag_y = p.at.y;
    }
}

fn you(v: View, r: rl.Rectangle) void {
    const u = v.u;
    const board = &leaderboard.board;
    const e = theme.reveal(2);
    const moved = e.move(r);

    if (leaderboard.me()[0] == 0) {
        theme.round(moved, r.height / 2, theme.fade(theme.slate, e.a));
        theme.center(theme.heavy, "LOG IN TO GET RANKED", moved.x + moved.width / 2, moved.y + moved.height / 2, 32 * u, theme.fade(theme.cream, e.a));

        return;
    }

    if (board.you_rank == 0) {
        theme.round(moved, r.height / 2, theme.fade(theme.slate, e.a));
        theme.center(theme.heavy, z(4, "{s}: NOT RANKED FOR {s} YET", .{ wire.nameSlice(&board.you.name), board.sort.label() }), moved.x + moved.width / 2, moved.y + moved.height / 2, 30 * u, theme.fade(theme.cream, e.a));

        return;
    }

    row(moved, board.you_rank, board.you, true, e.a);
}

fn state(v: View, x: f32, top: f32, w: f32, h: f32) void {
    const u = v.u;
    const e = theme.reveal(1);
    const cy = top + h * 0.4;

    if (leaderboard.state == .failed) {
        theme.dot(v.cx(), cy - 60 * u, 50 * u, theme.fade(theme.brick, e.a));
        theme.icon(.signal, v.cx(), cy - 60 * u, 62 * u, theme.fade(theme.cream, e.a));
        theme.center(theme.heavy, "SERVER NOT REACHABLE", v.cx(), cy + 30 * u, 48 * u, theme.fade(theme.cream, e.a));
        theme.center(theme.body, "Tap refresh to try again", v.cx(), cy + 80 * u, 26 * u, muted(e.a));
    } else {
        theme.spinner(v.cx(), cy, 52 * u, theme.fade(theme.cream, 0.12 * e.a), theme.fade(theme.sun, e.a));
    }

    _ = x;
    _ = w;
}
