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
        .sun_tint = .{ 1.18, 1.04, 0.84 },
        .grade_tint = .{ 1.03, 1.01, 0.97 },
        .grade_sat = 1.12,
        .fog = 0.0014,
        .fog_color = .{ 0.88, 0.80, 0.68 },
        .amb_sky = .{ 0.86, 0.94, 1.06 },
        .amb_ground = .{ 0.66, 0.64, 0.54 },
        .shade_tint = .{ 0.86, 0.92, 1.02 },
        .zenith = .{ 0.10, 0.34, 0.66 },
        .ao = 0.55,
        .sun_light = .{ 1.18, 1.04, 0.84 },
        .sky_fill = .{ 0.52, 0.56, 0.66 },
        .ground_fill = .{ 0.62, 0.50, 0.38 },
        .haze = 0.3,
        .aerial = .{ 0, 0.012, 0.35, 1 },
        .sky = "desert_dusk",
        .sky_sun = 0.6023,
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
    return roadkit.ground(x, z, .{ 0.58, 0.55, 0.50 }, .{ 0.80, 0.64, 0.46 }, .{ 0.84, 0.70, 0.50 });
}
