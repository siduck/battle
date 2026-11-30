const std = @import("std");
const rl = @import("raylib");
const shared = @import("shared");
const gfx = @import("gfx.zig");
const mesh = @import("mesh.zig");
const soldier = @import("soldier.zig");
const gunart = @import("gunart.zig");
const assets = @import("assets.zig");
const game_mod = @import("game.zig");
const theme = @import("theme.zig");
const app = @import("main.zig");
const settings = @import("settings.zig");
const pack = @import("pack.zig");

const Vec3 = shared.math.Vec3;
const Basis = mesh.Basis;

pub const backdrop = theme.navy;

pub var visible = false;
pub var turning = false;
pub var drag_yaw: f32 = 0;
pub var head: ?rl.Vector2 = null;
pub var x_frac: f32 = 0.56;
pub var top_px: f32 = 0;
pub var bottom_px: f32 = 0;
pub var arsenal: game_mod.Arsenal = .{};

var floor: ?rl.Mesh = null;
var loaded = false;
var time: f32 = 0;
var turn: f32 = 0;
var grab: ?f32 = null;
var spin_rate: f32 = 0;
var idle: f32 = 0;
pub var area: rl.Rectangle = .{ .x = 0, .y = 0, .width = 0, .height = 0 };

const tall: f32 = 2.1;
const dist: f32 = 60.5;
const lift: f32 = 4;
const fog_density: f32 = 0.077;
const stand: f32 = 0.06;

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

fn pump(dt: f32) void {
    settled += dt;

    if (settled < 0.6) return;

    const start = rl.GetTime();

    while (loadNext()) {
        if (rl.GetTime() - start > 0.004) break;
    }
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

fn load(r: *gfx.Renderer) void {
    if (loaded) return;

    loaded = true;

    preload();

    const first = weapon();

    if (app.kept_arts.?[first].body == null) gunart.loadWeapon(assets.dir(&gun_buf, "guns"), &app.kept_arts.?, first);

    tried[first] = true;
    r.enableSkinning(&app.kept_rig.?.model);

    var b: mesh.Builder = .{};

    b.style = .{ .color = .{ 58, 76, 104 } };
    b.cylinder(.{ .y = -0.2 }, .{ .y = 0 }, 160, 64, true);
    b.style = .{ .color = .{ 70, 90, 120 } };
    b.cylinder(.{ .y = -0.1 }, .{ .y = stand - 0.02 }, 0.86, 48, true);
    b.style = .{ .color = .{ 84, 106, 138 } };
    b.cylinder(.{ .y = -0.1 }, .{ .y = stand }, 0.74, 48, true);
    floor = b.finish();
}

fn spin(p: Vec3, angle: f32) rl.Vector3 {
    const c = @cos(angle);
    const s = @sin(angle);

    return .{ .x = p.x * c + p.z * s, .y = p.y, .z = -p.x * s + p.z * c };
}

fn tone(c: rl.Color) [3]f32 {
    return .{ @as(f32, @floatFromInt(c.r)) / 255, @as(f32, @floatFromInt(c.g)) / 255, @as(f32, @floatFromInt(c.b)) / 255 };
}

pub fn draw(r: *gfx.Renderer, clock: f32, dt: f32) void {
    head = null;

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
    const room = @max(h * 0.4, h - top_px - bottom_px);
    const span = tall * h / room;
    const fovy = std.math.radiansToDegrees(2 * std.math.atan(span / (2 * dist)));
    const look_y = tall - (h / 2 - top_px) * span / h;
    const shift = -(x_frac - 0.5) * span * (w / h);
    const azimuth = std.math.atan2(r.sun_dir.x, r.sun_dir.z) - 0.6;
    const camera: rl.Camera3D = .{
        .position = spin(.{ .x = shift, .y = look_y + lift, .z = dist }, azimuth),
        .target = spin(.{ .x = shift, .y = look_y, .z = 0 }, azimuth),
        .up = .{ .x = 0, .y = 1, .z = 0 },
        .fovy = fovy,
        .projection = rl.CAMERA_PERSPECTIVE,
    };
    const mouse = rl.GetMousePosition();
    const want = std.math.clamp((mouse.x / @max(w, 1) - x_frac) * 0.9, -0.45, 0.45);

    time += dt;
    turn += (want - turn) * @min(1, dt * 3);

    const yaw = azimuth + std.math.atan2(shift, dist) + 0.8 + drag_yaw + (if (turning) 0.61 * @sin(time * 0.5) else turn + 0.05 * @sin(time * 0.6));
    const aim = shared.math.lookDir(yaw - 0.1, -0.35);
    const fog = r.fog;
    const fog_color = r.fog_color;
    const haze = r.haze;

    r.fog = fog_density;
    r.fog_color = tone(backdrop);
    r.haze = 0;
    r.begin(camera, clock);
    rl.ClearBackground(backdrop);
    r.ambientBoost(1);
    r.setSurface(.{ .roughness = 0.9, .metallic = 0 });

    if (floor) |f| r.draw(f, mesh.transform(.{}, Basis.world, 1), false);

    const top = soldier.drawStill(r, rig, kit, arts, settings.character, settings.outfit(), .{ .y = stand }, yaw, .idle, time, weapon(), aim);

    r.setSurface(.{ .roughness = 1, .metallic = 0 });
    r.end();
    r.fog = fog;
    r.fog_color = fog_color;
    r.haze = haze;

    head = rl.GetWorldToScreen(.{ .x = top.x, .y = top.y + 0.34, .z = top.z }, camera);

    pump(dt);
}
