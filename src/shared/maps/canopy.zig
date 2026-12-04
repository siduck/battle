const api = @import("api.zig");
const roadkit = @import("roadkit.zig");
const kit = @import("forest_kit.zig");
const dress = @import("canopy_dress.zig");

pub const route = roadkit.route;

pub const def: api.Def = .{
    .name = "Canopy Loop",
    .note = "Wet jungle road, red mud edges",
    .tint = .{ 60, 150, 90 },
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
        .sun_dir = .{ -0.45, 1.15, -0.68 },
        .sun_tint = .{ 1.08, 1.0, 0.84 },
        .grade_tint = .{ 1.03, 1.01, 0.97 },
        .grade_sat = 1.12,
        .fog = 0.0015,
        .fog_color = .{ 0.70, 0.80, 0.78 },
        .amb_sky = .{ 0.86, 0.94, 1.06 },
        .amb_ground = .{ 0.66, 0.64, 0.54 },
        .shade_tint = .{ 0.86, 0.92, 1.02 },
        .zenith = .{ 0.08, 0.30, 0.52 },
        .ao = 0.55,
        .sun_light = .{ 1.08, 1.0, 0.84 },
        .sky_fill = .{ 0.50, 0.60, 0.62 },
        .ground_fill = .{ 0.40, 0.46, 0.30 },
        .haze = 0.18,
        .aerial = .{ 0, 0.012, 0.35, 1 },
        .sky = "tropic_cumulus",
        .sky_sun = 0.5999,
        .look = .{
            .on = true,
            .contrast = 0.42,
            .sat = 1.25,
            .gamma = 0.88,
            .vignette = 0.06,
            .lift = .{ 0.0, 0.0, 0.0 },
            .gain = .{ 1.05, 1.06, 0.97 },
            .glow = 0.35,
            .shadow = .{ 0.0, 0.012, 0.012 },
            .high = .{ 0.03, 0.025, -0.015 },
            .gloss = 0.5,
            .wet = 0.5,
            .rim = 0.7,
            .road = 1.15,
        },
    },
    .backdrop = .{ 70, 96, 60 },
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
    return roadkit.ground(x, z, .{ 0.24, 0.25, 0.26 }, .{ 0.30, 0.44, 0.15 }, .{ 0.26, 0.40, 0.13 });
}
