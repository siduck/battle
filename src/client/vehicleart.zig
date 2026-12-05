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
const nitro = @import("nitro.zig");

const vehicle = shared.vehicle;
const terrain = shared.terrain;
const Vec3 = shared.math.Vec3;
const vec = shared.math.vec;
const Basis = mesh.Basis;

pub var salvage: ?*const fn (path: []const u8, model: rl.Model) void = null;

pub const Hero = fleet.Hero;
pub const heroes = fleet.heroes;

const HeroArt = struct {
    body: rl.Model,
    mid: ?rl.Model = null,
    far: ?rl.Model = null,
    distant: ?rl.Model = null,
    glass: ?rl.Model = null,
    wheel: ?rl.Model = null,
    rear: ?rl.Model = null,
    fork: ?rl.Model = null,
    shared_wheels: bool = false,
    own_lods: bool = false,
    shine: ?gfx.CarMaps = null,
    wheel_shine: ?gfx.CarMaps = null,
    rear_shine: ?gfx.CarMaps = null,
};

pub const Art = struct {
    models: [vehicle.count]?HeroArt = @splat(null),

    pub fn build(cars_dir: []const u8, want: *const [vehicle.count]bool) Art {
        var a: Art = .{};

        warm_pending = true;

        for (heroes) |h| {
            if (!want[h.kind]) continue;

            if (tick) |t| t();

            if (!a.addBody(cars_dir, h.kind)) continue;

            a.addParts(cars_dir, h.kind);
        }

        return a;
    }

    pub fn addBody(a: *Art, cars_dir: []const u8, kind: usize) bool {
        const body = load(cars_dir, heroes[kind].dir, "body") orelse return false;

        rl.SetTextureFilter(albedo(body).*, rl.TEXTURE_FILTER_ANISOTROPIC_4X);
        a.models[kind] = .{ .body = body };

        return true;
    }

    pub fn addParts(a: *Art, cars_dir: []const u8, kind: usize) void {
        const h = heroes[kind];
        var art = a.models[kind] orelse return;
        const body = art.body;

        if (h.own_art) {
            art.mid = load(cars_dir, h.dir, "body.lod1");
            art.far = load(cars_dir, h.dir, "body.lod2");
            art.own_lods = true;
        } else {
            art.mid = lod(cars_dir, h.dir, "body.lod1", body, h);
            art.far = lod(cars_dir, h.dir, "body.lod2", body, h);
            art.distant = lod(cars_dir, h.dir, "body.lod3", body, null);
        }

        art.glass = lod(cars_dir, h.dir, "glass", body, null);

        if (art.glass) |g| g.materials[@intCast(g.meshMaterial[0])].maps[0].color.a = 150;

        if (h.split and h.own_art) {
            art.wheel = load(cars_dir, h.dir, "wheelF");
            art.rear = load(cars_dir, h.dir, "wheelR");
        } else if (h.split and vehicle.specs[h.kind].class == .bike) {
            art.wheel = lod(cars_dir, h.dir, "wheelF", body, null);
            art.rear = lod(cars_dir, h.dir, "wheelR", body, null);
            art.shared_wheels = true;

            if (h.head != null) art.fork = lod(cars_dir, h.dir, "fork", body, null);
        } else if (h.split) {
            art.wheel = load(cars_dir, h.dir, "wheel");
            art.rear = load(cars_dir, h.dir, "wheelR");
        }

        if (std.c.getenv("DF_NOSHINE") != null) shine_on = false;

        if (!h.own_art) {
            const car = vehicle.specs[h.kind].class != .bike;

            art.shine = gfx.CarMaps.load(cars_dir, h.dir, "body");

            if (car and art.wheel != null) art.wheel_shine = gfx.CarMaps.load(cars_dir, h.dir, "wheel");

            if (car and art.rear != null) art.rear_shine = gfx.CarMaps.load(cars_dir, h.dir, "wheelR");
        }

        a.models[kind] = art;
    }

    pub fn unload(a: Art) void {
        for (a.models) |slot| {
            if (slot) |art| release(art);
        }
    }

    pub fn follow(a: *Art, cars_dir: []const u8, used: *const [vehicle.count]bool) void {
        for (&a.models, 0..) |*slot, kind| {
            if (used[kind] or slot.* == null) continue;

            release(slot.*.?);
            slot.* = null;
        }

        for (used, 0..) |want, kind| {
            if (!want or a.models[kind] != null) continue;

            if (a.addBody(cars_dir, kind)) a.addParts(cars_dir, kind);

            return;
        }
    }

    fn release(art: HeroArt) void {
        for ([_]?rl.Model{ art.mid, art.far, art.glass, art.distant }, 0..) |l, k| {
            const m = l orelse continue;

            if (art.own_lods and k < 2) {
                drop(m);
                continue;
            }

            albedo(m).* = blank();
            drop(m);
        }

        drop(art.body);

        if (art.shine) |m| m.unload();

        if (art.wheel_shine) |m| m.unload();

        if (art.rear_shine) |m| m.unload();

        for ([_]?rl.Model{ art.wheel, art.rear, art.fork }) |l| {
            const m = l orelse continue;

            if (art.shared_wheels) albedo(m).* = blank();

            drop(m);
        }
    }
};

fn albedo(model: rl.Model) *allowzero rl.Texture2D {
    return &model.materials[@intCast(model.meshMaterial[0])].maps[0].texture;
}

fn blank() rl.Texture2D {
    return .{ .id = rlgl.rlGetTextureIdDefault(), .width = 1, .height = 1, .mipmaps = 1, .format = rl.PIXELFORMAT_UNCOMPRESSED_R8G8B8A8 };
}

fn lod(dir: []const u8, name: []const u8, part: []const u8, body: rl.Model, wheels_of: ?Hero) ?rl.Model {
    const m = loadStripped(dir, name, part, wheels_of) orelse return null;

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
    return loadStripped(dir, name, part, null);
}

fn loadStripped(dir: []const u8, name: []const u8, part: []const u8, wheels_of: ?Hero) ?rl.Model {
    var buf: [512]u8 = undefined;
    const path = std.fmt.bufPrintSentinel(&buf, "{s}/{s}/{s}.glb", .{ dir, name, part }, 0) catch return null;

    if (!assets.exists(path)) return null;

    assets.pace();

    const model = rl.LoadModel(path.ptr);

    if (model.meshCount == 0) return null;

    assets.pace();
    etc.apply(model, path);

    if (wheels_of) |h| stripWheels(model, h);

    const merged = mesh.mergeFlat(model);

    if (salvage) |hook| hook(path, merged);

    mesh.dropCpu(merged);

    return merged;
}

fn stripWheels(model: rl.Model, h: Hero) void {
    const s = vehicle.specs[h.kind];
    const bike = s.class == .bike;
    const radius = s.wheel * 1.06 / h.scale;
    const half: f32 = (if (bike) @as(f32, 0.11) else 0.2) / h.scale;
    var centres: [4]Vec3 = undefined;
    var n: usize = 0;

    for ([_]Vec3{ h.front, h.rear }) |w| {
        for ([_]f32{ 1, -1 }) |side| {
            if (bike and side < 0) continue;

            centres[n] = vec(w.x * side, w.y, w.z).scale(1 / h.scale);
            n += 1;
        }
    }

    for (model.meshes[0..@intCast(model.meshCount)]) |*m| {
        if (m.vertices == null) continue;

        const tris: usize = @intCast(m.triangleCount);
        const verts = m.vertices[0 .. @as(usize, @intCast(m.vertexCount)) * 3];
        var changed = false;

        for (0..tris) |t| {
            var corner: [3]usize = undefined;

            for (&corner, 0..) |*c, k| c.* = if (m.indices != null) m.indices[t * 3 + k] else t * 3 + k;

            var inside = false;

            for (centres[0..n]) |c| {
                var all = true;

                for (corner) |v| {
                    const dx = verts[v * 3] - c.x;
                    const dy = verts[v * 3 + 1] - c.y;
                    const dz = verts[v * 3 + 2] - c.z;

                    if (@abs(dx) > half or dy * dy + dz * dz > radius * radius) all = false;
                }

                if (all) inside = true;
            }

            if (!inside) continue;

            changed = true;

            if (m.indices != null) {
                m.indices[t * 3 + 1] = m.indices[t * 3];
                m.indices[t * 3 + 2] = m.indices[t * 3];
            } else {
                for (1..3) |k| {
                    for (0..3) |a| verts[(t * 3 + k) * 3 + a] = verts[t * 9 + a];
                }
            }
        }

        if (!changed) continue;

        if (m.indices != null) {
            rl.UpdateMeshBuffer(m.*, 6, m.indices, @intCast(tris * 3 * @sizeOf(c_ushort)), 0);
        } else {
            rl.UpdateMeshBuffer(m.*, 0, m.vertices, @intCast(verts.len * @sizeOf(f32)), 0);
        }
    }
}

pub fn rotate(v: Vec3, axis: Vec3, angle: f32) Vec3 {
    const c = @cos(angle);
    const s = @sin(angle);

    return v.scale(c).add(axis.cross(v).scale(s)).add(axis.scale(axis.dot(v) * (1 - c)));
}

pub fn rotateBasis(b: Basis, axis: Vec3, angle: f32) Basis {
    return .{ .x = rotate(b.x, axis, angle), .y = rotate(b.y, axis, angle), .z = rotate(b.z, axis, angle) };
}

const sway_pitch: f32 = 0.06;
const sway_roll: f32 = 0.04;

pub fn bodyBasis(v: vehicle.Vehicle) Basis {
    if (!v.twoWheeled() and !v.remote) {
        var shell = earthBasis(v);

        shell = rotateBasis(shell, shell.x, -std.math.clamp(v.pitch - v.ground_pitch, -sway_pitch, sway_pitch));

        return rotateBasis(shell, shell.z, std.math.clamp(v.bank() - v.ground_roll, -sway_roll, sway_roll));
    }

    var b = Basis.yawed(v.yaw);

    b = rotateBasis(b, b.x, -(v.pitch + v.wheelie));
    b = rotateBasis(b, b.z, pose_lean orelse v.bank());

    return b;
}

fn earthBasis(v: vehicle.Vehicle) Basis {
    var b = Basis.yawed(v.yaw);

    b = rotateBasis(b, b.x, -v.ground_pitch);

    return rotateBasis(b, b.z, v.ground_roll);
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

pub fn draw(r: *gfx.Renderer, art: *const Art, raw: vehicle.Vehicle, alpha: f32) void {
    const v = raw.eased(alpha);

    if (v.rush.wrecked()) return;

    const ha = art.models[v.kind] orelse return;
    const h = heroes[v.kind];
    var basis = bodyBasis(v);

    gfx.car_look = lookFor(v.kind);
    const age = vehicle.wreck_time - v.wreck;

    if (!v.alive()) {
        if (age > 10 or v.wreck > vehicle.wreck_time) return;

        const sink = @max(0, age - 8) * 0.6;

        charred(r, ha.mid orelse ha.body, mesh.transform(v.pos.add(basis.y.scale(-h.ground - sink)), basis, h.scale));

        return;
    }

    if (v.twoWheeled()) return drawBike(r, ha, h, v, alpha);

    var pos = v.prev.lerp(v.pos, alpha).add(basis.y.scale(-h.ground));
    const far2 = pos.sub(eye).dot(pos.sub(eye));

    const shadow = r.phase == .shadow;
    const px = gfx.pixelSize(pos, v.spec().length);
    const level: u8 = if (shadow) 2 else capped(v, sizeLevel(&car_level[draw_slot % car_level.len], px, car_full_px, car_mid_px));
    const tiny = shadow or px < car_far_px;
    const body = switch (level) {
        0 => ha.body,
        1 => ha.mid orelse ha.body,
        else => (if (tiny) ha.distant else null) orelse ha.far orelse ha.mid orelse ha.body,
    };
    const whole = ha.distant != null and body.meshes == ha.distant.?.meshes;

    if (!shadow and far2 < soft_reach * soft_reach) contactShadow(pos.add(basis.y.scale(h.ground)), nitro.spun(v, alpha), h);

    var axle_pos = pos;
    var axle_basis = if (v.remote) basis else earthBasis(v);

    pos = pos.add(axle_basis.y.scale(h.front.y)).sub(basis.y.scale(h.front.y));

    nitro.pose(v, alpha, &axle_pos, &axle_basis);
    nitro.pose(v, alpha, &pos, &basis);

    var shell = pos;
    var tilt = basis;

    sagged(v, &shell, &tilt);
    drawPart(r, body, mesh.transform(shell, tilt, h.scale), ha.shine);

    if (ha.glass) |g| {
        if (!shadow and far2 < 14 * 14) r.drawModelLit(g, mesh.transform(shell, tilt, h.scale));
    }

    if (whole) return r.setSurface(.{ .roughness = 0.5 });

    if (ha.wheel) |w| {
        var front: [2]rl.Matrix = undefined;
        var rear: [4]rl.Matrix = undefined;
        var n_rear: usize = 0;

        for ([_]Vec3{ h.front, h.rear }, 0..) |base, axle| {
            for ([_]f32{ 1, -1 }, 0..) |side, k| {
                var fixed = axle_basis;

                if (side < 0) fixed = rotateBasis(fixed, axle_basis.y, std.math.pi);

                if (axle == 0) fixed = rotateBasis(fixed, axle_basis.y, -(pose_steer orelse v.steer));

                const spot = at(axle_pos, axle_basis, vec(base.x * side, base.y, base.z));
                const spin = if (axle == 1) v.spin * h.rear_spin else v.spin;
                const flat = softness(v, axle * 2 + @as(usize, if (side < 0) 0 else 1));
                const radius = v.spec().wheel;
                const m = squashed(mesh.transform(spot, rotateBasis(fixed, axle_basis.x, spin), h.scale), axle_basis, spot.sub(axle_basis.y.scale(radius)), flat, v);

                if (axle == 0) {
                    front[k] = m;
                } else {
                    rear[n_rear] = m;
                    n_rear += 1;
                }
            }
        }

        const back = ha.rear orelse w;

        if (level < 2) {
            const rear_maps = if (ha.rear == null) ha.wheel_shine else ha.rear_shine;

            for (front) |m| {
                if (shine(ha.wheel_shine)) |maps| r.drawCar(w, m, maps) else drawFast(r, w, m);
            }

            for (rear[0..n_rear]) |m| {
                if (shine(rear_maps)) |maps| r.drawCar(back, m, maps) else drawFast(r, back, m);
            }
        } else {
            for ([_]Vec3{ h.front, h.rear }) |axle| {
                for ([_]f32{ 1, -1 }) |side| tyreAt(r, at(axle_pos, axle_basis, vec(axle.x * side, axle.y, axle.z)), axle_basis, v.spec());
            }
        }
    }

    r.setSurface(.{ .roughness = 0.5 });
}

var bike_level: [vehicle.count]u8 = @splat(0);
var car_level: [vehicle.count]u8 = @splat(0);
pub var draw_slot: usize = 0;
const bike_full_px: f32 = 70;
const bike_mid_px: f32 = 32;
pub var car_full_px: f32 = 70;
pub var car_mid_px: f32 = 30;
pub var car_far_px: f32 = 14;
pub var pose_steer: ?f32 = null;
pub var pose_lean: ?f32 = null;
const lod_hyst: f32 = 0.12;

pub var near_cap: usize = 4;
var was_near: [vehicle.count]bool = @splat(false);
var near_at: [vehicle.count]Vec3 = undefined;
var near_n: usize = 0;
var ranked = false;

var cap_reads: u32 = 0;

extern fn __system_property_get(name: [*:0]const u8, value: *[92]u8) callconv(.c) c_int;

pub fn rank(vehicles: []const vehicle.Vehicle) void {
    if (assets.mobile and cap_reads % 256 == 0) {
        var prop: [92]u8 = @splat(0);

        near_cap = if (__system_property_get("debug.df.carcap", &prop) > 0) std.fmt.parseInt(usize, std.mem.sliceTo(&prop, 0), 10) catch 4 else 4;
    }

    cap_reads +%= 1;

    var pick: [vehicle.count]usize = undefined;
    var score: [vehicle.count]f32 = undefined;
    var n: usize = 0;
    const cap = @min(near_cap, vehicle.count);

    for (vehicles, 0..) |v, i| {
        if (i >= was_near.len) break;

        if (!v.alive() or v.rush.wrecked() or !gfx.sphereVisible(v.pos, 6)) continue;

        const px = gfx.pixelSize(v.pos, v.spec().length) * (if (was_near[i]) 1 + lod_hyst else 1);
        var k = n;

        if (n < cap) {
            n += 1;
        } else if (px <= score[cap - 1]) {
            continue;
        } else {
            k = cap - 1;
        }

        while (k > 0 and score[k - 1] < px) : (k -= 1) {
            score[k] = score[k - 1];
            pick[k] = pick[k - 1];
        }

        score[k] = px;
        pick[k] = i;
    }

    was_near = @splat(false);

    for (pick[0..n], 0..) |i, k| {
        was_near[i] = true;
        near_at[k] = vehicles[i].pos;
    }

    near_n = n;
    ranked = true;
}

fn capped(v: vehicle.Vehicle, level: u8) u8 {
    if (level != 0 or !ranked) return level;

    for (near_at[0..near_n]) |p| {
        if (p.x == v.pos.x and p.y == v.pos.y and p.z == v.pos.z) return 0;
    }

    return 1;
}

fn sizeLevel(last: *u8, px: f32, full_px: f32, mid_px: f32) u8 {
    const up: f32 = 1 + lod_hyst;
    const down: f32 = 1 - lod_hyst;
    const full_at = if (last.* == 0) full_px * down else full_px * up;
    const mid_at = if (last.* <= 1) mid_px * down else mid_px * up;
    const level: u8 = if (px >= full_at) 0 else if (px >= mid_at) 1 else 2;

    last.* = level;

    return level;
}

fn softness(v: vehicle.Vehicle, w: usize) f32 {
    const left = v.flat[w];

    if (left <= 0) return 0;

    const settle = std.math.clamp((vehicle.flat_time - left) / 0.14, 0, 1);

    if (left > pop_time) return settle;

    const t = 1 - left / pop_time;

    return (1 - t) * (1 - t) - @sin(t * std.math.pi) * 0.28;
}

const pop_time: f32 = 0.3;

pub fn sag(v: vehicle.Vehicle) f32 {
    var out: f32 = 0;

    for (0..v.wheelCount()) |w| out += softness(v, w);

    return out * 0.032;
}

fn sagged(v: vehicle.Vehicle, pos: *Vec3, basis: *Basis) void {
    var roll: f32 = 0;
    var pitch: f32 = 0;
    var any = false;

    for (0..v.wheelCount()) |w| {
        const k = softness(v, w);

        if (k == 0) continue;

        any = true;

        const two = v.twoWheeled();
        const front = if (two) w == 0 else w < 2;

        pitch += k * (if (front) @as(f32, 1) else -1) * (if (two) @as(f32, 0.055) else 0.027);

        if (!two) roll += k * (if (w % 2 == 0) @as(f32, 1) else -1) * 0.042;
    }

    if (!any) return;

    pos.* = pos.sub(basis.y.scale(sag(v)));
    basis.* = rotateBasis(basis.*, basis.x, pitch);
    basis.* = rotateBasis(basis.*, basis.z, -roll);
}

fn squashed(m: rl.Matrix, basis: Basis, contact: Vec3, k: f32, v: vehicle.Vehicle) rl.Matrix {
    if (k == 0) return m;

    const flap = 1 + @sin(v.spin * 1.7) * 0.22 * std.math.clamp(@abs(v.speed) / 12, 0, 1);
    const q = if (k > 0) k * flap else k;
    const scale = [3]f32{ 1 + 0.3 * q, 1 - 0.31 * q, 1 + 0.1 * q };
    const axes = [3]Vec3{ basis.x, basis.y, basis.z };
    const apply = struct {
        fn at(p: Vec3, a: [3]Vec3, f: [3]f32) Vec3 {
            return a[0].scale(p.dot(a[0]) * f[0]).add(a[1].scale(p.dot(a[1]) * f[1])).add(a[2].scale(p.dot(a[2]) * f[2]));
        }
    }.at;
    const cx = apply(.{ .x = m.m0, .y = m.m1, .z = m.m2 }, axes, scale);
    const cy = apply(.{ .x = m.m4, .y = m.m5, .z = m.m6 }, axes, scale);
    const cz = apply(.{ .x = m.m8, .y = m.m9, .z = m.m10 }, axes, scale);
    const move = contact.add(apply((Vec3{ .x = m.m12, .y = m.m13, .z = m.m14 }).sub(contact), axes, scale));
    var out = m;

    out.m0 = cx.x;
    out.m1 = cx.y;
    out.m2 = cx.z;
    out.m4 = cy.x;
    out.m5 = cy.y;
    out.m6 = cy.z;
    out.m8 = cz.x;
    out.m9 = cz.y;
    out.m10 = cz.z;
    out.m12 = move.x;
    out.m13 = move.y;
    out.m14 = move.z;

    return out;
}

fn steerAxis(b: Basis, h: Hero) Vec3 {
    if (h.head == null) return b.y;

    return b.y.scale(@cos(h.rake)).sub(b.z.scale(@sin(h.rake)));
}

pub fn turnedGrip(h: Hero, grip: Vec3, steer: f32) Vec3 {
    const head = h.head orelse return grip;

    return head.add(rotate(grip.sub(head), steerAxis(Basis.world, h), -steer));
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
    const level: u8 = if (shadow) 2 else capped(v, sizeLevel(&bike_level[draw_slot % bike_level.len], gfx.pixelSize(pos, s.length), bike_full_px, bike_mid_px));
    const body = switch (level) {
        0 => ha.body,
        1 => ha.mid orelse ha.body,
        else => ha.far orelse ha.mid orelse ha.body,
    };

    if (!shadow and far2 < soft_reach * soft_reach) contactShadow(base, v, h);

    if (h.two_sided) rlgl.rlDisableBackfaceCulling();

    defer if (h.two_sided) rlgl.rlEnableBackfaceCulling();

    var shell = pos;
    var tilt = basis;

    sagged(v, &shell, &tilt);
    drawPart(r, body, mesh.transform(shell, tilt, h.scale), ha.shine);

    const head = h.head orelse h.front;
    const steer = pose_steer orelse v.steer;
    const turned = rotateBasis(basis, steerAxis(basis, h), -steer);

    if (level == 0) {
        if (ha.fork) |f| drawPart(r, f, mesh.transform(at(shell, tilt, head), rotateBasis(tilt, steerAxis(tilt, h), -steer), h.scale), ha.shine);
    }

    if (level == 2) {
        for ([_]Vec3{ h.front, h.rear }) |axle| tyreAt(r, at(pos, basis, axle), basis, s);
    } else {
        if (ha.wheel) |w| {
            const spot = at(at(pos, basis, head), turned, h.front.sub(head));

            drawPart(r, w, squashed(mesh.transform(spot, rotateBasis(turned, turned.x, v.spin), h.scale), basis, spot.sub(basis.y.scale(s.wheel)), softness(v, 0), v), ha.shine);
        }

        if (ha.rear) |w| {
            const spot = at(pos, basis, h.rear);

            drawPart(r, w, squashed(mesh.transform(spot, rotateBasis(basis, basis.x, v.spin * h.rear_spin), h.scale), basis, spot.sub(basis.y.scale(s.wheel)), softness(v, 1), v), ha.shine);
        }
    }

    r.setSurface(.{ .roughness = 0.5 });
}

const Look = struct { name: []const u8, look: [3]f32 };

const looks = [_]Look{
    .{ .name = "Carry", .look = .{ 1, 0.15, 1 } },
    .{ .name = "MOJ 69", .look = .{ 1, 0.15, 1 } },
    .{ .name = "Fat Boy", .look = .{ 1, 0.15, 1 } },
    .{ .name = "Chiron", .look = .{ 1, 1, 1.45 } },
    .{ .name = "Huayra", .look = .{ 1, 1, 1.45 } },
    .{ .name = "W1", .look = .{ 1, 1, 0.7 } },
    .{ .name = "Supercar GT", .look = .{ 1, 1, 0.78 } },
    .{ .name = "488 Challenge", .look = .{ 1, 1, 0.65 } },
    .{ .name = "Nevera", .look = .{ 1, 1, 1.3 } },
    .{ .name = "CSL Hommage", .look = .{ 1, 1, 1.15 } },
    .{ .name = "Trevita", .look = .{ 1, 1, 1.55 } },
};

fn lookFor(kind: usize) [3]f32 {
    for (looks) |l| {
        if (std.mem.eql(u8, vehicle.specs[kind].name, l.name)) return l.look;
    }

    return .{ 1, 1, 1 };
}

pub var eye: Vec3 = .{};
pub var warm_pending = true;
pub var shine_on = true;

fn shine(maps: ?gfx.CarMaps) ?gfx.CarMaps {
    return if (shine_on) maps else null;
}

fn drawPart(r: *gfx.Renderer, model: rl.Model, transform: rl.Matrix, maps: ?gfx.CarMaps) void {
    if (shine(maps)) |m| r.drawCar(model, transform, m) else r.drawModelLit(model, transform);
}

pub fn warm(r: *gfx.Renderer, art: *const Art) void {
    warm_pending = false;

    const t = mesh.transform(eye.add(.{ .y = -500 }), Basis.yawed(0), 0.001);

    for (art.models, 0..) |slot, kind| {
        const ha = slot orelse continue;

        for ([_]?rl.Model{ ha.body, ha.mid, ha.far, ha.wheel, ha.rear, ha.fork }) |m| {
            if (m) |model| r.drawModelLit(model, t);
        }

        if (shine(ha.shine)) |m| r.drawCar(ha.body, t, m);

        const bike = vehicle.specs[heroes[kind].kind].class == .bike;

        if (shine(if (bike) ha.shine else ha.wheel_shine)) |m| {
            if (ha.wheel) |w| r.drawCar(w, t, m);
        }

        if (shine(if (bike) ha.shine else ha.rear_shine)) |m| {
            if (ha.rear) |w| r.drawCar(w, t, m);
        }

        if (shine(ha.shine)) |m| {
            if (ha.fork) |f| r.drawCar(f, t, m);
        }
    }
}

const Soft = struct { at: Vec3, side: Vec3, ahead: Vec3, strength: f32, patch: bool };

var soft_texture: ?rl.Texture2D = null;
var soft_pixels: [64 * 128]rl.Color = undefined;
var softs: [96]Soft = undefined;
var soft_count: usize = 0;
const soft_reach: f32 = 45;
const soft_lift: f32 = 0.018;
const soft_bias: f32 = 0.06;

fn softTexture() rl.Texture2D {
    if (soft_texture) |t| return t;

    for (0..64) |y| {
        for (0..128) |x| {
            const u = (@as(f32, @floatFromInt(x % 64)) + 0.5) / 32 - 1;
            const v = (@as(f32, @floatFromInt(y)) + 0.5) / 32 - 1;
            const qx = @max(@abs(u) - 0.5, 0);
            const qy = @max(@abs(v) - 0.55, 0);
            const body = std.math.clamp(1 - @sqrt(qx * qx + qy * qy) / 0.42, 0, 1);
            const round = std.math.clamp(1 - @sqrt(u * u + v * v), 0, 1);
            const k = if (x < 64) body * body * (3 - 2 * body) else round * @sqrt(round);

            soft_pixels[y * 128 + x] = .{ .r = 255, .g = 255, .b = 255, .a = @intFromFloat(255 * k) };
        }
    }

    const image: rl.Image = .{ .data = &soft_pixels, .width = 128, .height = 64, .mipmaps = 1, .format = rl.PIXELFORMAT_UNCOMPRESSED_R8G8B8A8 };
    const t = rl.LoadTextureFromImage(image);

    rl.SetTextureFilter(t, rl.TEXTURE_FILTER_BILINEAR);
    rl.SetTextureWrap(t, rl.TEXTURE_WRAP_CLAMP);
    soft_texture = t;

    return t;
}

fn soften(at_point: Vec3, ground: Basis, half_side: f32, half_ahead: f32, strength: f32, patch: bool) void {
    if (soft_count >= softs.len or strength < 2) return;

    softs[soft_count] = .{ .at = at_point.add(ground.y.scale(soft_lift)), .side = ground.x.scale(half_side), .ahead = ground.z.scale(half_ahead), .strength = strength, .patch = patch };
    soft_count += 1;
}

fn contactShadow(pos: Vec3, v: vehicle.Vehicle, h: Hero) void {
    var ground = Basis.yawed(v.yaw);

    ground = rotateBasis(ground, ground.x, -(if (v.remote) v.pitch else v.ground_pitch));
    ground = rotateBasis(ground, ground.z, if (v.remote) v.roll else v.ground_roll);

    const height = if (v.grounded or v.remote) 0 else @max(0, pos.y - terrain.height(pos.x, pos.z));
    const fade = std.math.clamp(1 - height / 2.5, 0, 1);
    const base = pos.add(.{ .y = -height });
    const s = v.spec();

    if (v.twoWheeled()) {
        const tip = @sin(v.lean);
        const wheelie = std.math.clamp(1 - v.wheelie * 5, 0, 1);

        soften(base.add(ground.x.scale(-tip * 0.45)), ground, s.width * 0.5 + 0.24 + @abs(tip) * 0.25, s.length * 0.66, 112 * fade, false);
        soften(base.add(ground.z.scale(h.front.z)), ground, 0.27, 0.46, 190 * fade * wheelie, true);
        soften(base.add(ground.z.scale(h.rear.z)), ground, 0.3, 0.48, 190 * fade, true);

        return;
    }

    soften(base, ground, s.width * 0.64, s.length * 0.63, 128 * fade, false);

    for ([_]Vec3{ h.front, h.rear }) |axle| {
        for ([_]f32{ 1, -1 }) |side| {
            soften(base.add(ground.x.scale(axle.x * side * 0.96)).add(ground.z.scale(axle.z)), ground, 0.4, 0.58, 150 * fade, true);
        }
    }
}

pub fn riderShadow(pos: Vec3, yaw: f32) void {
    const floor = terrain.height(pos.x, pos.z);
    const fade = std.math.clamp(1 - (pos.y - floor) / 2.5, 0, 1);

    soften(.{ .x = pos.x, .y = floor, .z = pos.z }, Basis.yawed(yaw), 0.48, 0.9, 115 * fade, false);
}

fn underfoot(p: Vec3) Vec3 {
    const from = p.y + 0.4;
    var y = terrain.height(p.x, p.z);

    if (shared.floor.height(p.x, p.z, from)) |top| y = @max(y, top);
    if (shared.ramps.height(p.x, p.z, from)) |top| y = @max(y, top);

    y += soft_lift;

    return if (@abs(y - p.y) < 0.35) .{ .x = p.x, .y = y, .z = p.z } else p;
}

pub var soft_on = true;

pub fn flushShadows(r: *gfx.Renderer) void {
    if (!soft_on) soft_count = 0;

    if (soft_count == 0) return;

    const texture = softTexture();

    r.blend(true);
    rlgl.rlDrawRenderBatchActive();
    rlgl.rlSetBlendMode(rl.BLEND_ALPHA);
    rlgl.rlDisableDepthMask();
    rlgl.rlDisableBackfaceCulling();
    rlgl.rlSetTexture(texture.id);
    rlgl.rlBegin(rlgl.RL_QUADS);

    for (softs[0..soft_count]) |q| {
        const from: f32 = if (q.patch) 0.5 else 0;

        rlgl.rlColor4ub(0, 0, 0, @intFromFloat(@min(255, q.strength)));

        for ([_][2]f32{ .{ -1, -1 }, .{ -1, 1 }, .{ 1, 1 }, .{ 1, -1 } }) |c| {
            const on_ground = underfoot(q.at.add(q.side.scale(c[0])).add(q.ahead.scale(c[1])));
            const toward = eye.sub(on_ground);
            const dist = @sqrt(toward.dot(toward));
            const p = on_ground.add(toward.scale(@min(0.3, soft_bias / @max(dist, 0.5) + 0.003)));

            rlgl.rlTexCoord2f(from + (c[0] + 1) * 0.25, (c[1] + 1) * 0.5);
            rlgl.rlVertex3f(p.x, p.y, p.z);
        }
    }

    rlgl.rlEnd();
    rlgl.rlSetTexture(0);
    rlgl.rlDrawRenderBatchActive();
    rlgl.rlEnableBackfaceCulling();
    rlgl.rlEnableDepthMask();
    r.blend(false);
    gfx.draw_calls += 1;
    gfx.draw_tris += soft_count * 2;
    soft_count = 0;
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
    const local = vec(0.36, s.seat, s.seatZ());

    return at(v.prev.lerp(v.pos, alpha), basis, local);
}
