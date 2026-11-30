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

const Vec3 = shared.math.Vec3;
const Basis = mesh.Basis;

pub const backdrop = theme.navy;

pub var visible = false;
pub var turning = false;
pub var head: ?rl.Vector2 = null;
pub var x_frac: f32 = 0.56;
pub var top_px: f32 = 0;
pub var bottom_px: f32 = 0;
pub var arsenal: game_mod.Arsenal = .{};

var floor: ?rl.Mesh = null;
var loaded = false;
var time: f32 = 0;
var turn: f32 = 0;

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

pub fn loadArts() void {
    if (app.kept_arts != null) return;

    var buf: [1024]u8 = undefined;
    const tick = gunart.tick;

    gunart.tick = null;
    app.kept_arts = gunart.loadAll(assets.dir(&buf, "guns"));
    gunart.tick = tick;
}

fn load(r: *gfx.Renderer) void {
    if (loaded) return;

    loaded = true;

    var buf: [1024]u8 = undefined;

    if (app.kept_rig == null) app.kept_rig = soldier.Rig.load(assets.file(&buf, "characters/soldier.glb"));

    if (app.kept_kit == null) app.kept_kit = soldier.Kit.build();

    loadArts();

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

    const yaw = azimuth + std.math.atan2(shift, dist) + 0.8 + (if (turning) time * 0.6 else turn + 0.05 * @sin(time * 0.6));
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
}
