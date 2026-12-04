const api = @import("api.zig");
const roadkit = @import("roadkit.zig");
const kit = @import("desert_kit.zig");
const dress = @import("mesa_dress.zig");

pub const route = roadkit.route;

pub const def: api.Def = .{
    .name = "Mesa Run",
    .note = "Sun-bleached desert canyons",
    .tint = .{ 215, 150, 90 },
    .ready = true,
    .mode = .racing,
    .half = 720,
    .play = 710,
    .facet = 2.5,
    .height = roadkit.field.height,
    .ground = groundColor,
    .road = roadkit.field.road,
    .rail = roadkit.field.rail,
    .build = build,
    .spots = api.autoSpots,
    .route = &roadkit.route,
    .props = &kit.table,
    .palette = .{
        .sun_dir = .{ -0.40, 0.29, -0.68 },
        .sun_tint = .{ 1.26, 1.02, 0.74 },
        .grade_tint = .{ 1.05, 1.00, 0.94 },
        .grade_sat = 1.16,
        .fog = 0.0019,
        .fog_color = .{ 0.88, 0.80, 0.70 },
        .amb_sky = .{ 0.86, 0.94, 1.06 },
        .amb_ground = .{ 0.74, 0.58, 0.44 },
        .shade_tint = .{ 0.84, 0.88, 1.06 },
        .zenith = .{ 0.10, 0.30, 0.62 },
        .ao = 0.55,
        .sun_light = .{ 1.26, 1.02, 0.74 },
        .sky_fill = .{ 0.50, 0.54, 0.70 },
        .ground_fill = .{ 0.72, 0.50, 0.34 },
        .haze = 0.26,
        .aerial = .{ 0, 0.012, 0.35, 1 },
        .sky = "desert_dusk",
        .sky_sun = 0.6023,
        .look = .{
            .on = true,
            .contrast = 0.35,
            .sat = 1.06,
            .gamma = 1.12,
            .vignette = 0.06,
            .lift = .{ 0.0, 0.01, 0.03 },
            .gain = .{ 1.03, 1.0, 0.96 },
            .glow = 0.25,
            .shadow = .{ -0.015, 0.005, 0.025 },
            .high = .{ 0.012, 0.005, -0.006 },
            .gloss = 0.6,
            .wet = 0.0,
            .rim = 0.7,
            .road = 0.76,
        },
    },
    .backdrop = .{ 196, 160, 120 },
    .floor_y = -4,
    .grip = 0.9,
    .paved = true,
    .scan = true,
    .scatter = .{ .enabled = false },
};

fn build(b: *api.Builder) void {
    roadkit.dress(b, kit, &dress.items);
}

fn groundColor(x: f32, z: f32) api.Rgb {
    return roadkit.ground(x, z, .{ 0.43, 0.40, 0.375 }, .{ 0.86, 0.62, 0.42 }, .{ 0.90, 0.70, 0.48 });
}
