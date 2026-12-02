const std = @import("std");
const terrain = @import("terrain.zig");
const vehicle = @import("vehicle.zig");
const race = @import("race.zig");
const t6_route = @import("maps/t6_route.zig");
const speedway_route = @import("maps/speedway_route.zig");
const api = @import("maps/api.zig");
const math = @import("math.zig");

const Vec3 = math.Vec3;

fn bodyMin(v: vehicle.Vehicle) f32 {
    const s = v.spec();
    const f = v.forward();
    const r = v.right();
    var low: f32 = 99;

    for ([_][2]f32{ .{ 0.5, 0.5 }, .{ 0.5, -0.5 }, .{ -0.5, 0.5 }, .{ -0.5, -0.5 }, .{ 0.5, 0 }, .{ -0.5, 0 }, .{ 0, 0.5 }, .{ 0, -0.5 } }) |o| {
        const p = v.pos.add(f.scale(o[0] * s.length)).add(r.scale(o[1] * s.width));

        low = @min(low, terrain.rail(p.x, p.z));
    }

    return low;
}

fn drive(map: terrain.Map, samples: []const api.RouteSample) !void {
    terrain.current = map;
    terrain.configure();
    terrain.bakeHeights(std.heap.page_allocator);

    const angles = [_]f32{ 10, 30, 60, 90 };
    var worst: f32 = 99;
    var stuck: usize = 0;
    var runs: usize = 0;
    var slid: usize = 0;
    var shallow: usize = 0;

    var i: usize = 0;

    while (i < samples.len) : (i += 23) {
        const a = samples[i];
        const b = samples[(i + 1) % samples.len];
        const t = (Vec3{ .x = b.x - a.x, .z = b.z - a.z }).normalize();
        const side_dir = Vec3{ .x = -t.z, .z = t.x };

        for ([_]f32{ -1, 1 }) |sgn| {
            for (angles) |deg| {
                const ang = deg * std.math.pi / 180;
                const dir = t.scale(@cos(ang)).add(side_dir.scale(sgn * @sin(ang)));
                var car = vehicle.spawn(race.carKind(0), .{ .x = a.x, .y = terrain.height(a.x, a.z), .z = a.z }, std.math.atan2(dir.x, dir.z));

                car.speed = 20;

                var min_sd: f32 = 99;
                var touched = false;

                for (0..240) |_| {
                    vehicle.step(&car, .{ .throttle = 1 }, &.{}, 1.0 / 60.0);
                    const m = bodyMin(car);

                    min_sd = @min(min_sd, m);

                    if (m < 0.3) touched = true;
                }

                if (!touched) continue;

                runs += 1;
                worst = @min(worst, min_sd);

                if (min_sd < -0.06) std.debug.print("deep {d:.2} at sample {d} side {d} angle {d} pos {d:.1},{d:.1}\n", .{ min_sd, i, sgn, deg, car.pos.x, car.pos.z });

                if (deg <= 30) {
                    shallow += 1;

                    if (@abs(car.speed) > 4) slid += 1;
                }

                for (0..240) |_| vehicle.step(&car, .{ .brake = true }, &.{}, 1.0 / 60.0);

                const before = car.pos;

                for (0..120) |_| vehicle.step(&car, .{ .throttle = -1 }, &.{}, 1.0 / 60.0);

                if (car.pos.sub(before).length() < 1.5) {

                    stuck += 1;
                    std.debug.print("stuck at sample {d} side {d} angle {d} pos {d:.1},{d:.1} sd {d:.2}\n", .{ i, sgn, deg, car.pos.x, car.pos.z, bodyMin(car) });
                }
            }
        }
    }

    std.debug.print("{s} rail runs {d} deepest corner {d:.3} m, stuck reversing {d}, shallow slid {d}/{d}\n", .{ @tagName(map), runs, worst, stuck, slid, shallow });
    try std.testing.expect(runs > 20);
    try std.testing.expect(worst > -0.06);
    try std.testing.expect(stuck == 0);
}

test "cars slide along T6 rails, never enter them and can always reverse out" {
    try drive(.t6, &t6_route.samples);
}

test "cars slide along Speedway rails, never enter them and can always reverse out" {
    try drive(.speedway, &speedway_route.samples);
}
