const api = @import("api.zig");
const scanfield = @import("scanfield.zig");
const track = @import("t6_route.zig");

const field = scanfield.Field(@embedFile("t6_field.bin"));

pub const route = track.route;

pub const def: api.Def = .{
    .name = "Club Circuit",
    .note = "Scanned hillside road course",
    .tint = .{ 85, 140, 130 },
    .ready = true,
    .mode = .racing,
    .half = 240,
    .play = 232,
    .facet = 1,
    .height = field.height,
    .ground = groundColor,
    .road = field.road,
    .rail = field.rail,
    .build = field.build,
    .spots = api.autoSpots,
    .route = &track.route,
    .palette = .{
        .sun_dir = .{ -0.48, 0.52, -0.70 },
        .sun_tint = .{ 1.12, 1.04, 0.9 },
        .grade_tint = .{ 1.02, 1.03, 0.98 },
        .grade_sat = 1.08,
        .fog = 0.0027,
        .fog_color = .{ 0.64, 0.74, 0.86 },
        .amb_sky = .{ 0.78, 0.86, 0.98 },
        .amb_ground = .{ 0.66, 0.66, 0.5 },
        .shade_tint = .{ 0.86, 0.92, 1.02 },
        .zenith = .{ 0.06, 0.23, 0.54 },
        .ao = 0.55,
        .sun_light = .{ 1.08, 0.94, 0.68 },
        .sky_fill = .{ 0.42, 0.5, 0.64 },
        .ground_fill = .{ 0.46, 0.43, 0.33 },
        .haze = 0.3,
    },
    .backdrop = .{ 72, 86, 58 },
    .floor_y = -2,
    .grip = 0.9,
    .paved = true,
    .scan = true,
    .scatter = .{ .enabled = false },
};

fn groundColor(x: f32, z: f32) api.Rgb {
    if (field.edge(x, z) < 0) return api.shade(.{ 104, 106, 108 }, api.light(x, z));

    const variation = api.terrain.fbm(x * 0.08 + 3, z * 0.08 - 2);

    return api.shade(api.mix3(.{ 92, 104, 66 }, .{ 118, 113, 85 }, variation), api.light(x, z));
}
