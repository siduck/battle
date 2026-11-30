const std = @import("std");
const pvs = @import("pvs.zig");
const occlude = @import("occlude.zig");
const rl = @import("raylib");
const shared = @import("shared");
const gfx = @import("gfx.zig");
const mesh = @import("mesh.zig");
const ui = @import("ui.zig");
const game_mod = @import("game.zig");
const models_mod = @import("models.zig");
const gunart = @import("gunart.zig");
const propart = @import("propart.zig");
const cover = @import("cover.zig");
const soldier = @import("soldier.zig");
const fx_mod = @import("fx.zig");
const assets = @import("assets.zig");

var fx_state: ?fx_mod.Fx = null;
const vehicleart = @import("vehicleart.zig");
const driving = @import("driving.zig");
const air = @import("air.zig");
const feel = @import("feel.zig");
const reload = @import("reload.zig");
const settings = @import("settings.zig");
const vmhands = @import("vmhands.zig");

const math = shared.math;
const map = shared.map;
const movement = shared.movement;
const weapons = shared.weapons;
const Vec3 = math.Vec3;
const Basis = mesh.Basis;
const Game = game_mod.Game;
const View = game_mod.View;
const Models = models_mod.Models;

pub var base_fov: f32 = 80;

pub fn camera(g: Game, v: View) rl.Camera3D {
    const riding = driving.driving() or air.flying();
    const c: feel.Camera = if (riding) .{} else feel.camera(g.feel, g.bob, settings.head_bob);
    const eye = v.eye.add(v.up.scale(c.y));

    return .{
        .position = v3(eye),
        .target = v3(eye.add(v.forward)),
        .up = v3(rotate(v.up, v.forward, c.roll)),
        .fovy = (base_fov + driving.fov_extra) / g.zoom(),
        .projection = rl.CAMERA_PERSPECTIVE,
    };
}

fn v3(a: Vec3) rl.Vector3 {
    return .{ .x = a.x, .y = a.y, .z = a.z };
}

fn rotate(v: Vec3, axis: Vec3, angle: f32) Vec3 {
    const c = @cos(angle);
    const s = @sin(angle);

    return v.scale(c).add(axis.cross(v).scale(s)).add(axis.scale(axis.dot(v) * (1 - c)));
}

fn rotateBasis(b: Basis, axis: Vec3, angle: f32) Basis {
    return .{ .x = rotate(b.x, axis, angle), .y = rotate(b.y, axis, angle), .z = rotate(b.z, axis, angle) };
}

const Pose = struct {
    origin: Vec3,
    basis: Basis,
};

fn sightHeight(spec: weapons.Spec) f32 {
    return switch (spec.look.optic) {
        .iron => 0.012,
        .dot, .holo => 0.05,
        .scope2 => 0.06,
        .scope4, .scope8, .scope12 => 0.07,
    };
}

fn adsDrop(spec: weapons.Spec, top: ?f32) f32 {
    const sight = sightHeight(spec);

    if (top) |t| return -(t + sight) + ads_lift;

    return -(0.035 + sight);
}

const SwordPose = struct {
    yaw: f32,
    pitch: f32,
    roll: f32,
    x: f32,
    y: f32,
};

const sword_idle: SwordPose = .{ .yaw = 0.12, .pitch = 0.95, .roll = -0.2, .x = 0.2, .y = -0.155 };
const sword_block: SwordPose = .{ .yaw = 0.05, .pitch = 0.3, .roll = -1.45, .x = 0.06, .y = -0.17 };
const sword_staggered: SwordPose = .{ .yaw = 0.6, .pitch = 1.6, .roll = 0.3, .x = 0.3, .y = -0.1 };

const sword_arcs = [4][2]SwordPose{
    .{ .{ .yaw = 1.1, .pitch = 0.15, .roll = -1.45, .x = 0.28, .y = -0.14 }, .{ .yaw = -1.15, .pitch = 0.05, .roll = -1.5, .x = -0.16, .y = -0.2 } },
    .{ .{ .yaw = -0.85, .pitch = 0.7, .roll = 0.9, .x = -0.08, .y = -0.05 }, .{ .yaw = 0.95, .pitch = -0.35, .roll = 1.2, .x = 0.26, .y = -0.33 } },
    .{ .{ .yaw = 0.05, .pitch = 2.1, .roll = -0.1, .x = 0.12, .y = 0.02 }, .{ .yaw = -0.05, .pitch = -0.7, .roll = -0.1, .x = 0.05, .y = -0.38 } },
    .{ .{ .yaw = 0.7, .pitch = 1.9, .roll = -0.6, .x = 0.3, .y = 0.0 }, .{ .yaw = -1.1, .pitch = -0.6, .roll = -0.9, .x = -0.2, .y = -0.36 } },
};

fn easeInOut(t: f32) f32 {
    const k = math.clamp01(t);

    return k * k * (3 - 2 * k);
}

fn mixPose(a: SwordPose, b: SwordPose, t: f32) SwordPose {
    return .{
        .yaw = a.yaw + (b.yaw - a.yaw) * t,
        .pitch = a.pitch + (b.pitch - a.pitch) * t,
        .roll = a.roll + (b.roll - a.roll) * t,
        .x = a.x + (b.x - a.x) * t,
        .y = a.y + (b.y - a.y) * t,
    };
}

fn swordPose(g: Game, v: View) Pose {
    const m = g.melee_state;
    var p = sword_idle;
    var reach: f32 = 0.42;

    if (m.kind != .none) {
        const arc = sword_arcs[@min(m.arc, 3)];
        const t = m.progress();

        if (t < 0.3) {
            p = mixPose(sword_idle, arc[0], easeInOut(t / 0.3));
        } else if (t < 0.47) {
            const k = easeInOut((t - 0.3) / 0.17);

            p = mixPose(arc[0], arc[1], k);
            reach += @sin(k * std.math.pi) * 0.12;
        } else {
            p = mixPose(arc[1], sword_idle, easeInOut((t - 0.47) / 0.53));
        }
    } else if (m.stagger > 0) {
        p = mixPose(sword_idle, sword_staggered, math.clamp01(m.stagger / 0.3));
    } else if (m.block >= 0) {
        p = mixPose(sword_idle, sword_block, easeInOut(m.block / 0.09));
    } else if (m.holding) {
        const c = m.charging();

        p = mixPose(sword_idle, sword_arcs[3][0], easeInOut(math.clamp01(m.hold / 0.25)) * (0.55 + 0.45 * c));

        if (c >= 1) p.x += @sin(g.time * 70) * 0.004;
    }

    if (g.arsenal.switching > 0) p.y -= g.arsenal.switching * 0.8;

    var basis: Basis = .{ .x = v.right, .y = v.up, .z = v.forward.neg() };

    basis = rotateBasis(basis, v.up, p.yaw);
    basis = rotateBasis(basis, basis.x, p.pitch);
    basis = rotateBasis(basis, basis.z, p.roll);

    return .{
        .origin = v.eye.add(v.right.scale(p.x)).add(v.up.scale(p.y)).add(v.forward.scale(reach)),
        .basis = basis,
    };
}

fn gunPose(g: Game, v: View, top: ?f32, art: gunart.Art, rp: ?reload.Pose) ?Pose {
    if (g.dead > 0) return null;

    const spec = g.arsenal.spec();
    const rest = if (spec.class == .melee) swordPose(g, v) else restPose(g, v, top);
    var off = feel.gun(g.feel, g.bob);

    if (rp) |p| off = off.add(p.gun);

    return moved(rest, v, off, local(rest, gripOf(art, spec)));
}

fn moved(p: Pose, v: View, o: feel.Offset, pivot: Vec3) Pose {
    var out = p;

    out = spin(out, pivot, out.basis.z, o.cant);
    out = spin(out, pivot, out.basis.y, o.tip);
    out = spin(out, pivot, out.basis.x, o.rise);
    out = spin(out, v.eye, v.right, o.pitch);
    out = spin(out, v.eye, v.up, o.yaw);
    out = spin(out, v.eye, v.forward, o.roll);
    out.origin = out.origin.add(v.right.scale(o.x)).add(v.up.scale(o.y)).add(v.forward.scale(o.z));

    return out;
}

fn spin(p: Pose, pivot: Vec3, axis: Vec3, angle: f32) Pose {
    if (angle == 0) return p;

    return .{ .origin = pivot.add(rotate(p.origin.sub(pivot), axis, angle)), .basis = rotateBasis(p.basis, axis, angle) };
}

fn local(p: Pose, at: Vec3) Vec3 {
    return p.origin.add(p.basis.x.scale(at.x)).add(p.basis.y.scale(at.y)).add(p.basis.z.scale(at.z));
}

fn gunBox(art: gunart.Art, spec: weapons.Spec) rl.BoundingBox {
    return art.box orelse .{ .min = .{ .x = -0.02, .y = art.bottom, .z = -spec.reach() }, .max = .{ .x = 0.02, .y = art.top, .z = 0.05 } };
}

fn gripOf(art: gunart.Art, spec: weapons.Spec) Vec3 {
    const box = gunBox(art, spec);
    const len = box.max.z - box.min.z;

    return switch (spec.class) {
        .pistol => .{ .y = box.min.y * 0.4, .z = box.max.z - len * 0.25 },
        .melee => .{},
        else => .{ .y = box.min.y * 0.28, .z = box.max.z - len * 0.3 },
    };
}

fn shownScale(weapon: u8) f32 {
    return switch (weapons.specs[weapon].class) {
        .pistol, .melee => 1,
        else => 0.7,
    };
}

pub fn gripDepth(arts: *const [weapons.count]gunart.Art, weapon: u8) f32 {
    const spec = weapons.specs[weapon];

    return -gripOf(arts[weapon], spec).z;
}

fn reloadPose(g: Game, art: gunart.Art) ?reload.Pose {
    const a = g.arsenal;
    const spec = a.spec();

    if (force_reload) |t| return reload.sample(reload.kind(spec, art.mag != null), t, false, spec.mag);

    if (g.feel.reloadPhase(a.reloading)) |t| {
        const missing = spec.mag -| a.current().mag;

        return reload.sample(reload.kind(spec, art.mag != null), t, g.feel.reload_empty, missing);
    }

    if (reload.boltAction(spec) and a.cooldown > 0 and a.reloading <= 0) {
        var p = reload.sample(.bolt, 1 - a.cooldown / spec.interval, false, 0);

        p.gun = feel.Offset.mix(.{}, p.gun, 1 - g.ads);
        p.hand *= 1 - g.ads;

        return p;
    }

    return null;
}

fn restPose(g: Game, v: View, top: ?f32) Pose {
    const a = g.arsenal;
    const spec = a.spec();
    const ads = if (spec.class == .special or ads_irons != null) 0 else g.ads;
    var down = -0.165 + (0.165 + adsDrop(spec, top)) * ads;
    const launcher = spec.class == .launcher;
    const kick = if (launcher) 0 else a.kick * (1 - ads);
    const tilt = kick * 0.05;
    var reach: f32 = 0.27 - kick * 0.03;

    if (scope_eyepiece) |ez| reach += (scope_relief + ez - reach) * ads;

    if (spec.class != .pistol) reach += vm_reach * (1 - ads);
    if (spec.class != .pistol) down -= vm_down * (1 - ads);
    if (spec.class == .shotgun) reach += shotgun_ads_reach * ads;
    reach += ads_back * ads;

    if (spec.class == .pistol) {
        reach += pistol_reach * (1 - ads) + pistol_ads_reach * ads;
        down += pistol_down * (1 - ads);
    }

    if (launcher) {
        reach += launcher_reach * (1 - ads);
        down += launcher_lift * (1 - ads);
    }

    if (a.switching > 0) down -= a.switching * 0.8;

    var basis: Basis = .{ .x = v.right, .y = v.up, .z = v.forward.neg() };

    basis = rotateBasis(basis, v.right, tilt);

    if (spec.class != .melee) {
        basis = rotateBasis(basis, v.up, (if (launcher) launcher_yaw else yaw_side) * (1 - ads));
        basis = rotateBasis(basis, v.forward, (if (launcher) launcher_roll else roll_side) * (1 - ads));

        if (launcher) basis = rotateBasis(basis, v.right, launcher_pitch * (1 - ads));
    }

    if (a.swing > 0) {
        const t = a.swing / 0.28;
        const s = @sin(t * std.math.pi);

        basis = rotateBasis(basis, v.up, s * 0.9);
        basis = rotateBasis(basis, v.right, -s * 0.4);
        reach += s * 0.1;
    }

    const side = (if (launcher) launcher_side else 0.19) * (1 - ads);

    const pose: Pose = .{
        .origin = v.eye.add(v.right.scale(side)).add(v.up.scale(down)).add(v.forward.scale(reach)),
        .basis = basis,
    };

    if (ads_irons) |sights| return downSights(pose, v, sights, g.ads, a.switching);

    return pose;
}

fn downSights(hip: Pose, v: View, sights: gunart.Irons, t: f32, switching: f32) Pose {
    const line = sights.front.sub(sights.rear).normalize();
    const level = line.cross(.{ .y = 1 }).normalize();
    const flat = level.add(level.cross(line).scale(@tan(sights.roll))).normalize();
    const high = flat.cross(line);
    const aim: Basis = .{
        .x = v.right.scale(flat.x).add(v.up.scale(high.x)).add(v.forward.scale(line.x)),
        .y = v.right.scale(flat.y).add(v.up.scale(high.y)).add(v.forward.scale(line.y)),
        .z = v.right.scale(flat.z).add(v.up.scale(high.z)).add(v.forward.scale(line.z)),
    };
    const rear = local(.{ .origin = .{}, .basis = aim }, sights.rear);
    const origin = v.eye.add(v.forward.scale(sights.relief)).sub(rear).add(v.up.scale(-switching * 0.8));
    const z = hip.basis.z.lerp(aim.z, t).normalize();
    const lean = hip.basis.x.lerp(aim.x, t);
    const x = lean.sub(z.scale(lean.dot(z))).normalize();

    return .{ .origin = hip.origin.lerp(origin, t), .basis = .{ .x = x, .y = z.cross(x), .z = z } };
}

pub fn drawGunBare(r: *gfx.Renderer, models: *const Models, arts: *const [weapons.count]gunart.Art, weapon: u8, origin: Vec3, basis: Basis, s: f32, near: bool) void {
    const art = arts[weapon];
    const length = if (art.box) |box| box.max.z - box.min.z else 0.5;
    const size = gfx.pixelSize(origin, length * s);
    const lod = if (near and size >= gunart.near_pixels) null else art.lods[if (size >= gunart.middle_pixels) 0 else 1];
    const transform = mesh.transform(origin, basis, s);

    if (lod orelse art.bare orelse art.body) |body| r.drawModel(body, transform) else r.draw(models.guns[weapon], transform, true);

    if (size >= gunart.optic_pixels) drawBotOptic(r, art, near and size >= gunart.full_pixels, origin, basis, s);
}

fn drawBotOptic(r: *gfx.Renderer, art: gunart.Art, near: bool, origin: Vec3, basis: Basis, s: f32) void {
    const o = art.optic orelse return;

    if (o.kind == gunart.none) return;

    const far = if (near) null else gunart.optic_lods[o.kind][0];
    const model = far orelse gunart.optic_bare[o.kind] orelse return;
    const at = origin.add(basis.y.scale(o.y * s)).add(basis.z.scale(o.z * s));
    const turned: Basis = .{ .x = basis.x.neg(), .y = basis.y, .z = basis.z.neg() };

    r.drawModel(model, mesh.transform(at, turned, o.scale * s));
}

pub var skin: weapons.Rarity = .common;
pub var yaw_side: f32 = 0.26;
pub var show_hands = true;
pub var force_reload: ?f32 = null;
pub var blocky_hands = true;
pub var arm_scale: f32 = 0.85;
pub var r_off: Vec3 = .{};
pub var l_off: Vec3 = .{};
pub var vm_reach: f32 = -0.12;
pub var scope_eyepiece: ?f32 = null;
var optic_see_through = false;
var aim_optic: ?gunart.Mount = null;
pub var scope_relief: f32 = 0.1;
pub var ads_back: f32 = 0;
var ads_slide: f32 = 0;
var ads_irons: ?gunart.Irons = null;
pub var vm_down: f32 = -0.015;
pub var l_roll: f32 = 0;
pub var melee_tilt: f32 = -1.57;
pub var l_roll_far: f32 = 0;
pub var pistol_reach: f32 = 0.1;
const pistol_ads_reach: f32 = 0.34;
const pistol_ads_slide: f32 = 0.048;
const shotgun_ads_reach: f32 = 0.1;
pub var pistol_down: f32 = 0.03;
pub var roll_side: f32 = -0.05;
pub var ads_lift: f32 = 0;
pub var launcher_reach: f32 = -0.12;
pub var launcher_lift: f32 = 0.07;
pub var launcher_side: f32 = 0.2;
pub var launcher_yaw: f32 = 0.12;
pub var launcher_roll: f32 = -0.03;
pub var launcher_pitch: f32 = -0.18;
pub var grab_ahead: f32 = 0.1;
pub var grab_below: f32 = 0.03;
var left_busy = false;
var rocket_grab: ?Grab = null;
const Grab = struct { at: Vec3, away: Vec3, k: f32 };
const rocket_scale: f32 = 0.55;
const shell_scale: f32 = 0.13;
const round_scale: f32 = 0.11;

fn reloadAnchor(kind: reload.Kind, art: gunart.Art, spec: weapons.Spec) Vec3 {
    const box = gunBox(art, spec);
    const len = box.max.z - box.min.z;

    return switch (kind) {
        .mag => if (art.mag) |m| m.seat else .{ .y = box.min.y * 0.6, .z = box.max.z - len * 0.45 },
        .pistol => if (art.mag) |m| m.seat else .{ .y = box.min.y * 0.7, .z = box.max.z - len * 0.25 },
        .rocket => if (art.mag) |m| m.seat else .{ .y = (box.min.y + box.max.y) * 0.5, .z = box.min.z },
        .shells => .{ .y = box.min.y * 0.5, .z = box.max.z - len * 0.42 },
        .bolt => .{ .x = 0.03, .y = box.max.y * 0.45, .z = box.max.z - len * 0.32 },
        .single => if (art.bolt) |b| .{ .x = b.hi.x, .y = b.lo.y + (b.hi.y - b.lo.y) * 0.3, .z = b.hi.z - (b.hi.z - b.lo.z) * 0.12 } else .{ .x = 0.03, .y = box.max.y * 0.45, .z = box.max.z - len * 0.32 },
        .simple => .{},
    };
}

fn rocketGrab(v: View, pose: Pose, art: gunart.Art, spec: weapons.Spec, rp: ?reload.Pose) ?Grab {
    const p = rp orelse return null;

    if (p.hand < 0.001) return null;

    const item = local(pose, reloadAnchor(.rocket, art, spec).add(p.item));
    const k = p.hand * p.hand * (3 - 2 * p.hand);

    const away = pose.origin.add(v.right.scale(-0.3)).add(v.up.scale(-0.5));

    return .{ .at = item.add(pose.basis.z.scale(-grab_ahead)).add(pose.basis.y.scale(-grab_below)), .away = away, .k = k };
}

fn reloadItems(r: *gfx.Renderer, models: *const Models, v: View, pose: Pose, art: gunart.Art, spec: weapons.Spec, rp: ?reload.Pose, kind: reload.Kind) void {
    const p = rp orelse reload.Pose{};
    const item = local(pose, reloadAnchor(kind, art, spec).add(p.item));
    const carried = rp != null and p.hand > 0.05;

    r.setSurface(.{ .roughness = 0.6 });

    if (kind == .rocket and carried and art.mag == null) r.draw(models.rocket, mesh.transform(item, pose.basis, rocket_scale), false);

    if (kind == .shells and p.hand > 0.5) r.draw(models.rocket, mesh.transform(item, pose.basis, shell_scale), false);

    if (kind == .single and p.round > 0.5) r.draw(models.rocket, mesh.transform(item.add(pose.basis.z.scale(-0.06)).add(pose.basis.y.scale(0.012)), pose.basis, round_scale), false);

    if (rp == null or p.hand < 0.01 or !show_hands or rocket_grab != null) return;

    const down = v.up.neg();
    const hold = switch (kind) {
        .rocket => if (art.mag != null) item.add(pose.basis.z.scale(0.05)).add(down.scale(0.03)).add(v.right.scale(-0.012)) else item.add(pose.basis.z.scale(0.2 * rocket_scale)).add(down.scale(0.035)),
        .bolt, .single => item,
        else => item.add(down.scale(0.045)),
    };
    const rest = pose.origin.add(v.right.scale(-0.3)).add(down.scale(0.5));
    const k = p.hand * p.hand * (3 - 2 * p.hand);
    const hand = rest.lerp(hold, k);
    const elbow = if (kind == .rocket) hand.add(down.scale(0.26)).add(v.right.scale(-0.14)).add(v.forward.scale(-0.3)) else hand.add(down.scale(0.4)).add(v.right.scale(-0.2)).add(v.forward.scale(-0.15));

    r.setSurface(.{ .roughness = 0.9 });

    const vm_hold = if (kind == .rocket) hold else item.add(down.scale(0.012));

    if (vmhands.draw(r, if (kind == .rocket) .guard_l else .mag_l, mesh.transform(rest.lerp(vm_hold, k), pose.basis, 1))) return;

    if (!blocky_hands) {
        if (armModels()) |am| r.drawModel(am[1], mesh.transform(hand, pose.basis, arm_scale));

        return;
    }

    limb(r, models.block_sleeve, hand.add(elbow.sub(hand).normalize().scale(0.05)), elbow, 0.045);
    r.draw(models.block_glove, mesh.transform(hand, pose.basis, 1.1), false);
}

const skin_colors = [_][3]rl.Color{
    .{ .{ .r = 232, .g = 234, .b = 236, .a = 255 }, .{ .r = 52, .g = 58, .b = 66, .a = 255 }, .{ .r = 255, .g = 40, .b = 170, .a = 255 } },
    .{ .{ .r = 236, .g = 232, .b = 224, .a = 255 }, .{ .r = 48, .g = 52, .b = 58, .a = 255 }, .{ .r = 255, .g = 120, .b = 20, .a = 255 } },
    .{ .{ .r = 225, .g = 232, .b = 238, .a = 255 }, .{ .r = 30, .g = 62, .b = 120, .a = 255 }, .{ .r = 40, .g = 220, .b = 255, .a = 255 } },
    .{ .{ .r = 70, .g = 62, .b = 160, .a = 255 }, .{ .r = 40, .g = 42, .b = 50, .a = 255 }, .{ .r = 150, .g = 255, .b = 40, .a = 255 } },
    .{ .{ .r = 60, .g = 150, .b = 160, .a = 255 }, .{ .r = 44, .g = 48, .b = 54, .a = 255 }, .{ .r = 255, .g = 90, .b = 40, .a = 255 } },
};

fn drawSkinned(r: *gfx.Renderer, model: rl.Model, transform: rl.Matrix, weapon: u8) void {
    const tier = @backingInt(skin);

    if (tier < 9 or r.phase != .main) return r.drawModel(model, transform);

    for (model.materials[0..@intCast(model.materialCount)]) |m| {
        if (m.maps[0].texture.id > 1) return r.drawModel(model, transform);
    }

    const set = skin_colors[(@as(usize, weapon) + tier) % skin_colors.len];
    const mats = model.materials[0..@intCast(model.materialCount)];
    var saved: [24]rl.Color = undefined;
    const n = @min(mats.len, saved.len);

    for (mats[0..n], 0..) |*m, i| {
        saved[i] = m.maps[0].color;

        m.maps[0].color = switch (i % 3) {
            0 => set[0],
            1 => set[1],
            else => set[2],
        };
    }

    r.drawModel(model, transform);

    for (mats[0..n], 0..) |*m, i| m.maps[0].color = saved[i];
}

pub fn drawGun(r: *gfx.Renderer, models: *const Models, arts: *const [weapons.count]gunart.Art, weapon: u8, origin: Vec3, basis: Basis, s: f32) void {
    const art = arts[weapon];
    const length = if (art.box) |box| box.max.z - box.min.z else 0.5;
    const size = gfx.pixelSize(origin, length * s);
    const lod = if (size >= gunart.near_pixels * 2) null else art.lods[if (size >= gunart.middle_pixels) 0 else 1];

    drawArt(r, models, art, lod orelse art.bare orelse art.body, weapon, origin, basis, s);
}

fn drawViewGun(r: *gfx.Renderer, models: *const Models, art: gunart.Art, weapon: u8, pose: Pose, rp: ?reload.Pose, kind: reload.Kind) void {
    if (kind == .single) {
        const b = art.bolt orelse return drawArt(r, models, art, art.body, weapon, pose.origin, pose.basis, 1);
        const p = rp orelse return drawArt(r, models, art, art.body, weapon, pose.origin, pose.basis, 1);

        drawArt(r, models, art, b.frame, weapon, pose.origin, pose.basis, 1);
        drawSkinned(r, b.part, mesh.transform(local(pose, .{ .z = p.slide }), pose.basis, 1), weapon);

        return;
    }

    const mag = art.mag orelse return drawArt(r, models, art, art.body, weapon, pose.origin, pose.basis, 1);
    const p = rp orelse return drawArt(r, models, art, art.body, weapon, pose.origin, pose.basis, 1);

    if (kind == .rocket and reload.rocketSeated(p)) return drawArt(r, models, art, art.body, weapon, pose.origin, pose.basis, 1);

    if (kind != .mag and kind != .pistol and kind != .rocket) return drawArt(r, models, art, art.body, weapon, pose.origin, pose.basis, 1);

    drawArt(r, models, art, mag.frame, weapon, pose.origin, pose.basis, 1);
    drawSkinned(r, mag.part, mesh.transform(local(pose, p.item), pose.basis, 1), weapon);
}

fn drawRocket(r: *gfx.Renderer, models: *const Models, arts: *const [weapons.count]gunart.Art, p: game_mod.Projectile) void {
    const at = p.shown();
    const facing = Basis.facing(p.heading);
    const basis = rotateBasis(facing, facing.z, p.spin);
    const mag = arts[comptime weapons.indexOf("Boomer")].mag orelse return r.draw(models.rocket, mesh.transform(at, facing, 1), true);
    const seat = mag.seat;
    const head = at.sub(basis.x.scale(seat.x)).sub(basis.y.scale(seat.y)).sub(basis.z.scale(seat.z));

    if (!gfx.sphereVisible(at, 0.6)) return;

    r.drawModel(mag.part, mesh.transform(head, basis, 1));
    r.draw(models.rocket_motor, mesh.transform(at, basis, 1), false);
}

fn drawArt(r: *gfx.Renderer, models: *const Models, art: gunart.Art, shown: ?rl.Model, weapon: u8, origin: Vec3, basis: Basis, s: f32) void {
    const body = shown orelse {
        r.draw(models.guns[weapon], mesh.transform(origin, basis, s), true);

        return;
    };

    drawSkinned(r, body, mesh.transform(origin, basis, s), weapon);

    if (art.extra) |extra| {
        const at = origin.add(basis.x.scale(extra.offset.x * s)).add(basis.y.scale(extra.offset.y * s)).add(basis.z.scale(extra.offset.z * s));

        r.drawModel(extra.model, mesh.transform(at, basis, s));
    }
    drawOptic(r, art, origin, basis, s);
}

fn scopeSetup(art: gunart.Art) void {
    scope_eyepiece = null;

    const o = art.optic orelse return;

    if (o.kind == gunart.none) return;

    scope_eyepiece = gunart.eyepiece(o);
    scope_relief = gunart.relief(o);
}

fn drawOptic(r: *gfx.Renderer, art: gunart.Art, origin: Vec3, basis: Basis, s: f32) void {
    const o = aim_optic orelse art.optic orelse return;

    if (o.kind == gunart.none) return;

    const model = (if (optic_see_through) gunart.optic_open[o.kind] else gunart.optic_models[o.kind]) orelse return;
    const at = origin.add(basis.y.scale(o.y * s)).add(basis.z.scale(o.z * s));
    const turned: Basis = .{ .x = basis.x.neg(), .y = basis.y, .z = basis.z.neg() };

    r.drawModel(model, mesh.transform(at, turned, o.scale * s));
}

fn limb(r: *gfx.Renderer, m: rl.Mesh, a: Vec3, b: Vec3, radius: f32) void {
    const d = b.sub(a);
    const len = d.length();

    if (len < 1e-4) return;

    const y = d.scale(1 / len);
    const ref: Vec3 = if (@abs(y.y) > 0.9) .{ .x = 1 } else .{ .y = 1 };
    const x = ref.cross(y).normalize();
    const z = x.cross(y);
    const t: rl.Matrix = .{
        .m0 = x.x * radius,
        .m1 = x.y * radius,
        .m2 = x.z * radius,
        .m4 = d.x,
        .m5 = d.y,
        .m6 = d.z,
        .m8 = z.x * radius,
        .m9 = z.y * radius,
        .m10 = z.z * radius,
        .m12 = a.x,
        .m13 = a.y,
        .m14 = a.z,
        .m15 = 1,
    };

    r.draw(m, t, false);
}

var hand_models: ?[2]rl.Model = null;
var arm_models: ?[2]rl.Model = null;
var arm_tried = false;

fn armModels() ?[2]rl.Model {
    if (arm_models) |h| return h;

    if (arm_tried) return null;

    arm_tried = true;

    var a: [512]u8 = undefined;
    var b: [512]u8 = undefined;
    const right = rl.LoadModel(assets.file(&a, "characters/arm_r.glb").ptr);
    const left = rl.LoadModel(assets.file(&b, "characters/arm_l.glb").ptr);

    if (right.meshCount == 0 or left.meshCount == 0) return null;

    arm_models = .{ right, left };

    return arm_models;
}

fn handModels() ?[2]rl.Model {
    if (hand_models) |h| return h;

    var a: [512]u8 = undefined;
    var b: [512]u8 = undefined;
    const right = rl.LoadModel(assets.file(&a, "characters/hand_r.glb").ptr);
    const left = rl.LoadModel(assets.file(&b, "characters/hand_l.glb").ptr);

    if (right.meshCount == 0 or left.meshCount == 0) return null;

    hand_models = .{ right, left };

    return hand_models;
}

fn arm(r: *gfx.Renderer, models: *const Models, shoulder: Vec3, hand: Vec3, out: Vec3, down: Vec3, glove_basis: Basis) void {
    _ = shoulder;
    _ = out;
    _ = down;
    r.draw(models.glove, mesh.transform(hand, glove_basis, 0.85), false);
}

fn vmArms(r: *gfx.Renderer, spec: weapons.Spec, weapon: usize, pose: Pose, grip_local: Vec3) bool {
    r.setSurface(.{ .roughness = 0.9 });

    if (spec.class == .melee) return vmhands.draw(r, .fist_r, mesh.transform(local(pose, grip_local), pose.basis, 1));

    if (spec.class == .launcher) {
        const gb = rocket_grab orelse return true;

        _ = vmhands.draw(r, .vgrip_low_l, mesh.transform(gb.away.lerp(gb.at, gb.k), rotateBasis(pose.basis, pose.basis.x, vmhands.model_rake), 1));

        return true;
    }

    const h = vmhands.holds[weapon] orelse return false;
    const slid = h.grip.add(.{ .y = -ads_slide, .z = ads_slide * @tan(h.rake) });
    const grip = mesh.transform(local(pose, slid), rotateBasis(pose.basis, pose.basis.x, vmhands.model_rake - h.rake), 1);

    if (!vmhands.draw(r, .grip_r, grip)) return false;

    if (left_busy) return true;

    if (spec.class == .pistol) {
        _ = vmhands.draw(r, .cup_l, grip);

        return true;
    }

    if (h.vertical) {
        _ = vmhands.draw(r, .vgrip_l, mesh.transform(local(pose, h.fore), rotateBasis(pose.basis, pose.basis.x, vmhands.model_rake - h.fore_rake), 1));

        return true;
    }

    _ = vmhands.draw(r, .guard_l, mesh.transform(local(pose, h.fore), pose.basis, 1));

    return true;
}

fn arms(r: *gfx.Renderer, models: *const Models, arts: *const [weapons.count]gunart.Art, g: Game, v: View, pose: Pose) void {
    const held = g.arsenal.current();
    const spec = held.spec();
    const art = arts[held.weapon];
    const down = v.up.neg();
    const box: rl.BoundingBox = art.box orelse .{ .min = .{ .x = -0.02, .y = art.bottom, .z = -spec.reach() }, .max = .{ .x = 0.02, .y = art.top, .z = 0.05 } };
    const len = box.max.z - box.min.z;
    const low = box.min.y;
    const grip_local: Vec3 = switch (spec.class) {
        .pistol => .{ .x = -0.008, .y = low * 0.4, .z = box.max.z - len * 0.25 },
        .melee => .{ .y = -0.01, .z = @min(0.06, box.max.z * 0.5) },
        else => .{ .x = -0.012, .y = low * 0.28, .z = box.max.z - len * 0.3 },
    };
    const fore_local: Vec3 = switch (spec.class) {
        .pistol => .{ .x = -0.025, .y = low * 0.55, .z = box.max.z - len * 0.32 },
        else => .{ .x = -0.01, .y = low * 0.04, .z = box.min.z + len * 0.3 },
    };
    const at = struct {
        fn p(o: Vec3, b: Basis, l: Vec3) Vec3 {
            return o.add(b.x.scale(l.x)).add(b.y.scale(l.y)).add(b.z.scale(l.z));
        }
    }.p;
    const right_hand = at(pose.origin, pose.basis, grip_local);
    const left_hand = at(pose.origin, pose.basis, fore_local);
    const right_shoulder = v.eye.add(v.right.scale(0.26)).add(down.scale(0.4)).add(v.forward.scale(-0.04));
    const left_shoulder = v.eye.add(v.right.scale(-0.2)).add(down.scale(0.4)).add(v.forward.scale(0.02));
    const glove_r: Basis = .{ .x = pose.basis.x, .y = pose.basis.y, .z = pose.basis.z };
    const glove_l = Basis{ .x = pose.basis.y.neg(), .y = pose.basis.x, .z = pose.basis.z };

    if (vmArms(r, spec, held.weapon, pose, grip_local)) return;

    if (blocky_hands) {
        const kb: f32 = if (spec.class == .pistol) 0.85 else 1;
        const gr = at(right_hand, pose.basis, .{ .y = -0.015, .z = 0.015 }).add(down.scale(0.03 * g.ads));
        const er = gr.add(down.scale(0.4)).add(pose.basis.z.scale(0.35)).add(v.right.scale(0.3));

        r.setSurface(.{ .roughness = 0.9 });

        limb(r, models.block_sleeve, gr.add(er.sub(gr).normalize().scale(0.05)), er, 0.06);
        r.draw(models.block_glove, mesh.transform(gr, pose.basis, kb * 1.2), false);

        return;
    }

    if (armModels()) |am| {
        r.setSurface(.{ .roughness = 0.9 });
        const ro: Vec3 = switch (spec.class) {
            .pistol => .{ .y = 0.05 - 0.03 * g.ads, .z = 0.04 },
            .melee => .{ .y = -0.02, .z = -0.03 - 0.07 * math.clamp01((len - 0.35) / 0.6) },
            else => .{ .y = 0.018, .z = 0.058 },
        };
        const lo: Vec3 = .{ .y = 0.005 - 0.035 * g.ads, .z = -0.02 * g.ads };

        const rs: f32 = if (spec.class == .pistol) arm_scale * (0.92 - 0.12 * g.ads) else arm_scale;

        const rb = if (spec.class == .melee) rotateBasis(pose.basis, pose.basis.x, melee_tilt) else pose.basis;

        r.drawModel(am[0], mesh.transform(at(right_hand, pose.basis, ro.add(r_off)), rb, rs));

        if (spec.class != .melee and spec.class != .pistol and !left_busy) {
            const reach_fwd = math.clamp01((-fore_local.z - 0.25) / 0.35);
            const lb = rotateBasis(pose.basis, pose.basis.z, (l_roll + l_roll_far * reach_fwd) * (1 - g.ads));

            r.drawModel(am[1], mesh.transform(at(left_hand, pose.basis, lo.add(l_off)), lb, arm_scale));
        }

        return;
    }

    if (handModels()) |hands| {
        const k: f32 = if (spec.class == .pistol) 0.9 else std.math.clamp((box.max.y - box.min.y) / 0.19, 0.7, 1.0) * 1.05;

        const cuff_r = at(right_hand, pose.basis, .{ .x = 0.004 * k, .y = -0.062 * k, .z = 0.05 * k });
        const end_r = cuff_r.add(down.scale(0.5)).add(pose.basis.z.scale(0.22)).add(v.right.scale(0.06));

        const sleeves = spec.class != .melee and g.ads < 0.3;

        r.setSurface(.{ .roughness = 0.9 });

        if (sleeves) limb(r, models.sleeve, cuff_r, end_r, 0.045);

        r.drawModel(hands[0], mesh.transform(right_hand, pose.basis, k));

        if (spec.class != .melee and spec.class != .pistol) {
            const cuff_l = at(left_hand, pose.basis, .{ .x = -0.015 * k, .y = -0.075 * k, .z = 0.065 * k });
            const end_l = cuff_l.add(down.scale(0.6)).add(pose.basis.z.scale(0.18)).add(v.right.scale(-0.05));

            r.setSurface(.{ .roughness = 0.9 });

            if (sleeves) limb(r, models.sleeve, cuff_l, end_l, 0.043);

            r.drawModel(hands[1], mesh.transform(left_hand, pose.basis, k));
        }

        return;
    }

    arm(r, models, right_shoulder, right_hand, v.right, down, glove_r);

    if (spec.class != .melee) arm(r, models, left_shoulder, left_hand, v.right.neg(), down, glove_l);
}

fn drawChunks(r: *gfx.Renderer, v: View) void {
    const fwd = Vec3{ .x = v.forward.x, .z = v.forward.z };
    const flen = fwd.length();
    const f = if (flen > 0.01) fwd.scale(1 / flen) else Vec3{ .z = 1 };
    const shadow = r.phase == .shadow;

    var order: [512]u16 = undefined;
    var keys: [512]f32 = undefined;
    const n = @min(models_mod.chunks.len, order.len);

    for (0..n) |i| {
        const c = models_mod.chunks[i];

        order[i] = @intCast(i);
        keys[i] = (c.cx - v.eye.x) * (c.cx - v.eye.x) + (c.cz - v.eye.z) * (c.cz - v.eye.z);
    }

    std.mem.sort(u16, order[0..n], &keys, struct {
        fn less(k: *[512]f32, a: u16, b: u16) bool {
            return k[a] < k[b];
        }
    }.less);

    for (order[0..n]) |ci| {
        const c = &models_mod.chunks[ci];
        const d = Vec3{ .x = c.cx - v.eye.x, .z = c.cz - v.eye.z };
        const dist = d.length();

        if (shadow and dist > 200 + c.r) continue;

        if (dist > c.r * 1.2 and d.scale(1 / dist).dot(f) < -0.35 and !shadow) continue;

        if (dist > 760) continue;

        if (!shadow and !gfx.sphereVisible(.{ .x = c.cx, .y = 20, .z = c.cz }, c.r + 45)) continue;

        if (!shadow and !pvs.visible(v.eye, .{ .x = c.cx, .z = c.cz }, c.r)) continue;

        const near = dist < 140 + c.r;

        r.setSurface(.{ .roughness = 1, .metallic = 0 });

        const ground = if (near) c.hi else c.lo;

        r.setDetailMode(1);
        r.setSea(true);

        if (ground.triangleCount > 0) r.draw(ground, mesh.identity, near);

        r.setSea(false);
        r.setDetailMode(0);

        if (dist < 480 + c.r) {
            r.setSurface(.{ .roughness = 0.75, .metallic = 0.05 });

            r.setDeco(true);

            for (c.things[0..c.things_n]) |m| r.draw(m, mesh.identity, dist < 220 + c.r);

            r.setDeco(false);
        }
    }
}

fn dust(eye: Vec3, t: f32) void {
    const cur = shared.terrain.current;

    if (cur != .facility and cur != .conquest) return;

    const inside = indoors(eye);
    const span: f32 = if (inside) 18 else 26;
    const col: rl.Color = if (inside) .{ .r = 236, .g = 228, .b = 204, .a = 150 } else .{ .r = 214, .g = 198, .b = 160, .a = 130 };

    for (0..70) |i| {
        const f: f32 = @floatFromInt(i);
        const hx = @abs(@mod(@sin(f * 12.9898) * 43758.5453, 1.0));
        const hz = @abs(@mod(@sin(f * 78.233) * 24634.634, 1.0));
        const hy = @abs(@mod(@sin(f * 39.425) * 14325.159, 1.0));
        const x = eye.x - span / 2 + @mod(hx * span + t * (0.35 + hy * 0.4) - eye.x, span);
        const z = eye.z - span / 2 + @mod(hz * span + t * 0.15 - eye.z, span);
        const y = eye.y - 1.2 + @mod(hy * 5 + @sin(t * 0.6 + f) * 0.3, 5);
        const sz: f32 = 0.025 + hy * 0.02;

        rl.DrawCubeV(.{ .x = x, .y = y, .z = z }, .{ .x = sz, .y = sz, .z = sz }, col);
    }
}

fn indoors(eye: Vec3) bool {
    for (shared.world.hangar_zones[0..shared.world.hangar_count]) |h| {
        if (@abs(eye.x - h[0]) < 13.6 and @abs(eye.z - h[1]) < 9.4 and eye.y < h[2] + 9.5) return true;
    }

    return shared.terrain.current == .facility and @abs(eye.x) < 56 and @abs(eye.z) < 44 and eye.y < 17;
}

pub const Panorama = View;

pub fn statics(r: *gfx.Renderer, models: *const Models, scenery: *propart.Props, v: View) void {
    scenery.draw(r, v.eye, v.forward);
    r.setDeco(true);
    r.draw(models.world, mesh.identity, true);

    for (models_mod.extraMeshes()) |em| r.draw(em, mesh.identity, true);

    r.setDeco(false);

    if (shared.terrain.current != .courtyard) drawChunks(r, v);
}

pub fn panorama(r: *gfx.Renderer, set: models_mod.Scenery, scenery: *propart.Props, v: View) void {
    r.ambientBoost(1);
    r.setDetailMode(0);
    r.setSurface(.{ .roughness = 0.9, .metallic = 0 });
    r.setPropDetail(true);
    scenery.draw(r, v.eye, v.forward);
    r.setPropDetail(false);
    r.setSurface(.{ .roughness = 1, .metallic = 0 });
    r.setDeco(true);
    r.draw(set.world, mesh.identity, true);

    for (models_mod.extraMeshes()) |em| r.draw(em, mesh.identity, true);

    r.setDeco(false);

    drawChunks(r, v);
    r.setDetailMode(0);
    r.setSurface(.{ .roughness = 0.9, .metallic = 0 });
    r.setPropDetail(true);
    scenery.drawFootings(r, v.eye, v.forward);
    r.setPropDetail(false);
    r.setSurface(.{ .roughness = 1, .metallic = 0 });
    r.setSea(true);
    r.draw(set.backdrop, mesh.identity, false);
    r.setSea(false);
    r.drawSky();
    scenery.drawGlass(r, v.eye, v.forward);
}

pub var clean_shot = false;

pub var part_ms: [7]f32 = @splat(0);
pub var test_models: [6]?rl.Model = @splat(null);
pub var test_spots: [6]rl.Matrix = undefined;
pub var skip: u32 = 0;

fn drawSoldiers(r: *gfx.Renderer, rig: *soldier.Rig, kit: soldier.Kit, models: *const Models, arts: *const [weapons.count]gunart.Art, g: *const Game, eye: Vec3, dt: f32) void {
    @call(.never_inline, soldier.draw, .{ r, rig, kit, models, arts, g, eye, g.accumulator / movement.dt, dt });
}

fn on(bit: u32) bool {
    return skip & bit == 0;
}
var part_t: f64 = 0;

fn mark(i: usize) void {
    const now = rl.GetTime();

    if (i > 0) part_ms[i - 1] += @floatCast(now - part_t);
    part_t = now;
}

pub fn scene(r: *gfx.Renderer, models: *const Models, arts: *const [weapons.count]gunart.Art, scenery: *propart.Props, rig: *soldier.Rig, kit: soldier.Kit, cars: *const vehicleart.Art, g: Game, v: View, dt: f32) void {
    mark(0);

    r.ambientBoost(if (indoors(v.eye)) 1.8 else 1);
    r.setDetailMode(0);
    r.setSurface(.{ .roughness = 0.9, .metallic = 0 });
    r.setPropDetail(true);
    if (on(4)) scenery.draw(r, v.eye, v.forward);

    for (test_models, test_spots) |m, at| {
        if (m) |model| r.drawModel(model, at);
    }
    mark(2);
    if (on(8)) cover.draw(r, v.eye);
    mark(3);
    r.setPropDetail(false);
    r.setSurface(.{ .roughness = 1, .metallic = 0 });
    r.setDeco(true);

    if (on(16)) r.draw(models.world, mesh.identity, true);

    for (models_mod.extraMeshes()) |em| r.draw(em, mesh.identity, true);

    r.setDeco(false);

    if (shared.terrain.current != .courtyard and on(2)) drawChunks(r, v);

    if (on(4)) {
        r.setDetailMode(0);
        r.setSurface(.{ .roughness = 0.9, .metallic = 0 });
        r.setPropDetail(true);
        scenery.drawFootings(r, v.eye, v.forward);
        r.setPropDetail(false);
    }

    mark(1);
    r.setDetailMode(0);
    r.setSurface(.{ .roughness = 0.5 });

    for (g.drops.items) |d| {
        if (!d.active) continue;

        const gap = d.pos.sub(v.eye).length();

        if (gap > 90 or (gap > 3 and (!gfx.sphereVisible(d.pos, 1.5) or !pvs.visible(v.eye, d.pos, 1)))) continue;

        if (r.phase == .main and gap > 3 and occlude.around(d.pos, 2.5, 1.5, 6)) continue;

        const bob: Vec3 = .{ .y = @sin(d.phase * 1.3) * 0.08 };

        const near = gap < 40;

        skin = if (near) d.held.rarity else .common;
        drawGun(r, models, arts, d.held.weapon, d.pos.add(bob), Basis.yawed(d.phase), 1.6 * shownScale(d.held.weapon));
        skin = .common;

        if (near) r.draw(models.beams[@backingInt(d.held.rarity)], mesh.transform(d.pos, Basis.world, 1), false);
    }

    for (g.pickups.items) |p| {
        if (!p.active) continue;

        const gap = p.pos.sub(v.eye).length();

        if (gap > 90 or (gap > 3 and (!gfx.sphereVisible(p.pos, 1) or !pvs.visible(v.eye, p.pos, 1)))) continue;

        if (r.phase == .main and gap > 3 and occlude.around(p.pos, 1.5, 1, 1.5)) continue;

        const m = if (p.kind == .ammo) models.pickup else models.medkit;
        const at = p.pos.add(.{ .y = @sin(p.phase) * 0.12 });

        r.draw(m, mesh.transform(at, Basis.yawed(p.phase * 0.6), 1), true);
    }

    r.setSheen(0.75);

    vehicleart.eye = v.eye;

    if (vehicleart.warm_pending and r.phase == .main) vehicleart.warm(r, cars);

    air.view_eye = v.eye;

    for (g.vehicles) |car| {
        if (!on(1024)) break;

        const to = car.pos.sub(v.eye);
        const dist = to.length();
        const limit: f32 = if (r.phase == .shadow) 45 else 220;

        if (dist > limit) continue;

        if (dist > 6 and r.phase != .shadow and (!gfx.sphereVisible(car.pos, 6) or !pvs.visible(v.eye, car.pos, 4))) continue;

        if (dist > 8 and r.phase == .main and occlude.around(car.pos, 7, 2, 6)) continue;

        vehicleart.draw(r, cars, car, g.accumulator / movement.dt);
    }

    if (r.phase == .main) vehicleart.flushShadows(r);

    air.draw(r, models, g.accumulator / movement.dt);
    r.setSheen(0);

    if (driving.current(&g)) |car| {
        const alpha = g.accumulator / movement.dt;
        const basis = vehicleart.bodyBasis(car);
        const aiming = g.ads > 0.3 or g.arsenal.flash > 0 or driving.lean > 0.3;
        const s = car.spec();
        const drop = driving.riderDrop(car);
        var seat_at = driving.riderPoint(car, alpha, driving.place);
        var body = basis;

        if (driving.lean > 0.01 and !car.twoWheeled()) {
            const k = driving.lean;
            const k2 = k * k * (3 - 2 * k);
            const side = driving.windowSide(driving.place);
            const out = side * (s.width * 0.5 + 0.05) - 0.36 * side;
            const flat = Vec3{ .x = v.forward.x, .z = v.forward.z };
            const turn = std.math.atan2(flat.dot(basis.x), flat.dot(basis.z));

            seat_at = seat_at.add(basis.x.scale(out * k2)).add(basis.y.scale(@max(0.42, s.height * 0.3) * k2));
            body = rotateBasis(body, basis.z, -side * 0.55 * k2);
            body = rotateBasis(body, basis.y, -turn * 0.7 * k2);
        }

        if (std.c.getenv("DF_NORIDER") == null) soldier.drawRider(r, rig, kit, models, arts, settings.character, settings.outfit(), seat_at, body, drop, driving.riderPose(&g, driving.seat.?, driving.place), g.arsenal.current().weapon, if (aiming) v.forward else null, g.arsenal.flash / 0.05, dt);
    }

    const aim_w = rig.aim_w;
    const aim_yaw = rig.aim_yaw;
    const aim_pitch = rig.aim_pitch;

    for (g.bots.items, 0..) |b, i| {
        if (!b.active or !b.riding) continue;

        const k = b.seat orelse continue;

        if (k >= g.vehicles.len) continue;

        const car = g.vehicles[k];

        rig.aim_w = 0;
        soldier.drawRider(r, rig, kit, models, arts, soldier.lookOf(b, i), soldier.colorsOf(b, i), driving.riderPoint(car, 1, b.place), vehicleart.bodyBasis(car), driving.riderDrop(car), driving.riderPose(&g, k, b.place), b.weapon, null, 0, 0);
    }

    rig.aim_w = aim_w;
    rig.aim_yaw = aim_yaw;
    rig.aim_pitch = aim_pitch;

    r.setSurface(.{ .roughness = 0.7 });
    mark(4);
    if (on(32)) drawSoldiers(r, rig, kit, models, arts, &g, v.eye, dt);
    mark(5);
    r.setSurface(.{ .roughness = 0.5 });

    for (g.projectiles.items) |p| {
        if (!p.active) continue;

        switch (p.kind) {
            .rocket => drawRocket(r, models, arts, p),
            .grenade => r.draw(models.grenade, mesh.transform(p.pos, Basis.yawed(p.spin), 1), true),
            .orb => r.draw(models.orb, mesh.transform(p.pos, Basis.world, 1), true),
            .fireball => {},
            .gun => if (p.item) |item| drawGun(r, models, arts, item.weapon, p.pos, rotateBasis(Basis.facing(p.heading), Basis.facing(p.heading).x, p.spin * 1.5), 1.4 * shownScale(item.weapon)),
        }
    }

    r.setDetailMode(0);
    r.setSurface(.{ .roughness = 1, .metallic = 0 });

    r.setSea(true);

    if (on(256)) r.draw(models.backdrop, mesh.identity, false);

    r.setSea(false);

    if (on(1)) r.drawSky();
    scenery.drawGlass(r, v.eye, v.forward);

    if (fx_state == null) fx_state = fx_mod.Fx.init();

    r.blend(true);
    fx_mod.rocket_smoke = on(1024);
    fx_state.?.draw(r, g, .{ .right = v.right, .up = v.up, .eye = v.eye, .forward = v.forward, .muzzle = v.muzzle });

    if (r.phase != .shadow) dust(v.eye, g.time);
    r.blend(false);
    mark(6);

    if (driving.driving() or air.flying() or clean_shot or !on(64)) return;

    r.clearDepth();
    r.viewmodelProjection();
    r.ambientBoost(if (indoors(v.eye)) 2.1 else 1.35);
    r.setSurface(.{ .roughness = 0.5, .metallic = 0.08 });

    const held_art = arts[g.arsenal.current().weapon];
    var aim_art = held_art;

    if (held_art.optic) |o| aim_art.optic = gunart.aimed(o, g.currentZoom(), g.magnified());

    const sight_top: ?f32 = if (aim_art.optic) |o| o.eye - sightHeight(g.arsenal.spec()) else if (held_art.body != null) held_art.top else null;

    scopeSetup(aim_art);
    ads_back = held_art.back;
    ads_irons = held_art.irons;
    ads_slide = if (g.arsenal.spec().class == .pistol) pistol_ads_slide * g.ads else 0;

    if (g.arsenal.spec().class == .special) scope_eyepiece = null;

    gfx.vm_near = if (scope_eyepiece != null) 0.02 + @max(0, scope_relief - 0.05) * math.clamp01((g.ads - 0.4) / 0.4) else 0.02;
    r.viewmodelProjection();

    const rp = reloadPose(g, held_art);
    const shown = if (g.fullScope()) null else gunPose(g, v, sight_top, held_art, rp);

    if (shown) |pose| {
        const a = g.arsenal;
        const held = a.current();
        const spec = held.spec();
        const kind = if (rp != null and a.reloading <= 0 and force_reload == null) reload.Kind.bolt else reload.kind(spec, held_art.mag != null);

        skin = held.rarity;
        r.setSheen(1);
        optic_see_through = g.ads > 0.5;
        aim_optic = if (g.ads > 0.5) aim_art.optic else null;
        drawViewGun(r, models, held_art, held.weapon, pose, rp, kind);
        aim_optic = null;
        optic_see_through = false;
        skin = .common;
        r.setSurface(.{ .roughness = 0.85 });
        r.setSheen(0.45);
        rocket_grab = if (kind == .rocket and held_art.mag != null) rocketGrab(v, pose, held_art, spec, rp) else null;
        left_busy = if (rp) |p| p.hand > 0.3 and rocket_grab == null else false;
        if (show_hands) arms(r, models, arts, g, v, pose);
        reloadItems(r, models, v, pose, held_art, spec, rp, kind);
        r.setSheen(0);

        if (r.phase == .main) {
            const box = gunBox(held_art, spec);
            const tip: Vec3 = .{ .y = (box.min.y + box.max.y) * 0.5, .z = box.min.z };
            const mouth: Vec3 = if (held_art.mag) |m| .{ .y = m.seat.y, .z = m.seat.z } else tip;
            const muzzle = local(pose, if (spec.class == .launcher) mouth else tip);

            r.blend(true);
            fx_state.?.flash(.{ .right = v.right, .up = v.up, .eye = v.eye, .forward = v.forward, .muzzle = muzzle }, g);
            r.blend(false);
        }

        r.setSurface(.{ .roughness = 0.5, .metallic = 0.08 });

        if (spec.class != .melee and arts[held.weapon].body == null) {
            const band_at = pose.origin.add(pose.basis.x.scale(0.022)).add(pose.basis.y.scale(-0.004));

            r.draw(models.bands[@backingInt(held.rarity)], mesh.transform(band_at, pose.basis, 1), false);
        }
    }
}

const Projector = struct {
    cam: rl.Camera3D,
    eye: Vec3,
    forward: Vec3,
    focal: f32,

    fn init(cam: rl.Camera3D, v: View) Projector {
        const h: f32 = @floatFromInt(rl.GetScreenHeight());

        return .{
            .cam = cam,
            .eye = v.eye,
            .forward = v.forward,
            .focal = h * 0.5 / @tan(cam.fovy * 0.5 * std.math.pi / 180),
        };
    }

    fn depth(p: Projector, at: Vec3) f32 {
        return at.sub(p.eye).dot(p.forward);
    }

    fn point(p: Projector, at: Vec3) ?rl.Vector2 {
        if (p.depth(at) < 0.1) return null;

        return rl.GetWorldToScreen(v3(at), p.cam);
    }

    fn visible(p: Projector, at: Vec3) ?rl.Vector2 {
        const screen = p.point(at) orelse return null;
        const to = at.sub(p.eye);
        const dist = to.length();

        if (dist > 0.4) {
            if (movement.raycast(shared.world.pieces, p.eye, to.scale(1 / dist), dist - 0.35) != null) return null;
        }

        return screen;
    }

    fn pixels(p: Projector, at: Vec3, size: f32) f32 {
        return size * p.focal / @max(0.1, p.depth(at));
    }
};

pub fn overlay(g: Game, v: View, cam: rl.Camera3D, font: rl.Font) void {
    const pr = Projector.init(cam, v);
    const u: f32 = @as(f32, @floatFromInt(rl.GetScreenHeight())) / 900;

    for (g.bots.items) |d| {
        if (!d.alive() or d.remote or d.hp >= d.max_hp) continue;

        const p = pr.visible(d.body.pos.add(.{ .y = 2.15 })) orelse continue;
        const w = 64 * u;

        ui.bar(p.x - w / 2, p.y, w, 8 * u, math.clamp01(d.hp / d.max_hp), ui.red);
    }

    for (g.vehicles, 0..) |car, i| {
        if (!car.alive() or car.hp >= car.spec().hp or driving.seat == i) continue;

        const p = pr.visible(car.pos.add(.{ .y = car.spec().height + 0.6 })) orelse continue;
        const w = 80 * u;

        ui.bar(p.x - w / 2, p.y, w, 8 * u, math.clamp01(car.hp / car.spec().hp), ui.rgba(255, 196, 90, 255));
    }

    var buf: [16]u8 = undefined;

    for (g.popups.items) |pop| {
        if (!pop.active) continue;

        const p = pr.visible(pop.pos) orelse continue;
        const str = std.mem.printSentinel(&buf, "{d}", .{pop.value}, 0) catch continue;
        const size = 30 * u;

        ui.outlined(font, str, p.x - ui.width(font, str, size) / 2, p.y, size, ui.fade(ui.white, pop.life * 2));
    }
}
