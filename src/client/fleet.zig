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
    .{ .kind = 0, .dir = "swift", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = shared.vehicle.axles[0][0], .rear = shared.vehicle.axles[0][1], .rear_spin = 0.888 },
    .{ .kind = 1, .dir = "marauder", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = shared.vehicle.axles[1][0], .rear = shared.vehicle.axles[1][1] },
    .{ .kind = 2, .dir = "volt", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = shared.vehicle.axles[2][0], .rear = shared.vehicle.axles[2][1] },
    .{ .kind = 3, .dir = "cafe", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = shared.vehicle.axles[3][0], .rear = shared.vehicle.axles[3][1], .rear_spin = 0.997, .fit = .{ .saddle = vec(0, 0.80, -0.28), .left = vec(0.29, 1.07, 0.25), .peg = vec(0.22, 0.31, -0.155), .pillion = vec(0, 0.82, -0.57), .pillion_peg = vec(0.22, 0.42, -0.46), .lean = 0.40 }, .two_sided = true },
    .{ .kind = 4, .dir = "nomad", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = shared.vehicle.axles[4][0], .rear = shared.vehicle.axles[4][1], .rear_spin = 0.949, .fit = .{ .saddle = vec(0, 0.76, -0.28), .left = vec(0.32, 0.92, 0.33), .right = vec(-0.30, 0.90, 0.29), .peg = vec(0.20, 0.34, -0.18), .pillion = vec(0, 0.85, -0.60), .pillion_peg = vec(0.22, 0.45, -0.45), .lean = 0.52 }, .two_sided = true },
    .{ .kind = 5, .dir = "arrow", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = shared.vehicle.axles[5][0], .rear = shared.vehicle.axles[5][1] },
    .{ .kind = 6, .dir = "apex", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = shared.vehicle.axles[6][0], .rear = shared.vehicle.axles[6][1], .rear_spin = 0.970 },
    .{ .kind = 7, .dir = "vista", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = shared.vehicle.axles[7][0], .rear = shared.vehicle.axles[7][1] },
    .{ .kind = 8, .dir = "cheetah", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = shared.vehicle.axles[8][0], .rear = shared.vehicle.axles[8][1], .rear_spin = 0.912 },
    .{ .kind = 9, .dir = "prism", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = shared.vehicle.axles[9][0], .rear = shared.vehicle.axles[9][1] },
    .{ .kind = 10, .dir = "hatch", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = shared.vehicle.axles[10][0], .rear = shared.vehicle.axles[10][1], .rear_spin = 1.003 },
    .{ .kind = 11, .dir = "cab", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = shared.vehicle.axles[11][0], .rear = shared.vehicle.axles[11][1] },
    .{ .kind = 12, .dir = "scrambler", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = shared.vehicle.axles[12][0], .rear = shared.vehicle.axles[12][1], .rear_spin = 1.000, .fit = .{ .saddle = vec(0, 0.765, -0.36), .left = vec(0.275, 1.10, 0.17), .peg = vec(0.21, 0.34, -0.10), .pillion = vec(0, 0.80, -0.65), .pillion_peg = vec(0.21, 0.43, -0.47), .lean = 0.25 }, .two_sided = true },
    .{ .kind = 13, .dir = "cruiser", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = shared.vehicle.axles[13][0], .rear = shared.vehicle.axles[13][1], .rear_spin = 1.000, .fit = .{ .saddle = vec(0, 0.665, -0.34), .left = vec(0.32, 0.96, 0.24), .peg = vec(0.25, 0.30, 0.22), .pillion = vec(0, 0.70, -0.62), .pillion_peg = vec(0.22, 0.40, -0.42), .lean = 0.30 }, .two_sided = true },
    .{ .kind = 14, .dir = "sport", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = shared.vehicle.axles[14][0], .rear = shared.vehicle.axles[14][1], .rear_spin = 0.948, .fit = .{ .saddle = vec(0, 0.80, -0.30), .left = vec(0.28, 0.84, 0.37), .peg = vec(0.25, 0.40, -0.25), .pillion = vec(0, 0.96, -0.65), .pillion_peg = vec(0.21, 0.58, -0.52), .lean = 0.80 }, .two_sided = true },
    .{ .kind = 15, .dir = "enduro", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = shared.vehicle.axles[15][0], .rear = shared.vehicle.axles[15][1], .rear_spin = 1.133, .fit = .{ .saddle = vec(0, 0.81, -0.24), .left = vec(0.33, 1.07, 0.20), .peg = vec(0.19, 0.32, -0.12), .pillion = vec(0, 0.85, -0.56), .pillion_peg = vec(0.18, 0.43, -0.42), .lean = 0.25 }, .two_sided = true },
    .{ .kind = 16, .dir = "vector", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = shared.vehicle.axles[16][0], .rear = shared.vehicle.axles[16][1], .rear_spin = 1.136, .fit = .{ .saddle = vec(0, 0.525, -0.33), .left = vec(0.25, 0.60, 0.17), .peg = vec(0.24, 0.27, -0.05), .pillion = vec(0, 0.65, -0.66), .pillion_peg = vec(0.21, 0.36, -0.52), .lean = 0.72, .knee = 0.7 } },
    .{ .kind = 17, .dir = "shade", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = shared.vehicle.axles[17][0], .rear = shared.vehicle.axles[17][1], .rear_spin = 0.937, .fit = .{ .saddle = vec(0, 0.81, -0.22), .left = vec(0.23, 0.84, 0.42), .peg = vec(0.25, 0.30, -0.08), .pillion = vec(0, 0.86, -0.53), .pillion_peg = vec(0.24, 0.42, -0.40), .lean = 0.75 }, .two_sided = true },
    .{ .kind = 18, .dir = "diesel", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = shared.vehicle.axles[18][0], .rear = shared.vehicle.axles[18][1], .rear_spin = 0.897, .fit = .{ .saddle = vec(0, 0.775, -0.42), .left = vec(0.41, 1.10, 0.36), .peg = vec(0.28, 0.27, 0.02), .pillion = vec(0, 0.77, -0.70), .pillion_peg = vec(0.27, 0.36, -0.50), .lean = 0.72, .knee = 0.9 }, .two_sided = true },
    .{ .kind = 19, .dir = "classic", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = shared.vehicle.axles[19][0], .rear = shared.vehicle.axles[19][1], .rear_spin = 0.909, .fit = .{ .saddle = vec(0, 0.765, -0.30), .left = vec(0.26, 0.88, 0.17), .right = vec(-0.22, 1.10, 0.44), .peg = vec(0.22, 0.33, -0.15), .pillion = vec(0, 0.79, -0.61), .pillion_peg = vec(0.21, 0.42, -0.45), .lean = 0.52 }, .two_sided = true },
    .{ .kind = 20, .dir = "artura", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = shared.vehicle.axles[20][0], .rear = shared.vehicle.axles[20][1], .rear_spin = 0.908 },
    .{ .kind = 21, .dir = "gt3rs", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = shared.vehicle.axles[21][0], .rear = shared.vehicle.axles[21][1], .rear_spin = 1.0 },
    .{ .kind = 22, .dir = "centenario", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = shared.vehicle.axles[22][0], .rear = shared.vehicle.axles[22][1], .rear_spin = 0.901 },
    .{ .kind = 23, .dir = "trevita", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = shared.vehicle.axles[23][0], .rear = shared.vehicle.axles[23][1], .rear_spin = 0.936 },
};
