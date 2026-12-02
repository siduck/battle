const std = @import("std");
const rl = @import("raylib");
const shared = @import("shared");
const gfx = @import("gfx.zig");
const mesh = @import("mesh.zig");
const rlgl = @import("rlgl");
const soldier = @import("soldier.zig");
const gunart = @import("gunart.zig");
const assets = @import("assets.zig");
const game_mod = @import("game.zig");
const theme = @import("theme.zig");
const app = @import("main.zig");
const settings = @import("settings.zig");
const pack = @import("pack.zig");
const plate = @import("plate.zig");
const ride = @import("ride.zig");
const homeview = @import("homeview.zig");
const slant = @import("slant.zig");
const kit_ui = @import("kit.zig");
const diorama = @import("diorama.zig");
const render = @import("render.zig");

const Vec3 = shared.math.Vec3;
const Basis = mesh.Basis;

pub const backdrop = theme.navy;
pub const studio_color = kit_ui.navy;

pub var visible = false;
pub var turning = false;
pub var drag_yaw: f32 = 0;
pub var scenic = false;
pub var spot: ?homeview.Stand = null;
pub var behind: ?*const fn () void = null;
pub var x_frac: f32 = 0.56;
pub var top_px: f32 = 0;
pub var bottom_px: f32 = 0;
pub var arsenal: game_mod.Arsenal = .{};

var floor: ?rl.Mesh = null;
var lamps: ?rl.Mesh = null;
var loaded = false;
var time: f32 = 0;
var turn: f32 = 0;
var grab: ?f32 = null;
var spin_rate: f32 = 0;
var idle: f32 = 0;
pub var area: rl.Rectangle = .{ .x = 0, .y = 0, .width = 0, .height = 0 };

const tall: f32 = 2.1;
const dist: f32 = 60.5;
const lift: f32 = 11;
const lamp_turns = [_]f32{ -0.66, 0.66 };
const fog_density: f32 = 0.077;
const stand: f32 = 0.06;
const model_height: f32 = 1.86;
const home_share: f32 = 0.755;

pub fn weapon() u8 {
    return if (arsenal.slots[0]) |held| held.weapon else 0;
}

pub fn weaponName() [:0]const u8 {
    return shared.weapons.specs[weapon()].name;
}

var char_buf: [1024]u8 = undefined;
var gun_buf: [1024]u8 = undefined;
var char_path: [:0]const u8 = "";
var tried: [shared.weapons.count]bool = @splat(false);
var settled: f32 = 0;

pub fn prefetch() void {
    if (char_path.len == 0) char_path = assets.file(&char_buf, "characters/soldier.glb");

    if (app.kept_rig == null) soldier.prefetchAnims(char_path);
}

pub fn preload() void {
    if (char_path.len == 0) char_path = assets.file(&char_buf, "characters/soldier.glb");

    if (app.kept_rig == null) app.kept_rig = soldier.Rig.loadOnly(char_path, settings.character);

    if (app.kept_kit == null) app.kept_kit = soldier.Kit.build();

    if (app.kept_arts == null) app.kept_arts = @splat(.{});
}

pub fn finishArts(dir: []const u8) void {
    if (app.kept_arts == null) {
        app.kept_arts = gunart.loadAll(dir);

        return;
    }

    const arts = &app.kept_arts.?;

    for (0..shared.weapons.count) |i| {
        if (arts[i].body == null and !tried[i]) {
            if (gunart.tick) |t| t();

            gunart.loadWeapon(dir, arts, i);
        }
    }

    gunart.loadOptics(dir);
}

pub fn loadArts() void {
    const tick = gunart.tick;

    gunart.tick = null;
    finishArts(assets.dir(&gun_buf, "guns"));
    gunart.tick = tick;
}

fn loadNext() bool {
    const rig = &app.kept_rig.?;
    const arts = &app.kept_arts.?;

    if (rig.loadMoreLooks(char_path)) return true;

    for (0..shared.weapons.count) |i| {
        if (tried[i]) continue;

        tried[i] = true;

        if (arts[i].body == null) gunart.loadWeapon(assets.dir(&gun_buf, "guns"), arts, i);

        return true;
    }

    if (!gunart.optics_loaded) {
        gunart.loadOptics(assets.dir(&gun_buf, "guns"));
        pack.release();

        return true;
    }

    return false;
}

var quiet: f32 = 0;
var pumped_at: f32 = 0;

fn pump(dt: f32) void {
    settled += dt;
    quiet = if (theme.pointer.down or theme.pointer.pressed) 0 else quiet + dt;

    if (settled < 3 or quiet < 2 or settled - pumped_at < 0.25) return;

    if (loadNext()) pumped_at = settled;
}

pub fn control(dt: f32, active: bool, nudge: f32) void {
    const pointer = theme.pointer;

    if (active and pointer.pressed and pointer.over(area)) {
        grab = pointer.at.x;
        spin_rate = 0;
        idle = 0;
    }

    if (grab) |from| {
        const step = (pointer.at.x - from) * 0.01;

        drag_yaw += step;
        spin_rate += (step / @max(dt, 0.001) - spin_rate) * 0.5;
        grab = if (active and pointer.down) pointer.at.x else null;
        idle = 0;

        return;
    }

    if (active and nudge != 0) {
        spin_rate = nudge * 3;
        idle = 0;
    }

    drag_yaw += spin_rate * dt;
    spin_rate *= @exp(-dt * 3.5);
    idle += dt;

    if (idle > 4 and @abs(spin_rate) < 0.05) {
        const turns = std.math.tau;
        const home = @round(drag_yaw / turns) * turns;

        drag_yaw += (home - drag_yaw) * @min(1, dt * 1.2);
    }
}

pub fn load(r: *gfx.Renderer) void {
    if (loaded) return;

    loaded = true;

    preload();

    const first = weapon();

    if (app.kept_arts.?[first].body == null) gunart.loadWeapon(assets.dir(&gun_buf, "guns"), &app.kept_arts.?, first);

    tried[first] = true;
    r.enableSkinning(&app.kept_rig.?.model);

    var b: mesh.Builder = .{};

    b.style = .{ .color = .{ kit_ui.slab.r, kit_ui.slab.g, kit_ui.slab.b } };
    b.cylinder(.{ .y = -0.1 }, .{ .y = stand - 0.02 }, 0.64, 48, true);
    b.style = .{ .color = .{ kit_ui.line.r, kit_ui.line.g, kit_ui.line.b } };
    b.cylinder(.{ .y = -0.1 }, .{ .y = stand }, 0.55, 48, true);
    floor = b.finish();

    var glow: mesh.Builder = .{};

    glow.style = .{ .color = .{ kit_ui.red.r, kit_ui.red.g, kit_ui.red.b }, .glow = 230 };

    for (lamp_turns) |turned| {
        const side = Basis.yawed(turned);

        glow.box(side.z.scale(0.642).add(.{ .y = -0.025 }), side, .{ .x = 0.115, .y = 0.012, .z = 0.006 });
    }

    lamps = glow.finish();
}

fn spin(p: Vec3, angle: f32) rl.Vector3 {
    const c = @cos(angle);
    const s = @sin(angle);

    return .{ .x = p.x * c + p.z * s, .y = p.y, .z = -p.x * s + p.z * c };
}

fn tone(c: rl.Color) [3]f32 {
    return .{ @as(f32, @floatFromInt(c.r)) / 255, @as(f32, @floatFromInt(c.g)) / 255, @as(f32, @floatFromInt(c.b)) / 255 };
}

const View = struct {
    camera: rl.Camera3D,
    feet: f32,
    facing: f32,
    focus: f32,
    azimuth: f32 = 0,
};

fn studio(r: *const gfx.Renderer, w: f32, h: f32) View {
    const room = @max(h * 0.4, h - top_px - bottom_px);
    const span = tall * h / room;
    const fovy = std.math.radiansToDegrees(2 * std.math.atan(span / (2 * dist)));
    const look_y = tall - (h / 2 - top_px) * span / h;
    const shift = -(x_frac - 0.5) * span * (w / h);
    const azimuth = std.math.atan2(r.sun_dir.x, r.sun_dir.z) - 0.6;

    return .{
        .camera = .{
            .position = spin(.{ .x = shift, .y = look_y + lift, .z = dist }, azimuth),
            .target = spin(.{ .x = shift, .y = look_y, .z = 0 }, azimuth),
            .up = .{ .x = 0, .y = 1, .z = 0 },
            .fovy = fovy,
            .projection = rl.CAMERA_PERSPECTIVE,
        },
        .feet = stand,
        .facing = azimuth + std.math.atan2(shift, dist) + 0.45,
        .focus = x_frac,
        .azimuth = azimuth,
    };
}

pub fn standing() homeview.Stand {
    return spot orelse homeview.stand();
}

pub fn scene(w: f32, h: f32) rl.Rectangle {
    const at = standing();

    return if (spot == null) plate.place(w, h, at.feet) else plate.around(w, h, at.feet, at.height / home_share);
}

fn outdoors(w: f32, h: f32) View {
    const at = standing();
    const focal = plate.focal * scene(w, h).height;
    const away = focal * model_height / at.height;
    const feet = at.feet;
    const eye = away * @tan(std.math.atan((feet.y - h / 2) / focal) + plate.pitch);
    const shift = (w / 2 - feet.x) * away / focal;
    const settled_shift = (w / 2 - at.feet.x) * away / focal;

    return .{
        .camera = .{
            .position = .{ .x = shift, .y = eye, .z = away },
            .target = .{ .x = shift, .y = eye - away * @tan(plate.pitch), .z = 0 },
            .up = .{ .x = 0, .y = 1, .z = 0 },
            .fovy = std.math.radiansToDegrees(2 * std.math.atan(h / (2 * focal))),
            .projection = rl.CAMERA_PERSPECTIVE,
        },
        .feet = 0.045,
        .facing = std.math.atan2(settled_shift, away) + 0.45,
        .focus = at.feet.x / w,
    };
}

fn feetInView(cam: rl.Camera3D) Vec3 {
    const pos: Vec3 = .{ .x = cam.position.x, .y = cam.position.y, .z = cam.position.z };
    const ahead = (Vec3{ .x = cam.target.x - pos.x, .y = cam.target.y - pos.y, .z = cam.target.z - pos.z }).normalize();
    const right = ahead.cross(.{ .y = 1 }).normalize();
    const up = right.cross(ahead);
    const rel = pos.neg();

    return .{ .x = rel.dot(right), .y = rel.dot(up), .z = rel.dot(ahead) };
}

const stance_feet = [2]rl.Vector3{ .{ .x = 0.34, .y = 0, .z = 0.07 }, .{ .x = -0.32, .y = 0, .z = -0.06 } };
const gun_aim: Vec3 = .{ .x = 0.74, .y = -0.57, .z = 0.35 };

const Carry = struct {
    stance: ride.Ready,
    grip: Vec3,
    aim: Vec3,
};

fn along(from: Vec3, aim: Vec3, by: f32, down: f32) rl.Vector3 {
    const p = from.add(aim.scale(by));

    return .{ .x = p.x, .y = p.y - down, .z = p.z };
}

fn carry(rig: *const soldier.Rig, art: gunart.Art, which: u8) Carry {
    const spec = shared.weapons.specs[which];
    const length = if (art.box) |b| b.max.z - b.min.z else spec.reach();
    const chest = soldier.chestAt(rig, time);
    const aim = gun_aim.normalize();
    const breath = @sin(time * std.math.tau / 4.2);
    const settle = std.math.tanh(2.2 * @sin(time * std.math.tau / 14));
    const scan = std.math.tanh(1.8 * @sin(time * std.math.tau / 18 + 0.6));
    const grip: Vec3 = .{ .x = chest.x - 0.14 + 0.004 * @sin(time * 0.9) + 0.006 * settle, .y = chest.y - 0.025 + 0.006 * breath, .z = chest.z + 0.27 };
    const fore = std.math.clamp((length - 0.25) * 0.55, 0.015, 0.32);

    return .{
        .grip = grip,
        .aim = aim,
        .stance = .{
            .drop = 0.03 - 0.006 * breath,
            .feet = stance_feet,
            .toes = .{ 0.55, -0.3 },
            .hands = .{ along(grip, aim, fore, 0.035), along(grip, aim, -0.01, 0.065) },
            .fingers = .{ .{ .x = -0.45, .y = -0.15, .z = 0.88 }, .{ .x = 0.78, .y = -0.2, .z = 0.6 } },
            .thumbs = .{ .{ .x = 0.8, .y = -0.4, .z = 0.42 }, .{ .x = 0.35, .y = 0.92, .z = -0.1 } },
            .elbows = .{ .{ .x = 0.8, .y = -0.6, .z = -0.15 }, .{ .x = -0.85, .y = -0.5, .z = -0.25 } },
            .head = 0.04 + 0.125 * scan,
            .shift = 0.014 * settle,
            .breath = 0.03 * breath,
            .lean = 0.012 * settle,
        },
    };
}

fn planted(pos: Vec3, yaw: f32) [2]Vec3 {
    const basis = Basis.yawed(yaw);
    var out: [2]Vec3 = @splat(pos);

    for (&out, stance_feet) |*at, foot| at.* = pos.add(basis.x.scale(foot.x * soldier.scale)).add(basis.z.scale((foot.z + 0.04) * soldier.scale));

    return out;
}

fn shadow(camera: rl.Camera3D, feet: [2]Vec3) void {
    const tall_px = standing().height;
    var soles: [2]rl.Vector2 = undefined;

    for (&soles, feet) |*at, foot| at.* = rl.GetWorldToScreen(.{ .x = foot.x, .y = foot.y, .z = foot.z }, camera);

    const middle: rl.Vector2 = .{ .x = (soles[0].x + soles[1].x) / 2 + tall_px * 0.07, .y = (soles[0].y + soles[1].y) / 2 - tall_px * 0.008 };

    slant.ellipse(middle, tall_px * 0.34, tall_px * 0.05, theme.fade(rl.BLACK, 0.55));

    for (soles) |at| {
        const sole: rl.Vector2 = .{ .x = at.x + tall_px * 0.012, .y = at.y + tall_px * 0.004 };

        slant.ellipse(sole, tall_px * 0.11, tall_px * 0.024, theme.fade(rl.BLACK, 0.78));
        slant.ellipse(sole, tall_px * 0.06, tall_px * 0.013, theme.fade(rl.BLACK, 0.7));
    }
}

fn dusk(r: *gfx.Renderer) void {
    r.sun_dir = (Vec3{ .x = -0.66, .y = 0.6, .z = 0.46 }).normalize();
    r.sun_light = .{ 1.42, 1.12, 0.84 };
    r.sky_fill = .{ 0.56, 0.66, 0.9 };
    r.ground_fill = .{ 0.46, 0.4, 0.35 };
    r.fog = 0;
}

fn rim(r: *gfx.Renderer) void {
    r.sun_dir = (Vec3{ .x = 0.86, .y = 0.3, .z = -0.42 }).normalize();
    r.sun_light = .{ 1.3, 0.98, 0.86 };
    r.sky_fill = .{ 0, 0, 0 };
    r.ground_fill = .{ 0, 0, 0 };
}

fn operator(r: *gfx.Renderer, rig: *soldier.Rig, kit: soldier.Kit, arts: *const [shared.weapons.count]gunart.Art, feet: f32, yaw: f32, aim: Vec3, held: ?Carry, posed: bool) void {
    const pos: Vec3 = .{ .y = feet };

    if (held) |c| {
        if (posed) soldier.drawReadyAt(r, rig, arts, settings.character, 2, false, settings.outfit(), pos, yaw, weapon(), c.grip, c.aim) else soldier.drawReady(r, rig, arts, settings.character, settings.outfit(), pos, yaw, time, c.stance, weapon(), c.grip, c.aim);

        return;
    }

    _ = soldier.drawStill(r, rig, kit, arts, settings.character, settings.outfit(), pos, yaw, .idle, time, weapon(), aim);
}

pub fn draw(r: *gfx.Renderer, clock: f32, dt: f32) void {
    if (!visible) return;

    load(r);

    if (app.kept_rig == null or app.kept_arts == null) return;

    app.kept_rig.?.loadLookAt(char_path, settings.character);

    const wanted = weapon();

    if (app.kept_arts.?[wanted].body == null and !tried[wanted]) {
        tried[wanted] = true;
        gunart.loadWeapon(assets.dir(&gun_buf, "guns"), &app.kept_arts.?, wanted);
    }

    const rig = &app.kept_rig.?;
    const kit = app.kept_kit orelse return;
    const arts = &app.kept_arts.?;
    const w: f32 = @floatFromInt(rl.GetScreenWidth());
    const h: f32 = @floatFromInt(rl.GetScreenHeight());
    const outside = scenic;

    const view = if (outside) outdoors(w, h) else studio(r, w, h);
    const mouse = rl.GetMousePosition();
    const want = std.math.clamp((mouse.x / @max(w, 1) - view.focus) * 0.9, -0.45, 0.45);

    time += dt;
    turn += (want - turn) * @min(1, dt * 3);

    const yaw = view.facing + drag_yaw + (if (turning) 0.61 * @sin(time * 0.5) else turn + 0.05 * @sin(time * 0.6));
    const aim = shared.math.lookDir(yaw - 0.1, -0.35);
    const before = r.*;

    const held = carry(rig, arts[weapon()], weapon());

    if (outside) {
        diorama.draw(r, scene(w, h), feetInView(view.camera), clock, dt);
        shadow(view.camera, planted(.{ .y = view.feet }, yaw));
        rlgl.rlDrawRenderBatchActive();
        dusk(r);
    } else {
        r.fog = fog_density;
        r.fog_color = tone(studio_color);
    }

    if (!outside) {
        rl.ClearBackground(studio_color);

        if (behind) |paint| paint();

        rlgl.rlDrawRenderBatchActive();
    }

    r.haze = 0;
    r.keep_color = true;
    r.begin(view.camera, clock);
    r.ambientBoost(1);
    r.setSurface(.{ .roughness = 0.9, .metallic = 0 });

    if (!outside) if (floor) |f| r.draw(f, mesh.transform(.{}, Basis.world, 1), false);
    if (!outside) if (lamps) |f| r.draw(f, mesh.transform(.{}, Basis.yawed(view.azimuth), 1), false);

    if (render.skip & 32 == 0) operator(r, rig, kit, arts, view.feet, yaw, aim, held, false);

    r.setSurface(.{ .roughness = 1, .metallic = 0 });
    r.end();

    if (outside) {
        rim(r);
        r.begin(view.camera, clock);
        r.blend(true);
        rl.BeginBlendMode(rl.BLEND_ADDITIVE);

        if (render.skip & 32 == 0 and render.skip & 4096 == 0) operator(r, rig, kit, arts, view.feet, yaw, aim, held, true);

        rl.EndBlendMode();
        r.end();
    }

    r.keep_color = false;
    r.fog = before.fog;
    r.fog_color = before.fog_color;
    r.haze = before.haze;
    r.sun_dir = before.sun_dir;
    r.sun_light = before.sun_light;
    r.sky_fill = before.sky_fill;
    r.ground_fill = before.ground_fill;

    pump(dt);
}
