const api = @import("api.zig");
const scanfield = @import("scanfield.zig");
const track = @import("speedway_route.zig");

const field = scanfield.Field(@embedFile("speedway_field.bin"));

pub const route = track.route;

pub const def: api.Def = .{
    .name = "Sunline Speedway",
    .note = "Fast straights and wide sweepers",
    .tint = .{ 96, 150, 205 },
    .ready = true,
    .mode = .racing,
    .half = 480,
    .play = 470,
    .facet = 2.5,
    .height = field.height,
    .ground = groundColor,
    .road = field.road,
    .rail = field.rail,
    .build = field.build,
    .spots = api.autoSpots,
    .route = &track.route,
    .palette = .{
        .sun_dir = .{ -0.48, 0.52, -0.70 },
        .sun_tint = .{ 1.14, 1.05, 0.88 },
        .grade_tint = .{ 1.03, 1.02, 0.97 },
        .grade_sat = 1.1,
        .fog = 0.0011,
        .fog_color = .{ 0.62, 0.76, 0.92 },
        .amb_sky = .{ 0.80, 0.90, 1.04 },
        .amb_ground = .{ 0.68, 0.68, 0.52 },
        .shade_tint = .{ 0.86, 0.92, 1.02 },
        .zenith = .{ 0.05, 0.27, 0.62 },
        .ao = 0.55,
        .sun_light = .{ 1.12, 0.98, 0.72 },
        .sky_fill = .{ 0.46, 0.55, 0.70 },
        .ground_fill = .{ 0.48, 0.45, 0.35 },
        .haze = 0.25,
    },
    .backdrop = .{ 118, 140, 120 },
    .floor_y = -4,
    .grip = 0.9,
    .paved = true,
    .scan = true,
    .scatter = .{ .enabled = false },
};

fn groundColor(x: f32, z: f32) api.Rgb {
    if (field.edge(x, z) < 0) return api.shade(.{ 104, 106, 108 }, api.light(x, z));

    const variation = api.terrain.fbm(x * 0.08 + 3, z * 0.08 - 2);

    return api.shade(api.mix3(.{ 92, 122, 58 }, .{ 120, 132, 78 }, variation), api.light(x, z));
}
