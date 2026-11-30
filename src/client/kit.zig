const std = @import("std");
const rl = @import("raylib");
const theme = @import("theme.zig");
const rgba = @import("ui.zig").rgba;

const View = theme.View;
const fade = theme.fade;

pub const navy = rgba(32, 37, 47, 255);
pub const slab = rgba(41, 47, 56, 255);
pub const raised = rgba(54, 61, 72, 255);
pub const line = rgba(66, 74, 87, 255);
pub const red = rgba(217, 67, 54, 255);
pub const cream = rgba(247, 233, 212, 255);
pub const muted = rgba(168, 164, 160, 255);
pub const faint = rgba(105, 108, 114, 255);
pub const yellow = rgba(250, 191, 34, 255);
pub const dusk = rgba(10, 12, 16, 255);

pub const State = enum { normal, selected, disabled };

pub const Button = struct {
    state: State = .normal,
    primary: bool = false,
    icon: ?theme.Icon = null,
    left: bool = false,
    size: f32 = 0,
    radius: f32 = 0,
};

pub const Axis = enum { across, down };

pub const Hint = theme.Hint;

pub const Stat = struct {
    label: [:0]const u8,
    value: [:0]const u8,
    icon: ?theme.Icon = null,
    color: rl.Color = cream,
};

pub fn gap(v: View) f32 {
    return v.sp(12);
}

pub fn pad(v: View) f32 {
    return v.sp(16);
}

pub fn stroke(v: View) f32 {
    return @max(2, @round(v.unit * 0.6));
}

pub fn fill(r: rl.Rectangle, color: rl.Color, a: f32) void {
    rl.DrawRectangleRec(theme.snap(r), fade(color, a));
}

pub fn outline(r: rl.Rectangle, thick: f32, color: rl.Color, a: f32) void {
    rl.DrawRectangleLinesEx(theme.snap(r), thick, fade(color, a));
}

pub fn panel(r: rl.Rectangle, a: f32) void {
    fill(r, slab, a);
}

pub fn ink(state: State) rl.Color {
    return if (state == .disabled) faint else cream;
}

pub fn rounded(r: rl.Rectangle, radius: f32, color: rl.Color, a: f32) void {
    if (radius <= 0) return fill(r, color, a);

    theme.round(r, radius, fade(color, a));
}

fn ringed(r: rl.Rectangle, radius: f32, edge: rl.Color, face: rl.Color, a: f32) void {
    const thick = stroke(theme.view());

    if (radius <= 0) {
        fill(r, face, a);
        outline(r, thick, edge, a);

        return;
    }

    rounded(r, radius, edge, a);
    rounded(theme.grow(r, -thick), radius - thick, face, a);
}

pub fn row(r: rl.Rectangle, state: State, a: f32) void {
    rowRounded(r, state, 0, a);
}

pub fn rowRounded(r: rl.Rectangle, state: State, radius: f32, a: f32) void {
    switch (state) {
        .normal => rounded(r, radius, slab, a),
        .selected => ringed(r, radius, yellow, raised, a),
        .disabled => rounded(r, radius, slab, 0.55 * a),
    }
}

pub fn glowRow(r: rl.Rectangle, radius: f32, glow: f32, a: f32) void {
    if (glow <= 0.01) return rounded(r, radius, slab, a);

    ringed(r, radius, theme.mix(slab, yellow, glow), theme.mix(slab, raised, glow), a);
}

var mousing = false;

const nav_keys = [_]c_int{ rl.KEY_UP, rl.KEY_DOWN, rl.KEY_LEFT, rl.KEY_RIGHT, rl.KEY_W, rl.KEY_A, rl.KEY_S, rl.KEY_D, rl.KEY_Q, rl.KEY_E, rl.KEY_ENTER, rl.KEY_SPACE, rl.KEY_TAB };

pub fn hovering(r: rl.Rectangle) bool {
    if (theme.pointer.moved or theme.pointer.pressed) mousing = true;

    for (nav_keys) |key| {
        if (rl.IsKeyPressed(key)) mousing = false;
    }

    if (theme.pad_live) mousing = false;

    if (theme.view().touch) return theme.pointer.down and theme.pointer.over(r);

    return mousing and theme.pointer.over(r);
}

pub fn button(key: u32, r: rl.Rectangle, label: [:0]const u8, o: Button, a: f32) bool {
    const v = theme.view();
    const live = o.state != .disabled;
    const click = live and theme.press(key, r);
    const hover = live and hovering(r);

    if (o.primary and live) {
        const face = if (hover) theme.mix(red, cream, 0.1) else red;

        if (o.state == .selected) ringed(r, o.radius, yellow, face, a) else rounded(r, o.radius, face, a);
    } else {
        rowRounded(r, o.state, o.radius, a);

        if (hover and o.state == .normal) rounded(r, o.radius, raised, a);
    }

    const mid = r.y + r.height / 2;
    const color = fade(ink(o.state), a);
    const want = if (o.size > 0) o.size else @round(@min(v.fs(26), r.height * 0.42));
    const art: f32 = if (o.icon != null) @round(@min(v.sp(28), r.height * 0.5)) else 0;

    if (label.len == 0) {
        if (o.icon) |i| theme.icon(i, r.x + r.width / 2, mid, art, color);

        return click;
    }

    const between: f32 = if (o.icon != null) v.sp(12) else 0;
    const size = theme.fit(theme.heavy, label, want, r.width - pad(v) * 2 - art - between);
    const total = art + between + @round(theme.measure(theme.heavy, label, size));
    const x = @round(if (o.left) r.x + pad(v) else r.x + (r.width - total) / 2);

    if (o.icon) |i| theme.icon(i, x + art / 2, mid, art, color);

    theme.write(theme.heavy, label, x + art + between, mid, size, color);

    return click;
}

pub fn soft(v: View) f32 {
    return @round(6.7 * v.u);
}

pub fn page(a: f32) void {
    const v = theme.screenView();

    fill(.{ .x = 0, .y = 0, .width = v.w, .height = v.h }, navy, a);
}

pub fn shade(a: f32) void {
    const v = theme.screenView();

    fill(.{ .x = 0, .y = 0, .width = v.w, .height = v.h }, dusk, 0.66 * a);
}

pub fn dialog(r: rl.Rectangle, a: f32) void {
    rounded(r, @round(13.4 * theme.view().u), navy, a);
}

pub fn back(v: View, e: theme.Reveal) bool {
    const side = theme.headerHeight(v);

    return button(theme.tag("back", 0), e.move(.{ .x = v.left, .y = v.top, .width = side, .height = side }), "", .{ .icon = .back }, e.a);
}

pub fn header(title: [:0]const u8, sub: [:0]const u8) bool {
    const v = theme.view();
    const e = theme.reveal(0);
    const hit = back(v, e);

    theme.headerTitle(v, v.left + theme.headerHeight(v) + v.sp(24), title, sub, e);

    return hit;
}

pub fn bodyTop(v: View) f32 {
    return v.top + theme.headerHeight(v) + v.sp(24);
}

pub fn bodyBottom(v: View) f32 {
    return if (v.keyed()) v.bottom - hintBarHeight(v) - v.sp(24) else v.bottom;
}

pub fn footer(v: View, keys: []const Hint, pad_keys: []const Hint) void {
    if (!v.keyed()) return;

    const items = if (theme.pad_live) pad_keys else keys;
    const h = hintBarHeight(v);

    hintBar(.{ .x = v.left, .y = v.bottom - h, .width = @min(v.width(), hintBarWidth(v, items)), .height = h }, items, theme.reveal(4).a);
}

pub fn notice(r: rl.Rectangle, text: [:0]const u8, a: f32) void {
    const v = theme.view();
    const edge = v.sp(8);
    const x = r.x + edge + pad(v);
    const size = theme.fit(theme.body, text, v.fs(26), r.x + r.width - pad(v) - x);

    panel(r, a);
    fill(.{ .x = r.x, .y = r.y, .width = edge, .height = r.height }, red, a);
    theme.write(theme.body, text, x, r.y + r.height / 2, size, fade(cream, a));
}

pub const Cell = struct {
    text: [:0]const u8,
    color: rl.Color = cream,
    dot: ?rl.Color = null,
};

fn cellWidth(u: f32, c: Cell) f32 {
    const dot: f32 = if (c.dot != null) 16 * u else 0;

    return dot + @round(theme.measure(theme.heavy, c.text, @round(14 * u)));
}

pub fn infoWidth(u: f32, cells: []const Cell) f32 {
    var total: f32 = 32 * u;

    for (cells, 0..) |c, i| total += cellWidth(u, c) + (if (i > 0) 28 * u else 0);

    return @round(total);
}

pub fn infoBar(x: f32, y: f32, u: f32, cells: []const Cell) void {
    const h = @round(34 * u);
    const mid = y + h / 2;
    var at = x + 16 * u;

    fill(.{ .x = x, .y = y, .width = infoWidth(u, cells), .height = h }, navy, 0.9);

    for (cells, 0..) |c, i| {
        if (i > 0) {
            fill(.{ .x = at + 14 * u, .y = y + 10 * u, .width = 1, .height = h - 20 * u }, line, 1);
            at += 28 * u;
        }

        if (c.dot) |color| fill(.{ .x = at, .y = mid - 4 * u, .width = 8 * u, .height = 8 * u }, color, 1);

        const dot: f32 = if (c.dot != null) 16 * u else 0;

        theme.write(theme.heavy, c.text, at + dot, mid, @round(14 * u), c.color);
        at += cellWidth(u, c);
    }
}

pub fn tabRect(strip: rl.Rectangle, i: usize, count: usize, axis: Axis) rl.Rectangle {
    const n: f32 = @floatFromInt(count);
    const at: f32 = @floatFromInt(i);

    if (axis == .across) {
        const x0 = @round(strip.x + strip.width * at / n);
        const x1 = @round(strip.x + strip.width * (at + 1) / n);

        return .{ .x = x0, .y = strip.y, .width = x1 - x0, .height = strip.height };
    }

    const y0 = @round(strip.y + strip.height * at / n);
    const y1 = @round(strip.y + strip.height * (at + 1) / n);

    return .{ .x = strip.x, .y = y0, .width = strip.width, .height = y1 - y0 };
}

pub fn tabs(key: u32, strip: rl.Rectangle, names: []const [:0]const u8, active: usize, axis: Axis, a: f32) ?usize {
    return roundTabs(key, strip, names, active, axis, 0, a);
}

pub fn roundTabs(key: u32, strip: rl.Rectangle, names: []const [:0]const u8, active: usize, axis: Axis, radius: f32, a: f32) ?usize {
    const v = theme.view();
    const rule = stroke(v);
    const mark = rule * 2;
    var picked: ?usize = null;
    var longest: f32 = 0;
    const base = @round(@min(v.fs(24), tabRect(strip, 0, names.len, axis).height * 0.4));
    var size = base;

    for (names) |name| longest = @max(longest, theme.measure(theme.heavy, name, base));

    const room = tabRect(strip, 0, names.len, axis).width - pad(v) * 2;

    if (longest > room) size = base * room / longest;

    if (axis == .across) {
        fill(.{ .x = strip.x, .y = strip.y + strip.height - rule, .width = strip.width, .height = rule }, line, a);
    } else {
        fill(.{ .x = strip.x + strip.width - rule, .y = strip.y, .width = rule, .height = strip.height }, line, a);
    }

    for (names, 0..) |name, i| {
        const r = tabRect(strip, i, names.len, axis);
        const on = i == active;
        const hover = hovering(r);

        if (theme.press(key +% @as(u32, @intCast(i)), r)) picked = i;

        var face = r;

        if (radius > 0 and axis == .down) face.width -= v.sp(12);

        if (on and radius > 0) {
            const reach = mark + radius * 2;
            const accent: rl.Rectangle = if (axis == .across)
                .{ .x = face.x, .y = face.y + face.height - reach, .width = face.width, .height = reach }
            else
                .{ .x = face.x, .y = face.y, .width = reach, .height = face.height };
            const body: rl.Rectangle = if (axis == .across)
                .{ .x = face.x, .y = face.y, .width = face.width, .height = face.height - mark }
            else
                .{ .x = face.x + mark, .y = face.y, .width = face.width - mark, .height = face.height };

            rounded(accent, radius, yellow, a);
            rounded(body, radius, raised, a);
        } else if (on) {
            fill(r, raised, a);

            if (axis == .across) {
                fill(.{ .x = r.x, .y = r.y + r.height - mark, .width = r.width, .height = mark }, yellow, a);
            } else {
                fill(.{ .x = r.x, .y = r.y, .width = mark, .height = r.height }, yellow, a);
            }
        } else if (hover) {
            rounded(face, radius, slab, a);
        }

        const color = fade(if (on or hover) cream else muted, a);
        const mid = r.y + r.height / 2;

        if (axis == .across) {
            theme.center(theme.heavy, name, r.x + r.width / 2, mid, size, color);
        } else {
            theme.write(theme.heavy, name, r.x + pad(v) + mark, mid, size, color);
        }
    }

    return picked;
}

fn keyHeight(v: View) f32 {
    return v.sp(28);
}

fn keyWidth(v: View, key: [:0]const u8, scale: f32) f32 {
    return @max(keyHeight(v), @round(theme.measure(theme.heavy, key, v.fs(16)) + v.sp(16)) * scale);
}

fn hintsRun(v: View, items: []const Hint, scale: f32) f32 {
    var total: f32 = 0;

    for (items, 0..) |h, i| {
        total += keyWidth(v, h.key, scale) + @round((v.sp(8) + theme.measure(theme.body, h.label, v.fs(20))) * scale);

        if (i + 1 < items.len) total += @round(v.sp(24) * scale);
    }

    return total;
}

pub fn hintBarHeight(v: View) f32 {
    return keyHeight(v) + v.sp(8) * 2;
}

pub fn hintBarWidth(v: View, items: []const Hint) f32 {
    return hintsRun(v, items, 1) + v.sp(8) * 2;
}

pub fn hintBar(r: rl.Rectangle, items: []const Hint, a: f32) void {
    roundHintBar(r, items, 0, a);
}

pub fn roundHintBar(r: rl.Rectangle, items: []const Hint, radius: f32, a: f32) void {
    const v = theme.view();
    const h = @min(keyHeight(v), r.height);
    const inset = @round((r.height - h) / 2);
    const natural = hintsRun(v, items, 1);
    const scale = @min(1, (r.width - inset * 2) / @max(1, natural));
    const mid = r.y + inset + h / 2;
    var x = @round(r.x + inset);

    rounded(r, radius, slab, a);

    for (items) |item| {
        const kw = keyWidth(v, item.key, scale);

        rounded(.{ .x = x, .y = r.y + inset, .width = kw, .height = h }, @round(radius * 0.75), raised, a);
        theme.center(theme.heavy, item.key, x + kw / 2, mid, v.fs(16) * scale, fade(cream, a));
        x += kw + @round(v.sp(8) * scale);
        theme.write(theme.body, item.label, x, mid, v.fs(20) * scale, fade(cream, a));
        x += @round((theme.measure(theme.body, item.label, v.fs(20)) + v.sp(24)) * scale);
    }
}

pub fn stat(r: rl.Rectangle, s: Stat, a: f32) void {
    const v = theme.view();
    const inset = pad(v);
    var x = r.x + inset;

    panel(r, a);

    if (s.icon) |i| {
        const art = @round(@min(r.height * 0.42, r.width * 0.22));

        theme.icon(i, x + art / 2, r.y + r.height / 2, art, fade(s.color, a));
        x += art + inset;
    }

    const room = r.x + r.width - inset - x;
    const value_size = theme.fit(theme.heavy, s.value, @round(@min(v.fs(52), r.height * 0.4)), room);
    const label_size = theme.fit(theme.body, s.label, v.fs(22), room);
    const at = theme.lines(r.y + r.height / 2, value_size, label_size, v.sp(12));

    theme.write(theme.heavy, s.value, x, at.title, value_size, fade(cream, a));
    theme.write(theme.body, s.label, x, at.sub, label_size, fade(muted, a));
}

pub fn statRow(r: rl.Rectangle, s: Stat, a: f32) void {
    const v = theme.view();
    const inset = pad(v);
    const mid = r.y + r.height / 2;
    const size = @round(@min(v.fs(24), r.height * 0.5));
    var x = r.x + inset;

    panel(r, a);

    if (s.icon) |i| {
        const art = @round(r.height * 0.5);

        theme.icon(i, x + art / 2, mid, art, fade(s.color, a));
        x += art + v.sp(12);
    }

    const right = r.x + r.width - inset;
    const value_size = theme.fit(theme.heavy, s.value, size, (right - x) * 0.6);
    const value_w = theme.measure(theme.heavy, s.value, value_size);

    theme.write(theme.body, s.label, x, mid, theme.fit(theme.body, s.label, size, right - x - value_w - v.sp(12)), fade(muted, a));
    theme.writeRight(theme.heavy, s.value, right, mid, value_size, fade(cream, a));
}
