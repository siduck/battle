const std = @import("std");

pub var tick: ?*const fn () void = null;
const rl = @import("raylib");
const rlgl = @import("rlgl");
const shared = @import("shared");
const mesh = @import("mesh.zig");
const gfx = @import("gfx.zig");
const fleet = @import("fleet.zig");
const assets = @import("assets.zig");
const etc = @import("etc.zig");

const vehicle = shared.vehicle;
const Vec3 = shared.math.Vec3;
const vec = shared.math.vec;
const Basis = mesh.Basis;

pub const Hero = fleet.Hero;
pub const heroes = fleet.heroes;

const HeroArt = struct {
    body: rl.Model,
    mid: ?rl.Model = null,
    far: ?rl.Model = null,
    glass: ?rl.Model = null,
    wheel: ?rl.Model = null,
    rear: ?rl.Model = null,
    shared_wheels: bool = false,
};

pub const Art = struct {
    models: [vehicle.count]?HeroArt = @splat(null),

    pub fn build(cars_dir: []const u8, want: *const [vehicle.count]bool) Art {
        var a: Art = .{};

        warm_pending = true;

        for (heroes) |h| {
            if (!want[h.kind]) continue;

            if (tick) |t| t();

            const body = load(cars_dir, h.dir, "body") orelse continue;
            var art: HeroArt = .{ .body = body };

            art.mid = lod(cars_dir, h.dir, "body.lod1", body);
            art.far = lod(cars_dir, h.dir, "body.lod2", body);
            art.glass = lod(cars_dir, h.dir, "glass", body);

            if (art.glass) |g| g.materials[@intCast(g.meshMaterial[0])].maps[0].color.a = 150;

            if (h.split and vehicle.specs[h.kind].class == .bike) {
                art.wheel = lod(cars_dir, h.dir, "wheelF", body);
                art.rear = lod(cars_dir, h.dir, "wheelR", body);
                art.shared_wheels = true;
            } else if (h.split) {
                art.wheel = load(cars_dir, h.dir, "wheel");
                art.rear = load(cars_dir, h.dir, "wheelR");
            }

            a.models[h.kind] = art;
        }

        return a;
    }

    pub fn unload(a: Art) void {
        for (a.models) |slot| {
            const art = slot orelse continue;

            for ([_]?rl.Model{ art.mid, art.far, art.glass }) |l| {
                const m = l orelse continue;

                albedo(m).* = blank();
                drop(m);
            }

            drop(art.body);

            for ([_]?rl.Model{ art.wheel, art.rear }) |l| {
                const m = l orelse continue;

                if (art.shared_wheels) albedo(m).* = blank();

                drop(m);
            }
        }
    }
};

fn albedo(model: rl.Model) *allowzero rl.Texture2D {
    return &model.materials[@intCast(model.meshMaterial[0])].maps[0].texture;
}

fn blank() rl.Texture2D {
    return .{ .id = rlgl.rlGetTextureIdDefault(), .width = 1, .height = 1, .mipmaps = 1, .format = rl.PIXELFORMAT_UNCOMPRESSED_R8G8B8A8 };
}

fn lod(dir: []const u8, name: []const u8, part: []const u8, body: rl.Model) ?rl.Model {
    const m = load(dir, name, part) orelse return null;

    if (albedo(m).id > 0 and albedo(m).id != rlgl.rlGetTextureIdDefault()) rl.UnloadTexture(albedo(m).*);

    albedo(m).* = albedo(body).*;

    return m;
}

fn drop(model: rl.Model) void {
    for (model.materials[0..@intCast(model.materialCount)]) |m| {
        const t = m.maps[0].texture;

        if (t.id > 0 and t.id != rlgl.rlGetTextureIdDefault()) rl.UnloadTexture(t);
    }

    rl.UnloadModel(model);
}

fn load(dir: []const u8, name: []const u8, part: []const u8) ?rl.Model {
    var buf: [512]u8 = undefined;
    const path = std.fmt.bufPrintSentinel(&buf, "{s}/{s}/{s}.glb", .{ dir, name, part }, 0) catch return null;

    if (!assets.exists(path)) return null;

    const model = rl.LoadModel(path.ptr);

    if (model.meshCount == 0) return null;

    etc.apply(model, path);

    const merged = mesh.mergeFlat(model);

    mesh.dropCpu(merged);

    return merged;
}

fn rotate(v: Vec3, axis: Vec3, angle: f32) Vec3 {
    const c = @cos(angle);
    const s = @sin(angle);

    return v.scale(c).add(axis.cross(v).scale(s)).add(axis.scale(axis.dot(v) * (1 - c)));
}

pub fn rotateBasis(b: Basis, axis: Vec3, angle: f32) Basis {
    return .{ .x = rotate(b.x, axis, angle), .y = rotate(b.y, axis, angle), .z = rotate(b.z, axis, angle) };
}

pub fn bodyBasis(v: vehicle.Vehicle) Basis {
    var b = Basis.yawed(v.yaw);

    b = rotateBasis(b, b.x, -(v.pitch + v.wheelie));
    b = rotateBasis(b, b.z, v.roll + v.lean);

    return b;
}

fn groundBasis(v: vehicle.Vehicle) Basis {
    const b = Basis.yawed(v.yaw);

    return rotateBasis(b, b.x, -v.pitch);
}

var tyre_mesh: ?rl.Mesh = null;

fn tyre() rl.Mesh {
    if (tyre_mesh) |m| return m;

    const profile = [_][2]f32{ .{ -1, 0.7 }, .{ -1, 0.88 }, .{ -0.88, 0.975 }, .{ -0.55, 1.0 }, .{ 0.55, 1.0 }, .{ 0.88, 0.975 }, .{ 1, 0.88 }, .{ 1, 0.7 } };
    var normals: [profile.len][2]f32 = undefined;
    const segs = 48;
    var b: mesh.Builder = .{};

    for (profile, 0..) |_, k| {
        var nx: f32 = 0;
        var nr: f32 = 0;

        if (k > 0) {
            nx += profile[k][1] - profile[k - 1][1];
            nr += -(profile[k][0] - profile[k - 1][0]);
        }

        if (k + 1 < profile.len) {
            nx += profile[k + 1][1] - profile[k][1];
            nr += -(profile[k + 1][0] - profile[k][0]);
        }

        const l = @max(1e-5, @sqrt(nx * nx + nr * nr));

        normals[k] = .{ -nx / l, -nr / l };
    }

    b.style = .{ .color = .{ 30, 30, 33 } };

    for (0..segs) |i| {
        const a0 = @as(f32, @floatFromInt(i)) / segs * std.math.tau;
        const a1 = @as(f32, @floatFromInt(i + 1)) / segs * std.math.tau;

        for (0..profile.len - 1) |k| {
            const pt = struct {
                fn f(q: [2]f32, ang: f32) Vec3 {
                    return vec(q[0], @cos(ang) * q[1], @sin(ang) * q[1]);
                }

                fn n(q: [2]f32, ang: f32) Vec3 {
                    return vec(q[0], @cos(ang) * q[1], @sin(ang) * q[1]);
                }
            };
            const p00 = pt.f(profile[k], a0);
            const p01 = pt.f(profile[k + 1], a0);
            const p10 = pt.f(profile[k], a1);
            const p11 = pt.f(profile[k + 1], a1);
            const n00 = pt.n(normals[k], a0);
            const n01 = pt.n(normals[k + 1], a0);
            const n10 = pt.n(normals[k], a1);
            const n11 = pt.n(normals[k + 1], a1);
            const out = n00.add(n11);

            b.tri(p00, p01, p11, n00, n01, n11, out);
            b.tri(p00, p11, p10, n00, n11, n10, out);
        }
    }

    tyre_mesh = b.finish();

    return tyre_mesh.?;
}

fn tyreAt(r: *gfx.Renderer, spot: Vec3, basis: Basis, s: vehicle.Spec) void {
    const radius = s.wheel * 1.03;
    const half: f32 = s.wheel * 0.46;
    const m: rl.Matrix = .{
        .m0 = basis.x.x * half,
        .m1 = basis.x.y * half,
        .m2 = basis.x.z * half,
        .m4 = basis.y.x * radius,
        .m5 = basis.y.y * radius,
        .m6 = basis.y.z * radius,
        .m8 = basis.z.x * radius,
        .m9 = basis.z.y * radius,
        .m10 = basis.z.z * radius,
        .m12 = spot.x,
        .m13 = spot.y,
        .m14 = spot.z,
        .m15 = 1,
    };

    r.setSurface(.{ .roughness = 0.92, .metallic = 0 });
    r.draw(tyre(), m, true);
}

fn at(pos: Vec3, basis: Basis, local: Vec3) Vec3 {
    return pos.add(basis.x.scale(local.x)).add(basis.y.scale(local.y)).add(basis.z.scale(local.z));
}

pub fn draw(r: *gfx.Renderer, art: *const Art, v: vehicle.Vehicle, alpha: f32) void {
    const ha = art.models[v.kind] orelse return;
    const h = heroes[v.kind];
    const basis = bodyBasis(v);
    const age = vehicle.wreck_time - v.wreck;

    if (!v.alive()) {
        if (age > 10 or v.wreck > vehicle.wreck_time) return;

        const sink = @max(0, age - 8) * 0.6;

        charred(r, ha.mid orelse ha.body, mesh.transform(v.pos.add(basis.y.scale(-h.ground - sink)), basis, h.scale));

        return;
    }

    if (v.twoWheeled()) return drawBike(r, ha, h, v, alpha);

    const pos = v.prev.lerp(v.pos, alpha).add(basis.y.scale(-h.ground));
    const far2 = pos.sub(eye).dot(pos.sub(eye));

    const shadow = r.phase == .shadow;
    const len = v.spec().length;
    const far = shadow or far2 > len * len * 196;
    const body = if (far) ha.far orelse ha.mid orelse ha.body else if (far2 > len * len * 42 or far2 > full_limit2) ha.mid orelse ha.body else ha.body;

    if (!shadow and far2 < 30 * 30) contactShadow(pos.add(basis.y.scale(h.ground)), basis, v.spec());

    r.drawModelLit(body, mesh.transform(pos, basis, h.scale));

    if (ha.glass) |g| {
        if (!shadow and far2 < 14 * 14) r.drawModelLit(g, mesh.transform(pos, basis, h.scale));
    }

    if (shadow or (body.meshes != ha.body.meshes and ha.mid != null and ha.far != null)) return;

    if (ha.wheel) |w| {
        var front: [2]rl.Matrix = undefined;
        var rear: [4]rl.Matrix = undefined;
        var n_rear: usize = 0;

        for ([_]Vec3{ h.front, h.rear }, 0..) |base, axle| {
            for ([_]f32{ 1, -1 }, 0..) |side, k| {
                var fixed = basis;

                if (side < 0) fixed = rotateBasis(fixed, basis.y, std.math.pi);

                if (axle == 0) fixed = rotateBasis(fixed, basis.y, -v.steer);

                const spot = at(pos, basis, vec(base.x * side, base.y, base.z));
                const spin = if (axle == 1) v.spin * h.rear_spin else v.spin;
                const m = mesh.transform(spot, rotateBasis(fixed, basis.x, spin), h.scale);

                if (axle == 0) {
                    front[k] = m;
                } else {
                    rear[n_rear] = m;
                    n_rear += 1;
                }
            }
        }

        for (front) |m| drawFast(r, w, m);

        const back = ha.rear orelse w;

        for (rear[0..n_rear]) |m| drawFast(r, back, m);
    }

    r.setSurface(.{ .roughness = 0.5 });
}

var bike_level: [vehicle.count]u8 = @splat(0);
const bike_full_px: f32 = 70;
const bike_mid_px: f32 = 32;
const bike_hyst: f32 = 0.12;

fn bikeLevel(kind: u8, px: f32) u8 {
    const last = bike_level[kind];
    const up: f32 = 1 + bike_hyst;
    const down: f32 = 1 - bike_hyst;
    const full_at = if (last == 0) bike_full_px * down else bike_full_px * up;
    const mid_at = if (last <= 1) bike_mid_px * down else bike_mid_px * up;
    const level: u8 = if (px >= full_at) 0 else if (px >= mid_at) 1 else 2;

    bike_level[kind] = level;

    return level;
}

pub fn bikeLift(v: vehicle.Vehicle) Vec3 {
    return wheelieLift(v, heroes[v.kind]);
}

fn wheelieLift(v: vehicle.Vehicle, h: Hero) Vec3 {
    if (v.wheelie <= 0.001) return .{};

    const flat = groundBasis(v);
    const raised = bodyBasis(v);
    const back = vec(0, 0, h.rear.z);

    return at(.{}, flat, back).sub(at(.{}, raised, back));
}

fn drawBike(r: *gfx.Renderer, ha: HeroArt, h: Hero, v: vehicle.Vehicle, alpha: f32) void {
    const basis = bodyBasis(v);
    const base = v.prev.lerp(v.pos, alpha);
    const pos = base.add(wheelieLift(v, h));
    const shadow = r.phase == .shadow;
    const s = v.spec();
    const far2 = pos.sub(eye).dot(pos.sub(eye));
    const level: u8 = if (shadow) 2 else bikeLevel(v.kind, gfx.pixelSize(pos, s.length));
    const near_enough = far2 <= full_limit2;
    const body = switch (level) {
        0 => if (near_enough) ha.body else ha.mid orelse ha.body,
        1 => ha.mid orelse ha.body,
        else => ha.far orelse ha.mid orelse ha.body,
    };

    if (!shadow and far2 < 30 * 30) {
        const flat = groundBasis(v);

        contactShadow(base.add(flat.x.scale(-v.lean * 0.35)), flat, s);
    }

    r.drawModelLit(body, mesh.transform(pos, basis, h.scale));

    if (shadow or body.meshes != ha.body.meshes) return;

    if (ha.wheel) |w| {
        const steered = rotateBasis(basis, basis.y, -v.steer);

        drawFast(r, w, mesh.transform(at(pos, basis, h.front), rotateBasis(steered, steered.x, v.spin), h.scale));
    }

    if (ha.rear) |w| drawFast(r, w, mesh.transform(at(pos, basis, h.rear), rotateBasis(basis, basis.x, v.spin * h.rear_spin), h.scale));

    r.setSurface(.{ .roughness = 0.5 });
}

pub var eye: Vec3 = .{};
pub var warm_pending = true;
var full_limit2: f32 = 1e12;

pub fn rank(vehicles: []const vehicle.Vehicle) void {
    var near: [4]f32 = @splat(1e12);

    for (vehicles) |v| {
        if (!v.alive()) continue;

        var d = v.pos.sub(eye).dot(v.pos.sub(eye));

        for (&near) |*slot| {
            if (d < slot.*) std.mem.swap(f32, &d, slot);
        }
    }

    full_limit2 = near[near.len - 1];
}

pub fn warm(r: *gfx.Renderer, art: *const Art) void {
    warm_pending = false;

    const t = mesh.transform(eye.add(.{ .y = -500 }), Basis.yawed(0), 0.001);

    for (art.models) |slot| {
        const ha = slot orelse continue;

        for ([_]?rl.Model{ ha.body, ha.mid, ha.far, ha.wheel, ha.rear }) |m| {
            if (m) |model| r.drawModelLit(model, t);
        }
    }
}

var blob: ?rl.Material = null;
var blob_mesh: rl.Mesh = undefined;
var blob_pixels: [64 * 64]rl.Color = undefined;

fn blobMaterial() rl.Material {
    if (blob) |m| return m;

    for (0..64) |y| {
        for (0..64) |x| {
            const u = (@as(f32, @floatFromInt(x)) + 0.5) / 32 - 1;
            const v = (@as(f32, @floatFromInt(y)) + 0.5) / 32 - 1;
            const qx = @max(@abs(u) - 0.55, 0);
            const qy = @max(@abs(v) - 0.7, 0);
            const d = @sqrt(qx * qx + qy * qy) / 0.32;
            const k = std.math.clamp(1 - d, 0, 1);
            const shade: u8 = @intFromFloat(255 - 175 * k * k * (3 - 2 * k));

            blob_pixels[y * 64 + x] = .{ .r = shade, .g = shade, .b = shade, .a = 255 };
        }
    }

    const image: rl.Image = .{ .data = &blob_pixels, .width = 64, .height = 64, .mipmaps = 1, .format = rl.PIXELFORMAT_UNCOMPRESSED_R8G8B8A8 };
    var m = rl.LoadMaterialDefault();

    m.maps[rl.MATERIAL_MAP_ALBEDO].texture = rl.LoadTextureFromImage(image);
    rl.SetTextureFilter(m.maps[rl.MATERIAL_MAP_ALBEDO].texture, rl.TEXTURE_FILTER_BILINEAR);
    blob_mesh = rl.GenMeshPlane(1, 1, 1, 1);
    blob = m;

    return m;
}

var blobs: [6]rl.Matrix = undefined;
var blob_count: usize = 0;

fn contactShadow(pos: Vec3, basis: Basis, s: vehicle.Spec) void {
    if (blob_count >= blobs.len) return;

    const w = s.width * 1.12;
    const l = s.length * 1.08;
    const spot = pos.add(basis.y.scale(0.035));

    blobs[blob_count] = .{
        .m0 = basis.x.x * w,
        .m1 = basis.x.y * w,
        .m2 = basis.x.z * w,
        .m4 = basis.y.x,
        .m5 = basis.y.y,
        .m6 = basis.y.z,
        .m8 = basis.z.x * l,
        .m9 = basis.z.y * l,
        .m10 = basis.z.z * l,
        .m12 = spot.x,
        .m13 = spot.y,
        .m14 = spot.z,
        .m15 = 1,
    };
    blob_count += 1;
}

pub fn flushShadows(r: *gfx.Renderer) void {
    if (blob_count == 0) return;

    const m = blobMaterial();

    r.blend(true);
    rlgl.rlSetBlendMode(rl.BLEND_MULTIPLIED);
    rlgl.rlDisableDepthMask();

    for (blobs[0..blob_count]) |t| rl.DrawMesh(blob_mesh, m, t);

    rlgl.rlEnableDepthMask();
    rlgl.rlSetBlendMode(rl.BLEND_ALPHA);
    r.blend(false);
    gfx.draw_calls += blob_count;
    blob_count = 0;
}

fn drawFast(r: *gfx.Renderer, model: rl.Model, transform: rl.Matrix) void {
    if (r.skip) return;

    var material = model.materials[@intCast(model.meshMaterial[0])];

    material.shader = r.litFor(material);
    rl.DrawMesh(model.meshes[0], material, transform);
    gfx.draw_calls += 1;
    gfx.draw_tris += @intCast(model.meshes[0].triangleCount);
}

fn charred(r: *gfx.Renderer, model: rl.Model, transform: rl.Matrix) void {
    var saved: [64]rl.Color = undefined;
    const n: usize = @min(64, @as(usize, @intCast(model.materialCount)));

    for (0..n) |i| {
        saved[i] = model.materials[i].maps[0].color;
        model.materials[i].maps[0].color = .{ .r = 38, .g = 34, .b = 32, .a = saved[i].a };
    }

    r.drawModelLit(model, transform);

    for (0..n) |i| model.materials[i].maps[0].color = saved[i];
}

pub fn seatPoint(v: vehicle.Vehicle, alpha: f32) Vec3 {
    const s = v.spec();
    const basis = bodyBasis(v);
    const local = vec(0.36, s.seat, -s.length * 0.06);

    return at(v.prev.lerp(v.pos, alpha), basis, local);
}
