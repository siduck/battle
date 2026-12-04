const api = @import("api.zig");
const roadkit = @import("roadkit.zig");
const kit = @import("frost_kit.zig");
const dress = @import("frostline_dress.zig");

pub const route = roadkit.route;

pub const def: api.Def = .{
    .name = "Frostline Pass",
    .note = "Snowbound pass, salted asphalt",
    .tint = .{ 120, 160, 210 },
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
        .sun_dir = .{ -0.52, 0.42, -0.74 },
        .sun_tint = .{ 1.06, 1.0, 0.92 },
        .grade_tint = .{ 1.03, 1.01, 0.97 },
        .grade_sat = 1.12,
        .fog = 0.0016,
        .fog_color = .{ 0.76, 0.82, 0.92 },
        .amb_sky = .{ 0.86, 0.94, 1.06 },
        .amb_ground = .{ 0.66, 0.64, 0.54 },
        .shade_tint = .{ 0.86, 0.92, 1.02 },
        .zenith = .{ 0.06, 0.26, 0.58 },
        .ao = 0.55,
        .sun_light = .{ 1.06, 1.0, 0.92 },
        .sky_fill = .{ 0.56, 0.64, 0.80 },
        .ground_fill = .{ 0.60, 0.62, 0.68 },
        .haze = 0.3,
        .aerial = .{ 0, 0.012, 0.35, 1 },
        .sky = "alpine_day",
        .sky_sun = 0.5964,
        .look = .{
            .on = true,
            .contrast = 0.26,
            .sat = 1.16,
            .gamma = 1.0,
            .vignette = 0.06,
            .lift = .{ 0.005, 0.0, 0.02 },
            .gain = .{ 1.02, 1.0, 1.02 },
            .glow = 0.35,
            .shadow = .{ 0.012, 0.0, 0.03 },
            .high = .{ 0.03, 0.015, -0.005 },
            .gloss = 0.7,
            .wet = 0.25,
            .rim = 0.7,
            .road = 0.9,
        },
    },
    .backdrop = .{ 150, 160, 175 },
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
    return roadkit.ground(x, z, .{ 0.36, 0.38, 0.42 }, .{ 0.80, 0.84, 0.92 }, .{ 0.72, 0.76, 0.86 });
}
