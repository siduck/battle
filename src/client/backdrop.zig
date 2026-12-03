const std = @import("std");
const rl = @import("raylib");
const shared = @import("shared");
const gfx = @import("gfx.zig");
const models = @import("models.zig");
const assets = @import("assets.zig");
const pack = @import("pack.zig");
const theme = @import("theme.zig");
const mesh = @import("mesh.zig");
const game = @import("main.zig");
const menustage = @import("menustage.zig");
const plate = @import("plate.zig");
const kit = @import("kit.zig");
const soldier = @import("soldier.zig");
const mips = @import("mips.zig");
const memlog = @import("memlog.zig");

const Map = shared.terrain.Map;
const Vec3 = shared.math.Vec3;

const map: Map = .coast;
const focus: Vec3 = .{ .x = -4, .y = 4, .z = -8 };

const Stage = enum { idle, renderer, ground, operator, warm, ready };

var stage: Stage = .idle;
var sky: ?rl.Mesh = null;
var renderer: gfx.Renderer = undefined;
var pristine: gfx.Renderer = undefined;
var previous: Map = .facility;
var facet: f32 = 0;
var clock: f32 = 0;
var shown: f32 = 0;
var held_at: f64 = 0;
var ground_path: [1024]u8 = undefined;
var ground_image: rl.Image = std.mem.zeroes(rl.Image);
var ground_job: ?std.Thread = null;
var ground_done = std.atomic.Value(bool).init(false);
pub var reuse: ?gfx.Renderer = null;

pub fn name() [:0]const u8 {
    return if (shared.maps.get(map)) |d| d.name else "";
}

pub fn begin() void {
    if (stage != .idle or std.c.getenv("DF_NOBACKDROP") != null) return;

    previous = shared.terrain.current;
    facet = shared.terrain.facet;
    shared.terrain.current = map;
    shared.terrain.configure();
    stage = .renderer;
    shown = 0;

    if (reuse == null) decodeGround();
}

fn decodeGround() void {
    var dir: [1024]u8 = undefined;
    const path = gfx.Renderer.groundPath(&ground_path, assets.dir(&dir, "textures"));

    if (path.len == 0 or !assets.exists(path)) return;

    ground_done.store(false, .release);
    ground_job = std.Thread.spawn(.{}, groundWorker, .{path}) catch null;
}

fn groundWorker(path: [:0]const u8) void {
    ground_image = rl.LoadImage(path.ptr);
    ground_done.store(true, .release);
}

pub fn ready() bool {
    return stage == .ready or stage == .idle;
}

pub fn hold() void {
    const w: f32 = @floatFromInt(rl.GetScreenWidth());
    const h: f32 = @floatFromInt(rl.GetScreenHeight());
    const v = theme.view();
    const spin = v.sp(24);

    rl.BeginDrawing();
    rl.ClearBackground(menustage.backdrop);

    if (stage == .warm) warm();

    plate.draw(menustage.scene(w, h), 1);
    theme.spinner(v.right - spin, v.bottom - spin, spin, kit.line, kit.cream);
    rl.EndDrawing();
    held_at = rl.GetTime();
}

fn warm() void {
    const was = .{ menustage.visible, menustage.scenic };

    menustage.visible = true;
    menustage.scenic = true;
    menustage.draw(&renderer, clock, 0);
    menustage.visible = was[0];
    menustage.scenic = was[1];
}

fn pace() void {
    if (rl.GetTime() - held_at > 1.0 / 60.0) hold();
}

pub fn step() void {
    switch (stage) {
        .idle, .ready => {},
        .renderer => {
            var sky_path: [1024]u8 = undefined;

            menustage.prefetch();
            assets.tick = &pace;

            if (sky == null) sky = models.buildSky();

            if (reuse) |r| {
                renderer = r;
                renderer.sky_mesh = sky.?;
            } else {
                renderer = gfx.Renderer.init(assets.file(&sky_path, "sky/sky.hdr"), sky.?);
            }

            assets.tick = null;
            memlog.at("backdrop renderer");
            stage = .ground;
        },
        .ground => {
            if (ground_job) |t| {
                if (!ground_done.load(.acquire)) return;

                t.join();
                ground_job = null;

                if (ground_image.data != null) renderer.useGround(mips.upload(ground_image));

                rl.UnloadImage(ground_image);
                ground_image = std.mem.zeroes(rl.Image);
            } else if (reuse == null) {
                var ground: [1024]u8 = undefined;

                renderer.loadGround(assets.dir(&ground, "textures"));
            }

            pristine = renderer;
            renderer.setGroundMap(null, 0);

            if (shared.maps.get(map)) |d| renderer.applyPalette(d.palette);

            renderer.shadows_on = false;
            renderer.post = false;

            for (0..renderer.cascades) |cascade| {
                renderer.beginShadow(focus, cascade);
                renderer.endShadow();
            }

            memlog.at("backdrop ground");
            stage = .operator;
        },
        .operator => {
            if (!soldier.animsReady()) return;

            assets.tick = &pace;
            menustage.load(&renderer);
            assets.tick = null;
            pack.release();
            mesh.releaseScratch();
            memlog.at("backdrop operator");
            stage = .warm;
        },
        .warm => stage = .ready,
    }
}

pub fn draw(dt: f32) void {

    rl.ClearBackground(if (menustage.visible) menustage.studio_color else menustage.backdrop);

    const w: f32 = @floatFromInt(rl.GetScreenWidth());
    const h: f32 = @floatFromInt(rl.GetScreenHeight());

    if (menustage.scenic) plate.draw(menustage.scene(w, h), 1);

    if (stage != .ready) return;

    clock += @min(dt, 0.05);
    shown += @min(dt, 0.05);
    menustage.draw(&renderer, clock, dt);

    if (shown < 0.8) {
        const left = 1 - shown / 0.8;

        if (menustage.scenic) {
            plate.draw(menustage.scene(w, h), left * left);
        } else {
            rl.DrawRectangle(0, 0, rl.GetScreenWidth(), rl.GetScreenHeight(), theme.fade(menustage.studio_color, left * left));
        }
    }
}

var opened: f64 = 0;

pub fn open(dt: f32) void {
    opened = rl.GetTime();
    theme.begin(dt);
    rl.BeginDrawing();
    draw(dt);
}

pub fn close(dt: f32) void {
    const drawn = rl.GetTime();

    game.dropDepth(true);
    rl.EndDrawing();
    game.frameStats(dt, @floatCast(drawn - opened), @floatCast(rl.GetTime() - drawn));
    step();
}

pub fn finish() ?gfx.Renderer {
    plate.unload();

    if (stage == .idle) return null;

    if (ground_job) |t| {
        t.join();
        ground_job = null;
        rl.UnloadImage(ground_image);
        ground_image = std.mem.zeroes(rl.Image);
    }

    const out: ?gfx.Renderer = if (@backingInt(stage) > @backingInt(Stage.ground)) pristine else null;

    shared.terrain.current = previous;
    shared.terrain.facet = facet;
    stage = .idle;

    return out;
}
