const std = @import("std");

pub const size: usize = 256;
pub const layers: usize = 32;

fn hash(x: u32, y: u32, seed: u32) f32 {
    var h = x *% 374761393 +% y *% 668265263 +% seed *% 2246822519;

    h = (h ^ (h >> 13)) *% 1274126177;
    h ^= h >> 16;

    return @as(f32, @floatFromInt(h & 0xffff)) / 65535.0;
}

fn noise(u: f32, v: f32, period: u32, seed: u32) f32 {
    return noise2(u, v, period, period, seed);
}

fn noise2(u: f32, v: f32, pu: u32, pv: u32, seed: u32) f32 {
    const x = u * @as(f32, @floatFromInt(pu));
    const y = v * @as(f32, @floatFromInt(pv));
    const fx = @floor(x);
    const fy = @floor(y);
    const ix: u32 = @intCast(@mod(@as(i64, @intFromFloat(fx)), @as(i64, pu)));
    const iy: u32 = @intCast(@mod(@as(i64, @intFromFloat(fy)), @as(i64, pv)));
    const tx = x - fx;
    const ty = y - fy;
    const ux = tx * tx * (3 - 2 * tx);
    const uy = ty * ty * (3 - 2 * ty);
    const x0 = ix % pu;
    const y0 = iy % pv;
    const x1 = (ix + 1) % pu;
    const y1 = (iy + 1) % pv;
    const a = hash(x0, y0, seed);
    const b = hash(x1, y0, seed);
    const c = hash(x0, y1, seed);
    const d = hash(x1, y1, seed);
    const top = a + (b - a) * ux;
    const bottom = c + (d - c) * ux;

    return top + (bottom - top) * uy;
}

fn fbm(u: f32, v: f32, period: u32, octaves: u32, seed: u32) f32 {
    var sum: f32 = 0;
    var amp: f32 = 1;
    var total: f32 = 0;
    var p = period;

    for (0..octaves) |o| {
        sum += noise(u, v, p, seed + @as(u32, @intCast(o)) * 17) * amp;
        total += amp;
        amp *= 0.5;
        p *= 2;
    }

    return sum / total;
}

fn grain(ix: usize, iy: usize, seed: u32) f32 {
    return hash(@intCast(ix), @intCast(iy), seed) - 0.5;
}

fn soft(a: f32, b: f32, x: f32) f32 {
    const t = std.math.clamp((x - a) / (b - a), 0, 1);

    return t * t * (3 - 2 * t);
}

fn band(t: f32, w: f32) f32 {
    const d = @min(t, 1 - t);

    return 1 - std.math.clamp(d / w, 0, 1);
}

fn detail(u: f32, v: f32, ix: usize, iy: usize) f32 {
    _ = ix;
    _ = iy;

    return 0.5 + (fbm(u, v, 3, 4, 11) - 0.5) * 0.7;
}

fn plaster(u: f32, v: f32, ix: usize, iy: usize) f32 {
    var g: f32 = 0.5;

    g += (fbm(u, v, 2, 3, 21) - 0.5) * 0.08;
    g += (fbm(u, v, 8, 2, 23) - 0.5) * 0.03;
    g += grain(ix, iy, 25) * 0.025;

    const wear = fbm(u, v, 6, 3, 27);

    g += soft(0.75, 0.83, wear) * 0.03 - soft(0.72, 0.76, wear) * (1 - soft(0.78, 0.82, wear)) * 0.02;

    const drip = noise(u, 0, 14, 29);
    const run = noise2(u, v, 3, 2, 31);

    if (drip > 0.8 and run > 0.62) g -= (drip - 0.8) * 0.35 * (run - 0.62) * 4;

    return g;
}

fn tile(u: f32, v: f32, ix: usize, iy: usize) f32 {
    const rows: f32 = 4;
    const cols: f32 = 3;
    const y = v * rows;
    const row = @floor(y);
    const fy = y - row;
    const x = u * cols + @mod(row, 2) * 0.5;
    const col = @floor(x);
    const fx = x - col;
    const id = hash(@intFromFloat(@mod(col, cols)), @intFromFloat(row), 41);
    var g: f32 = 0.6 - fy * 0.2 + (id - 0.5) * 0.09;

    g -= band(fx, 0.05) * 0.14;
    if (fy > 0.88) g = 0.27 + (fy - 0.88) * 0.8;
    if (fy < 0.06) g += 0.08;
    g += (fbm(u, v, 4, 2, 43) - 0.5) * 0.06 + grain(ix, iy, 45) * 0.02;

    return g;
}

fn metal(u: f32, v: f32, ix: usize, iy: usize) f32 {
    const seams: f32 = 4;
    const x = u * seams;
    const fx = x - @floor(x);
    var g: f32 = 0.45 + (fx - 0.5) * 0.06;

    if (fx < 0.04) g = 0.58 else if (fx < 0.08) g = 0.33;
    g += (fbm(u, v, 3, 3, 51) - 0.5) * 0.08 + grain(ix, iy, 53) * 0.015;

    const rust = fbm(u, v, 5, 3, 55);

    if (rust > 0.68) g -= (rust - 0.68) * 0.6;

    return g;
}

fn wood(u: f32, v: f32, ix: usize, iy: usize) f32 {
    const boards: f32 = 5;
    const y = v * boards;
    const row = @floor(y);
    const fy = y - row;
    const id = hash(@intFromFloat(row), 0, 61);
    var g: f32 = 0.5 + (id - 0.5) * 0.12;

    g += (noise2(u, v, 3, 60, 63) - 0.5) * 0.1;
    g += (fbm(u, v, 4, 2, 65) - 0.5) * 0.05 + grain(ix, iy, 67) * 0.02;
    if (fy > 0.9) g = 0.3;
    if (fy < 0.06) g += 0.06;

    return g;
}

fn concrete(u: f32, v: f32, ix: usize, iy: usize) f32 {
    var g: f32 = 0.5 + (fbm(u, v, 2, 4, 71) - 0.5) * 0.14 + grain(ix, iy, 73) * 0.05;
    const x = u * 2 - @floor(u * 2);
    const y = v * 2 - @floor(v * 2);

    g -= (band(x, 0.012) + band(y, 0.012)) * 0.06;

    return g;
}

fn shutter(u: f32, v: f32, ix: usize, iy: usize) f32 {
    const y = v * 12;
    const fy = y - @floor(y);

    return 0.41 + (fy - 0.5) * 0.15 - band(fy, 0.08) * 0.08 + (fbm(u, v, 3, 2, 81) - 0.5) * 0.06 + grain(ix, iy, 83) * 0.015;
}

fn fabric(u: f32, v: f32, ix: usize, iy: usize) f32 {
    const weave = if ((ix / 2 + iy / 2) % 2 == 0) @as(f32, 0.015) else -0.015;

    return 0.52 + weave + (fbm(u, v, 3, 2, 91) - 0.5) * 0.08;
}

fn pane(u: f32, v: f32) f32 {
    var g: f32 = 0.46 + (fbm(u, v, 2, 2, 97) - 0.5) * 0.06;
    const dx = (u - 0.16) / 0.14;
    const dy = (v - 0.12) / 0.1;
    const spot = 1 - std.math.clamp(dx * dx + dy * dy, 0, 1);

    g += spot * spot * 0.1;

    return g;
}

fn shopglass(u: f32, v: f32, ix: usize, iy: usize) f32 {
    _ = ix;
    _ = iy;

    const row = @floor(v * 4);
    const fy = v * 4 - row;
    const col = @floor(u * 5);
    const fx = u * 5 - col;
    const id = hash(@intFromFloat(col), @intFromFloat(row), 101);

    if (fy > 0.84) return 0.3;

    if (fx > 0.1 and fx < 0.9 and fy > 0.3 and id > 0.3) return 0.5 + (id - 0.3) * 0.14;

    return pane(u, v) - 0.06;
}

fn winglass(u: f32, v: f32, ix: usize, iy: usize) f32 {
    _ = u;
    _ = ix;
    _ = iy;

    const slat = v * 9 - @floor(v * 9);

    return if (slat > 0.78) 0.48 else 0.6;
}

fn plainglass(u: f32, v: f32, ix: usize, iy: usize) f32 {
    _ = ix;
    _ = iy;

    if (u < 0.12 or u > 0.88) return 0.58 + (noise2(u, v, 9, 1, 111) - 0.5) * 0.06;

    return pane(u, v);
}

fn stone(u: f32, v: f32, ix: usize, iy: usize) f32 {
    var g: f32 = 0.5 + (fbm(u, v, 2, 3, 121) - 0.5) * 0.3;

    g += (fbm(u, v, 6, 2, 123) - 0.5) * 0.12;

    const s = hash(@intCast(ix), @intCast(iy), 125);

    if (s > 0.96) g += 0.07 else if (s < 0.03) g -= 0.07;
    g += grain(ix, iy, 127) * 0.04;

    const crack = @abs(fbm(u, v, 3, 3, 129) - 0.5);

    if (crack < 0.008) g -= 0.08 * (1 - crack / 0.008);

    const lichen = fbm(u, v, 4, 3, 131);

    if (lichen > 0.62) g -= (lichen - 0.62) * 0.45;

    return g;
}

fn paintmetal(u: f32, v: f32, ix: usize, iy: usize) f32 {
    var g: f32 = 0.5 + (fbm(u, v, 2, 3, 141) - 0.5) * 0.16;

    g += (fbm(u, v, 7, 2, 143) - 0.5) * 0.06 + grain(ix, iy, 145) * 0.025;

    const streak = noise2(u, v, 24, 2, 147);

    g -= std.math.clamp((streak - 0.6) * 0.25, 0, 0.04) * (1.2 - v);

    const chip = fbm(u, v, 8, 3, 149);

    g += soft(0.71, 0.735, chip) * (1 - soft(0.74, 0.765, chip)) * 0.03 - soft(0.74, 0.77, chip) * 0.05;

    return g;
}

const Cell = struct { d1: f32, d2: f32, id: f32, cx: f32, cy: f32 };

fn cellular(u: f32, v: f32, n: u32, seed: u32) Cell {
    const nf: f32 = @floatFromInt(n);
    const x = u * nf;
    const y = v * nf;
    const fx = @floor(x);
    const fy = @floor(y);
    var out: Cell = .{ .d1 = 9, .d2 = 9, .id = 0, .cx = 0, .cy = 0 };
    var oy: i32 = -1;

    while (oy <= 1) : (oy += 1) {
        var ox: i32 = -1;

        while (ox <= 1) : (ox += 1) {
            const gx = fx + @as(f32, @floatFromInt(ox));
            const gy = fy + @as(f32, @floatFromInt(oy));
            const wx: u32 = @intFromFloat(@mod(gx, nf));
            const wy: u32 = @intFromFloat(@mod(gy, nf));
            const px = gx + 0.15 + hash(wx, wy, seed) * 0.7;
            const py = gy + 0.15 + hash(wx, wy, seed + 1) * 0.7;
            const d = @sqrt((px - x) * (px - x) + (py - y) * (py - y));

            if (d < out.d1) {
                out.d2 = out.d1;
                out.d1 = d;
                out.id = hash(wx, wy, seed + 2);
                out.cx = px - x;
                out.cy = py - y;
            } else if (d < out.d2) out.d2 = d;
        }
    }

    return out;
}

fn wash(u: f32, v: f32, seed: u32) f32 {
    return (fbm(u, v, 2, 3, seed) - 0.5) * 0.1 + (fbm(u, v, 6, 2, seed + 3) - 0.5) * 0.04;
}

fn brick(u: f32, v: f32, ix: usize, iy: usize) f32 {
    const rows: f32 = 12;
    const cols: f32 = 4;
    const y = v * rows;
    const row = @floor(y);
    const fy = y - row;
    const x = u * cols + @mod(row, 2) * 0.5;
    const col = @floor(x);
    const fx = x - col;
    const id = hash(@intFromFloat(@mod(col, cols)), @intFromFloat(row), 151);
    const id2 = hash(@intFromFloat(@mod(col, cols)), @intFromFloat(row), 152);
    var g: f32 = 0.56 + (id - 0.5) * 0.16 + (id2 - 0.5) * 0.05;

    g += (noise2(u, v, 24, 48, 153) - 0.5) * 0.07 + grain(ix, iy, 155) * 0.05;
    if (fy > 0.82) g += 0.04 * (1 - (fy - 0.82) / 0.04);
    if (fy < 0.2) g -= (0.2 - fy) * 0.25;

    const mx = @min(fx, 1 - fx) * 4.2;
    const my = @min(fy, 1 - fy) * 1;

    if (mx < 0.05 or my < 0.07) g = 0.34 + grain(ix, iy, 157) * 0.06 + (fbm(u, v, 8, 2, 159) - 0.5) * 0.05;

    return g + wash(u, v, 161);
}

fn planks(u: f32, v: f32, ix: usize, iy: usize) f32 {
    const n: f32 = 6;
    const x = u * n;
    const col = @floor(x);
    const fx = x - col;
    const id = hash(@intFromFloat(@mod(col, n)), 0, 171);
    var g: f32 = 0.52 + (id - 0.5) * 0.14;

    g += (noise2(u, v, 96, 3, 173) - 0.5) * 0.12 + (noise2(u, v, 192, 6, 175) - 0.5) * 0.06;
    g += grain(ix, iy, 177) * 0.03;
    g -= (fbm(u, v, 3, 3, 179) - 0.5) * 0.12;

    const knot = cellular(u, v, 5, 181);

    if (knot.id > 0.8 and knot.d1 < 0.12) g -= (0.12 - knot.d1) * 1.2;

    if (fx < 0.035 or fx > 0.975) g = 0.24 + grain(ix, iy, 183) * 0.04;
    if (fx > 0.04 and fx < 0.1) g -= 0.03;

    const nail = @abs(fx - 0.5) < 0.05 and (@abs(v - 0.1) < 0.008 or @abs(v - 0.9) < 0.008);

    if (nail) g -= 0.12;

    return g;
}

fn adobe(u: f32, v: f32, ix: usize, iy: usize) f32 {
    var g: f32 = 0.52 + (fbm(u, v, 3, 4, 191) - 0.5) * 0.14;
    const sweep = noise2(u + noise(u, v, 4, 193) * 0.15, v, 3, 18, 195);

    g += (sweep - 0.5) * 0.06 + grain(ix, iy, 197) * 0.035;

    const bare = fbm(u, v, 4, 3, 199);

    if (bare > 0.64) {
        const y = v * 16;
        const row = @floor(y);
        const fy = y - row;
        const x = u * 6 + @mod(row, 2) * 0.5;
        const fx = x - @floor(x);
        const id = hash(@intFromFloat(@mod(@floor(x), 6)), @intFromFloat(row), 201);
        var b: f32 = 0.42 + (id - 0.5) * 0.1;

        if (fy < 0.1 or fx < 0.04) b = 0.33;

        g = std.math.lerp(g, b, std.math.clamp((bare - 0.64) * 14, 0, 1));
    }

    const crack = cellular(u, v, 7, 203);

    if (crack.d2 - crack.d1 < 0.025 and fbm(u, v, 3, 2, 204) > 0.6) g -= 0.07;

    return g;
}

fn corrugated(u: f32, v: f32, ix: usize, iy: usize) f32 {
    const ribs: f32 = 12;
    const ph = u * ribs * std.math.tau;
    var g: f32 = 0.5 + @sin(ph) * 0.09 + @sin(ph * 2) * 0.02;

    g += (fbm(u, v, 3, 3, 211) - 0.5) * 0.1 + grain(ix, iy, 213) * 0.02;

    const streak = noise2(u, v, 48, 3, 215);

    g -= std.math.clamp(streak - 0.55, 0, 0.3) * 0.35 * (1.1 - v);

    const rust = fbm(u, v, 5, 3, 217);

    if (rust > 0.66) g -= (rust - 0.66) * 0.7;
    if (u < 0.015 or u > 0.995) g -= 0.1;

    const fixing = (@abs(v - 0.08) < 0.01 or @abs(v - 0.92) < 0.01) and @mod(u * ribs * 0.5, 1) < 0.08;

    if (fixing) g += 0.08;

    return g;
}

fn strata(u: f32, v: f32, ix: usize, iy: usize) f32 {
    const warp = (fbm(u, v, 2, 3, 221) - 0.5) * 1.4;
    const y = v * 7 + warp;
    const bed = @floor(y);
    const fy = y - bed;
    const id = hash(@intFromFloat(@mod(bed, 7)), 0, 223);
    var g: f32 = 0.5 + (id - 0.5) * 0.2 + (fy - 0.5) * 0.1;

    g += (noise2(u, v, 32, 5, 225) - 0.5) * 0.07 + grain(ix, iy, 227) * 0.045;
    if (fy < 0.06) g -= 0.12 * (1 - fy / 0.06);

    const jx = u * 9 + (noise2(u, v, 3, 8, 229) - 0.5) * 0.5;
    const joint = @abs(jx - @floor(jx) - 0.5);

    if (joint > 0.485 and hash(@intFromFloat(@mod(@floor(jx), 9)), @intFromFloat(@mod(bed, 7)), 230) > 0.5) g -= 0.08;

    return g + (fbm(u, v, 4, 3, 231) - 0.5) * 0.08;
}

fn snow(u: f32, v: f32, ix: usize, iy: usize) f32 {
    var g: f32 = 0.5 + (fbm(u, v, 2, 4, 241) - 0.5) * 0.08;
    const ripple = @sin((v * 9 + fbm(u, v, 3, 3, 243) * 3) * std.math.tau);

    g += ripple * 0.012 + grain(ix, iy, 245) * 0.02;

    if (hash(@intCast(ix), @intCast(iy), 247) > 0.993) g += 0.06;

    return g;
}

fn shingle(u: f32, v: f32, ix: usize, iy: usize) f32 {
    const rows: f32 = 8;
    const y = v * rows;
    const row = @floor(y);
    const fy = y - row;
    const shift = hash(@intFromFloat(row), 0, 251);
    const x = u * 3 + shift;
    const col = @floor(x);
    const fx = x - col;
    const id = hash(@intFromFloat(@mod(col, 3)), @intFromFloat(row), 253);
    var g: f32 = 0.52 + (id - 0.5) * 0.14 + fy * 0.08;

    g += grain(ix, iy, 255) * 0.07 + (fbm(u, v, 6, 2, 257) - 0.5) * 0.06;
    if (fy < 0.12) g -= (0.12 - fy) * 1.6;
    if (fx < 0.03 and fy > 0.12) g = 0.3;

    return g + wash(u, v, 259);
}

fn canvas(u: f32, v: f32, ix: usize, iy: usize) f32 {
    const weave: f32 = if ((ix + iy) % 2 == 0) 0.018 else -0.018;
    var g: f32 = 0.52 + weave + grain(ix, iy, 261) * 0.02;
    const crease = noise2(u + noise(u, v, 3, 262) * 0.2, v, 5, 5, 263);

    g += (crease - 0.5) * 0.12;

    const stain = fbm(u, v, 3, 3, 265);

    if (stain > 0.62) g -= (stain - 0.62) * 0.4;
    if (@abs(v - 0.5) < 0.012 or @abs(v - 0.535) < 0.004) g -= 0.06;

    return g + (fbm(u, v, 2, 2, 267) - 0.5) * 0.06;
}

fn rock(u: f32, v: f32, ix: usize, iy: usize) f32 {
    const c = cellular(u, v, 6, 271);
    const k = cellular(u, v, 15, 273);
    const dir = c.id * std.math.tau;
    var g: f32 = 0.5 + (c.id - 0.5) * 0.12 + (c.cx * @cos(dir) + c.cy * @sin(dir)) * 0.16;

    g += (k.cx * 0.6 - k.cy) * 0.06;
    g += (fbm(u, v, 4, 3, 275) - 0.5) * 0.1 + grain(ix, iy, 277) * 0.04;

    const edge = c.d2 - c.d1;

    if (edge < 0.06) g -= (0.06 - edge) * 2.2;

    const lichen = fbm(u, v, 5, 3, 279);

    if (lichen > 0.64) g -= (lichen - 0.64) * 0.5;

    return g;
}

fn cinder(u: f32, v: f32, ix: usize, iy: usize) f32 {
    const rows: f32 = 6;
    const cols: f32 = 3;
    const y = v * rows;
    const row = @floor(y);
    const fy = y - row;
    const x = u * cols + @mod(row, 2) * 0.5;
    const col = @floor(x);
    const fx = x - col;
    const id = hash(@intFromFloat(@mod(col, cols)), @intFromFloat(row), 281);
    var g: f32 = 0.54 + (id - 0.5) * 0.08;

    g += grain(ix, iy, 283) * 0.08 + (noise(u, v, 40, 285) - 0.5) * 0.06;
    if (hash(@intCast(ix), @intCast(iy), 287) > 0.97) g -= 0.1;
    if (fy > 0.9) g += 0.03;
    if (fy < 0.12) g -= (0.12 - fy) * 0.4;
    if (fx < 0.02 or fy < 0.04) g = 0.38 + grain(ix, iy, 289) * 0.04;

    return g + wash(u, v, 291);
}

fn osb(u: f32, v: f32, ix: usize, iy: usize) f32 {
    var g: f32 = 0.5;
    var k: u32 = 0;

    while (k < 3) : (k += 1) {
        const off = @as(f32, @floatFromInt(k)) * 0.37;
        const cx = @floor(u * 18 + off + noise(u, v, 12, 301 + k) * 1.2);
        const cy = @floor(v * 44 + off * 2 + noise(u, v, 12, 305 + k) * 1.5);
        const id = hash(@intFromFloat(@mod(cx, 18)), @intFromFloat(@mod(cy, 44)), 309 + k);

        g += (id - 0.5) * 0.08;
    }

    g += grain(ix, iy, 313) * 0.03 + (fbm(u, v, 3, 2, 315) - 0.5) * 0.06;
    if (u < 0.01 or v < 0.01) g -= 0.12;

    return g;
}

fn rustplate(u: f32, v: f32, ix: usize, iy: usize) f32 {
    const px = u * 2 - @floor(u * 2);
    const py = v * 2 - @floor(v * 2);
    const id = hash(@intFromFloat(@floor(u * 2)), @intFromFloat(@floor(v * 2)), 321);
    var g: f32 = 0.52 + (id - 0.5) * 0.08 + (fbm(u, v, 3, 3, 323) - 0.5) * 0.1;

    g += grain(ix, iy, 325) * 0.025;

    const rust = fbm(u, v, 6, 4, 327);

    if (rust > 0.6) g -= (rust - 0.6) * 0.3;

    const streak = noise2(u, v, 40, 2, 329);

    g -= std.math.clamp(streak - 0.6, 0, 0.3) * 0.3 * (1 - py);

    const seam = @min(px, 1 - px) < 0.012 or @min(py, 1 - py) < 0.012;

    if (seam) g -= 0.12;

    const rx = @mod(u * 2 * 10, 1);
    const ry = @mod(v * 2 * 10, 1);
    const near_x = @min(px, 1 - px) < 0.05 and @abs(ry - 0.5) < 0.12 and @abs(@min(px, 1 - px) - 0.032) < 0.012;
    const near_y = @min(py, 1 - py) < 0.05 and @abs(rx - 0.5) < 0.12 and @abs(@min(py, 1 - py) - 0.032) < 0.012;

    if (near_x or near_y) g += 0.09;

    return g;
}

fn barrel(u: f32, v: f32, ix: usize, iy: usize) f32 {
    const cols: f32 = 7;
    const rows: f32 = 4;
    const x = u * cols;
    const col = @floor(x);
    const fx = x - col;
    const y = v * rows;
    const row = @floor(y);
    const fy = y - row;
    const id = hash(@intFromFloat(@mod(col, cols)), @intFromFloat(row), 331);
    const cap = @mod(col, 2) == 0;
    const round = @sin(fx * std.math.pi);
    var g: f32 = (if (cap) 0.44 + round * 0.2 else 0.4 + round * 0.08) + (id - 0.5) * 0.12;

    g += fy * 0.06 + grain(ix, iy, 333) * 0.04 + (fbm(u, v, 5, 2, 335) - 0.5) * 0.06;
    if (fy < 0.1) g -= (0.1 - fy) * 1.8;
    if (fx < 0.04 or fx > 0.96) g -= 0.06;

    const lichen = fbm(u, v, 4, 3, 337);

    if (lichen > 0.66) g -= (lichen - 0.66) * 0.4;

    return g;
}

fn logs(u: f32, v: f32, ix: usize, iy: usize) f32 {
    const n: f32 = 5;
    const y = v * n;
    const row = @floor(y);
    const fy = y - row;
    const id = hash(@intFromFloat(@mod(row, n)), 0, 341);
    const round = std.math.pow(f32, @sin(fy * std.math.pi), 0.6);
    var g: f32 = 0.3 + round * 0.3 + (id - 0.5) * 0.1;

    g += (noise2(u, v, 3, 120, 343) - 0.5) * 0.1 + grain(ix, iy, 345) * 0.03;

    const cx = u * 3 + noise2(u, v, 2, 10, 347) * 0.3;
    const check = @abs(fy - 0.35 - hash(@intFromFloat(@mod(@floor(cx), 3)), @intFromFloat(@mod(row, n)), 348) * 0.3);

    if (check < 0.012 and @mod(cx, 1) < 0.7) g -= 0.08;
    if (fy < 0.05 or fy > 0.95) g = 0.2 + grain(ix, iy, 349) * 0.05;

    return g + wash(u, v, 351);
}

fn stucco(u: f32, v: f32, ix: usize, iy: usize) f32 {
    var g: f32 = 0.5 + (fbm(u, v, 2, 3, 361) - 0.5) * 0.08;
    g += (noise2(u + noise(u, v, 6, 363) * 0.3, v, 4, 26, 365) - 0.5) * 0.03;
    g += grain(ix, iy, 367) * 0.025 + (noise(u, v, 64, 369) - 0.5) * 0.025;

    const drip = noise(u, 0, 18, 371);
    const run = noise2(u, v, 3, 2, 373);

    if (drip > 0.78 and run > 0.6) g -= (drip - 0.78) * 0.15 * (run - 0.6) * 4;

    return g;
}

fn flagstone(u: f32, v: f32, ix: usize, iy: usize) f32 {
    const c = cellular(u, v, 5, 381);
    var g: f32 = 0.54 + (c.id - 0.5) * 0.16 + (fbm(u, v, 6, 3, 383) - 0.5) * 0.08;

    g += grain(ix, iy, 385) * 0.04 + (c.cx - c.cy) * 0.05;

    const edge = c.d2 - c.d1;

    if (edge < 0.08) g = std.math.lerp(0.32 + grain(ix, iy, 387) * 0.05, g, std.math.clamp(edge / 0.08, 0, 1) * std.math.clamp(edge / 0.08, 0, 1));

    return g;
}

fn woodgrain(u: f32, v: f32, ix: usize, iy: usize) f32 {
    const warp = (noise(u, v, 3, 391) - 0.5) * 0.08;
    var g: f32 = 0.5 + (noise2(u, v + warp, 2, 5, 393) - 0.5) * 0.1;

    g += (noise2(u, v + warp, 3, 64, 395) - 0.5) * 0.1 + (noise2(u, v + warp, 6, 160, 397) - 0.5) * 0.05;
    g += grain(ix, iy, 399) * 0.02;

    const knot = cellular(u, v, 4, 401);
    const kx = knot.cx * 0.45;
    const kd = @sqrt(kx * kx + knot.cy * knot.cy);

    if (knot.id > 0.72) g -= (1 - soft(0.02, 0.1, kd)) * 0.14;

    const cy = v * 9 + (noise(u, v, 3, 403) - 0.5) * 0.6;
    const check = @abs(cy - @floor(cy) - 0.5);

    g -= (1 - soft(0.0, 0.012, check)) * soft(0.6, 0.75, noise2(u, v, 6, 9, 405)) * 0.08;

    return g;
}

fn endgrain(u: f32, v: f32, ix: usize, iy: usize) f32 {
    const c = cellular(u, v, 2, 411);
    const r = c.d1 * (1 + (noise(u, v, 6, 413) - 0.5) * 0.15);
    const rings = @sin(r * 90 + c.id * 6);
    var g: f32 = 0.52 + rings * 0.035 - (1 - soft(0.0, 0.18, r)) * 0.08;
    const a = std.math.atan2(c.cy, c.cx);
    const crack = @abs(@sin(a * 1.5 + c.id * 9));

    if (crack < 0.03 and r < 0.3) g -= 0.1;

    g += grain(ix, iy, 415) * 0.03 + (fbm(u, v, 4, 2, 417) - 0.5) * 0.06;
    g = std.math.lerp(g, 0.3 + (fbm(u, v, 8, 3, 419) - 0.5) * 0.14, soft(0.38, 0.44, r));

    return g;
}

fn precast(u: f32, v: f32, ix: usize, iy: usize) f32 {
    var g: f32 = 0.52 + (fbm(u, v, 2, 3, 421) - 0.5) * 0.08 + grain(ix, iy, 423) * 0.035;

    g += (noise(u, v, 48, 425) - 0.5) * 0.03;

    const fy = v * 2 - @floor(v * 2);
    const fx = u - @floor(u);
    const streak = noise2(u, v, 20, 2, 427);
    const below = 1 - fy;

    g -= soft(0.45, 0.8, streak) * soft(0.3, 1.0, below) * 0.05;

    const bolt = cellular(u, v, 3, 429);

    if (bolt.id > 0.5) g -= (1 - soft(0.0, 0.06, @abs(bolt.cx) * 4)) * soft(-0.3, 0.0, bolt.cy) * (1 - soft(0.0, 0.25, -bolt.cy)) * 0.05;

    if (fy < 0.012 or fx < 0.006) g = 0.3 + grain(ix, iy, 431) * 0.03;
    if (fy > 0.012 and fy < 0.025) g -= 0.04;

    return g;
}

const Painter = *const fn (f32, f32, usize, usize) f32;

const painters = [layers]Painter{ detail, plaster, tile, metal, wood, concrete, shutter, fabric, shopglass, winglass, plainglass, woodgrain, endgrain, precast, stone, paintmetal, brick, planks, adobe, corrugated, strata, snow, shingle, canvas, rock, cinder, osb, rustplate, barrel, logs, stucco, flagstone };

const centred = [layers]bool{ false, false, false, false, false, false, false, false, false, false, false, true, true, true, false, false, true, true, true, true, true, true, true, true, true, true, true, true, true, true, true, true };

pub fn paint(pixels: []u8) void {
    const n = size * size;
    var values: [size * size]f32 = undefined;

    for (painters, 0..) |p, l| {
        const layer = pixels[l * n ..][0..n];
        var sum: f32 = 0;

        for (0..size) |iy| {
            for (0..size) |ix| {
                const u = (@as(f32, @floatFromInt(ix)) + 0.5) / @as(f32, @floatFromInt(size));
                const v = (@as(f32, @floatFromInt(iy)) + 0.5) / @as(f32, @floatFromInt(size));
                const g = p(u, v, ix, iy);

                values[iy * size + ix] = g;
                sum += g;
            }
        }

        const shift: f32 = if (centred[l]) 0.5 - sum / @as(f32, @floatFromInt(n)) else 0;

        for (values, 0..) |g, i| layer[i] = @intFromFloat(std.math.clamp(g + shift, 0, 1) * 255);
    }
}
