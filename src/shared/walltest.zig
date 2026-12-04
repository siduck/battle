const std = @import("std");
const terrain = @import("terrain.zig");
const vehicle = @import("vehicle.zig");
const world = @import("world.zig");
const race = @import("race.zig");
const racebot = @import("racebot.zig");
const rush = @import("rush.zig");
const rampsim = @import("rampsim.zig");
const math = @import("math.zig");

const route = race.route;
const Vec3 = math.Vec3;
const dt: f32 = 1.0 / 60.0;

const maps = [_]terrain.Map{ .t6, .speedway, .frostline, .mesa, .canopy };

const Tally = struct {
    runs: usize = 0,
    centre: f32 = -99,
    corner: f32 = -99,
    escapes: usize = 0,
    at: Vec3 = .{},
    corner_at: Vec3 = .{},
};

fn fastest() u8 {
    var best: usize = 0;

    for (vehicle.specs, 0..) |spec, i| {
        if (spec.class == .car and spec.top_speed > vehicle.specs[best].top_speed) best = i;
    }

    return @intCast(best);
}

fn bike() u8 {
    return race.kindOf(.bike, 0);
}

fn past(car: vehicle.Vehicle, hint: *usize, tally: *Tally) void {
    const t = &route.track;
    var p = t.project(car.pos, hint.*, 8);

    if (p.gap > 144) p = t.locate(car.pos);

    hint.* = p.index;

    const wall = route.wallAt(t, p);

    if (wall <= 0) return;

    const centre = @abs(p.lateral) - wall;

    if (centre > tally.centre) {
        tally.centre = centre;
        tally.at = car.pos;
    }

    const s = car.spec();
    const f = car.forward();
    const r = car.right();

    for ([_][2]f32{ .{ 0.5, 0.5 }, .{ 0.5, -0.5 }, .{ -0.5, 0.5 }, .{ -0.5, -0.5 } }) |o| {
        const q = car.pos.add(f.scale(o[0] * s.length)).add(r.scale(o[1] * s.width));
        const pq = t.project(q, p.index, 4);
        const wq = route.wallAt(t, pq);

        if (wq > 0 and @abs(pq.lateral) - wq > tally.corner) {
            tally.corner = @abs(pq.lateral) - wq;
            tally.corner_at = q;
        }
    }
}

fn ram(kind: u8, d0: f32, sign: f32, angle: f32, wild: bool, tally: *Tally) void {
    const t = &route.track;
    var hint = t.indexAt(d0);
    const sample = t.at(hint);
    var start = t.point(d0, sign * 2);

    start.y = terrain.height(start.x, start.z);

    const dir = sample.tangent.scale(@cos(angle)).add(sample.right.scale(sign * @sin(angle)));
    var cars: [1]vehicle.Vehicle = .{vehicle.spawn(kind, start, std.math.atan2(dir.x, dir.z))};
    const car = &cars[0];

    car.racing = true;
    car.occupied = true;
    vehicle.settle(car, world.pieces);
    car.speed = car.spec().top_speed * 1.4;

    var state = race.State.init(.{ .laps = 9 });

    state.phase = .running;
    state.ignored = @splat(true);
    state.ignored[0] = false;
    state.racers[0].reset_pos = start;
    state.racers[0].reset_yaw = t.yawAt(hint);
    state.racers[0].hint = @intCast(hint);
    tally.runs += 1;

    var time: f32 = 0;

    while (time < 1.6) : (time += dt) {
        if (wild) {
            car.nitro = 1;
            car.rush.tier = .shock;
        }

        const input: vehicle.Input = .{ .throttle = 1, .steer = sign * 0.6, .boost = wild, .trick = wild and time > 0.2 and time < 0.3, .shock = wild };

        car.prev = car.pos;
        vehicle.step(car, input, world.pieces, dt);
        state.step(&cars, dt);
        past(car.*, &hint, tally);
    }

    tally.escapes += state.escapes;
}

fn rams(map: terrain.Map) !void {
    rampsim.load(map);

    const t = &route.track;
    var tally: Tally = .{};
    var d: f32 = 0;

    while (d < t.length) : (d += 37) {
        for ([_]u8{ fastest(), bike() }) |kind| {
            for ([_]f32{ -1, 1 }) |sign| {
                for ([_]f32{ 0.25, 0.6, 1.0, 1.5 }) |angle| {
                    for ([_]bool{ false, true }) |wild| ram(kind, d, sign, angle, wild, &tally);
                }
            }
        }
    }

    std.debug.print("{s} wall rams: runs {d}, centre past wall {d:.2} m at {d:.1},{d:.1}, corner past wall {d:.2} m at {d:.1},{d:.1}, escapes {d}\n", .{ @tagName(map), tally.runs, tally.centre, tally.at.x, tally.at.z, tally.corner, tally.corner_at.x, tally.corner_at.z, tally.escapes });

    try std.testing.expect(tally.runs > 100);
    try std.testing.expect(tally.centre < 0);
    try std.testing.expect(tally.corner < 1.0);
    try std.testing.expectEqual(@as(usize, 0), tally.escapes);
}

fn lapRace(map: terrain.Map) !void {
    rampsim.load(map);

    var state = race.State.init(.{ .laps = 3, .difficulty = .hard });
    var bots: racebot.Field = .{};
    var field: rush.Field = .{};
    var cars: [race.racer_count]vehicle.Vehicle = undefined;
    var hints: [race.racer_count]usize = @splat(0);
    var tally: Tally = .{};
    const kinds = [_]u8{ fastest(), race.carKind(0), race.carKind(3), race.carKind(1), bike() };

    bots.init(state.config);

    for (&cars, 0..) |*car, i| {
        const pose = race.gridPose(i);

        car.* = vehicle.spawn(kinds[i % kinds.len], pose.pos, pose.yaw);
        car.occupied = true;
        car.racing = true;
        vehicle.settle(car, world.pieces);
    }

    field.start(&cars);

    var time: f32 = 0;

    while (time < 240) : (time += dt) {
        field.prepare(&state, &cars);

        for (&cars, 0..) |*car, i| {
            var input = bots.drive(&state, &cars, i, dt);
            const ahead = state.racers[i].route_distance + @max(car.speed, 10) * 1.3;

            field.botInput(&state, &cars, i, &input, bots.speed[route.track.indexAt(ahead)], dt);
            car.prev = car.pos;
            vehicle.step(car, input, world.pieces, dt);
        }

        bots.step();
        field.step(&state, &cars, dt);
        state.step(&cars, dt);

        for (cars, 0..) |car, i| past(car, &hints[i], &tally);

        if (state.phase == .results) break;
    }

    var laps: usize = 0;

    for (state.racers) |r| laps += r.lap;

    std.debug.print("{s} race: laps {d}, centre past wall {d:.2} m at {d:.1},{d:.1}, corner past wall {d:.2} m, escapes {d}\n", .{ @tagName(map), laps, tally.centre, tally.at.x, tally.at.z, tally.corner, state.escapes });

    try std.testing.expect(tally.centre < 0);
    try std.testing.expect(tally.corner < 1.0);
    try std.testing.expectEqual(@as(u16, 0), state.escapes);
}

test "walls hold every racer in at full speed, on jumps, tricks and shockwaves" {
    for (maps) |map| try rams(map);
}

test "three laps with ten bots never leave the circuit" {
    for (maps) |map| try lapRace(map);
}

test "every lap has a wall on both sides" {
    for (maps) |map| {
        rampsim.load(map);

        const t = &route.track;
        var open: usize = 0;
        var bends: usize = 0;

        for (t.samples[0..t.count]) |s| {
            if (s.reach_left <= 0 or s.reach_right <= 0) open += 1;
            if (s.wall_left <= 0 or s.wall_right <= 0) bends += 1;
        }

        std.debug.print("{s}: {d} samples without a wall, {d} of {d} hairpin samples held by the rail alone\n", .{ @tagName(map), open, bends, t.count });
        try std.testing.expectEqual(@as(usize, 0), open);
        try std.testing.expect(bends * 20 < t.count);
    }
}
