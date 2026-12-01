const std = @import("std");
const rl = @import("raylib");
const theme = @import("theme.zig");
const kit = @import("kit.zig");
const frame = @import("frame.zig");

const fade = theme.fade;
const mix = theme.mix;

pub fn header(r: rl.Rectangle, s: f32, name: [:0]const u8, a: f32) void {
    const right = r.x + r.width;
    const cy = r.y + 55 * s;

    frame.slash(right - 489 * s, r.y + 3 * s, 57 * s, 70 * s, -68 * s, fade(mix(kit.navy, kit.red, 0.27), a));
    frame.slash(right - 531 * s, r.y + 88 * s, 5 * s, 21 * s, -21 * s, fade(mix(kit.navy, kit.red, 0.2), a));
    _ = frame.title(r.x + 47 * s, cy, s, name, a);
}

fn octagon(cx: f32, cy: f32, size: f32, color: rl.Color) void {
    frame.cut(.{ .x = cx - size / 2, .y = cy - size / 2, .width = size, .height = size }, size * 0.29, color);
}

pub fn slider(track: rl.Rectangle, f: f32, active: bool, s: f32, a: f32) void {
    const cy = track.y + track.height / 2;
    const x = track.x + track.width * std.math.clamp(f, 0, 1);

    kit.pill(track, mix(kit.line, kit.muted, 0.15), a);
    kit.pill(.{ .x = track.x, .y = track.y, .width = x - track.x, .height = track.height }, kit.cream, a);
    octagon(x, cy, (if (active) @as(f32, 36) else 31) * s, fade(kit.cream, a));
}

pub fn toggle(right: f32, cy: f32, knob: f32, s: f32, a: f32) void {
    const w = 77 * s;
    const h = 39 * s;
    const edge = 4.5 * s;
    const side = h - edge * 2;
    const x = right - w;
    const y = cy - h / 2;

    kit.pill(.{ .x = x, .y = y, .width = w, .height = h }, mix(kit.line, kit.cream, knob), a);
    theme.dot(x + edge + side / 2 + (w - side - edge * 2) * knob, cy, side / 2, fade(mix(kit.cream, kit.navy, knob), a));
}

pub fn choice(mid: f32, cy: f32, room: f32, name: [:0]const u8, swatch: ?rl.Color, index: usize, count: usize, s: f32, a: f32) void {
    const mark: f32 = if (swatch != null) 36 * s else 0;
    const word = @min(frame.width(theme.bold, name, 19 * s), room - mark);
    const x = mid - (word + mark) / 2;
    const high = cy - 11 * s;
    const n: f32 = @floatFromInt(count);
    const step = @min(27 * s, room / n);
    const pip = step - 8 * s;
    const start = mid - (n * step - 8 * s) / 2;

    if (swatch) |color| theme.dot(x + 12 * s, high - s, 12 * s, fade(color, a));

    frame.text(theme.bold, name, x + mark, high, 19 * s, room - mark, fade(kit.cream, a));

    for (0..count) |i| {
        const color = if (i == index) kit.cream else mix(kit.line, kit.muted, 0.1);

        kit.pill(.{ .x = start + @as(f32, @floatFromInt(i)) * step, .y = cy + 12 * s, .width = pip, .height = 6 * s }, color, a);
    }
}
