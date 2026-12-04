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
    head: ?Vec3 = null,
    rake: f32 = 0,
};

pub const heroes = [_]Hero{
    .{ .kind = 0, .dir = "artura", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = shared.vehicle.axles[0][0], .rear = shared.vehicle.axles[0][1], .rear_spin = 0.908 },
    .{ .kind = 1, .dir = "trevita", .scale = 1, .ground = 0.0000, .split = true, .flip = false, .front = shared.vehicle.axles[1][0], .rear = shared.vehicle.axles[1][1], .rear_spin = 0.936 },
};
