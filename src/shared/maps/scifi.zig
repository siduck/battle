const std = @import("std");
const api = @import("api.zig");
const k = @import("scifi_kit.zig");

const t = api.terrain;
const wd = api.world;
const kit = k.kit;
const K = k.K;
const vec = api.vec;
const Builder = api.Builder;
const pi = std.math.pi;
const hp = api.half_pi;

pub const def: api.Def = .{
    .name = "Spaceport",
    .note = "Landing pads, hangar and reactor on red rock",
    .cars = &.{ 4, 7 },
    .tint = .{ 214, 126, 78 },
    .ready = false,
    .layers = true,
    .occluders = true,
    .uv_scale = 64,
    .facet = 2.0,
    .height = height,
    .ground = ground,
    .build = build,
    .spots = pinned,
    .props = &k.table,
    .palette = .{
        .sun_dir = .{ 0.48, 0.42, -0.77 },
        .sun_tint = .{ 1.22, 0.9, 0.78 },
        .grade_tint = .{ 0.92, 0.88, 1.0 },
        .grade_sat = 1.14,
        .fog = 0.0012,
        .fog_color = .{ 0.62, 0.36, 0.38 },
        .amb_sky = .{ 0.74, 0.7, 1.0 },
        .amb_ground = .{ 0.74, 0.5, 0.46 },
        .shade_tint = .{ 0.84, 0.8, 1.04 },
        .zenith = .{ 0.1, 0.07, 0.22 },
    },
    .backdrop = .{ 74, 46, 48 },
    .floor_y = -4,
    .grip = 0.84,
    .scatter = .{ .flowers = 0, .litter = 0.25, .pebbles = 1 },
};

const edge: f32 = api.arena_half;

const Seg = struct { ax: f32, az: f32, bx: f32, bz: f32, hw: f32 };

const roads = [_]Seg{
    .{ .ax = 0, .az = 12, .bx = 0, .bz = 40, .hw = 4.5 },
    .{ .ax = -12, .az = 2, .bx = -38, .bz = 6, .hw = 3.5 },
    .{ .ax = 12, .az = 1, .bx = 44, .bz = 3, .hw = 3.5 },
    .{ .ax = -8, .az = -9, .bx = -20, .bz = -38, .hw = 4 },
    .{ .ax = 9, .az = -8, .bx = 40, .bz = -44, .hw = 3 },
    .{ .ax = 8, .az = 9, .bx = 40, .bz = 40, .hw = 3 },
    .{ .ax = 20, .az = 20, .bx = 26, .bz = 26, .hw = 2.5 },
};

const Apron = struct { x: f32, z: f32, hx: f32, hz: f32, round: bool };

const aprons = [_]Apron{
    .{ .x = 0, .z = 0, .hx = 15, .hz = 15, .round = true },
    .{ .x = 0, .z = 37, .hx = 15, .hz = 4, .round = false },
    .{ .x = -24, .z = -50, .hx = 15, .hz = 12, .round = false },
    .{ .x = -48, .z = 6, .hx = 9, .hz = 9, .round = true },
    .{ .x = 50, .z = -10, .hx = 9, .hz = 22, .round = false },
    .{ .x = 46, .z = 44, .hx = 11, .hz = 11, .round = true },
    .{ .x = 47, .z = -50, .hx = 7, .hz = 7, .round = false },
};

fn pinned(gpa: std.mem.Allocator) void {
    api.autoSpots(gpa);
    wd.vehicle_spots = &.{};
}

fn segDist(x: f32, z: f32, s: Seg) f32 {
    const dx = s.bx - s.ax;
    const dz = s.bz - s.az;
    const f = std.math.clamp(((x - s.ax) * dx + (z - s.az) * dz) / (dx * dx + dz * dz), 0, 1);
    const ex = x - s.ax - dx * f;
    const ez = z - s.az - dz * f;

    return @sqrt(ex * ex + ez * ez);
}

fn roadAt(x: f32, z: f32) ?f32 {
    var best: ?f32 = null;

    for (roads) |s| {
        const d = segDist(x, z, s) - s.hw;

        if (d < 0 and (best == null or d < best.?)) best = d;
    }

    return best;
}

fn apronDist(x: f32, z: f32) f32 {
    var best: f32 = 1e9;

    for (aprons) |a| {
        const d = if (a.round)
            @sqrt((x - a.x) * (x - a.x) + (z - a.z) * (z - a.z)) - a.hx
        else
            @max(@abs(x - a.x) - a.hx, @abs(z - a.z) - a.hz);

        best = @min(best, d);
    }

    return best;
}

fn paved(x: f32, z: f32) f32 {
    return @min(apronDist(x, z), if (roadAt(x, z)) |d| d else 1e9);
}

fn height(x: f32, z: f32) f32 {
    const e = @max(@abs(x), @abs(z));
    const rim = t.smooth(edge - 2, t.half, e) * (9 + t.fbm(x * 0.035 + 3, z * 0.035 - 7) * 14);
    const dune = (t.fbm(x * 0.03 - 4, z * 0.03 + 9) - 0.45) * 3.2;
    const keep = t.smooth(2, 14, paved(x, z));
    const nw = t.smooth(30, 8, @sqrt((x + 56) * (x + 56) + (z - 48) * (z - 48))) * 2.2;

    return rim + @max(dune, -0.6) * keep + nw * keep;
}

fn mix(a: [3]f32, c: [3]f32, f: f32) [3]f32 {
    return api.mix3(a, c, f);
}

fn hash(x: f32, z: f32) f32 {
    return wd.hash2(x, z);
}

fn regolith(x: f32, z: f32, l: f32) api.Rgb {
    const n = t.fbm(x * 0.06 + 5, z * 0.06 - 3);
    const m = t.fbm(x * 0.18 - 11, z * 0.18 + 6);
    const basalt = t.smooth(0.62, 0.74, t.fbm(x * 0.05 + 17, z * 0.05 - 2));
    const fine = t.fbm(x * 0.45 + 3, z * 0.45 - 9);
    var c = mix(.{ 136, 86, 74 }, .{ 112, 72, 66 }, n);

    c = mix(c, .{ 156, 112, 92 }, t.smooth(0.5, 0.75, m) * 0.65);
    c = mix(c, .{ 96, 62, 64 }, t.smooth(0.55, 0.8, fine) * 0.45);
    c = mix(c, .{ 150, 104, 88 }, t.smooth(0.6, 0.85, 1 - fine) * 0.35);
    c = mix(c, .{ 84, 66, 76 }, basalt * 0.6);

    const steep = 1 - t.normal(x, z).y;

    c = mix(c, .{ 104, 70, 64 }, t.smooth(0.08, 0.3, steep));

    return api.shade(c, l);
}

fn slabs(x: f32, z: f32) [3]f32 {
    const sx = @floor(x / 4);
    const sz = @floor(z / 4);
    const id = hash(sx, sz);
    const stain = t.fbm(x * 0.12 + 2, z * 0.12 + 8);
    var c = mix(.{ 118, 120, 130 }, .{ 102, 104, 116 }, id);

    c = mix(c, .{ 124, 96, 88 }, t.smooth(0.55, 0.75, stain) * 0.5);

    return c;
}

fn ground(x: f32, z: f32) api.Rgb {
    const l = api.light(x, z);
    const d = paved(x, z);
    const ragged = (t.fbm(x * 0.16 + 4, z * 0.16 - 1) - 0.5) * 1.2;

    if (d > ragged + 0.6) return regolith(x, z, l);

    const dust = t.smooth(ragged - 0.8, ragged + 0.6, d);
    const base = if (roadAt(x, z) != null and apronDist(x, z) > 0) asphalt(x, z) else slabs(x, z);

    return api.shade(mix(base, .{ 130, 88, 76 }, dust * 0.7), l);
}

fn asphalt(x: f32, z: f32) [3]f32 {
    const n = t.fbm(x * 0.2 - 2, z * 0.2 + 8);

    return mix(.{ 68, 70, 80 }, .{ 58, 60, 70 }, n);
}

fn paint(b: *Builder, x0: f32, z0: f32, x1: f32, z1: f32, tone: api.Tone) void {
    b.deco(vec(x0, 0.012, z0), vec(x1, 0.04, z1), tone);
}

fn markings(b: *Builder) void {
    var z: f32 = 16;

    while (z < 34) : (z += 4) paint(b, -0.12, z, 0.12, z + 2, .paint_line);

    for ([_]f32{ -4.3, 4.3 }) |x| paint(b, x - 0.1, 14, x + 0.1, 36, .marking);

    for ([_]f32{ -39, -31, -17, -9 }) |x| paint(b, x - 0.1, -61, x + 0.1, -39, .paint_line);

    paint(b, -38, -39.2, -10, -39, .paint_line);
    paint(b, -14, 40.6, 14, 40.9, .paint_line);
}

fn place(b: *Builder, e: K, x: f32, z: f32, yaw: f32) void {
    placeAt(b, e, x, t.height(x, z), z, yaw, 1);
}

fn placeAt(b: *Builder, e: K, x: f32, y: f32, z: f32, yaw: f32, s: f32) void {
    b.putAt(kit.of(e), vec(x, y, z), yaw, s);

    for (k.solids[@backingInt(e)]) |q| {
        const r = wd.rotBox(x, z, yaw, q[0] * s, q[1] * s, q[2] * s, q[3] * s);

        b.solid(.{ .box = .{ .min = vec(r[0], y + q[4] * s, r[1]), .max = vec(r[2], y + q[5] * s, r[3]) } });
    }
}

fn put(b: *Builder, e: K, x: f32, z: f32, yaw: f32) void {
    b.put(kit.of(e), x, z, yaw, 1);
}

fn putS(b: *Builder, e: K, x: f32, z: f32, yaw: f32, s: f32) void {
    b.put(kit.of(e), x, z, yaw, s);
}

fn putY(b: *Builder, e: K, x: f32, y: f32, z: f32, yaw: f32) void {
    b.putAt(kit.of(e), vec(x, y, z), yaw, 1);
}

fn seat(b: *Builder, e: K, x: f32, z: f32, yaw: f32, s: f32, half: f32, sink: f32) void {
    b.putAt(kit.of(e), vec(x, wd.lowest(x, z, half * s) - sink * s, z), yaw, s);
}

fn jit(b: *Builder, a: f32) f32 {
    return b.rng.range(-a, a);
}

fn stack(b: *Builder, e: K, x: f32, z: f32, yaw: f32, n: usize) void {
    const y = t.height(x, z);
    var i: usize = 0;

    while (i < n) : (i += 1) {
        const fy = @as(f32, @floatFromInt(i));

        putY(b, e, x + if (i > 0) jit(b, 0.12) else 0, y + fy * 2.6, z + if (i > 0) jit(b, 0.12) else 0, yaw + if (i > 0) jit(b, 0.03) else 0);
    }
}

fn spaceport(b: *Builder) void {
    place(b, .pad, 0, 0, 0);
    const deck = t.height(0, 0) + 0.45;

    placeAt(b, .dropship, 0.5, deck, 1.4, 0, 1);
    b.solid(.{ .ramp = .{ .min = vec(-1.0, deck - 0.3, -10.6), .max = vec(2.0, deck + 2.1, -7.0), .rise = .pos_z } });

    for ([_][2]f32{ .{ -14, -4 }, .{ -13, 6 }, .{ 13, -6 }, .{ 14, 5 }, .{ -5, 14 }, .{ 6, 14 }, .{ -6, -14 }, .{ 5, -14 } }) |p| put(b, .beacon, p[0], p[1], 0);

    put(b, .console, 9.5, 10.5, -2.4);
    put(b, .cellrack, -10, 9.5, 0.8);
    put(b, .tankette, 11.5, -9.5, 2.3);
    put(b, .spool, -10.5, -9.5, 0.4);
    put(b, .hatch, 12.5, 2.5, 0);
    put(b, .hatch, -12.8, -1.5, 0);
    put(b, .lamp, 14.2, 11, -0.8);
    put(b, .lamp, -14.2, -11, 2.3);
    put(b, .crate, -8.6, -11.8, 0.3);
    put(b, .crate, -7.5, -12.6, 1.2);
    put(b, .drum, 10.4, -11.2, 0);
    put(b, .drum, 10.9, -12, 0);
}

fn hangar(b: *Builder) void {
    place(b, .hangar, 0, 50, pi);

    const fz: f32 = 50;

    put(b, .gen, -9, fz - 1, 0.1);
    put(b, .cellrack, -7.5, fz + 7.5, pi);
    put(b, .pallet, 8.5, fz + 6, 0.3);
    put(b, .pallet, 7, fz + 7.6, -0.2);
    put(b, .crate, 4, fz + 7.8, 0.1);
    put(b, .crate, 5.2, fz + 7.6, 0.4);
    putY(b, .crate, 4.5, t.height(4.5, fz + 7.7) + 1.05, fz + 7.7, 0.7);
    put(b, .console, -3, fz + 8.5, pi);
    put(b, .container_w, 8, fz - 2, hp + 0.05);
    put(b, .spool, -9.6, fz + 4, 0.2);
    put(b, .drum, -10.2, fz + 8.2, 0);
    put(b, .drum, -9.5, fz + 8.6, 0);
    put(b, .tankette, -5, fz - 4, 0.0);
    put(b, .lamp, -13.5, fz - 12.5, 0);
    put(b, .lamp, 13.5, fz - 12.5, 0);
    put(b, .barrier, -15.5, fz - 4, hp);
    put(b, .barrier, 15.5, fz - 4, hp);
    put(b, .sign, 11, 33, -0.3);
}

fn ops(b: *Builder) void {
    place(b, .ops, 28, 30, -2.4);
    put(b, .gen, 34.5, 25, 0.8);
    put(b, .antenna, 21, 36.5, 0);
    put(b, .crate, 33, 37, 0.2);
    put(b, .crate, 34.2, 36.4, 0.9);
    put(b, .barrier, 20, 22, 0.75);
    put(b, .lamp, 19, 27, 0);
}

fn reactor(b: *Builder) void {
    place(b, .reactor, 54, 6, 0);
    place(b, .tanks, 54, -24, hp);
    place(b, .piperack, 46, -9, hp);
    put(b, .tankette, 61, -9, hp);
    put(b, .tankette, 61, -14, hp + 0.04);
    put(b, .hatch, 44, 12, 0);
    put(b, .hatch, 63, 14, 0);
    put(b, .console, 46.5, 0, -hp);
    put(b, .cellrack, 62, 0, -hp);
    put(b, .drum, 42, -18, 0);
    put(b, .drum, 42.6, -18.8, 0);
    put(b, .drum, 41.5, -19.2, 0);
    put(b, .barrier, 41, 14, 0.2);
    put(b, .barrier, 39.5, -3, hp);
    put(b, .lamp, 41, 17, 0);
    put(b, .lamp, 63, -31, 0);

    var z: f32 = -32;

    while (z < 22) : (z += 4.1) put(b, .fence, 66.5, z, hp);

    put(b, .sign, 41, 22, -0.6);
}

fn habitat(b: *Builder) void {
    const hx: f32 = -48;
    const hz: f32 = 6;

    place(b, .habhub, hx, hz, 0);
    place(b, .walkway, hx + 8, hz, 0);
    place(b, .walkway, hx - 8, hz, 0);
    place(b, .walkway, hx, hz + 8, hp);
    place(b, .walkway, hx, hz - 8, hp);
    place(b, .habmod, hx + 17.4, hz, 0);
    place(b, .habmod, hx - 17.4, hz, pi);
    place(b, .habmod, hx, hz + 17.4, hp);
    place(b, .habmod, hx, hz - 17.4, -hp);
    put(b, .solar, hx - 13, hz + 13, 0.78);
    put(b, .solar, hx - 15, hz - 13, 2.36);
    put(b, .solar, hx + 13, hz + 14, -0.78);
    put(b, .gen, hx + 11, hz - 10, 0.4);
    put(b, .console, hx + 6.5, hz + 6.5, -0.8);
    put(b, .pallet, hx - 7.5, hz - 7.2, 0.2);
    put(b, .crate, hx + 7, hz - 7.2, 0.1);
    put(b, .crate, hx + 8, hz - 6.5, 0.7);
    put(b, .lamp, hx + 9.5, hz + 9.5, 0.8);
    put(b, .lamp, hx - 9.5, hz - 9.5, 0.8);
    put(b, .sign, -30, 12, 0.4);
}

fn yard(b: *Builder) void {
    place(b, .crane, -24, -50, 0);

    const cols = [_]K{ .container_r, .container_b, .container_w };
    const rows = [_][3]f32{ .{ -36, -44, 2 }, .{ -36, -51, 1 }, .{ -36, -58, 2 }, .{ -28.5, -44, 1 }, .{ -19.5, -58, 2 }, .{ -12, -44, 2 }, .{ -12, -51, 1 }, .{ -12, -58, 2 }, .{ -28.5, -58, 1 } };

    for (rows, 0..) |r, i| stack(b, cols[i % 3], r[0], r[1], hp + jit(b, 0.02), @intFromFloat(r[2]));

    put(b, .container_b, -22, -42.5, hp + 0.06);
    put(b, .crate, -23.5, -52, 0.2);
    put(b, .crate, -25, -53.4, 0.9);
    put(b, .pallet, -21, -54, 0.4);
    put(b, .spool, -27, -47, 1.2);
    put(b, .cellrack, -3.5, -48, hp);
    put(b, .lamp, -38, -38, 0);
    put(b, .lamp, -10, -38, 0);
    put(b, .barrier, -26, -36.5, 0.05);
    put(b, .barrier, -21.5, -36.5, -0.05);
    put(b, .sign, -6, -34, 0.5);
}

fn comms(b: *Builder) void {
    place(b, .mast, 50, -52, 0.3);
    place(b, .commshut, 43, -47, -0.3);
    put(b, .solar, 58, -42, -0.15);
    put(b, .solar, 58, -46.5, -0.15);
    put(b, .solar, 58, -51, -0.15);
    put(b, .antenna, 45, -56, 0);
    put(b, .antenna, 54, -59, 0);
    put(b, .gen, 40, -53, hp);

    var x: f32 = 36;

    while (x < 64) : (x += 4.1) put(b, .fence, x, -64, 0);
}

fn landing(b: *Builder) void {
    placeAt(b, .pad, 46, t.height(46, 44), 44, 0.4, 0.72);

    const y = t.height(46, 44) + 0.45 * 0.72;

    putY(b, .pallet, 44, y, 42, 0.2);
    putY(b, .pallet, 45.6, y, 41.4, 0.5);
    putY(b, .cellrack, 49, y, 47, -0.7);
    putY(b, .crate, 43.5, y, 47, 0.3);
    putY(b, .crate, 44.6, y, 47.8, 1.0);
    stack(b, .container_r, 58, 46, 0.1, 2);
    stack(b, .container_b, 57, 38, 0.05, 1);
    put(b, .lamp, 36, 52, 0);
    put(b, .lamp, 56, 33, 0);

    for ([_][2]f32{ .{ 37, 44 }, .{ 46, 35 }, .{ 55, 44 }, .{ 46, 53 } }) |p| put(b, .beacon, p[0], p[1], 0);
}

fn rocks(b: *Builder) void {
    const outcrop = [_][4]f32{ .{ -56, 52, 0.3, 1.6 }, .{ -64, 40, 1.4, 1.3 }, .{ -46, 62, 2.6, 1.1 }, .{ -66, 62, 0.8, 1.8 }, .{ 24, -56, 1.9, 1.2 }, .{ -22, 64, 0.6, 1.0 } };

    for (outcrop) |o| seat(b, .spire, o[0], o[1], o[2], o[3], 2.4, 0.5);

    const stones = [_][4]f32{
        .{ -50, 44, 0.4, 1.2 }, .{ -60, 48, 1.9, 1.0 }, .{ -40, 54, 2.2, 0.9 }, .{ -54, 30, 0.7, 1.1 },
        .{ -18, 24, 1.1, 0.9 }, .{ -24, 30, 2.4, 1.2 }, .{ 20, -20, 0.3, 1.0 }, .{ 26, -28, 1.7, 1.1 },
        .{ -30, -20, 2.9, 1.2 }, .{ -36, -26, 0.5, 0.9 }, .{ 22, 52, 0.9, 1.1 }, .{ 30, 60, 2.0, 1.0 },
        .{ 66, 30, 1.2, 1.0 }, .{ -66, -36, 0.2, 1.2 }, .{ -60, -60, 1.0, 1.1 }, .{ 10, -62, 2.6, 1.0 },
        .{ -6, 64, 0.7, 1.0 }, .{ 64, 62, 1.6, 0.9 },
    };

    for (stones, 0..) |s, i| {
        if (i % 3 == 0) seat(b, .crystal, s[0], s[1], s[2], s[3] * 1.3, 0.8, 0.1) else seat(b, .boulder, s[0], s[1], s[2], s[3], 1.2, 0.25);
    }

    const flora = [_][3]f32{ .{ -44, 48, 1.1 }, .{ -62, 30, 0.9 }, .{ -16, 36, 1.0 }, .{ 30, -22, 1.2 }, .{ 64, 22, 0.9 }, .{ -36, -40, 1.1 }, .{ 12, 58, 1.0 }, .{ -64, -26, 1.2 }, .{ 58, -64, 1.0 }, .{ 2, -66, 0.9 }, .{ -70, 4, 1.0 }, .{ 70, 52, 1.1 } };

    for (flora, 0..) |f, i| putS(b, .fungus, f[0], f[1], @as(f32, @floatFromInt(i)) * 1.7, f[2]);

    const shards = [_][3]f32{ .{ -52, 40, 1.4 }, .{ -40, 60, 1.1 }, .{ -68, 50, 1.6 }, .{ 20, 62, 1.2 }, .{ 66, -30, 1.3 }, .{ -20, -64, 1.2 }, .{ 40, 64, 1.0 }, .{ -66, -64, 1.5 } };

    for (shards, 0..) |f, i| seat(b, .crystal, f[0], f[1], @as(f32, @floatFromInt(i)) * 2.3, f[2], 0.8, 0.1);

    place(b, .arch, -40, 46, 0.5);
    b.putAt(kit.of(.skydome), vec(0, 0, 0), 0, 1);
    seat(b, .tether, 18, 104, 0.3, 1, 9, 0.4);

    var i: usize = 0;

    while (i < 40) : (i += 1) {
        const x = b.rng.range(-70, 70);
        const z = b.rng.range(-70, 70);

        if (paved(x, z) < 4) continue;

        putS(b, .pebbles, x, z, b.rng.range(0, 6.28), b.rng.range(0.8, 1.4));
    }

    const rim = [_][4]f32{
        .{ -36, 86, 0.2, 1.0 }, .{ 9, 90, 1.4, 1.2 }, .{ 54, 85, 2.8, 1.0 }, .{ 88, 45, 0.6, 1.1 },
        .{ 90, -9, 1.9, 1.2 }, .{ 86, -59, 0.9, 1.0 }, .{ 36, -90, 2.2, 1.2 }, .{ -18, -88, 0.4, 1.0 },
        .{ -68, -85, 1.6, 1.1 }, .{ -90, -36, 2.6, 1.2 }, .{ -88, 18, 0.1, 1.0 }, .{ -83, 68, 1.2, 1.1 },
    };

    for (rim) |r| seat(b, .mesa, r[0], r[1], r[2], r[3], 14, 3.0);

    const spires = [_][3]f32{ .{ -84, 50, 1.3 }, .{ 84, 12, 1.5 }, .{ 78, -84, 1.2 }, .{ -84, -70, 1.4 }, .{ 30, 86, 1.3 }, .{ -58, -84, 1.1 } };

    for (spires) |s| seat(b, .spire, s[0], s[1], b.rng.range(0, 6), s[2], 2.4, 0.6);
}

fn cover(b: *Builder) void {
    const spots = [_][3]f32{
        .{ -20, -14, 0.5 }, .{ -16, -22, 2.0 }, .{ 22, -6, 1.2 }, .{ 24, 10, 0.4 }, .{ -22, 18, 2.6 },
        .{ 18, -32, 0.9 }, .{ -40, -32, 1.6 }, .{ 30, -40, 0.2 }, .{ -30, 40, 1.1 }, .{ 14, 44, 2.2 },
        .{ -27, -4, 0.3 }, .{ -10, 27, 1.9 }, .{ 32, 14, 2.4 }, .{ -46, -26, 0.8 }, .{ 40, -36, 1.4 },
        .{ 26, 47, 0.6 }, .{ -24, 47, 2.1 }, .{ 8, -50, 1.0 }, .{ 30, -14, 0.2 }, .{ -62, -12, 1.7 },
    };

    for (spots, 0..) |s, i| {
        switch (i % 4) {
            0 => {
                put(b, .barrier, s[0], s[1], s[2]);
                put(b, .crate, s[0] + 1.6, s[1] + 1.2, s[2] + 0.3);
            },
            1 => {
                put(b, .pallet, s[0], s[1], s[2]);
                put(b, .drum, s[0] + 1.2, s[1] - 0.4, 0);
                put(b, .drum, s[0] + 1.5, s[1] + 0.4, 0);
            },
            2 => put(b, .container_w, s[0], s[1], s[2]),
            else => {
                put(b, .crate, s[0], s[1], s[2]);
                put(b, .crate, s[0] + 1.3, s[1] + 0.2, s[2] + 0.5);
                put(b, .barrier, s[0] - 1, s[1] - 2, s[2] + 1.2);
            },
        }
    }
}

fn build(b: *Builder) void {
    markings(b);
    spaceport(b);
    hangar(b);
    ops(b);
    reactor(b);
    habitat(b);
    yard(b);
    comms(b);
    landing(b);
    cover(b);
    rocks(b);
}
