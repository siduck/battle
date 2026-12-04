const std = @import("std");
const rl = @import("raylib");
const rlgl = @import("rlgl");
const shared = @import("shared");
const mesh = @import("mesh.zig");
const icons = @import("icons.zig");
const vehicleart = @import("vehicleart.zig");
const assets = @import("assets.zig");
const theme = @import("theme.zig");
const kit = @import("kit.zig");
const mips = @import("mips.zig");
const app = @import("main.zig");
const gfx = @import("gfx.zig");

const vehicle = shared.vehicle;
const Vec3 = shared.math.Vec3;
const vec = shared.math.vec;

const settle_time: f32 = 0.12;
const idle_spin: f32 = 0.4;
const fovy: f32 = 24;
const pitch: f32 = 0.22;

const Stage = enum { empty, body, ready };

var shader: ?rl.Shader = null;
var view_loc: c_int = 0;
var rim_loc: c_int = 0;
var shine_shader: ?rl.Shader = null;
var shine_view: c_int = 0;
var shine_rim: c_int = 0;
var target: ?rl.RenderTexture2D = null;
var art: vehicleart.Art = .{};
var stage: Stage = .empty;
var loaded: usize = 0;
var wanted: usize = 0;
var wait: f32 = 0;
var yaw: f32 = 0.75;
var spin: f32 = idle_spin;
var grab: ?f32 = null;
var thumbs: [vehicle.count]?rl.Texture2D = @splat(null);
var crops: [vehicle.count]rl.Rectangle = @splat(.{ .x = 0, .y = 0, .width = 0, .height = 0 });
var tried: [vehicle.count]bool = @splat(false);
var budget: u8 = 0;

pub fn frame() void {
    budget = 2;
}

pub fn thumb(kind: usize) ?rl.Texture2D {
    if (thumbs[kind]) |t| return t;

    if (tried[kind] or budget == 0) return null;

    tried[kind] = true;
    budget -= 1;

    var sub: [128]u8 = undefined;
    var buf: [640]u8 = undefined;
    const name = std.fmt.bufPrint(&sub, "ui/vehicles/{s}.png", .{vehicleart.heroes[kind].dir}) catch return null;
    const path = assets.file(&buf, name);

    if (!assets.exists(path)) return null;

    const image = rl.LoadImage(path.ptr);

    if (image.data == null) return null;

    defer rl.UnloadImage(image);

    const tex = mips.upload(image);

    if (tex.id == 0) return null;

    const border = rl.GetImageAlphaBorder(image, 0.04);

    rl.SetTextureFilter(tex, rl.TEXTURE_FILTER_TRILINEAR);
    rl.SetTextureWrap(tex, rl.TEXTURE_WRAP_CLAMP);
    thumbs[kind] = tex;
    crops[kind] = if (border.width > 0 and border.height > 0) border else .{ .x = 0, .y = 0, .width = @floatFromInt(tex.width), .height = @floatFromInt(tex.height) };

    return tex;
}

pub fn picture(kind: usize, r: rl.Rectangle, alpha: f32) void {
    const tex = thumb(kind) orelse return;
    const crop = crops[kind];
    const k = @min(r.width / crop.width, r.height / crop.height);
    const w = @round(crop.width * k);
    const h = @round(crop.height * k);
    const at: rl.Rectangle = .{ .x = @round(r.x + (r.width - w) / 2), .y = @round(r.y + (r.height - h) / 2), .width = w, .height = h };

    rl.DrawTexturePro(tex, crop, at, .{ .x = 0, .y = 0 }, 0, theme.fade(rl.WHITE, alpha));
}

fn drop() void {
    art.unload();
    art = .{};
    stage = .empty;
}

pub fn release() void {
    drop();

    for (&thumbs, &tried) |*t, *seen| {
        if (t.*) |tex| rl.UnloadTexture(tex);

        t.* = null;
        seen.* = false;
    }

    if (target) |t| rl.UnloadRenderTexture(t);

    target = null;

    if (shader) |s| rl.UnloadShader(s);

    shader = null;

    if (shine_shader) |s| rl.UnloadShader(s);

    shine_shader = null;
}

fn step(kind: usize, dt: f32) void {
    if (kind != wanted) {
        wanted = kind;
        wait = settle_time;
    }

    wait = @max(0, wait - dt);

    if (stage != .empty and loaded != wanted) drop();

    var buf: [512]u8 = undefined;

    switch (stage) {
        .empty => {
            if (wait > 0) return;

            loaded = wanted;

            if (art.addBody(assets.dir(&buf, "cars"), loaded)) stage = .body;
        },
        .body => {
            art.addParts(assets.dir(&buf, "cars"), loaded);
            stage = .ready;
        },
        .ready => {},
    }
}

fn control(dt: f32, area: rl.Rectangle, turn: f32) void {
    const pointer = theme.pointer;

    if (pointer.pressed and pointer.over(area)) grab = pointer.at.x;

    if (grab) |from| {
        const moved = -(pointer.at.x - from) * 0.012;

        yaw += moved;
        spin += (moved / @max(dt, 0.001) - spin) * 0.5;
        grab = if (pointer.down) pointer.at.x else null;

        return;
    }

    if (turn != 0) spin = turn * 2.6;

    yaw += spin * dt;
    spin += (idle_spin - spin) * @min(1, dt * 2.5);
}

fn scene(kind: usize, to: rl.RenderTexture2D, angle: f32, floor: bool, fill: f32) void {
    const ha = art.models[kind] orelse return;
    const h = vehicleart.heroes[kind];
    const s = vehicle.specs[kind];

    if (shader == null) {
        shader = icons.loadShader();
        view_loc = rl.GetShaderLocation(shader.?, "viewDir");
        rim_loc = rl.GetShaderLocation(shader.?, "rimColor");
    }

    if (shine_shader == null and ha.shine != null) {
        shine_shader = icons.loadCarShader();
        shine_view = rl.GetShaderLocation(shine_shader.?, "viewDir");
        shine_rim = rl.GetShaderLocation(shine_shader.?, "rimColor");
    }

    const aspect = @as(f32, @floatFromInt(to.texture.width)) / @as(f32, @floatFromInt(to.texture.height));
    const half = @tan(fovy * std.math.pi / 360);
    const wide = if (floor) 0.5 * @sqrt(s.length * s.length + s.width * s.width) else 0.5 * (s.length * @abs(@sin(angle)) + s.width * @abs(@cos(angle)));
    const tall = @max(s.height, if (s.class == .bike) @as(f32, 1.25) else 0) * 0.5 + @sin(pitch) * wide * 0.7;
    const distance = @max(wide / (half * aspect), tall / half) / fill + wide * 0.5;
    const aim = vec(0, s.height * (if (floor) @as(f32, 0.28) else 0.46), 0);
    const back = vec(@sin(angle) * @cos(pitch), @sin(pitch), @cos(angle) * @cos(pitch));
    const eye = aim.add(back.scale(distance));
    const cam: rl.Camera3D = .{
        .position = .{ .x = eye.x, .y = eye.y, .z = eye.z },
        .target = .{ .x = aim.x, .y = aim.y, .z = aim.z },
        .up = .{ .x = 0, .y = 1, .z = 0 },
        .fovy = fovy,
        .projection = rl.CAMERA_PERSPECTIVE,
    };
    const look = back.neg();
    const direction = [3]f32{ look.x, look.y, look.z };
    const rim = [3]f32{ 0.22, 0.34, 0.45 };

    rl.SetShaderValue(shader.?, view_loc, &direction, rl.SHADER_UNIFORM_VEC3);
    rl.SetShaderValue(shader.?, rim_loc, &rim, rl.SHADER_UNIFORM_VEC3);

    if (shine_shader) |sh| {
        rl.SetShaderValue(sh, shine_view, &direction, rl.SHADER_UNIFORM_VEC3);
        rl.SetShaderValue(sh, shine_rim, &rim, rl.SHADER_UNIFORM_VEC3);
    }
    rl.BeginTextureMode(to);
    rl.ClearBackground(.{ .r = 0, .g = 0, .b = 0, .a = 0 });
    rl.BeginMode3D(cam);
    rlgl.rlEnableDepthTest();

    if (floor) {
        const reach = wide * 0.96;

        rl.DrawCylinder(.{ .x = 0, .y = -0.11, .z = 0 }, reach, reach, 0.04, 64, theme.mix(kit.line, kit.muted, 0.22));
        rl.DrawCylinder(.{ .x = 0, .y = -0.08, .z = 0 }, reach * 0.92, reach * 0.92, 0.04, 64, kit.navy);
        rl.DrawCylinder(.{ .x = 0, .y = -0.05, .z = 0 }, reach * 0.82, reach * 0.82, 0.045, 64, kit.raised);
        rlgl.rlDrawRenderBatchActive();
    }

    rlgl.rlDisableBackfaceCulling();
    part(ha.body, mesh.transform(vec(0, -h.ground, 0), mesh.Basis.world, h.scale), ha.shine);

    if (ha.glass) |g| part(g, mesh.transform(vec(0, -h.ground, 0), mesh.Basis.world, h.scale), null);

    if (ha.fork) |f| {
        const head = h.head orelse h.front;

        part(f, mesh.transform(vec(head.x, head.y - h.ground, head.z), mesh.Basis.world, h.scale), ha.shine);
    }

    if (ha.wheel) |w| {
        const bike = s.class == .bike;

        for ([_]Vec3{ h.front, h.rear }, 0..) |base, axle| {
            const model = if (axle == 1) ha.rear orelse w else w;

            for ([_]f32{ 1, -1 }) |side| {
                if (bike and side < 0) continue;

                var basis = mesh.Basis.world;

                if (side < 0) basis = vehicleart.rotateBasis(basis, basis.y, std.math.pi);

                part(model, mesh.transform(vec(base.x * side, base.y - h.ground, base.z), basis, h.scale), if (axle == 1 and ha.rear != null) null else ha.wheel_shine);
            }
        }
    }

    rlgl.rlDrawRenderBatchActive();
    rlgl.rlEnableBackfaceCulling();
    rl.EndMode3D();
    app.dropDepth(false);
    rl.EndTextureMode();
}

fn part(model: rl.Model, transform: rl.Matrix, maps: ?gfx.CarMaps) void {
    for (0..@intCast(model.meshCount)) |k| {
        var m = model.materials[@intCast(model.meshMaterial[k])];

        m.shader = shader.?;

        if (maps) |cm| {
            if (shine_shader) |sh| {
                if (vehicleart.shine_on) {
                    m.shader = sh;
                    m.maps[rl.MATERIAL_MAP_METALNESS].texture = cm.mask;
                    m.maps[rl.MATERIAL_MAP_NORMAL].texture = cm.normal;
                }
            }
        }
        rl.DrawMesh(model.meshes[k], m, transform);
    }
}

pub fn preview(kind: usize, r: rl.Rectangle, dt: f32, turn: f32, alpha: f32) void {
    step(kind, dt);
    control(dt, r, turn);

    const w: c_int = @intFromFloat(@min(1280, r.width * 1.5));
    const h: c_int = @intFromFloat(@as(f32, @floatFromInt(w)) * r.height / r.width);

    if (target) |t| {
        if (t.texture.width != w or t.texture.height != h) {
            rl.UnloadRenderTexture(t);
            target = null;
        }
    }

    if (target == null) {
        target = rl.LoadRenderTexture(w, h);
        rl.SetTextureFilter(target.?.texture, rl.TEXTURE_FILTER_BILINEAR);
    }

    if (stage != .ready or loaded != kind) {
        picture(kind, r, alpha * 0.9);

        return;
    }

    scene(kind, target.?, yaw, true, 1.08);

    const src: rl.Rectangle = .{ .x = 0, .y = 0, .width = @floatFromInt(w), .height = -@as(f32, @floatFromInt(h)) };

    rl.DrawTexturePro(target.?.texture, src, r, .{ .x = 0, .y = 0 }, 0, theme.fade(rl.WHITE, alpha));
}

pub fn bake(dir: []const u8) void {
    const to = rl.LoadRenderTexture(1280, 720);

    defer rl.UnloadRenderTexture(to);

    var buf: [512]u8 = undefined;
    var out: [640]u8 = undefined;

    for (0..vehicle.count) |kind| {
        drop();

        if (!art.addBody(assets.dir(&buf, "cars"), kind)) continue;

        art.addParts(assets.dir(&buf, "cars"), kind);

        const bike = vehicle.specs[kind].class == .bike;

        scene(kind, to, if (bike) 1.2 else 0.78, false, 0.94);

        var image = rl.LoadImageFromTexture(to.texture);

        defer rl.UnloadImage(image);

        rl.ImageFlipVertical(&image);

        const path = std.fmt.bufPrintSentinel(&out, "{s}/{s}.png", .{ dir, vehicleart.heroes[kind].dir }, 0) catch continue;

        _ = rl.ExportImage(image, path.ptr);
    }

    drop();
}
