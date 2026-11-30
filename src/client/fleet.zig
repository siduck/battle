const shared = @import("shared");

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
    saddle: Vec3 = .{},
    pillion: Vec3 = .{},
    rider_drop: f32 = 0.82,
    hunch: f32 = 0,
};

pub const heroes = [_]Hero{
    .{ .kind = 0, .dir = "rescue", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = vec(-0.851, 0.436, 2.026), .rear = vec(-0.851, 0.436, -1.755) },
    .{ .kind = 1, .dir = "carrier", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = vec(-0.893, 0.419, 1.512), .rear = vec(-0.893, 0.419, -1.208) },
    .{ .kind = 2, .dir = "tractor", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = vec(-0.597, 0.323, 1.339), .rear = vec(-0.635, 0.516, -0.800), .rear_spin = 0.626 },
    .{ .kind = 3, .dir = "swift", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = vec(-0.817, 0.317, 1.166), .rear = vec(-0.777, 0.350, -1.551), .rear_spin = 0.905 },
    .{ .kind = 4, .dir = "marauder", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = vec(-0.855, 0.343, 1.251), .rear = vec(-0.867, 0.356, -1.444), .rear_spin = 0.962 },
    .{ .kind = 5, .dir = "volt", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = vec(-0.855, 0.363, 1.233), .rear = vec(-0.874, 0.363, -1.511) },
    .{ .kind = 6, .dir = "trekker", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = vec(-0.781, 0.400, 1.476), .rear = vec(-0.815, 0.395, -1.332) },
    .{ .kind = 7, .dir = "buggy", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = vec(-1.285, 0.389, 1.430), .rear = vec(-1.256, 0.386, -1.692) },
    .{ .kind = 8, .dir = "tank", .scale = 1, .ground = 0.0000, .split = false, .flip = false, .front = vec(0, 0, 0), .rear = vec(0, 0, 0) },
    .{ .kind = 9, .dir = "nomad", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = vec(0, 0.440, 0.610), .rear = vec(0, 0.4425, -0.6075), .rear_spin = 0.994, .saddle = vec(0, 0.80, -0.07), .pillion = vec(0, 0.88, -0.46), .rider_drop = 0.75, .hunch = 0.8 },
    .{ .kind = 10, .dir = "phantom", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = vec(0, 0.2425, 0.8075), .rear = vec(0, 0.2725, -0.7775), .rear_spin = 0.89, .saddle = vec(0, 0.56, -0.25), .pillion = vec(0, 0.62, -0.6), .hunch = 0.6 },
};
