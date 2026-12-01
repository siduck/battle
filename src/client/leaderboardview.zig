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
    const mid = r.y + r.height / 2;
    const pad = kit.pad(v);
    const tile = rankWidth(v);
    const rank_cx = r.x + pad + tile / 2;
    const rank = if (place == 0) z(0, "-", .{}) else if (place < 1000) z(0, "{d}", .{place}) else z(0, "{d}k", .{place / 1000});
    var vbuf: [24]u8 = undefined;
    const value = z(1, "{s}", .{leaderboard.board.sort.format(&vbuf, e.value)});
    const name = z(2, "{s}", .{wire.nameSlice(&e.name)});
    const size = kit.size(v, .label);
    const level = stats.progress(e.xp).level;
    const nx = nameX(v, r.x);
    const chip = kit.keycapHeight(v);
    const value_right = r.x + r.width - pad;
    const name_room = value_right - valueWidth(v) - kit.section(v) - chip - kit.tight(v) - nx;
    const shown_size = theme.fitInk(theme.heavy, name, size, name_room);

    kit.card(r, if (mine) kit.raised else kit.slab, a);

    if (medal(place)) |m| {
        kit.card(.{ .x = @round(rank_cx - tile / 2), .y = @round(mid - tile / 2), .width = tile, .height = tile }, m, a);
        kit.writeCenter(.label, rank, rank_cx, mid, tile - kit.hair(v) * 2, kit.navy, a);
    } else {
        kit.writeCenter(.label, rank, rank_cx, mid, tile, if (mine) kit.cream else kit.muted, a);
    }

    theme.writeInk(theme.heavy, name, nx, mid, shown_size, theme.fade(kit.cream, a));
    profileview.levelChip(@round(nx + theme.inkWidth(theme.heavy, name, shown_size) + kit.tight(v) + chip / 2), mid, chip, level, false, a);
    kit.writeRight(.label, value, value_right, mid, valueWidth(v), kit.cream, a);
}

fn rankWidth(v: View) f32 {
    return kit.keycapHeight(v);
}

fn valueWidth(v: View) f32 {
    return v.sp(200);
}

fn nameX(v: View, x: f32) f32 {
    return x + kit.pad(v) + rankWidth(v) + kit.group(v);
}

fn tableHead(v: View, r: rl.Rectangle, a: f32) void {
    const cy = r.y + r.height / 2;

    kit.columnLabel("Rank", r.x + kit.pad(v), cy, a);
    kit.columnLabel("Player", nameX(v, r.x), cy, a);
    kit.columnLabelRight(leaderboard.board.sort.label(), r.x + r.width - kit.pad(v), cy, a);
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

    const sub = if (leaderboard.state == .ready) z(3, "Top {d} of {d} players by {s}", .{ leaderboard.board.len, leaderboard.board.total, leaderboard.board.sort.label() }) else z(3, "Best players on the server", .{});

    theme.headerTitle(v, v.left + s + kit.group(v), "Leaderboard", if (v.cramped()) "" else sub, e);

    const refresh_r = e.move(.{ .x = v.right - s, .y = v.top, .width = s, .height = s });
    const waiting = leaderboard.state == .waiting;

    if (kit.button(theme.tag("lb-refresh", 0), refresh_r, "", .{ .icon = if (waiting) null else .refresh }, e.a)) leaderboard.fetch(leaderboard.sort, true);

    if (waiting) theme.spinner(refresh_r.x + s / 2, refresh_r.y + s / 2, @round(s * 0.25), theme.fade(kit.line, e.a), theme.fade(kit.cream, e.a));

    const sf = e.move(sortRect(v));
    const label = leaderboard.sort.label();
    const smid = sf.y + sf.height / 2;
    const lx = sf.x + kit.pad(v) + @round(kit.width(.body, "Sort")) + kit.tight(v);
    const caret = kit.iconSize(v);
    const caret_w = theme.iconInk(.down, caret).width;

    if (kit.button(theme.tag("lb-sort", 0), sf, "", .{ .state = if (menu_open) .selected else .normal }, e.a)) menu_open = !menu_open;

    kit.write(.body, "Sort", sf.x + kit.pad(v), smid, sf.width, kit.muted, e.a);
    kit.write(.label, label, lx, smid, sf.x + sf.width - kit.pad(v) - caret_w - kit.tight(v) - lx, kit.cream, e.a);
    theme.icon(.down, sf.x + sf.width - kit.pad(v) - caret_w / 2, smid, caret, theme.fade(kit.cream, e.a));

    return out;
}

fn dropdown(v: View) void {
    const sort_r = sortRect(v);
    const gap = kit.gap(v);
    const top = sort_r.y + sort_r.height + gap;
    const room = v.bottom - top - gap * 2;
    const tall = kit.control(v, .sm);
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

    kit.bordered(panel, kit.dialogRadius(v), kit.navy, 1);

    for (sorts, 0..) |srt, i| {
        const r: rl.Rectangle = .{ .x = panel.x + gap + (cw + gap) * @as(f32, @floatFromInt(i / rows)), .y = top + gap + (ih + gap) * @as(f32, @floatFromInt(i % rows)), .width = cw, .height = ih };
        const on = srt == leaderboard.sort;

        if (kit.button(theme.tag("lb-pick", i), r, srt.label(), .{ .state = if (on) .selected else .normal, .left = true }, 1)) {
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
    const head_h = kit.cap(v, .caption) + kit.group(v);
    const top = kit.bodyTop(v) + head_h;
    const bottom = kit.bodyBottom(v);
    const gap = kit.hair(v);
    const apart = kit.group(v);
    const base = v.sp(48);
    const count = @max(1, @floor((bottom - top - apart - base + gap) / (base + gap)));
    const rh = @floor((bottom - top - apart - gap * (count - 1)) / (count + 1));
    const step = rh + gap;
    const board = &leaderboard.board;
    const ready = leaderboard.state == .ready or (leaderboard.state == .waiting and board.sort == leaderboard.sort and board.len > 0);

    if (!ready) {
        state(v, top - head_h, bottom - top + head_h);
    } else {
        const area: rl.Rectangle = .{ .x = x, .y = top, .width = list_w, .height = count * step - gap };
        const you_y = area.y + area.height + apart;
        const content = @as(f32, @floatFromInt(board.len)) * step - gap;
        const max_scroll = @max(0, content - area.height);
        const e = theme.reveal(1);

        scrolling(area, dy, step);
        scroll = std.math.clamp(scroll, 0, max_scroll);

        if (board.len == 0) {
            kit.empty(area, .trophy, "No ranked players yet", "Play an online match to get on the board", e.a);
        } else {
            tableHead(v, .{ .x = x, .y = top - head_h, .width = list_w, .height = head_h - kit.group(v) }, e.a);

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
                const knob_h = @max(kit.control(v, .sm), track_h * area.height / content);
                const knob_y = area.y + (track_h - knob_h) * (scroll / max_scroll);

                kit.pill(.{ .x = x + list_w + kit.tight(v), .y = knob_y, .width = kit.hair(v), .height = knob_h }, kit.faint, 1);
            }
        }

        you(v, .{ .x = x, .y = you_y, .width = list_w, .height = rh });
    }

    if (menu_open) dropdown(v);

    if (!menu_open) kit.footer(v, &.{ .{ .key = "Arrows", .label = "Sort and scroll" }, .{ .key = "Esc", .label = "Back" } }, &.{ .{ .key = "D-pad", .label = "Sort and scroll" }, .{ .key = "B", .label = "Back" } });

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

    const label = if (leaderboard.me()[0] == 0) "Log in to get ranked" else z(4, "{s}: not ranked for {s} yet", .{ wire.nameSlice(&board.you.name), board.sort.label() });

    kit.panel(moved, e.a);
    kit.writeCenter(.label, label, moved.x + moved.width / 2, moved.y + moved.height / 2, moved.width - kit.pad(v) * 2, kit.cream, e.a);
}

fn state(v: View, top: f32, h: f32) void {
    const e = theme.reveal(1);
    const r: rl.Rectangle = .{ .x = v.left, .y = top, .width = v.width(), .height = h };

    if (leaderboard.state != .failed) return kit.loader(r, "Loading players", e.a);

    kit.empty(r, .signal, "Server not reachable", "Tap refresh to try again", e.a);
}
