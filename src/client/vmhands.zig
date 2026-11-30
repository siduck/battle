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

pub const Pose = enum { grip_r, guard_l, cup_l, fist_r, mag_l };

pub const model_rake: f32 = 16.0 * std.math.pi / 180.0;

pub const Hold = struct {
    grip: Vec3,
    rake: f32,
    fore: Vec3,
};

pub var holds: [weapons.count]?Hold = @splat(null);
pub var log = false;

const files = [_][:0]const u8{ "characters/vmhand_grip_r.glb", "characters/vmhand_guard_l.glb", "characters/vmhand_cup_l.glb", "characters/vmhand_fist_r.glb", "characters/vmhand_mag_l.glb" };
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

fn rearEdge(body: rl.Model, mag: ?gunmag.Mag, y0: f32, y1: f32, z0: f32, z1: f32) ?f32 {
    var best: ?f32 = null;

    for (body.meshes[0..@intCast(body.meshCount)]) |m| {
        if (m.vertices == null or isMag(m, mag)) continue;

        const v = m.vertices[0..@intCast(m.vertexCount * 3)];
        var i: usize = 0;

        while (i < v.len) : (i += 3) {
            if (@abs(v[i]) > 0.04 or v[i + 1] < y0 or v[i + 1] > y1 or v[i + 2] < z0 or v[i + 2] > z1) continue;

            best = @max(best orelse v[i + 2], v[i + 2]);
        }
    }

    return best;
}

pub fn measure(weapon: usize, body: rl.Model, box: rl.BoundingBox, spec: weapons.Spec, mag: ?gunmag.Mag) void {
    if (spec.class == .melee) return;

    const len = box.max.z - box.min.z;

    if (len < 0.05) return;

    var low: [slices]f32 = @splat(1e9);

    for (body.meshes[0..@intCast(body.meshCount)]) |m| {
        if (m.vertices == null or isMag(m, mag)) continue;

        const v = m.vertices[0..@intCast(m.vertexCount * 3)];
        var i: usize = 0;

        while (i < v.len) : (i += 3) {
            if (@abs(v[i]) > 0.04) continue;

            const k = sliceOf(v[i + 2], box);

            low[k] = @min(low[k], v[i + 1]);
        }
    }

    const pistol = spec.class == .pistol;
    const from: usize = if (pistol) slices * 3 / 10 else slices / 4;
    const to: usize = if (pistol) slices else slices * 92 / 100;
    var deepest = from;

    for (from..to) |k| {
        if (low[k] < low[deepest]) deepest = k;
    }

    const bottom = low[deepest];

    if (bottom > 1e8) return;

    var top: f32 = -1e9;
    const reach: usize = 8;

    for (deepest -| reach..@min(slices, deepest + reach + 1)) |k| {
        if (low[k] < 1e8) top = @max(top, low[k]);
    }

    top = std.math.clamp(top, bottom + 0.05, bottom + 0.11);

    const zc = zOf(deepest, box);
    const span = top - bottom;
    const z0 = zc - 0.07;
    const z1 = zc + 0.07;
    const hi_y = top - span * 0.25;
    const lo_y = bottom + span * 0.2;
    const hi_z = rearEdge(body, mag, hi_y - 0.006, hi_y + 0.006, z0, z1) orelse zc;
    const lo_z = rearEdge(body, mag, lo_y - 0.006, lo_y + 0.006, z0, z1) orelse zc;
    const rake = std.math.clamp(std.math.atan2(lo_z - hi_z, hi_y - lo_y), -0.05, 0.6);
    const back = hi_z + (hi_z - lo_z) / @max(hi_y - lo_y, 0.01) * (top - hi_y);
    var fore_z = back - std.math.clamp(0.5 * (back - box.min.z), 0.17, 0.4);

    if (mag) |g| {
        if (@abs(fore_z - g.seat.z) < 0.09) fore_z = g.seat.z - 0.09;
    }

    fore_z = @max(fore_z, box.min.z + 0.05);

    var under: f32 = 1e9;
    const fk = sliceOf(fore_z, box);

    for (fk -| 1..@min(slices, fk + 2)) |k| under = @min(under, low[k]);

    if (under > 1e8) under = bottom + span;

    holds[weapon] = .{
        .grip = .{ .y = top, .z = back },
        .rake = rake,
        .fore = .{ .y = under, .z = fore_z },
    };

    if (log) std.debug.print("HOLD {s} len={d:.2} grip=({d:.3},{d:.3}) bottom={d:.3} rake={d:.1}deg fore=({d:.3},{d:.3})\n", .{ spec.name, len, top, back, bottom, rake * 180 / std.math.pi, under, fore_z });
}
