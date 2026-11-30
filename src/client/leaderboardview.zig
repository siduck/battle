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
    const v = theme.view();
    const h = r.height;
    const mid = r.y + h / 2;
    const ink = theme.fade(theme.cream, a);
    const pad = v.sp(16);
    const disc = @round(h * 0.6);
    const rank_cx = r.x + pad + disc / 2;
    const rank = if (place == 0) z(0, "-", .{}) else if (place < 1000) z(0, "{d}", .{place}) else z(0, "{d}k", .{place / 1000});
    var vbuf: [24]u8 = undefined;
    const value = z(1, "{s}", .{leaderboard.board.sort.format(&vbuf, e.value)});
    const name = z(2, "{s}", .{wire.nameSlice(&e.name)});
    const size = @min(v.fs(28), @round(h * 0.44));
    const value_w = theme.measure(theme.heavy, value, size);
    const level = stats.progress(e.xp).level;
    const nx = r.x + pad + disc + v.sp(16);
    const chip = @round(@min(h * 0.56, size * 1.6));
    const name_room = r.x + r.width - pad - value_w - v.sp(24) - chip - v.sp(12) - nx;
    const shown_size = theme.fit(theme.heavy, name, size, name_room);

    theme.round(r, v.sp(12), if (mine) theme.fade(theme.teal, a) else theme.fade(theme.navy, 0.9 * a));

    if (medal(place)) |m| {
        theme.dot(rank_cx, mid, disc / 2, theme.fade(m, a));
        theme.center(theme.heavy, rank, rank_cx, mid, @round(disc * 0.5), theme.fade(theme.navy, a));
    } else {
        theme.center(theme.heavy, rank, rank_cx, mid, theme.fit(theme.heavy, rank, @round(disc * 0.56), disc), if (mine) ink else muted(a));
    }

    theme.write(theme.heavy, name, nx, mid, shown_size, ink);
    profileview.levelChip(@round(nx + theme.measure(theme.heavy, name, shown_size) + v.sp(12) + chip * 0.43), mid, chip, level, mine, a);
    theme.writeRight(theme.heavy, value, r.x + r.width - pad, mid, size, ink);
}

fn sortRect(v: View) rl.Rectangle {
    const s = theme.headerHeight(v);
    const w = @min(v.sp(320), @round(v.width() * 0.3));

    return .{ .x = v.right - s - v.sp(16) - w, .y = v.top, .width = w, .height = s };
}

fn header(v: View) Action {
    const e = theme.reveal(0);
    const s = theme.headerHeight(v);
    const b = theme.backButton(v, e);
    var out: Action = .none;

    if (b.click) out = .back;

    const tile: rl.Rectangle = e.move(.{ .x = v.left + s + v.sp(16), .y = v.top, .width = s, .height = s });

    theme.round(tile, v.sp(16), theme.fade(theme.raised, e.a));
    theme.icon(.trophy, tile.x + s / 2, tile.y + s / 2, @round(s * 0.56), theme.fade(theme.sun, e.a));

    const sub = if (leaderboard.state == .ready) z(3, "Top {d} of {d} players by {s}", .{ leaderboard.board.len, leaderboard.board.total, leaderboard.board.sort.label() }) else z(3, "Best players on the server", .{});

    theme.headerTitle(v, tile.x + s + v.sp(24), "LEADERBOARD", if (v.cramped()) "" else sub, e);

    const refresh_r: rl.Rectangle = .{ .x = v.right - s, .y = v.top, .width = s, .height = s };
    const rb = theme.button(theme.tag("lb-refresh", 0), refresh_r, v.sp(16), tones.navy_tone, theme.pointer.over(refresh_r), e);

    if (leaderboard.state == .waiting) {
        theme.spinner(rb.face.x + s / 2, rb.face.y + s / 2, @round(s * 0.3), theme.fade(theme.cream, 0.15 * e.a), theme.fade(theme.teal, e.a));
    } else {
        theme.icon(.refresh, rb.face.x + s / 2, rb.face.y + s / 2, @round(s * 0.5), theme.fade(theme.cream, e.a));
    }

    if (rb.click) leaderboard.fetch(leaderboard.sort, true);

    const sort_r = sortRect(v);
    const sb = theme.button(theme.tag("lb-sort", 0), sort_r, v.sp(16), tones.navy_tone, menu_open or theme.pointer.over(sort_r), e);
    const label = leaderboard.sort.label();
    const sf = sb.face;
    const smid = sf.y + sf.height / 2;
    const small = v.fs(20);
    const lx = sf.x + v.sp(16) + @round(theme.measure(theme.body, "Sort", small)) + v.sp(12);
    const caret_r = v.sp(8);

    theme.write(theme.body, "Sort", sf.x + v.sp(16), smid, small, muted(e.a));
    theme.write(theme.heavy, label, lx, smid, theme.fit(theme.heavy, label, v.fs(28), sf.x + sf.width - v.sp(16) - caret_r * 2 - v.sp(12) - lx), theme.fade(theme.cream, e.a));
    caret(sf.x + sf.width - v.sp(16) - caret_r, smid, caret_r, theme.fade(theme.cream, e.a));

    if (sb.click) menu_open = !menu_open;

    return out;
}

fn caret(cx: f32, cy: f32, r: f32, color: rl.Color) void {
    rl.DrawTriangle(.{ .x = cx - r, .y = cy - r * 0.5 }, .{ .x = cx, .y = cy + r * 0.5 }, .{ .x = cx + r, .y = cy - r * 0.5 }, color);
}

fn dropdown(v: View) void {
    const sort_r = sortRect(v);
    const top = sort_r.y + sort_r.height + v.sp(8);
    const ih = v.tap(48);
    const pad = v.sp(8);
    const panel: rl.Rectangle = .{ .x = sort_r.x, .y = top, .width = sort_r.width, .height = pad * 2 + (ih + pad) * @as(f32, @floatFromInt(sorts.len)) - pad };
    var inside = theme.pointer.over(panel);

    theme.round(panel, v.sp(16), theme.fade(theme.night, 0.97));

    for (sorts, 0..) |srt, i| {
        const r: rl.Rectangle = .{ .x = panel.x + pad, .y = top + pad + (ih + pad) * @as(f32, @floatFromInt(i)), .width = panel.width - pad * 2, .height = ih };
        const on = srt == leaderboard.sort;
        const label = srt.label();

        if (on) theme.round(r, v.sp(8), theme.teal);

        theme.write(theme.heavy, label, r.x + v.sp(16), r.y + r.height / 2, v.fs(26), theme.cream);

        if (theme.press(theme.tag("lb-pick", i), r)) {
            pick(srt);
            inside = true;
        }
    }

    if (theme.pointer.released and !inside and !theme.pointer.over(.{ .x = panel.x, .y = v.top, .width = panel.width, .height = top - v.top })) menu_open = false;
}

pub fn draw(v: View, dx: i32, dy: i32) Action {
    const u = v.u;

    theme.scrim(0.38);

    const out = header(v);

    if (dx != 0) {
        const at: i32 = @intCast(@backingInt(leaderboard.sort));

        pick(sorts[@intCast(@mod(at + dx, @as(i32, sorts.len)))]);
    }

    const list_w = v.width();
    const x = v.left;
    const top = theme.bodyTop(v);
    const bottom = theme.bodyBottom(v);
    const rh = v.tap(56);
    const gap = v.sp(8);
    const step = rh + gap;
    const board = &leaderboard.board;
    const ready = leaderboard.state == .ready or (leaderboard.state == .waiting and board.sort == leaderboard.sort and board.len > 0);

    if (!ready) {
        state(v, x, top, list_w, bottom - top);
    } else {
        const you_y = bottom - rh;
        const area: rl.Rectangle = .{ .x = x, .y = top, .width = list_w, .height = you_y - v.sp(16) - top };
        const content = @as(f32, @floatFromInt(board.len)) * step - gap;
        const max_scroll = @max(0, content - area.height);
        const e = theme.reveal(1);

        scrolling(area, dy, step);
        scroll = std.math.clamp(scroll, 0, max_scroll);

        if (board.len == 0) {
            theme.center(theme.heavy, "NO RANKED PLAYERS YET", v.cx(), top + 80 * u, 44 * u, theme.fade(theme.cream, e.a));
            theme.center(theme.body, "Play an online match to get on the board", v.cx(), top + 130 * u, 26 * u, muted(e.a));
        } else {
            rl.BeginScissorMode(@intFromFloat(area.x - v.sp(4)), @intFromFloat(area.y), @intFromFloat(area.width + v.sp(8)), @intFromFloat(area.height));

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

                theme.round(.{ .x = x + list_w + v.sp(8), .y = @round(knob_y), .width = v.sp(4), .height = @round(knob_h) }, v.sp(4) / 2, theme.fade(theme.cream, 0.35));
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
        theme.round(moved, v.sp(12), theme.fade(theme.slate, e.a));
        theme.center(theme.heavy, "LOG IN TO GET RANKED", moved.x + moved.width / 2, moved.y + moved.height / 2, 32 * u, theme.fade(theme.cream, e.a));

        return;
    }

    if (board.you_rank == 0) {
        theme.round(moved, v.sp(12), theme.fade(theme.slate, e.a));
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
