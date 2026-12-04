const std = @import("std");

pub const back: f32 = 2.2;
pub const side: f32 = 0.75;
pub const rise: f32 = 0.2;
pub const margin: f32 = 0.25;
pub const fold_start: f32 = 0.3;
pub const fold_end: f32 = 0.6;
pub const shown_from: f32 = 0.3;
pub const blend_s: f32 = 0.18;
pub const fov_extra: f32 = 8;

pub fn offsetLength() f32 {
    return @sqrt(back * back + side * side + rise * rise);
}

pub fn eased(k: f32) f32 {
    const c = std.math.clamp(k, 0, 1);

    return c * c * (3 - 2 * c);
}

pub fn pulled(hit: ?f32, want: f32) f32 {
    const t = hit orelse return want;

    return std.math.clamp(t - margin, 0, want);
}

pub fn folded(allowed: f32) f32 {
    return eased((allowed - fold_start) / (fold_end - fold_start));
}

pub fn distance(hit: ?f32, k: f32) f32 {
    const allowed = pulled(hit, offsetLength());

    return allowed * eased(k) * folded(allowed);
}

pub fn visible(d: f32) bool {
    return d > shown_from;
}

pub fn blend(k: f32, on: bool, dt: f32) f32 {
    const step = dt / blend_s;

    return if (on) @min(1, k + step) else @max(0, k - step);
}

test "open ground keeps the full distance" {
    try std.testing.expectApproxEqAbs(offsetLength(), distance(null, 1), 1e-4);
    try std.testing.expectApproxEqAbs(offsetLength(), distance(offsetLength() + 3, 1), 1e-4);
}

test "a wall pulls the camera in by the margin" {
    const hit: f32 = 1.5;

    try std.testing.expectApproxEqAbs(hit - margin, distance(hit, 1), 1e-4);
}

test "a wall right behind falls back to first person" {
    try std.testing.expectEqual(@as(f32, 0), distance(0.4, 1));
    try std.testing.expectEqual(@as(f32, 0), distance(0.0, 1));
    try std.testing.expect(!visible(distance(0.7, 1)));
}

test "fold is smooth between thresholds" {
    const a = distance(0.55 + margin, 1);
    const b = distance(0.8 + margin, 1);

    try std.testing.expect(a > 0 and a < 0.55);
    try std.testing.expect(b > a);
}

test "blend reaches both ends in the transition time" {
    var k: f32 = 0;
    var t: f32 = 0;

    while (t < blend_s + 0.01) : (t += 0.01) k = blend(k, true, 0.01);

    try std.testing.expectEqual(@as(f32, 1), k);

    t = 0;

    while (t < blend_s + 0.01) : (t += 0.01) k = blend(k, false, 0.01);

    try std.testing.expectEqual(@as(f32, 0), k);
}

test "zero blend means no distance" {
    try std.testing.expectEqual(@as(f32, 0), distance(null, 0));
}
