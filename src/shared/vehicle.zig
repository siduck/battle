const std = @import("std");
const grid = @import("grid.zig");
const math = @import("math.zig");
const map = @import("map.zig");
const terrain = @import("terrain.zig");
const floor = @import("floor.zig");
const world = @import("world.zig");
const props = @import("props.zig");

const Vec3 = math.Vec3;

pub const Class = enum { car, bike };

pub const Spec = struct {
    name: [:0]const u8,
    class: Class = .car,
    length: f32,
    width: f32,
    height: f32,
    seat: f32,
    wheel: f32,
    top_speed: f32,
    accel: f32,
    steer: f32 = 0.55,
    grip: f32 = 8,
    hp: f32,
};

pub const specs = [_]Spec{
    .{ .name = "Swift GT", .length = 4.30, .width = 1.95, .height = 1.15, .seat = 0.32, .wheel = 0.313, .top_speed = 45.0, .accel = 14.5, .steer = 0.5, .grip = 10, .hp = 650 },
    .{ .name = "Marauder", .length = 4.60, .width = 2.10, .height = 1.17, .seat = 0.34, .wheel = 0.348, .top_speed = 44.0, .accel = 14.0, .steer = 0.5, .grip = 9.8, .hp = 700 },
    .{ .name = "Volt Roadster", .length = 4.65, .width = 1.99, .height = 1.15, .seat = 0.34, .wheel = 0.363, .top_speed = 46.0, .accel = 15.0, .steer = 0.5, .grip = 10.2, .hp = 620 },
    .{ .name = "Trekker SUV", .length = 5.05, .width = 2.08, .height = 1.80, .seat = 0.78, .wheel = 0.386, .top_speed = 36.0, .accel = 10.5, .steer = 0.5, .grip = 8.8, .hp = 950 },
    .{ .name = "Cafe Racer", .class = .bike, .length = 2.05, .width = 0.74, .height = 1.10, .seat = 0.82, .wheel = 0.321, .top_speed = 48.0, .accel = 17.0, .steer = 0.5, .grip = 7.8, .hp = 300 },
    .{ .name = "Nomad Bike", .class = .bike, .length = 2.05, .width = 0.69, .height = 1.06, .seat = 0.78, .wheel = 0.308, .top_speed = 50.0, .accel = 18.0, .steer = 0.5, .grip = 7.5, .hp = 320 },
    .{ .name = "Arrow GT", .length = 4.64, .width = 2.00, .height = 1.17, .seat = 0.34, .wheel = 0.352, .top_speed = 46.0, .accel = 15.0, .steer = 0.5, .grip = 10.2, .hp = 650 },
    .{ .name = "Apex One", .length = 4.76, .width = 2.00, .height = 1.17, .seat = 0.34, .wheel = 0.324, .top_speed = 47.0, .accel = 15.5, .steer = 0.5, .grip = 10.4, .hp = 640 },
    .{ .name = "Behemoth", .length = 6.00, .width = 2.50, .height = 2.38, .seat = 1.10, .wheel = 0.543, .top_speed = 32.0, .accel = 8.0, .steer = 0.46, .grip = 8.5, .hp = 1300 },
    .{ .name = "Vista SUV", .length = 4.37, .width = 2.00, .height = 1.66, .seat = 0.75, .wheel = 0.410, .top_speed = 37.0, .accel = 11.0, .steer = 0.52, .grip = 9.0, .hp = 900 },
    .{ .name = "Surge EV", .length = 4.75, .width = 2.00, .height = 1.26, .seat = 0.34, .wheel = 0.363, .top_speed = 48.0, .accel = 16.0, .steer = 0.5, .grip = 10.4, .hp = 650 },
    .{ .name = "Cheetah", .length = 4.30, .width = 2.00, .height = 1.06, .seat = 0.32, .wheel = 0.305, .top_speed = 44.0, .accel = 14.0, .steer = 0.5, .grip = 9.8, .hp = 640 },
    .{ .name = "Prism GT", .length = 4.85, .width = 2.00, .height = 1.39, .seat = 0.36, .wheel = 0.364, .top_speed = 43.0, .accel = 13.0, .steer = 0.5, .grip = 9.6, .hp = 720 },
    .{ .name = "Hatch GT", .length = 3.76, .width = 1.75, .height = 1.64, .seat = 0.45, .wheel = 0.289, .top_speed = 34.0, .accel = 10.5, .steer = 0.56, .grip = 9.0, .hp = 600 },
    .{ .name = "City Cab", .length = 5.39, .width = 2.00, .height = 1.49, .seat = 0.55, .wheel = 0.345, .top_speed = 36.0, .accel = 10.0, .steer = 0.5, .grip = 8.8, .hp = 850 },
    .{ .name = "Scrambler", .class = .bike, .length = 2.05, .width = 0.64, .height = 1.13, .seat = 0.80, .wheel = 0.340, .top_speed = 46.0, .accel = 17.0, .steer = 0.5, .grip = 8.0, .hp = 300 },
    .{ .name = "Iron Cruiser", .class = .bike, .length = 2.05, .width = 0.83, .height = 1.12, .seat = 0.78, .wheel = 0.299, .top_speed = 46.0, .accel = 15.0, .steer = 0.5, .grip = 7.8, .hp = 340 },
    .{ .name = "Strike 750", .class = .bike, .length = 2.05, .width = 0.79, .height = 1.15, .seat = 0.81, .wheel = 0.303, .top_speed = 56.0, .accel = 20.0, .steer = 0.5, .grip = 7.4, .hp = 280 },
    .{ .name = "Enduro 125", .class = .bike, .length = 2.05, .width = 0.80, .height = 1.37, .seat = 0.96, .wheel = 0.340, .top_speed = 40.0, .accel = 15.0, .steer = 0.5, .grip = 8.4, .hp = 260 },
    .{ .name = "Vector MX", .class = .bike, .length = 2.05, .width = 0.58, .height = 0.75, .seat = 0.53, .wheel = 0.283, .top_speed = 54.0, .accel = 19.0, .steer = 0.5, .grip = 7.6, .hp = 300 },
    .{ .name = "Shade Custom", .class = .bike, .length = 2.05, .width = 0.56, .height = 0.92, .seat = 0.64, .wheel = 0.311, .top_speed = 50.0, .accel = 18.0, .steer = 0.5, .grip = 7.6, .hp = 300 },
    .{ .name = "Dieselpunk", .class = .bike, .length = 2.05, .width = 0.97, .height = 1.14, .seat = 0.80, .wheel = 0.280, .top_speed = 46.0, .accel = 16.0, .steer = 0.5, .grip = 7.8, .hp = 340 },
    .{ .name = "Classic 900", .class = .bike, .length = 2.05, .width = 0.62, .height = 1.16, .seat = 0.78, .wheel = 0.300, .top_speed = 46.0, .accel = 15.0, .steer = 0.5, .grip = 7.8, .hp = 320 },
};

pub const bike_cap: f32 = 1.2;
pub const stand_lean: f32 = 0.1;
pub const fall_time: f32 = 2.4;

pub const regen_delay: f32 = 5;
pub const regen_rate: f32 = 0.08;
pub const wreck_time: f32 = 14;

pub const count = specs.len;

pub const Input = struct {
    throttle: f32 = 0,
    steer: f32 = 0,
    brake: bool = false,
    boost: bool = false,
};

pub const nitro_burn: f32 = 3.2;
pub const nitro_refill: f32 = 8;
pub const nitro_delay: f32 = 1.2;

pub const Vehicle = struct {
    kind: u8,
    pos: Vec3,
    prev: Vec3,
    yaw: f32,
    speed: f32 = 0,
    side: f32 = 0,
    vy: f32 = 0,
    steer: f32 = 0,
    pitch: f32 = 0,
    roll: f32 = 0,
    spin: f32 = 0,
    grounded: bool = true,
    occupied: bool = false,
    hp: f32 = 0,
    since_hurt: f32 = 99,
    wreck: f32 = 0,
    home: Vec3 = .{},
    home_yaw: f32 = 0,
    yaw_kick: f32 = 0,
    jolt: f32 = 0,
    jolt_roll: f32 = 0,
    impact: f32 = 0,
    nitro: f32 = 1,
    nitro_idle: f32 = 0,
    boosting: bool = false,
    boost_start: f32 = 0,
    yaw_rate: f32 = 0,
    ground_pitch: f32 = 0,
    ground_roll: f32 = 0,
    body_pitch: f32 = 0,
    body_pitch_v: f32 = 0,
    body_roll: f32 = 0,
    body_roll_v: f32 = 0,
    paved: bool = true,
    tilt_time: f32 = 0,
    righting: f32 = 0,
    remote: bool = false,
    lean: f32 = 0,
    wheelie: f32 = 0,
    down: f32 = 0,
    down_side: f32 = 1,
    slip: f32 = 0,
    thrown: bool = false,

    pub fn alive(v: Vehicle) bool {
        return v.wreck <= 0;
    }

    pub fn twoWheeled(v: Vehicle) bool {
        return v.spec().class == .bike;
    }

    pub fn spec(v: Vehicle) Spec {
        return specs[v.kind];
    }

    pub fn forward(v: Vehicle) Vec3 {
        return math.flatDir(v.yaw);
    }

    pub fn right(v: Vehicle) Vec3 {
        return v.forward().cross(math.up);
    }

    pub fn radius(v: Vehicle) f32 {
        return @max(v.spec().width * 0.45, 0.35);
    }

    pub fn reach(v: Vehicle) f32 {
        return v.spec().length * 0.5;
    }

    pub fn center(v: Vehicle) Vec3 {
        return v.pos.add(.{ .y = v.spec().height * 0.45 });
    }

    pub fn seat(v: Vehicle) Vec3 {
        const s = v.spec();
        const back: f32 = -s.length * 0.06;

        return v.pos.add(v.forward().scale(back)).add(.{ .y = s.seat });
    }
};

const gravity: f32 = 22;

fn climbLimit(s: Spec) f32 {
    if (s.class == .bike) return @max(0.26, s.wheel);

    return @max(0.32, s.wheel * 1.15);
}

const Ground = struct {
    y: f32,
    piece: bool,
};

fn groundAt(pieces: []const map.Piece, p: Vec3, r: f32, climb: f32) Ground {
    var best = terrain.height(p.x, p.z);
    var piece = false;
    const box: @import("geom.zig").Rect = .{ .min_x = p.x - r, .max_x = p.x + r, .min_z = p.z - r, .max_z = p.z + r };

    var near = grid.rect(pieces, box);

    while (near.next()) |pc| {
        const top = pc.shape.topOver(box) orelse continue;

        if (top <= p.y + climb and top > best) {
            best = top;
            piece = true;
        }
    }

    if (floor.height(p.x, p.z, p.y + climb)) |top| best = @max(best, top);

    return .{ .y = best, .piece = piece };
}

fn blocked(pieces: []const map.Piece, p: Vec3, r: f32, climb: f32, height: f32) bool {
    const box: @import("geom.zig").Rect = .{ .min_x = p.x - r, .max_x = p.x + r, .min_z = p.z - r, .max_z = p.z + r };

    var near = grid.rect(pieces, box);

    while (near.next()) |pc| {
        const top = pc.shape.topOver(box) orelse continue;

        if (top > p.y + climb and pc.shape.bottom() < p.y + height) return true;
    }

    return false;
}

const Contact = struct {
    y: f32,
    pitch: f32,
    roll: f32,
    paved: bool,
};

fn contact(pieces: []const map.Piece, v: Vehicle, base: Vec3) Contact {
    const s = v.spec();
    const climb = climbLimit(s);
    const two = s.class == .bike;
    const half_l = s.length * 0.34;
    const half_w: f32 = if (two) 0 else s.width * 0.4;
    const f = v.forward().scale(half_l);
    const r = v.right().scale(half_w);
    const pr: f32 = if (two) 0.12 else 0.18;
    const fl = groundAt(pieces, base.add(f).sub(r), pr, climb);
    const fr = groundAt(pieces, base.add(f).add(r), pr, climb);
    const bl = groundAt(pieces, base.sub(f).sub(r), pr, climb);
    const br = groundAt(pieces, base.sub(f).add(r), pr, climb);
    const front = (fl.y + fr.y) * 0.5;
    const back = (bl.y + br.y) * 0.5;
    const left = (fl.y + bl.y) * 0.5;
    const right_y = (fr.y + br.y) * 0.5;
    const mean = (front + back) * 0.5;
    const pitch = std.math.clamp(std.math.atan2(front - back, half_l * 2), -0.6, 0.6);
    const roll = if (two) 0 else std.math.clamp(std.math.atan2(right_y - left, @max(half_w * 2, 0.5)), -0.5, 0.5);
    const rise = @tan(pitch) * half_l;
    const tilt = @tan(roll) * half_w;
    const lift = @max(@max(fl.y - (mean + rise - tilt), fr.y - (mean + rise + tilt)), @max(bl.y - (mean - rise - tilt), br.y - (mean - rise + tilt)));
    const road = terrain.roadDistance(base.x, base.z) < terrain.road_half + 1;

    return .{
        .y = mean + @max(lift, 0),
        .pitch = pitch,
        .roll = roll,
        .paved = fl.piece or br.piece or road or terrain.current == .facility or terrain.current == .prism,
    };
}

fn surfaceGrip(paved: bool) f32 {
    if (paved) return 1;

    if (@import("maps/registry.zig").current()) |d| return d.grip;

    return switch (terrain.current) {
        .desert => 0.72,
        .valley, .islands, .conquest => 0.84,
        else => 0.95,
    };
}

pub fn massOf(v: Vehicle) f32 {
    return if (v.twoWheeled()) 0.45 else 1.5;
}

fn massive(file: []const u8) bool {
    return std.mem.indexOf(u8, file, "mesa") != null;
}

fn insideMassive(p: Vec3, r: f32) bool {
    for (world.placements) |pl| {
        const info = props.info(pl.kind);

        if (info.collide != .none or !massive(info.file)) continue;

        const s = pl.scale * 0.85;
        const ex = @max(@abs(info.min[0]), @abs(info.max[0])) * s + r;
        const ez = @max(@abs(info.min[2]), @abs(info.max[2])) * s + r;
        const dx = p.x - pl.pos.x;
        const dz = p.z - pl.pos.z;

        if (dx * dx + dz * dz > ex * ex + ez * ez) continue;

        if (p.y > pl.pos.y + info.max[1] * pl.scale * 0.5) continue;

        const c = @cos(pl.yaw);
        const sn = @sin(pl.yaw);
        const lx = dx * c - dz * sn;
        const lz = dx * sn + dz * c;

        if (lx > info.min[0] * s - r and lx < info.max[0] * s + r and lz > info.min[2] * s - r and lz < info.max[2] * s + r) return true;
    }

    return false;
}

fn seaward(pieces: []const map.Piece, from: Vec3, to: Vec3) bool {
    const adrift = @import("movement.zig").adrift;

    return adrift(pieces, to) and !adrift(pieces, from);
}

fn hull(pieces: []const map.Piece, v: Vehicle, at: Vec3, dir_sign: f32) bool {
    const s = v.spec();
    const climb = climbLimit(s);
    const h = @max(1.0, s.height * 0.9);
    const fwd = v.forward();
    const side = v.right();
    const r = @max(s.width * 0.42, 0.3);
    const half = @max(s.length * 0.5 - r, 0);

    if (blocked(pieces, at, r, climb, h)) return true;

    if (insideMassive(at, r) and !insideMassive(v.pos, r)) return true;

    const lead = at.add(fwd.scale(half * dir_sign));

    if (blocked(pieces, lead, r, climb, h)) return true;

    if (seaward(pieces, v.pos, at) or seaward(pieces, v.pos.add(fwd.scale(half * dir_sign)), lead)) return true;

    if (s.class == .bike) return false;

    const w = side.scale(s.width * 0.28);

    if (blocked(pieces, lead.add(w), r * 0.6, climb, h) or blocked(pieces, lead.sub(w), r * 0.6, climb, h)) return true;

    return false;
}

pub fn step(v: *Vehicle, input: Input, pieces: []const map.Piece, dt: f32) void {
    if (rightingStep(v, pieces, dt)) return;

    if (fallenStep(v, pieces, dt)) return;

    const s = v.spec();
    const two = s.class == .bike;
    const throttle = std.math.clamp(input.throttle, -1, 1);

    v.prev = v.pos;

    const was = v.boosting;

    v.boosting = input.boost and v.nitro > 0.02 and v.speed > -0.5;

    if (v.boosting) {
        v.nitro = @max(0, v.nitro - dt / nitro_burn);
        v.nitro_idle = 0;
    } else {
        v.nitro_idle += dt;

        if (v.nitro_idle > nitro_delay) v.nitro = @min(1, v.nitro + dt / nitro_refill);
    }

    if (v.boosting and !was) v.boost_start = 0.35;

    v.boost_start = @max(0, v.boost_start - dt);

    const mu = surfaceGrip(v.paved);
    const soft = 1 - mu;
    const cruise = @min(s.top_speed, if (two) terrain.car_top * bike_cap else terrain.car_top);
    const top = (if (v.boosting) cruise * 1.35 else cruise) * (1 - soft * 0.5);
    const before = v.speed;
    var long_accel: f32 = 0;

    if (v.grounded) {
        const ratio = math.clamp01(v.speed / top);
        const curve = std.math.pow(f32, 1 - ratio, 0.7);

        if (v.boosting) v.speed += s.accel * 1.6 * dt * curve;

        if (throttle > 0) {
            if (v.speed < -0.5) {
                v.speed = math.approach(v.speed, 0, brake_decel * throttle * dt);
            } else {
                v.speed += throttle * s.accel * dt * curve;
            }
        } else if (throttle < 0) {
            if (v.speed > 0.5) {
                v.speed = math.approach(v.speed, 0, brake_decel * -throttle * dt);
            } else {
                const reverse_top = s.top_speed * 0.28;

                v.speed = @max(v.speed + throttle * s.accel * 0.55 * dt, -reverse_top);
            }
        } else {
            v.speed = math.approach(v.speed, 0, (2.2 + soft * 4) * dt);
        }

        if (input.brake) v.speed = math.approach(v.speed, 0, (if (two) rear_brake else 3.5) * dt);

        v.speed = math.approach(v.speed, 0, (soft * 1.5 + v.speed * v.speed * 0.0004) * dt);

        if (v.speed > top) v.speed = math.approach(v.speed, top, s.accel * 0.6 * dt);

    }

    const steer_limit = s.steer / (1 + @abs(v.speed) / 16);
    const steer_target = std.math.clamp(input.steer, -1, 1) * @max(steer_limit, s.steer * 0.18);
    const toward_center = @abs(steer_target) < @abs(v.steer);

    v.steer = math.approach(v.steer, steer_target, dt * (if (toward_center) @as(f32, 6) else 3.5));

    const wheelbase = @max(s.length * 0.6, 0.9);
    const handbrake = input.brake and !two and @abs(v.speed) > 4;
    const lat_max = mu * gravity * (if (two) @as(f32, 0.95) else 1.05);
    var target_rate: f32 = 0;

    if (v.grounded) {
        target_rate = v.speed * @tan(v.steer) / wheelbase;

        const cap = lat_max * 1.25 / @max(@abs(v.speed), 1);

        target_rate = std.math.clamp(target_rate, -cap, cap);

        if (handbrake) target_rate *= 1.7;
    }

    const yaw_response: f32 = if (!v.grounded) 3 else if (handbrake) 3 else if (two) 7 else 9;

    v.yaw_rate += (target_rate - v.yaw_rate) * @min(1, dt * yaw_response);

    const fwd0 = v.forward();
    const right0 = v.right();
    const world_vel = fwd0.scale(v.speed).add(right0.scale(v.side));

    v.yaw -= v.yaw_rate * dt + v.yaw_kick * dt;
    v.yaw_kick = math.approach(v.yaw_kick, 0, dt * (3 + @abs(v.yaw_kick) * 2));

    const fwd = v.forward();
    const right = v.right();

    v.speed = world_vel.dot(fwd);
    v.side = world_vel.dot(right);

    if (v.grounded) {
        const counter = v.side * v.steer < 0;
        const base_grip = if (two) lat_max * 1.5 else lat_max;
        const lat_grip: f32 = if (handbrake) lat_max * 0.22 else if (counter) base_grip * 1.3 else base_grip;
        const slide = @abs(v.side);

        v.side = math.approach(v.side, 0, lat_grip * dt);

        if (slide > 1) v.speed = math.approach(v.speed, 0, slide * 0.35 * dt);
    }

    const travel = fwd.scale(v.speed * dt).add(right.scale(v.side * dt));
    const dist = @sqrt(travel.x * travel.x + travel.z * travel.z);
    const steps: usize = @intFromFloat(@min(8, @ceil(dist / 0.35) + 1));
    const part = travel.scale(1 / @as(f32, @floatFromInt(steps)));
    const dir_sign: f32 = if (v.speed < -0.2) -1 else 1;
    var stopped = false;
    var normal_speed: f32 = 0;

    for (0..steps) |_| {
        const full = Vec3{ .x = v.pos.x + part.x, .y = v.pos.y, .z = v.pos.z + part.z };

        if (!hull(pieces, v.*, full, dir_sign)) {
            v.pos.x = full.x;
            v.pos.z = full.z;
            continue;
        }

        const only_x = Vec3{ .x = v.pos.x + part.x, .y = v.pos.y, .z = v.pos.z };
        const only_z = Vec3{ .x = v.pos.x, .y = v.pos.y, .z = v.pos.z + part.z };
        const vel = fwd.scale(v.speed).add(right.scale(v.side));

        if (@abs(part.x) > 1e-5 and !hull(pieces, v.*, only_x, dir_sign)) {
            v.pos.x = only_x.x;
            normal_speed = @max(normal_speed, @abs(vel.z));
            slideAlong(v, .{ .x = vel.x }, fwd, right, dt);
        } else if (@abs(part.z) > 1e-5 and !hull(pieces, v.*, only_z, dir_sign)) {
            v.pos.z = only_z.z;
            normal_speed = @max(normal_speed, @abs(vel.x));
            slideAlong(v, .{ .z = vel.z }, fwd, right, dt);
        } else {
            normal_speed = @max(normal_speed, vel.length());
            stopped = true;
        }

        break;
    }

    if (stopped) {
        hit(v, if (normal_speed > 0) normal_speed * dir_sign else 0, v.side);
        v.speed *= -0.15;
        v.side *= -0.15;
        v.yaw_rate *= 0.3;
    } else if (normal_speed > 3) {
        hit(v, normal_speed * dir_sign * (if (two) @as(f32, 1) else 0.6), v.side);
    }

    if (v.grounded and !stopped) long_accel = (v.speed - before) / dt;

    const lat_accel = v.speed * v.yaw_rate;
    const bound = terrain.play - 2;

    v.pos.x = std.math.clamp(v.pos.x, -bound, bound);
    v.pos.z = std.math.clamp(v.pos.z, -bound, bound);

    const touch = contact(pieces, v.*, v.pos);
    const ground = touch.y;

    v.paved = touch.paved;

    if (v.grounded) {
        if (ground >= v.pos.y - 0.02) {
            const rise = ground - v.pos.y;

            v.pos.y = ground;
            v.vy = 0;

            if (rise > 0.05) v.body_pitch_v += @min(rise, 0.3) * 1.5 * std.math.sign(v.speed);
        } else if (v.pos.y - ground < 0.08 + @abs(v.speed) * 0.006) {
            v.pos.y = ground;
            v.vy = 0;
        } else {
            v.grounded = false;
            v.vy = @min(v.vy, 0);
        }
    }

    if (!v.grounded) {
        v.vy -= gravity * dt;
        v.pos.y += v.vy * dt;

        if (v.pos.y <= ground) {
            const landing = -v.vy;

            v.pos.y = ground;
            v.grounded = true;
            v.vy = 0;

            if (two and landing > 13) fall(v);

            if (landing > 3) {
                v.body_pitch_v -= landing * 0.05;
                v.speed *= 1 - @min(0.25, landing * 0.015);
                v.impact = @max(v.impact, @min(1, landing / 14));
            }
        }
    }

    if (v.grounded) {
        v.ground_pitch += (touch.pitch - v.ground_pitch) * @min(1, dt * 12);
        v.ground_roll += (touch.roll - v.ground_roll) * @min(1, dt * 12);
    } else {
        const glide = std.math.clamp(std.math.atan2(v.vy, @max(@abs(v.speed), 4)) * 0.6, -0.5, 0.4);

        v.ground_pitch += (glide - v.ground_pitch) * @min(1, dt * 1.5);
        v.ground_roll += (0 - v.ground_roll) * @min(1, dt * 1.5);
    }

    const soft_body: f32 = if (two) 0.006 else 0.012;
    const pitch_target = if (v.grounded) std.math.clamp(long_accel * soft_body, -0.09, 0.07) else 0;
    const roll_target = if (v.grounded and !two) std.math.clamp(lat_accel * soft_body * 0.55, -0.08, 0.08) else 0;
    const k: f32 = 90;
    const c: f32 = 13;

    v.body_pitch_v += ((pitch_target - v.body_pitch) * k - v.body_pitch_v * c) * dt;
    v.body_pitch += v.body_pitch_v * dt;
    v.body_roll_v += ((roll_target - v.body_roll) * k - v.body_roll_v * c) * dt;
    v.body_roll += v.body_roll_v * dt;
    v.body_pitch = std.math.clamp(v.body_pitch, -0.15, 0.15);
    v.body_roll = std.math.clamp(v.body_roll, -0.12, 0.12);

    v.jolt = math.approach(v.jolt, 0, dt * 2.2) * (1 - @min(1, dt * 3));
    v.jolt_roll = math.approach(v.jolt_roll, 0, dt * 2.2) * (1 - @min(1, dt * 3));
    v.impact = @max(0, v.impact - dt * 2.5);

    const wobble = @sin(v.impact * 38) * v.impact * 0.5;

    v.pitch = std.math.clamp(v.ground_pitch + v.body_pitch + v.jolt * (1 + wobble), -0.75, 0.75);
    v.roll = v.ground_roll + v.body_roll + v.jolt_roll * (1 - wobble);

    if (two) bikeLean(v, input, lat_accel, mu, dt);

    const tilted = @abs(v.pitch) > 0.45 or @abs(v.roll) > 0.6;
    const slow = @abs(v.speed) < 0.6 and @abs(v.side) < 0.6;

    v.tilt_time = if (tilted and slow and v.grounded) v.tilt_time + dt else 0;

    if (v.tilt_time > 2) reset(v);
    v.spin += v.speed * dt / @max(s.wheel, 0.1);
}

const brake_decel: f32 = 15;
const rear_brake: f32 = 9;

fn bikeLean(v: *Vehicle, input: Input, lat_accel: f32, mu: f32, dt: f32) void {
    const moving = @abs(v.speed) > 1.5;
    const rest: f32 = if (v.occupied or v.remote) 0 else stand_lean;
    const turn = std.math.clamp(-std.math.atan2(lat_accel, gravity), -0.75, 0.75);
    const target = if (moving) turn else rest;
    const rate: f32 = if (moving) 7 else 3;

    v.lean += (target - v.lean) * @min(1, dt * rate);

    const lift_target: f32 = if (v.boosting and v.grounded and v.speed > 2 and v.speed < 22 and input.throttle > 0.5) 0.32 * (1 - v.speed / 22) + 0.06 else 0;

    v.wheelie += (lift_target - v.wheelie) * @min(1, dt * (if (lift_target > v.wheelie) @as(f32, 3) else 5));

    if (!v.grounded) v.wheelie *= 1 - @min(1, dt * 2);

    const loose = mu < 0.9 and @abs(v.lean) > 0.68 and @abs(v.speed) > 10;

    v.slip = if (loose) v.slip + dt else @max(0, v.slip - dt * 2);

    if (v.slip > 0.6 or @abs(v.pitch + v.wheelie) > 0.62) fall(v);
}

pub fn fall(v: *Vehicle) void {
    if (!v.twoWheeled() or v.down > 0 or v.righting > 0) return;

    v.down = fall_time;
    v.down_side = if (v.lean > 0.05) 1 else if (v.lean < -0.05) -1 else if (@sin(v.pos.x * 5.3 + v.pos.z * 2.9) > 0) 1 else -1;
    v.thrown = true;
    v.boosting = false;
    v.wheelie = 0;
    v.slip = 0;
}

fn fallenStep(v: *Vehicle, pieces: []const map.Piece, dt: f32) bool {
    if (v.down <= 0) return false;

    v.prev = v.pos;
    v.down = @max(0, v.down - dt);
    v.lean += (v.down_side * 1.4 - v.lean) * @min(1, dt * 7);
    v.wheelie = 0;
    v.steer = 0;
    v.yaw_rate *= 1 - @min(1, dt * 3);
    v.speed = math.approach(v.speed, 0, 11 * dt);
    v.side = math.approach(v.side, 0, 11 * dt);

    const travel = v.forward().scale(v.speed * dt).add(v.right().scale(v.side * dt));
    const next = Vec3{ .x = v.pos.x + travel.x, .y = v.pos.y, .z = v.pos.z + travel.z };

    if (!hull(pieces, v.*, next, if (v.speed < 0) -1 else 1)) {
        v.pos.x = next.x;
        v.pos.z = next.z;
    } else {
        v.speed = 0;
        v.side = 0;
    }

    const touch = contact(pieces, v.*, v.pos);

    if (v.pos.y > touch.y + 0.05) {
        v.vy -= gravity * dt;
        v.pos.y = @max(touch.y, v.pos.y + v.vy * dt);
    } else {
        v.pos.y = touch.y;
        v.vy = 0;
    }

    v.ground_pitch += (touch.pitch - v.ground_pitch) * @min(1, dt * 8);
    v.pitch = v.ground_pitch;
    v.roll = 0;
    v.grounded = true;

    if (v.down <= 0) reset(v);

    return true;
}

fn slideAlong(v: *Vehicle, kept: Vec3, fwd: Vec3, right: Vec3, dt: f32) void {
    const scrub = 1 - dt * 1.5;
    const mag = @sqrt(kept.x * kept.x + kept.z * kept.z);

    v.speed = kept.dot(fwd) * scrub;
    v.side = kept.dot(right) * scrub;
    v.yaw_rate *= 1 - dt * 6;

    if (mag > 1.5) {
        const dir = if (kept.dot(fwd) >= 0) kept else kept.scale(-1);
        const want = std.math.atan2(dir.x, dir.z);
        const diff = std.math.atan2(@sin(want - v.yaw), @cos(want - v.yaw));

        v.yaw += diff * @min(1, dt * 4);
    }
}

pub fn hit(v: *Vehicle, speed: f32, side: f32) void {
    const force = @abs(speed);

    if (force < 2.5) return;

    const k = @min(1, force / 30);
    const glance = std.math.clamp(side / @max(force, 1) + @sin(v.pos.x * 3.1 + v.pos.z * 1.7) * 0.35, -1, 1);
    const two = v.twoWheeled();

    v.jolt = -std.math.sign(speed) * k * (if (two) @as(f32, 0.3) else 0.16);
    v.jolt_roll = if (two) 0 else glance * k * 0.2;
    v.yaw_kick += glance * k * 2.5;
    v.impact = @max(v.impact, k);

    if (two and force > 13) {
        v.lean += glance * 0.4;
        fall(v);
    }

    if (force > 16 and v.grounded) v.vy = 0.6 + k * 1.6;
}

pub fn settle(v: *Vehicle, pieces: []const map.Piece) void {
    v.pos.y = terrain.height(v.pos.x, v.pos.z);

    const touch = contact(pieces, v.*, v.pos);

    v.pos.y = touch.y;
    v.ground_pitch = touch.pitch;
    v.ground_roll = touch.roll;
    v.pitch = touch.pitch;
    v.roll = touch.roll;
    v.body_pitch = 0;
    v.body_roll = 0;
    v.body_pitch_v = 0;
    v.body_roll_v = 0;
    v.yaw_rate = 0;
    v.paved = touch.paved;
    v.grounded = true;
    v.vy = 0;
    v.prev = v.pos;
    v.lean = if (v.twoWheeled() and !v.occupied) stand_lean else 0;
    v.wheelie = 0;
    v.down = 0;
}

pub fn reset(v: *Vehicle) void {
    if (v.righting > 0) return;

    v.righting = 0.6;
    v.speed = 0;
    v.side = 0;
    v.yaw_rate = 0;
    v.vy = 0;
    v.tilt_time = 0;
}

fn rightingStep(v: *Vehicle, pieces: []const map.Piece, dt: f32) bool {
    if (v.righting <= 0) return false;

    v.righting = @max(0, v.righting - dt);

    const k = @min(1, dt * 9);

    v.prev = v.pos;
    v.speed = 0;
    v.side = 0;
    v.yaw_rate = 0;
    v.ground_pitch += (0 - v.ground_pitch) * k;
    v.ground_roll += (0 - v.ground_roll) * k;
    v.body_pitch = 0;
    v.body_roll = 0;
    v.body_pitch_v = 0;
    v.body_roll_v = 0;
    v.jolt = 0;
    v.jolt_roll = 0;
    v.pitch = v.ground_pitch;
    v.roll = v.ground_roll;
    v.lean += (0 - v.lean) * k;
    v.wheelie = 0;
    v.down = 0;

    const touch = contact(pieces, v.*, v.pos);

    v.pos.y += (touch.y + 0.6 * (v.righting / 0.6) - v.pos.y) * k;

    if (v.righting <= 0) {
        v.grounded = false;
        v.vy = 0;
    }

    return true;
}

pub fn spawn(kind: u8, pos: Vec3, yaw: f32) Vehicle {
    return .{ .kind = kind, .pos = pos, .prev = pos, .yaw = yaw, .hp = specs[kind].hp, .home = pos, .home_yaw = yaw };
}

pub fn usableBy(pos: Vec3, v: Vehicle) bool {
    return pos.distance(v.pos) < v.spec().length * 0.5 + 1.8;
}

pub fn inView(pos: Vec3, yaw: f32, v: Vehicle) bool {
    const dx = v.pos.x - pos.x;
    const dz = v.pos.z - pos.z;
    const d = @sqrt(dx * dx + dz * dz);

    if (d < v.spec().width * 0.5 + 0.6) return true;

    const f = math.flatDir(yaw);

    return (dx * f.x + dz * f.z) / d > 0.5;
}

