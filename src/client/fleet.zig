const shared = @import("shared");
const ride = @import("ride.zig");

const Vec3 = shared.math.Vec3;
const vec = shared.math.vec;

pub const Hero = struct {
    kind: u8,
    dir: [:0]const u8,
    scale: f32,
    ground: f32,
    split: bool,
    flip: bool,
    front: Vec3,
    rear: Vec3,
    rear_spin: f32 = 1,
    fit: ride.Fit = .{},
    own_art: bool = false,
    two_sided: bool = false,
};

pub const heroes = [_]Hero{
    .{ .kind = 0, .dir = "swift", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = vec(-0.817, 0.317, 1.165), .rear = vec(-0.777, 0.350, -1.552), .rear_spin = 0.905 },
    .{ .kind = 1, .dir = "marauder", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = vec(-0.801, 0.348, 1.217), .rear = vec(-0.908, 0.368, -1.415), .rear_spin = 0.947 },
    .{ .kind = 2, .dir = "volt", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = vec(-0.860, 0.363, 1.233), .rear = vec(-0.879, 0.363, -1.510) },
    .{ .kind = 3, .dir = "trekker", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = vec(-0.851, 0.386, 1.496), .rear = vec(-0.836, 0.386, -1.368) },
    .{ .kind = 4, .dir = "cafe", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = vec(0, 0.3217, 0.7043), .rear = vec(0, 0.3217, -0.7033), .rear_spin = 0.997, .fit = .{ .saddle = vec(0, 0.80, -0.28), .left = vec(0.29, 1.07, 0.25), .peg = vec(0.22, 0.31, -0.155), .pillion = vec(0, 0.82, -0.57), .pillion_peg = vec(0.22, 0.42, -0.46), .lean = 0.40 }, .two_sided = true },
    .{ .kind = 5, .dir = "nomad", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = vec(0, 0.3076, 0.6927), .rear = vec(0, 0.3257, -0.7080), .rear_spin = 0.949, .fit = .{ .saddle = vec(0, 0.76, -0.28), .left = vec(0.32, 0.92, 0.33), .right = vec(-0.30, 0.90, 0.29), .peg = vec(0.20, 0.34, -0.18), .pillion = vec(0, 0.85, -0.60), .pillion_peg = vec(0.22, 0.45, -0.45), .lean = 0.52 }, .two_sided = true },
    .{ .kind = 6, .dir = "arrow", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = vec(-0.834, 0.352, 1.252), .rear = vec(-0.834, 0.352, -1.521) },
    .{ .kind = 7, .dir = "apex", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = vec(-0.813, 0.324, 1.373), .rear = vec(-0.826, 0.329, -1.295), .rear_spin = 0.986 },
    .{ .kind = 8, .dir = "behemoth", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = vec(-1.042, 0.543, 1.990), .rear = vec(-1.042, 0.543, -1.785) },
    .{ .kind = 9, .dir = "vista", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = vec(-0.809, 0.410, 1.303), .rear = vec(-0.809, 0.410, -1.463) },
    .{ .kind = 10, .dir = "surge", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = vec(-0.917, 0.363, 1.268), .rear = vec(-0.903, 0.363, -1.554) },
    .{ .kind = 11, .dir = "cheetah", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = vec(-0.822, 0.303, 1.159), .rear = vec(-0.864, 0.303, -1.212) },
    .{ .kind = 12, .dir = "prism", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = vec(-0.810, 0.367, 1.500), .rear = vec(-0.810, 0.364, -1.325) },
    .{ .kind = 13, .dir = "hatch", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = vec(-0.701, 0.289, 1.092), .rear = vec(-0.692, 0.282, -1.336), .rear_spin = 1.003 },
    .{ .kind = 14, .dir = "cab", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = vec(-0.827, 0.345, 1.595), .rear = vec(-0.827, 0.345, -1.354) },
    .{ .kind = 15, .dir = "scrambler", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = vec(0, 0.3401, 0.6850), .rear = vec(0, 0.3401, -0.6849), .rear_spin = 1.000, .fit = .{ .saddle = vec(0, 0.765, -0.36), .left = vec(0.275, 1.10, 0.17), .peg = vec(0.21, 0.34, -0.10), .pillion = vec(0, 0.80, -0.65), .pillion_peg = vec(0.21, 0.43, -0.47), .lean = 0.25 }, .two_sided = true },
    .{ .kind = 16, .dir = "cruiser", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = vec(0, 0.2990, 0.7260), .rear = vec(0, 0.2990, -0.6670), .rear_spin = 1.000, .fit = .{ .saddle = vec(0, 0.665, -0.34), .left = vec(0.32, 0.96, 0.24), .peg = vec(0.25, 0.30, 0.22), .pillion = vec(0, 0.70, -0.62), .pillion_peg = vec(0.22, 0.40, -0.42), .lean = 0.30 }, .two_sided = true },
    .{ .kind = 17, .dir = "sport", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = vec(0, 0.3047, 0.7217), .rear = vec(0, 0.3199, -0.6889), .rear_spin = 0.948, .fit = .{ .saddle = vec(0, 0.80, -0.30), .left = vec(0.28, 0.84, 0.37), .peg = vec(0.25, 0.40, -0.25), .pillion = vec(0, 0.96, -0.65), .pillion_peg = vec(0.21, 0.58, -0.52), .lean = 0.80 }, .two_sided = true },
    .{ .kind = 18, .dir = "enduro", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = vec(0, 0.3450, 0.6860), .rear = vec(0, 0.3000, -0.5990), .rear_spin = 1.133, .fit = .{ .saddle = vec(0, 0.81, -0.24), .left = vec(0.33, 1.07, 0.20), .peg = vec(0.19, 0.32, -0.12), .pillion = vec(0, 0.85, -0.56), .pillion_peg = vec(0.18, 0.43, -0.42), .lean = 0.25 }, .two_sided = true },
    .{ .kind = 19, .dir = "vector", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = vec(0, 0.2896, 0.7419), .rear = vec(0, 0.2491, -0.7759), .rear_spin = 1.136, .fit = .{ .saddle = vec(0, 0.525, -0.33), .left = vec(0.25, 0.60, 0.17), .peg = vec(0.24, 0.27, -0.05), .pillion = vec(0, 0.65, -0.66), .pillion_peg = vec(0.21, 0.36, -0.52), .lean = 0.72, .knee = 0.7 } },
    .{ .kind = 20, .dir = "shade", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = vec(0, 0.3140, 0.7240), .rear = vec(0, 0.3375, -0.6970), .rear_spin = 0.937, .fit = .{ .saddle = vec(0, 0.81, -0.22), .left = vec(0.23, 0.84, 0.42), .peg = vec(0.25, 0.30, -0.08), .pillion = vec(0, 0.86, -0.53), .pillion_peg = vec(0.24, 0.42, -0.40), .lean = 0.75 }, .two_sided = true },
    .{ .kind = 21, .dir = "diesel", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = vec(0, 0.2810, 0.7450), .rear = vec(0, 0.3160, -0.7230), .rear_spin = 0.897, .fit = .{ .saddle = vec(0, 0.775, -0.42), .left = vec(0.41, 1.10, 0.36), .peg = vec(0.28, 0.27, 0.02), .pillion = vec(0, 0.77, -0.70), .pillion_peg = vec(0.27, 0.36, -0.50), .lean = 0.72, .knee = 0.9 }, .two_sided = true },
    .{ .kind = 22, .dir = "classic", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = vec(0, 0.3000, 0.7300), .rear = vec(0, 0.3300, -0.6300), .rear_spin = 0.909, .fit = .{ .saddle = vec(0, 0.765, -0.30), .left = vec(0.26, 0.88, 0.17), .right = vec(-0.22, 1.10, 0.44), .peg = vec(0.22, 0.33, -0.15), .pillion = vec(0, 0.79, -0.61), .pillion_peg = vec(0.21, 0.42, -0.45), .lean = 0.52 }, .two_sided = true },
};
