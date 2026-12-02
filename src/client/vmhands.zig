const std = @import("std");
const rl = @import("raylib");
const rlgl = @import("rlgl");
const shared = @import("shared");
const gfx = @import("gfx.zig");
const mesh = @import("mesh.zig");
const assets = @import("assets.zig");
const etc = @import("etc.zig");
const gunmag = @import("gunmag.zig");
const settings = @import("settings.zig");
const soldier = @import("soldier.zig");

const weapons = shared.weapons;
const Vec3 = shared.math.Vec3;

pub const Pose = enum { grip_r, guard_l, cup_l, fist_r, mag_l, grip_low_r, vgrip_low_l, vgrip_l };

pub const model_rake: f32 = 16.0 * std.math.pi / 180.0;

pub const Hold = struct {
    grip: Vec3,
    rake: f32,
    fore: Vec3,
    vertical: bool = false,
    fore_rake: f32 = model_rake,
};

pub var holds: [weapons.count]?Hold = @splat(null);
pub var log = false;

const files = [_][:0]const u8{ "characters/vmhand_grip_r.glb", "characters/vmhand_guard_l.glb", "characters/vmhand_cup_l.glb", "characters/vmhand_fist_r.glb", "characters/vmhand_mag_l.glb", "characters/vmhand_grip_low_r.glb", "characters/vmhand_vgrip_low_l.glb", "characters/vmhand_vgrip_l.glb" };
const pose_count = files.len;

var models: [pose_count]rl.Model = undefined;
var state: enum { untried, ready, missing } = .untried;
var look: ?usize = null;
var texture: ?rl.Texture2D = null;

fn load() bool {
    switch (state) {
        .ready => return true,
        .missing => return false,
        .untried => {},
    }

    state = .missing;

    for (files, 0..) |name, i| {
        var buf: [512]u8 = undefined;
        const path = assets.file(&buf, name);

        if (!assets.exists(path)) return false;

        const model = rl.LoadModel(path.ptr);

        if (model.meshCount == 0) return false;

        mesh.dropCpu(model);
        models[i] = model;
    }

    state = .ready;

    return true;
}

fn loadTexture(name: []const u8) ?rl.Texture2D {
    var sub: [128]u8 = undefined;
    var buf: [512]u8 = undefined;

    if (assets.mobile) {
        const file = std.fmt.bufPrint(&sub, "characters/vmhands_{s}.etc", .{name}) catch return null;
        const path = assets.file(&buf, file);

        if (assets.exists(path)) return etc.load(path);
    }

    const file = std.fmt.bufPrint(&sub, "characters/vmhands_{s}.jpg", .{name}) catch return null;
    const path = assets.file(&buf, file);

    if (!assets.exists(path)) return null;

    var t = rl.LoadTexture(path.ptr);

    if (t.id == 0) return null;

    rl.GenTextureMipmaps(&t);
    rl.SetTextureFilter(t, rl.TEXTURE_FILTER_TRILINEAR);

    return t;
}

fn dress() void {
    const want = @min(settings.character, soldier.looks.len - 1);

    if (look == want) return;

    look = want;

    if (texture) |t| rl.UnloadTexture(t);

    texture = loadTexture(soldier.looks[want]);

    const fallback: rl.Texture2D = .{ .id = rlgl.rlGetTextureIdDefault(), .width = 1, .height = 1, .mipmaps = 1, .format = rl.PIXELFORMAT_UNCOMPRESSED_R8G8B8A8 };

    for (&models) |*m| {
        for (m.materials[0..@intCast(m.materialCount)]) |*mat| mat.maps[rl.MATERIAL_MAP_ALBEDO].texture = texture orelse fallback;
    }
}

pub fn draw(r: *gfx.Renderer, pose: Pose, transform: rl.Matrix) bool {
    if (!load()) return false;

    dress();
    r.drawModel(models[@intFromEnum(pose)], transform);

    return true;
}

const slices = 96;

const Window = struct { name: []const u8, from: f32, to: f32 };

const windows = [_]Window{
    .{ .name = "Hunter", .from = 0.5, .to = 0.65 },
};

fn isMag(m: rl.Mesh, mag: ?gunmag.Mag) bool {
    const g = mag orelse return false;

    for (g.part.meshes[0..@intCast(g.part.meshCount)]) |p| {
        if (p.vertices == m.vertices) return true;
    }

    return false;
}

fn sliceOf(z: f32, box: rl.BoundingBox) usize {
    const t = (z - box.min.z) / @max(box.max.z - box.min.z, 1e-4);

    return @intFromFloat(std.math.clamp(t * slices, 0, slices - 1));
}

fn zOf(k: usize, box: rl.BoundingBox) f32 {
    return box.min.z + (@as(f32, @floatFromInt(k)) + 0.5) / slices * (box.max.z - box.min.z);
}

fn corner(m: rl.Mesh, t: usize, k: usize) Vec3 {
    const i: usize = if (m.indices != null) m.indices[t * 3 + k] else t * 3 + k;

    return .{ .x = m.vertices[i * 3], .y = m.vertices[i * 3 + 1], .z = m.vertices[i * 3 + 2] };
}

fn visit(body: rl.Model, mag: ?gunmag.Mag, step: f32, ctx: anytype) void {
    for (body.meshes[0..@intCast(body.meshCount)]) |m| {
        if (m.vertices == null or isMag(m, mag)) continue;

        const v = m.vertices[0..@intCast(m.vertexCount * 3)];
        var i: usize = 0;

        while (i < v.len) : (i += 3) ctx.add(.{ .x = v[i], .y = v[i + 1], .z = v[i + 2] });

        for (0..@intCast(m.triangleCount)) |t| {
            const a = corner(m, t, 0);
            const b = corner(m, t, 1);
            const c = corner(m, t, 2);
            const edge = @max(b.sub(a).length(), @max(c.sub(b).length(), a.sub(c).length()));
            const n: usize = @intFromFloat(@min(16, @ceil(edge / step)));

            if (n < 2) continue;

            const nf: f32 = @floatFromInt(n);

            for (0..n + 1) |ii| {
                for (0..n + 1 - ii) |jj| {
                    const u = @as(f32, @floatFromInt(ii)) / nf;
                    const w = @as(f32, @floatFromInt(jj)) / nf;

                    ctx.add(a.add(b.sub(a).scale(u)).add(c.sub(a).scale(w)));
                }
            }
        }
    }
}

const Span = struct {
    mid_y: f32,
    lo: f32 = 1e9,
    hi: f32 = -1e9,

    fn add(s: *Span, p: Vec3) void {
        if (p.y <= s.mid_y) return;

        s.lo = @min(s.lo, p.x);
        s.hi = @max(s.hi, p.x);
    }
};

const Profile = struct {
    box: rl.BoundingBox,
    xc: f32,
    low: [slices]f32 = @splat(1e9),

    fn add(s: *Profile, p: Vec3) void {
        if (@abs(p.x - s.xc) > 0.04) return;

        const k = sliceOf(p.z, s.box);

        s.low[k] = @min(s.low[k], p.y);
    }
};

const Width = struct {
    box: rl.BoundingBox,
    xc: f32,
    low: *const [slices]f32,
    wide: [slices]f32 = @splat(0),

    fn add(s: *Width, p: Vec3) void {
        if (@abs(p.x - s.xc) > 0.04) return;

        const k = sliceOf(p.z, s.box);

        if (p.y <= s.low[k] + 0.025) s.wide[k] = @max(s.wide[k], @abs(p.x - s.xc));
    }
};

const Rear = struct {
    xc: f32,
    y: f32,
    z0: f32,
    z1: f32,
    best: ?f32 = null,

    fn add(s: *Rear, p: Vec3) void {
        if (@abs(p.x - s.xc) > 0.04 or @abs(p.y - s.y) > 0.007 or p.z < s.z0 or p.z > s.z1) return;

        s.best = @max(s.best orelse p.z, p.z);
    }
};

fn rearEdge(body: rl.Model, mag: ?gunmag.Mag, step: f32, xc: f32, y: f32, z0: f32, z1: f32) ?f32 {
    var r: Rear = .{ .xc = xc, .y = y, .z0 = z0, .z1 = z1 };

    visit(body, mag, step, &r);

    return r.best;
}

const Fixed = struct { name: []const u8, hold: Hold };

const fixed = [_]Fixed{
    .{ .name = "Nine", .hold = .{ .grip = .{ .x = 0, .y = 0.022, .z = -0.024 }, .rake = 0.33, .fore = .{ .x = 0, .y = 0.022, .z = -0.124 } } },
    .{ .name = "Hand Cannon", .hold = .{ .grip = .{ .x = 0, .y = 0.022, .z = -0.026 }, .rake = 0.33, .fore = .{ .x = 0, .y = 0.022, .z = -0.126 } } },
    .{ .name = "Wheelgun", .hold = .{ .grip = .{ .x = 0, .y = 0.006, .z = -0.022 }, .rake = 0.42, .fore = .{ .x = 0, .y = 0.006, .z = -0.122 } } },
    .{ .name = "Buzz", .hold = .{ .grip = .{ .x = 0, .y = 0.012, .z = -0.245 }, .rake = 0.5, .fore = .{ .x = 0, .y = 0.040, .z = -0.440 } } },
    .{ .name = "Whip", .hold = .{ .grip = .{ .x = 0.004, .y = 0.075, .z = -0.237 }, .rake = 0.32, .fore = .{ .x = 0.006, .y = 0.035, .z = -0.478 }, .vertical = true, .fore_rake = 0 } },
    .{ .name = "Hornet", .hold = .{ .grip = .{ .x = 0, .y = 0.038, .z = -0.128 }, .rake = 0.02, .fore = .{ .x = 0, .y = 0.042, .z = -0.290 } } },
    .{ .name = "Tri-Shot", .hold = .{ .grip = .{ .x = -0.003, .y = -0.012, .z = -0.312 }, .rake = 0.55, .fore = .{ .x = -0.006, .y = 0.005, .z = -0.560 } } },
    .{ .name = "Liner", .hold = .{ .grip = .{ .x = 0, .y = 0, .z = -0.292 }, .rake = 0.38, .fore = .{ .x = 0, .y = 0.022, .z = -0.550 } } },
    .{ .name = "Brick", .hold = .{ .grip = .{ .x = -0.007, .y = 0.030, .z = -0.260 }, .rake = 0.28, .fore = .{ .x = -0.009, .y = 0.058, .z = -0.550 } } },
    .{ .name = "Relic", .hold = .{ .grip = .{ .x = 0, .y = 0.042, .z = -0.265 }, .rake = 0.5, .fore = .{ .x = 0, .y = 0.083, .z = -0.550 } } },
    .{ .name = "Marksman", .hold = .{ .grip = .{ .x = -0.003, .y = 0, .z = -0.160 }, .rake = 0.32, .fore = .{ .x = -0.003, .y = 0.010, .z = -0.520 } } },
    .{ .name = "Tapper", .hold = .{ .grip = .{ .x = -0.004, .y = -0.008, .z = -0.140 }, .rake = 0.52, .fore = .{ .x = -0.004, .y = 0, .z = -0.500 } } },
    .{ .name = "Hush", .hold = .{ .grip = .{ .x = -0.009, .y = 0.012, .z = -0.310 }, .rake = 0.3, .fore = .{ .x = -0.011, .y = 0.020, .z = -0.540 } } },
    .{ .name = "Ranger", .hold = .{ .grip = .{ .x = -0.005, .y = 0, .z = -0.258 }, .rake = 0.2, .fore = .{ .x = -0.006, .y = 0.012, .z = -0.600 } } },
    .{ .name = "Longshot", .hold = .{ .grip = .{ .x = 0, .y = 0, .z = -0.300 }, .rake = 0.25, .fore = .{ .x = 0, .y = 0.028, .z = -0.620 } } },
    .{ .name = "Scatter", .hold = .{ .grip = .{ .x = 0, .y = 0.012, .z = -0.27 }, .rake = 0.45, .fore = .{ .x = 0, .y = 0.018, .z = -0.620 } } },
    .{ .name = "Breacher", .hold = .{ .grip = .{ .x = -0.008, .y = 0, .z = -0.270 }, .rake = 0.38, .fore = .{ .x = -0.008, .y = 0.010, .z = -0.610 } } },
    .{ .name = "Barrel Roll", .hold = .{ .grip = .{ .x = 0.008, .y = 0.032, .z = -0.280 }, .rake = 0.3, .fore = .{ .x = 0.008, .y = 0.022, .z = -0.715 }, .vertical = true, .fore_rake = 0 } },
    .{ .name = "Anchor", .hold = .{ .grip = .{ .x = -0.017, .y = -0.035, .z = -0.260 }, .rake = 0.35, .fore = .{ .x = 0.035, .y = -0.045, .z = -0.550 } } },
    .{ .name = "Chatter", .hold = .{ .grip = .{ .x = 0.005, .y = -0.006, .z = -0.305 }, .rake = 0.45, .fore = .{ .x = 0.005, .y = -0.022, .z = -0.580 } } },
    .{ .name = "Spinner", .hold = .{ .grip = .{ .x = -0.015, .y = 0.035, .z = -0.235 }, .rake = 0.25, .fore = .{ .x = -0.014, .y = 0.025, .z = -0.560 }, .vertical = true, .fore_rake = 0 } },
    .{ .name = "Farsight", .hold = .{ .grip = .{ .y = 0.004, .z = -0.29 }, .rake = 0.1, .fore = .{ .y = 0.004, .z = -0.66 } } },
    .{ .name = "Static", .hold = .{ .grip = .{ .x = 0, .y = 0, .z = -0.17 }, .rake = 0.12, .fore = .{ .x = 0, .y = 0.006, .z = -0.325 } } },
};

const Foregrip = struct { name: []const u8, at: Vec3, rake: f32 };

const foregrips = [_]Foregrip{
    .{ .name = "Scout Carbine", .at = .{ .y = 0.003, .z = -0.416 }, .rake = 0 },
};

pub fn measure(weapon: usize, body: rl.Model, box: rl.BoundingBox, spec: weapons.Spec, mag: ?gunmag.Mag) void {
    measureGrip(weapon, body, box, spec, mag);

    const h = if (holds[weapon]) |*held| held else return;

    for (foregrips) |f| {
        if (!std.mem.eql(u8, f.name, spec.name)) continue;

        h.fore = .{ .x = h.grip.x, .y = f.at.y, .z = f.at.z };
        h.vertical = true;
        h.fore_rake = f.rake;
    }
}

fn measureGrip(weapon: usize, body: rl.Model, box: rl.BoundingBox, spec: weapons.Spec, mag: ?gunmag.Mag) void {
    if (spec.class == .melee) return;

    for (fixed) |f| {
        if (!std.mem.eql(u8, f.name, spec.name)) continue;

        holds[weapon] = f.hold;

        return;
    }

    const len = box.max.z - box.min.z;

    if (len < 0.05) return;

    const step = len / slices;
    var span_x: Span = .{ .mid_y = (box.min.y + box.max.y) / 2 };

    visit(body, mag, step, &span_x);

    const xc = if (span_x.hi > span_x.lo) (span_x.lo + span_x.hi) / 2 else 0;
    var profile: Profile = .{ .box = box, .xc = xc };

    visit(body, mag, step, &profile);

    const low = &profile.low;
    const pistol = spec.class == .pistol;
    var from: usize = if (pistol) slices * 3 / 10 else slices / 4;
    var to: usize = if (pistol) slices else slices * 82 / 100;

    for (windows) |w| {
        if (!std.mem.eql(u8, w.name, spec.name)) continue;

        from = @intFromFloat(w.from * slices);
        to = @intFromFloat(w.to * slices);
    }

    var width: Width = .{ .box = box, .xc = xc, .low = low };

    visit(body, mag, step, &width);

    const wide = &width.wide;

    var narrow: ?usize = null;
    var any = from;

    for (from..to) |k| {
        if (low[k] < low[any]) any = k;

        if (wide[k] > 0.026) continue;

        if (narrow == null or low[k] < low[narrow.?]) narrow = k;
    }

    const deepest = narrow orelse any;
    const bottom = low[deepest];

    if (bottom > 1e8) {
        if (log) std.debug.print("HOLD {s} no vertices\n", .{spec.name});

        return;
    }

    var top: f32 = -1e9;
    const reach: usize = @intFromFloat(@min(24.0, 0.06 / len * slices));

    for (deepest -| reach..@min(slices, deepest + reach + 1)) |k| {
        if (low[k] < 1e8) top = @max(top, low[k]);
    }

    top = std.math.clamp(top, bottom + 0.05, bottom + 0.11);

    const span = top - bottom;
    const hi_y = top - span * 0.35;
    const lo_y = bottom + span * 0.2;
    const cut = top - span * 0.2;
    var first = deepest;
    var last = deepest;

    while (first > from and low[first - 1] <= cut) first -= 1;

    while (last + 1 < to and low[last + 1] <= cut) last += 1;

    const za = zOf(first, box) - step;
    const zb = zOf(last, box) + step;
    const hi_z = rearEdge(body, mag, step, xc, hi_y, za, zb) orelse zOf(last, box);
    const lo_z = rearEdge(body, mag, step, xc, lo_y, za, zb) orelse zOf(last, box);
    const rake = std.math.clamp(std.math.atan2(lo_z - hi_z, hi_y - lo_y), -0.05, 0.6);
    const back = hi_z + (hi_z - lo_z) / @max(hi_y - lo_y, 0.01) * (top - hi_y);
    var fore_z = back - if (spec.class == .launcher) 0.28 else std.math.clamp(0.5 * (back - box.min.z), 0.17, 0.4);

    if (mag) |g| {
        if (spec.class != .launcher and @abs(fore_z - g.seat.z) < 0.09) fore_z = g.seat.z - 0.09;
    }

    fore_z = @max(fore_z, box.min.z + 0.05);

    var under: f32 = 1e9;
    const fk = sliceOf(fore_z, box);

    for (fk -| 1..@min(slices, fk + 2)) |k| under = @min(under, low[k]);

    if (under > 1e8) under = bottom + span;

    holds[weapon] = .{
        .grip = .{ .x = xc, .y = top, .z = back },
        .rake = rake,
        .fore = .{ .x = xc, .y = under, .z = fore_z },
    };

    if (log) std.debug.print("HOLD {s} len={d:.2} grip=({d:.3},{d:.3}) bottom={d:.3} rake={d:.1}deg fore=({d:.3},{d:.3})\n", .{ spec.name, len, top, back, bottom, rake * 180 / std.math.pi, under, fore_z });
}
