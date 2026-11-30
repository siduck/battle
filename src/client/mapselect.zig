const std = @import("std");
const rl = @import("raylib");
const rlgl = @import("rlgl");
const shared = @import("shared");
const theme = @import("theme.zig");
const mips = @import("mips.zig");
const backdrop = @import("backdrop.zig");

const Map = shared.terrain.Map;

const Entry = struct {
    map: Map,
    name: [:0]const u8,
    note: [:0]const u8,
    tint: rl.Color,
};

const max_entries = 32;
const map_count = @typeInfo(Map).@"enum".field_names.len;

var entry_buf: [max_entries]Entry = undefined;
var shots: [map_count]?rl.Texture2D = @splat(null);
var dir_buf: [512]u8 = undefined;
var dir_len: usize = 0;
var picked: usize = 0;

fn collect() []const Entry {
    var n: usize = 0;

    inline for (@typeInfo(Map).@"enum".field_names) |tag| {
        const m = @field(Map, tag);

        if (shared.maps.get(m)) |d| {
            if (d.ready and n < max_entries) {
                entry_buf[n] = .{ .map = m, .name = d.name, .note = d.note, .tint = .{ .r = d.tint[0], .g = d.tint[1], .b = d.tint[2], .a = 255 } };
                n += 1;
            }
        }
    }

    return entry_buf[0..n];
}

fn padId() ?c_int {
    var i: c_int = 0;

    while (i < 4) : (i += 1) {
        if (rl.IsGamepadAvailable(i) and rl.GetGamepadAxisCount(i) >= 4) return i;
    }

    return null;
}

pub fn setDir(dir: []const u8) void {
    dir_len = @min(dir.len, dir_buf.len);
    @memcpy(dir_buf[0..dir_len], dir[0..dir_len]);
}

pub fn thumb(m: Map) ?rl.Texture2D {
    const i: usize = @backingInt(m);

    if (shots[i]) |t| return t;

    if (dir_len == 0) return null;

    var buf: [640]u8 = undefined;
    const path = std.fmt.bufPrintSentinel(&buf, "{s}/maps/{s}.png", .{ dir_buf[0..dir_len], @tagName(m) }, 0) catch return null;
    const tex = mips.load(path.ptr);

    if (tex.id == 0) return null;

    rl.SetTextureFilter(tex, rl.TEXTURE_FILTER_TRILINEAR);
    rl.SetTextureWrap(tex, rl.TEXTURE_WRAP_CLAMP);
    shots[i] = tex;

    return tex;
}

pub fn release(keep: ?Map) void {
    for (&shots, 0..) |*s, i| {
        if (keep) |m| {
            if (@backingInt(m) == i) continue;
        }

        if (s.*) |t| rl.UnloadTexture(t);

        s.* = null;
    }
}

pub fn picture(m: Map, r: rl.Rectangle, radius: f32, frame: rl.Color, tint: rl.Color, a: f32) void {
    if (thumb(m)) |tex| {
        const tw: f32 = @floatFromInt(tex.width);
        const th: f32 = @floatFromInt(tex.height);
        const want = r.width / r.height;
        const src_w = @min(tw, th * want);
        const src_h = @min(th, tw / want);
        const src: rl.Rectangle = .{ .x = (tw - src_w) / 2, .y = (th - src_h) / 2, .width = src_w, .height = src_h };

        rl.DrawTexturePro(tex, src, r, .{ .x = 0, .y = 0 }, 0, theme.fade(tint, a));
    } else {
        rl.DrawRectangleRec(r, theme.fade(theme.teal, a));
    }

    theme.notch(r, radius, theme.fade(frame, a));
}

var shot_frames: u32 = 0;

fn slotX(i: usize, cols: usize, count: usize) f32 {
    const row = i / cols;
    const rows = (count + cols - 1) / cols;
    const in_row = if (row + 1 == rows) count - row * cols else cols;

    return @as(f32, @floatFromInt(i % cols)) + (@as(f32, @floatFromInt(cols)) - @as(f32, @floatFromInt(in_row))) / 2;
}

fn below(sel: usize, dy: i32, cols: usize, count: usize) usize {
    const rows: i32 = @intCast((count + cols - 1) / cols);
    const row: usize = @intCast(@mod(@as(i32, @intCast(sel / cols)) + dy, rows));
    const x = slotX(sel, cols, count);
    const first = row * cols;
    const last = @min(count, first + cols);
    var best = first;

    for (first..last) |i| {
        if (@abs(slotX(i, cols, count) - x) < @abs(slotX(best, cols, count) - x)) best = i;
    }

    return best;
}

pub fn pick() ?Map {
    const entries = collect();
    var cool: f32 = 0;

    if (entries.len == 0) return null;

    var sel: usize = @min(picked, entries.len - 1);

    rl.EnableCursor();

    while (!rl.WindowShouldClose()) {
        const dt = rl.GetFrameTime();
        var choose = false;
        var back = false;
        var dx: i32 = 0;
        var dy: i32 = 0;

        cool = @max(0, cool - dt);

        if (rl.IsKeyPressed(rl.KEY_RIGHT) or rl.IsKeyPressed(rl.KEY_D)) dx = 1;
        if (rl.IsKeyPressed(rl.KEY_LEFT) or rl.IsKeyPressed(rl.KEY_A)) dx = -1;
        if (rl.IsKeyPressed(rl.KEY_DOWN) or rl.IsKeyPressed(rl.KEY_S)) dy = 1;
        if (rl.IsKeyPressed(rl.KEY_UP) or rl.IsKeyPressed(rl.KEY_W)) dy = -1;
        if (rl.IsKeyPressed(rl.KEY_ENTER) or rl.IsKeyPressed(rl.KEY_SPACE)) choose = true;
        if (rl.IsKeyPressed(rl.KEY_ESCAPE) or rl.IsKeyPressed(rl.KEY_BACK)) back = true;

        const pad = padId();

        if (pad) |id| {
            const ax = rl.GetGamepadAxisMovement(id, rl.GAMEPAD_AXIS_LEFT_X);
            const ay = rl.GetGamepadAxisMovement(id, rl.GAMEPAD_AXIS_LEFT_Y);

            if (rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_LEFT_FACE_RIGHT) or (ax > 0.6 and cool == 0)) dx = 1;
            if (rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_LEFT_FACE_LEFT) or (ax < -0.6 and cool == 0)) dx = -1;
            if (rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_LEFT_FACE_DOWN) or (ay > 0.6 and cool == 0)) dy = 1;
            if (rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_LEFT_FACE_UP) or (ay < -0.6 and cool == 0)) dy = -1;
            if (rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_RIGHT_FACE_DOWN)) choose = true;
            if (rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_RIGHT_FACE_RIGHT)) back = true;

            if ((@abs(ax) > 0.6 or @abs(ay) > 0.6) and cool == 0) cool = 0.22;
        }

        backdrop.open(dt);
        theme.enterScene(theme.tag("maps", 0));
        theme.dim(0.6);

        const v = theme.view();
        const gap = v.sp(16);
        const inset = v.sp(8);
        const name_size = v.fs(30);
        const note_size = v.fs(21);
        const name_cap = theme.capHeight(theme.heavy, name_size);
        const note_cap = theme.capHeight(theme.body, note_size);
        const text_h = v.sp(16) + name_cap + v.sp(12) + note_cap + v.sp(16);
        const top = theme.bodyTop(v);
        const avail_w = v.width();
        const avail_h = theme.bodyBottom(v) - top;
        var cols: usize = 3;
        var cw: f32 = 0;
        var ch: f32 = 0;
        var best: f32 = 1e9;
        var try_cols: usize = 2;

        while (try_cols <= 6) : (try_cols += 1) {
            const tc: f32 = @floatFromInt(try_cols);
            const tr: f32 = @floatFromInt((entries.len + try_cols - 1) / try_cols);
            const w = v.down((avail_w - gap * (tc - 1)) / tc);
            const h = v.down((avail_h - gap * (tr - 1)) / tr);
            const image_h = h - inset - text_h;

            if (image_h < v.sp(48)) continue;

            const score = @abs(@log((w - inset * 2) / image_h / 2));

            if (score < best) {
                best = score;
                cols = try_cols;
                cw = w;
                ch = h;
            }
        }

        const n: i32 = @intCast(entries.len);
        const rows: usize = (entries.len + cols - 1) / cols;

        sel = @intCast(@mod(@as(i32, @intCast(sel)) + dx, n));

        if (dy != 0) sel = below(sel, dy, cols, entries.len);
        const fc: f32 = @floatFromInt(cols);
        const gx = @round(v.cx() - (cw * fc + gap * (fc - 1)) / 2);
        const grid_h = ch * @as(f32, @floatFromInt(rows)) + gap * @as(f32, @floatFromInt(rows - 1));
        const gy = top + v.down((avail_h - grid_h) / 2);
        const radius = v.sp(16);

        if (theme.header("CHOOSE A MAP", "")) back = true;

        for (entries, 0..) |e, i| {
            const row = i / cols;
            const in_row = if (row + 1 == rows) entries.len - row * cols else cols;
            const shift_x = @round((fc - @as(f32, @floatFromInt(in_row))) * (cw + gap) / 2);
            const col: f32 = @floatFromInt(i % cols);
            const rowf: f32 = @floatFromInt(row);
            const r: rl.Rectangle = .{ .x = gx + shift_x + (cw + gap) * col, .y = gy + (ch + gap) * rowf, .width = cw, .height = ch };
            const in = theme.reveal(1 + (col + rowf) * 0.8);
            const b = theme.button(theme.tag("map", i), r, radius, theme.tones.cream_tone, i == sel, in);

            if (b.hot) sel = i;

            if (b.click) {
                sel = i;
                choose = true;
            }

            const f = b.face;
            const image: rl.Rectangle = .{ .x = f.x + inset, .y = f.y + inset, .width = f.width - inset * 2, .height = f.height - inset - text_h };
            const tx = image.x + v.sp(8);
            const name_cy = image.y + image.height + v.sp(16) + name_cap / 2;
            const note_cy = name_cy + name_cap / 2 + v.sp(12) + note_cap / 2;
            const text_w = image.width - v.sp(16);

            picture(e.map, image, radius - inset, theme.raised, rl.WHITE, in.a);
            theme.write(theme.heavy, e.name, tx, name_cy, theme.fit(theme.heavy, e.name, name_size, text_w), theme.fade(theme.cream, in.a));
            theme.write(theme.body, e.note, tx, note_cy, theme.fit(theme.body, e.note, note_size, text_w), theme.fade(theme.mist, in.a));

            if (i == sel) {
                const badge_s = v.sp(48);
                const badge: rl.Rectangle = .{ .x = image.x + image.width - badge_s - v.sp(12), .y = image.y + image.height - badge_s - v.sp(12), .width = badge_s, .height = badge_s };

                theme.round(badge, badge_s / 2, theme.fade(theme.coral, in.a));
                theme.icon(.play, badge.x + badge_s / 2, badge.y + badge_s / 2, @round(badge_s * 0.56), theme.fade(theme.cream, in.a));
            }
        }

        theme.footer(v, &.{ .{ .key = "ARROWS", .label = "Choose" }, .{ .key = "ENTER", .label = "Play" }, .{ .key = "ESC", .label = "Back" } }, &.{ .{ .key = "D-PAD", .label = "Choose" }, .{ .key = "A", .label = "Play" }, .{ .key = "B", .label = "Back" } });

        if (std.c.getenv("DF_MAPSHOT")) |shot| {
            shot_frames += 1;

            if (shot_frames == 200) {
                rlgl.rlDrawRenderBatchActive();
                rl.TakeScreenshot(shot);
                std.c.exit(0);
            }
        }

        backdrop.close(dt);

        if (back) return null;

        if (choose) {
            picked = sel;
            rl.DisableCursor();

            return entries[sel].map;
        }
    }

    return null;
}

pub fn loading(label: [:0]const u8, progress: f32) void {
    const v = theme.view();
    const p = std.math.clamp(progress, 0, 1);
    const m = shared.terrain.current;
    const def = shared.maps.get(m);
    const iw = v.down(@min(v.sp(680), v.width() * 0.62));
    const ih = v.down(iw * 0.5);
    const pad = v.sp(12);
    const name_size = v.fs(64);
    const note_size = v.fs(26);
    const line_size = v.fs(24);
    const name_cap = theme.capHeight(theme.heavy, name_size);
    const note_cap = theme.capHeight(theme.body, note_size);
    const line_cap = theme.capHeight(theme.body, line_size);
    const bar_h = v.sp(16);
    const bw = v.down(@min(v.sp(520), iw));
    const lw = v.down(@min(v.sp(460), iw));
    const head = if (def != null) ih + pad * 2 + v.sp(32) + name_cap + v.sp(16) + note_cap else theme.lockupHeight(lw);
    const total = head + v.sp(32) + bar_h + v.sp(16) + line_cap;
    var y = v.down((v.h - total) / 2);

    rl.BeginDrawing();
    rl.ClearBackground(theme.night);

    if (def) |d| {
        const x = @round(v.cx() - iw / 2);
        const frame: rl.Rectangle = .{ .x = x - pad, .y = y, .width = iw + pad * 2, .height = ih + pad * 2 };

        theme.panel(frame, v.sp(24), theme.surface, 1);
        picture(m, .{ .x = x, .y = y + pad, .width = iw, .height = ih }, v.sp(16), theme.surface, rl.WHITE, 1);
        y += frame.height + v.sp(32);
        theme.center(theme.heavy, d.name, v.cx(), y + name_cap / 2, name_size, theme.cream);
        y += name_cap + v.sp(16);
        theme.center(theme.body, d.note, v.cx(), y + note_cap / 2, note_size, theme.mist);
        y += note_cap;
    } else {
        theme.lockup(@round(v.cx() - lw / 2), y, lw, .{}, .{});
        y += head;
    }

    y += v.sp(32);

    const bar: rl.Rectangle = .{ .x = @round(v.cx() - bw / 2), .y = y, .width = bw, .height = bar_h };

    theme.round(bar, bar_h / 2, theme.raised);

    if (p > 0.001) theme.round(.{ .x = bar.x, .y = bar.y, .width = @round(@max(bar_h, bw * p)), .height = bar_h }, bar_h / 2, theme.teal);

    var pct_buf: [64]u8 = undefined;
    const line = std.fmt.bufPrintSentinel(&pct_buf, "{s}  {d}%", .{ label, @as(u32, @intFromFloat(p * 100)) }, 0) catch label;
    const spin = v.sp(24);

    theme.center(theme.body, line, v.cx(), y + bar_h + v.sp(16) + line_cap / 2, line_size, theme.mist);
    theme.spinner(v.right - spin, v.bottom - spin, spin, theme.raised, theme.teal);

    if (std.c.getenv("DF_LOADSHOT")) |shot| {
        if (p >= 0.5) {
            rlgl.rlDrawRenderBatchActive();
            rl.TakeScreenshot(shot);
            std.c.exit(0);
        }
    }

    rl.EndDrawing();
}
