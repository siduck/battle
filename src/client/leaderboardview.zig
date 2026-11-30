const std = @import("std");
const rl = @import("raylib");
const shared = @import("shared");
const theme = @import("theme.zig");
const leaderboard = @import("leaderboard.zig");
const profileview = @import("profileview.zig");
const kit = @import("kit.zig");

const stats = shared.profile;
const wire = shared.net;
const View = theme.View;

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

fn muted(a: f32) rl.Color {
    return theme.fade(kit.muted, a);
}

fn row(r: rl.Rectangle, place: u32, e: stats.Entry, mine: bool, a: f32) void {
    const v = theme.view();
    const h = r.height;
    const mid = r.y + h / 2;
    const ink = theme.fade(kit.cream, a);
    const pad = kit.pad(v);
    const tile = @round(h * 0.6);
    const rank_cx = r.x + pad + tile / 2;
    const rank = if (place == 0) z(0, "-", .{}) else if (place < 1000) z(0, "{d}", .{place}) else z(0, "{d}k", .{place / 1000});
    var vbuf: [24]u8 = undefined;
    const value = z(1, "{s}", .{leaderboard.board.sort.format(&vbuf, e.value)});
    const name = z(2, "{s}", .{wire.nameSlice(&e.name)});
    const size = @min(v.fs(28), @round(h * 0.44));
    const value_w = theme.measure(theme.heavy, value, size);
    const level = stats.progress(e.xp).level;
    const nx = r.x + pad + tile + pad;
    const chip = @round(@min(h * 0.56, size * 1.6));
    const name_room = r.x + r.width - pad - value_w - v.sp(24) - chip - v.sp(12) - nx;
    const shown_size = theme.fit(theme.heavy, name, size, name_room);

    kit.row(r, if (mine) .selected else .normal, a);

    if (medal(place)) |m| {
        kit.fill(.{ .x = rank_cx - tile / 2, .y = mid - tile / 2, .width = tile, .height = tile }, m, a);
        theme.center(theme.heavy, rank, rank_cx, mid, @round(tile * 0.5), theme.fade(kit.navy, a));
    } else {
        theme.center(theme.heavy, rank, rank_cx, mid, theme.fit(theme.heavy, rank, @round(tile * 0.56), tile), if (mine) ink else muted(a));
    }

    theme.write(theme.heavy, name, nx, mid, shown_size, ink);
    profileview.levelChip(@round(nx + theme.measure(theme.heavy, name, shown_size) + v.sp(12) + chip * 0.43), mid, chip, level, false, a);
    theme.writeRight(theme.heavy, value, r.x + r.width - pad, mid, size, ink);
}

fn sortRect(v: View) rl.Rectangle {
    const s = theme.headerHeight(v);
    const w = v.down(@min(v.sp(320), v.width() * 0.3));

    return .{ .x = v.right - s - kit.gap(v) - w, .y = v.top, .width = w, .height = s };
}

fn header(v: View) Action {
    const e = theme.reveal(0);
    const s = theme.headerHeight(v);
    var out: Action = .none;

    if (kit.back(v, e)) out = .back;

    const tile: rl.Rectangle = e.move(.{ .x = v.left + s + kit.gap(v), .y = v.top, .width = s, .height = s });

    kit.panel(tile, e.a);
    theme.icon(.trophy, tile.x + s / 2, tile.y + s / 2, @round(s * 0.5), theme.fade(kit.cream, e.a));

    const sub = if (leaderboard.state == .ready) z(3, "Top {d} of {d} players by {s}", .{ leaderboard.board.len, leaderboard.board.total, leaderboard.board.sort.label() }) else z(3, "Best players on the server", .{});

    theme.headerTitle(v, tile.x + s + v.sp(24), "LEADERBOARD", if (v.cramped()) "" else sub, e);

    const refresh_r = e.move(.{ .x = v.right - s, .y = v.top, .width = s, .height = s });
    const waiting = leaderboard.state == .waiting;

    if (kit.button(theme.tag("lb-refresh", 0), refresh_r, "", .{ .icon = if (waiting) null else .refresh }, e.a)) leaderboard.fetch(leaderboard.sort, true);

    if (waiting) theme.spinner(refresh_r.x + s / 2, refresh_r.y + s / 2, @round(s * 0.25), theme.fade(kit.line, e.a), theme.fade(kit.cream, e.a));

    const sf = e.move(sortRect(v));
    const label = leaderboard.sort.label();
    const smid = sf.y + sf.height / 2;
    const small = v.fs(20);
    const lx = sf.x + kit.pad(v) + @round(theme.measure(theme.body, "Sort", small)) + v.sp(12);
    const caret_r = v.sp(8);

    if (kit.button(theme.tag("lb-sort", 0), sf, "", .{ .state = if (menu_open) .selected else .normal }, e.a)) menu_open = !menu_open;

    theme.write(theme.body, "Sort", sf.x + kit.pad(v), smid, small, muted(e.a));
    theme.write(theme.heavy, label, lx, smid, theme.fit(theme.heavy, label, v.fs(26), sf.x + sf.width - kit.pad(v) - caret_r * 2 - v.sp(12) - lx), theme.fade(kit.cream, e.a));
    caret(sf.x + sf.width - kit.pad(v) - caret_r, smid, caret_r, theme.fade(kit.cream, e.a));

    return out;
}

fn caret(cx: f32, cy: f32, r: f32, color: rl.Color) void {
    rl.DrawTriangle(.{ .x = cx - r, .y = cy - r * 0.5 }, .{ .x = cx, .y = cy + r * 0.5 }, .{ .x = cx + r, .y = cy - r * 0.5 }, color);
}

fn dropdown(v: View) void {
    const sort_r = sortRect(v);
    const gap = v.sp(8);
    const top = sort_r.y + sort_r.height + gap;
    const room = v.bottom - top - gap * 2;
    const tall = v.tap(48);
    const count: f32 = @floatFromInt(sorts.len);
    const cols: usize = if ((tall + gap) * count - gap > room) 2 else 1;
    const rows = (sorts.len + cols - 1) / cols;
    const fr: f32 = @floatFromInt(rows);
    const fc: f32 = @floatFromInt(cols);
    const ih = @min(tall, @floor((room + gap) / fr) - gap);
    const cw = if (cols == 1) sort_r.width - gap * 2 else @max(v.sp(224), @floor((sort_r.width - gap * 3) / 2));
    const width = gap * (fc + 1) + cw * fc;
    const panel: rl.Rectangle = .{ .x = @max(v.left, sort_r.x + sort_r.width - width), .y = top, .width = width, .height = gap + (ih + gap) * fr };
    var inside = theme.pointer.over(panel);

    kit.fill(panel, kit.navy, 1);
    kit.outline(panel, kit.stroke(v), kit.line, 1);

    for (sorts, 0..) |srt, i| {
        const r: rl.Rectangle = .{ .x = panel.x + gap + (cw + gap) * @as(f32, @floatFromInt(i / rows)), .y = top + gap + (ih + gap) * @as(f32, @floatFromInt(i % rows)), .width = cw, .height = ih };
        const on = srt == leaderboard.sort;

        if (kit.button(theme.tag("lb-pick", i), r, srt.label(), .{ .state = if (on) .selected else .normal, .left = true, .size = v.fs(24) }, 1)) {
            pick(srt);
            inside = true;
        }
    }

    if (theme.pointer.released and !inside and !theme.pointer.over(sort_r)) menu_open = false;
}

pub fn draw(v: View, dx: i32, dy: i32) Action {
    const out = header(v);

    if (dx != 0) {
        const at: i32 = @intCast(@backingInt(leaderboard.sort));

        pick(sorts[@intCast(@mod(at + dx, @as(i32, sorts.len)))]);
    }

    const list_w = v.width();
    const x = v.left;
    const top = kit.bodyTop(v);
    const bottom = kit.bodyBottom(v);
    const gap = v.sp(8);
    const base = v.tap(56);
    const count = @max(1, @floor((bottom - top - kit.gap(v) - base + gap) / (base + gap)));
    const rh = @floor((bottom - top - kit.gap(v) - gap * (count - 1)) / (count + 1));
    const step = rh + gap;
    const board = &leaderboard.board;
    const ready = leaderboard.state == .ready or (leaderboard.state == .waiting and board.sort == leaderboard.sort and board.len > 0);

    if (!ready) {
        state(v, top, bottom - top);
    } else {
        const area: rl.Rectangle = .{ .x = x, .y = top, .width = list_w, .height = count * step - gap };
        const you_y = area.y + area.height + kit.gap(v);
        const content = @as(f32, @floatFromInt(board.len)) * step - gap;
        const max_scroll = @max(0, content - area.height);
        const e = theme.reveal(1);

        scrolling(area, dy, step);
        scroll = std.math.clamp(scroll, 0, max_scroll);

        if (board.len == 0) {
            const at = theme.lines(area.y + area.height / 2, v.fs(40), v.fs(26), v.sp(16));

            theme.center(theme.heavy, "NO RANKED PLAYERS YET", v.cx(), at.title, v.fs(40), theme.fade(kit.cream, e.a));
            theme.center(theme.body, "Play an online match to get on the board", v.cx(), at.sub, v.fs(26), muted(e.a));
        } else {
            rl.BeginScissorMode(@intFromFloat(area.x), @intFromFloat(area.y), @intFromFloat(area.width), @intFromFloat(area.height));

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
                const knob_h = @max(v.sp(40), track_h * area.height / content);
                const knob_y = area.y + (track_h - knob_h) * (scroll / max_scroll);

                kit.fill(.{ .x = x + list_w + v.sp(8), .y = knob_y, .width = v.sp(4), .height = knob_h }, kit.faint, 1);
            }
        }

        you(v, .{ .x = x, .y = you_y, .width = list_w, .height = rh });
    }

    if (menu_open) dropdown(v);

    if (!menu_open) kit.footer(v, &.{ .{ .key = "ARROWS", .label = "Sort and scroll" }, .{ .key = "ESC", .label = "Back" } }, &.{ .{ .key = "D-PAD", .label = "Sort and scroll" }, .{ .key = "B", .label = "Back" } });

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
    const board = &leaderboard.board;
    const e = theme.reveal(2);
    const moved = e.move(r);

    if (leaderboard.me()[0] != 0 and board.you_rank != 0) return row(moved, board.you_rank, board.you, true, e.a);

    const label = if (leaderboard.me()[0] == 0) "LOG IN TO GET RANKED" else z(4, "{s}: NOT RANKED FOR {s} YET", .{ wire.nameSlice(&board.you.name), board.sort.label() });

    kit.panel(moved, e.a);
    theme.center(theme.heavy, label, moved.x + moved.width / 2, moved.y + moved.height / 2, theme.fit(theme.heavy, label, v.fs(26), moved.width - kit.pad(v) * 2), theme.fade(kit.cream, e.a));
}

fn state(v: View, top: f32, h: f32) void {
    const e = theme.reveal(1);
    const cy = top + h * 0.5;

    if (leaderboard.state != .failed) return theme.spinner(v.cx(), cy, v.sp(48), theme.fade(kit.line, e.a), theme.fade(kit.cream, e.a));

    const art = v.sp(80);
    const title_size = v.fs(40);
    const at = theme.lines(cy + art / 2 + v.sp(12), title_size, v.fs(26), v.sp(16));

    theme.icon(.signal, v.cx(), cy - art / 2 - v.sp(12), art, muted(e.a));
    theme.center(theme.heavy, "SERVER NOT REACHABLE", v.cx(), at.title, title_size, theme.fade(kit.cream, e.a));
    theme.center(theme.body, "Tap refresh to try again", v.cx(), at.sub, v.fs(26), muted(e.a));
}
