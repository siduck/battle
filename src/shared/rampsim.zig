const std = @import("std");
const math = @import("math.zig");
const terrain = @import("terrain.zig");
const vehicle = @import("vehicle.zig");
const world = @import("world.zig");
const race = @import("race.zig");
const route = @import("race_route.zig");
const ramps = @import("ramps.zig");
const racebot = @import("racebot.zig");
const rush = @import("rush.zig");

const Vec3 = math.Vec3;
const dt: f32 = 1.0 / 60.0;

pub const Case = struct { ramp: usize, kind: u8, speed: f32, angle: f32, offset: f32 };

pub const Outcome = struct {
    launched: bool = false,
    air: f32 = 0,
    snap: f32 = 0,
    leap: f32 = 0,
    sink: f32 = 0,
    wall: f32 = 0,
    kept: f32 = 1,
    outside: f32 = -99,
    tilt: f32 = 0,
    unrolled: f32 = 0,
    nose: f32 = 0,
    fell: bool = false,
    leap_along: f32 = 0,
    leap_air: bool = false,
    righted: bool = false,
    barrel: bool = false,
    peak: f32 = 0,
    reach: f32 = 0,
    bounce: bool = false,
    turns: f32 = 0,
    touch: f32 = 0,
};

pub const Watch = struct {
    rolls: usize = 0,
    stray: usize = 0,
    broken: usize = 0,
    turns: f32 = 0,
    fastest: f32 = 0,
    uneven: f32 = 0,
    late: usize = 0,
    tilted: f32 = 0,
    planned: bool = false,
    done: f32 = 0,
    last: f32 = 0,
    pace: f32 = 0,

    fn see(w: *Watch, car: vehicle.Vehicle, was: rush.Air) void {
        const s = car.rush;

        if (s.air != .none and was == .none) {
            const turns = @abs(s.roll_goal + s.bank) / std.math.tau;

            w.planned = turns > 0.5;
            w.done = 0;
            w.pace = 0;

            if (w.planned) {
                if (s.air == .barrel) w.rolls += 1 else w.stray += 1;
                if (@abs(turns - @round(turns)) > 1e-3) w.broken += 1;

                w.turns = @max(w.turns, turns);
            }
        }

        if (s.air == .none and !car.grounded and s.roll_goal != 0) w.stray += 1;

        if (s.air != .none and !car.grounded) w.last = std.math.atan2(@sin(car.ground_roll + s.roll), @cos(car.ground_roll + s.roll));

        if (s.air != .none and !car.grounded and w.planned) {
            if (s.roll == s.roll_goal) {
                w.done += dt;
            } else {
                const rate = @abs(s.roll - s.roll_prev) / dt;

                w.fastest = @max(w.fastest, rate);

                if (w.pace > 0) w.uneven = @max(w.uneven, (rate - w.pace) / w.pace);

                w.pace = rate;
            }
        }

        if (was != .none and s.air == .none) {
            if (w.planned and (s.roll_goal != s.roll or w.done < rush.roll_tail * 0.3)) w.late += 1;

            w.tilted = @max(w.tilted, @abs(w.last));
            w.planned = false;
        }
    }
};

pub var watch: Watch = .{};

pub fn load(map: terrain.Map) void {
    terrain.current = map;
    terrain.configure();
    terrain.bakeHeights(std.heap.page_allocator);
    world.build(std.heap.page_allocator);
    _ = race.State.init(.{});
    ramps.load(map);
}

fn surface(x: f32, z: f32, from: f32) f32 {
    return @max(terrain.height(x, z), ramps.height(x, z, from) orelse -1e9);
}

pub fn run(c: Case) Outcome {
    const t = &route.track;
    const r = ramps.list[c.ramp];
    const back: f32 = 28;
    const aim = r.origin.add(r.fwd.scale(-8));
    const d0 = r.distance - back;
    const edge = t.at(t.indexAt(d0));
    const lateral = std.math.clamp(r.lateral + c.angle * 14 + c.offset, -edge.left + 1.3, edge.width_right - 1.3);
    var start = t.point(d0, lateral);
    const toward = aim.sub(start);
    const heading = std.math.atan2(toward.x, toward.z);

    start.y = terrain.height(start.x, start.z);

    var car = vehicle.spawn(c.kind, start, heading);

    car.racing = true;
    car.occupied = true;
    vehicle.settle(&car, world.pieces);
    car.speed = c.speed;
    car.nitro = 0;

    var out: Outcome = .{};
    var hint: usize = t.locate(start).index;
    var landed_at: f32 = -1;
    var takeoff: f32 = c.speed;
    var from: Vec3 = .{};
    var time: f32 = 0;
    var last_vy: f32 = 0;
    var state = race.State.init(.{ .laps = 3 });
    var bots: racebot.Field = .{};
    var cars: [race.racer_count]vehicle.Vehicle = undefined;
    var assist: rush.Field = .{};

    bots.init(state.config);
    state.phase = .running;

    while (time < 7) : (time += dt) {
        const here = t.project(car.pos, hint, 20);

        hint = here.index;

        var input: vehicle.Input = .{ .throttle = 1 };

        if (landed_at >= 0) {
            for (&cars, 0..) |*other, i| {
                other.* = car;
                other.pos.x += if (i == 0) 0 else 3000 + @as(f32, @floatFromInt(i)) * 20;
            }

            for (&state.racers, 0..) |*racer, i| {
                racer.route_distance = here.distance - @as(f32, if (i == 0) 0 else 200);
                racer.lateral = here.lateral;
                racer.hint = here.index;
            }

            input = bots.drive(&state, &cars, 0, dt);
        } else if (car.rush.air == .none) {
            const q = r.local(car.pos.x, car.pos.z);

            if (q[0] < r.length) car.speed = c.speed;
        }

        const before = car.pos;
        const was_air = car.rush.air != .none;
        const was_kind = car.rush.air;

        vehicle.step(&car, input, world.pieces, dt);
        watch.see(car, was_kind);

        state.racers[0].route_distance = t.project(car.pos, hint, 20).distance;
        state.racers[0].lateral = t.project(car.pos, hint, 20).lateral;
        state.racers[0].hint = @intCast(hint);
        cars[0] = car;
        assist.step(&state, cars[0..1], dt);
        car = cars[0];

        if (state.reset_requested[0]) out.righted = true;

        const move = car.pos.sub(before);
        const speed = @sqrt(car.speed * car.speed + car.side * car.side);
        const near = car.rush.air != .none or was_air or (car.pos.sub(r.origin).flatLength() < r.length + 4);

        if (near) {
            const rise = move.y - (if (car.rush.air != .none) car.vy * dt else last_vy * dt);
            const slope = move.flatLength() * 0.45;

            if (landed_at < 0) out.snap = @max(out.snap, @abs(rise) - slope);

            if (move.flatLength() - speed * dt > out.leap) {
                const q = r.local(car.pos.x, car.pos.z);

                out.leap = move.flatLength() - speed * dt;
                out.leap_along = q[0];
                out.leap_air = car.rush.air != .none;
            }
        }

        last_vy = if (car.grounded) 0 else car.vy;

        if (car.grounded) {
            const under = surface(car.pos.x, car.pos.z, car.pos.y);

            if (near) out.sink = @max(out.sink, under - car.pos.y);
        }

        if (!was_air and car.rush.air != .none) {
            out.launched = true;
            out.barrel = car.rush.air == .barrel and car.rush.roll_goal + car.rush.bank != 0;
            out.turns = @abs(car.rush.roll_goal + car.rush.bank) / std.math.tau;
            takeoff = car.speed;
            from = car.pos;
        }

        if (car.rush.air != .none) {
            out.peak = @max(out.peak, car.pos.y - terrain.height(car.pos.x, car.pos.z));
        }

        if (was_air and car.rush.air == .none and landed_at < 0) {
            landed_at = time;
            out.air = car.rush.flown;
            out.reach = car.pos.sub(from).flatLength();
            out.unrolled = @abs(car.rush.roll_goal - car.rush.roll);
            out.touch = @sqrt(car.speed * car.speed + car.side * car.side) / @max(takeoff, 1);

            const sample = t.at(here.index);

            out.outside = @max(-here.lateral - sample.left, here.lateral - sample.width_right);
        }

        if (car.down > 0) out.fell = true;
        if (car.righting > 0) out.righted = true;

        if (landed_at >= 0) {
            out.wall = @max(out.wall, car.impact);
            out.tilt = @max(out.tilt, @abs(car.bank()));
            out.nose = @max(out.nose, @abs(car.pitch));

            if (time - landed_at > 0.5 and time - landed_at < 0.52) out.kept = car.speed / @max(takeoff, 1);
            if (time - landed_at > 0.05 and time - landed_at < 1 and !car.grounded and car.rush.air == .none) out.bounce = true;
            if (time - landed_at > 1.8) break;
        }
    }

    return out;
}

pub fn fault(o: Outcome) ?[]const u8 {
    if (!o.launched) return "no launch";
    if (o.air <= 0) return "never landed";
    if (o.snap > 0.22) return "height snap";
    if (o.leap > 0.25) return "teleport";
    if (o.sink > 0.4) return "sinks into ramp";
    if (o.outside > 0) return "lands off road";
    if (o.fell) return "bike fell";
    if (o.righted) return "reset";
    if (o.unrolled > 0.05) return "lands rolled";
    if (o.bounce) return "bounces";
    if (o.wall > 0.45) return "hits wall";
    if (o.kept < 0.55 and o.wall > 0.2) return "loses speed";

    return null;
}

pub const speeds = [_]f32{ 14, 28, 44, 54 };
pub const angles = [_]f32{ 0, 0.17, -0.17, 0.32, -0.32 };

fn bikeKind() u8 {
    return race.kindOf(.bike, 0);
}

test "every ramp takes cars and bikes cleanly" {
    var bad: usize = 0;
    var total: usize = 0;

    for ([_]terrain.Map{ .t6, .speedway, .frostline }) |map| {
        load(map);

        for (0..ramps.count) |i| {
            for ([_]u8{ race.carKind(0), bikeKind() }) |kind| {
                for (speeds) |speed| {
                    for (angles) |angle| {
                        const o = run(.{ .ramp = i, .kind = kind, .speed = speed, .angle = angle, .offset = 0 });

                        total += 1;

                        if (fault(o)) |why| {
                            bad += 1;
                            std.debug.print("{s} ramp {d} at {d:.0} {s} v={d:.0} a={d:.2}: {s} (air {d:.2} reach {d:.0} snap {d:.2} leap {d:.2} sink {d:.2} wall {d:.2} kept {d:.2} out {d:.1} unrolled {d:.2} tilt {d:.2} nose {d:.2} peak {d:.1} leapat {d:.1} {})\n", .{ @tagName(map), i + 1, ramps.list[i].distance, if (vehicle.specs[kind].class == .bike) "bike" else "car", speed, angle, why, o.air, o.reach, o.snap, o.leap, o.sink, o.wall, o.kept, o.outside, o.unrolled, o.tilt, o.nose, o.peak, o.leap_along, o.leap_air });
                        }
                    }
                }
            }
        }
    }

    std.debug.print("ramp runs {d}, faulty {d}\n", .{ total, bad });

    try std.testing.expectEqual(@as(usize, 0), bad);
}

test "half on a ramp: jump ramps never roll, barrel ramps roll whole turns and land level" {
    load(.t6);

    var rolled: usize = 0;
    var launched: usize = 0;

    for (0..ramps.count) |i| {
        const r = ramps.list[i];

        for ([_]u8{ race.carKind(0), bikeKind() }) |kind| {
            for ([_]f32{ -1, 1 }) |side| {
                const o = run(.{ .ramp = i, .kind = kind, .speed = 40, .angle = 0, .offset = side * (r.width * 0.5 + 0.2) });

                if (!o.launched) continue;

                launched += 1;

                if (o.barrel) rolled += 1;

                if (o.unrolled > 0.05 or o.fell or o.righted or o.bounce or (o.barrel and r.kind != .barrel)) std.debug.print("partial ramp {d} side {d:.0} {s}: unrolled {d:.2} fell {} righted {} bounce {} barrel {}\n", .{ i + 1, side, if (vehicle.specs[kind].class == .bike) "bike" else "car", o.unrolled, o.fell, o.righted, o.bounce, o.barrel });

                try std.testing.expect(o.unrolled <= 0.05 and !o.fell and !o.righted and !o.bounce);
                try std.testing.expect(!o.barrel or r.kind == .barrel);
            }
        }
    }

    std.debug.print("partial ramp launches {d}, rolled {d}\n", .{ launched, rolled });

    try std.testing.expect(rolled > 0);
}

fn dial(kmh: f32) f32 {
    return kmh / 5.76;
}

fn rampOf(kind: ramps.Kind, nth: usize) usize {
    var seen: usize = 0;

    for (ramps.list[0..ramps.count], 0..) |r, i| {
        if (r.kind != kind) continue;
        if (seen == nth) return i;

        seen += 1;
    }

    unreachable;
}

test "asphalt numbers: 190 km/h on a straight ramp flies 1.89 s, barrel ramps roll one or two whole turns and land level at full speed" {
    load(.t6);

    const car = race.carKind(0);
    const straight = run(.{ .ramp = rampOf(.jump, 0), .kind = car, .speed = dial(190), .angle = 0, .offset = 0 });

    std.debug.print("straight 190: air {d:.2} peak {d:.1} reach {d:.0} kept {d:.3}\n", .{ straight.air, straight.peak, straight.reach, straight.touch });

    try std.testing.expect(@abs(straight.air - 1.89) <= 1.89 * 0.05);
    try std.testing.expect(straight.turns == 0 and !straight.bounce and straight.touch >= 0.97);

    for ([_][2]f32{ .{ 190, 1 }, .{ 260, 2 } }) |c| {
        const o = run(.{ .ramp = rampOf(.barrel, 1), .kind = car, .speed = dial(c[0]), .angle = 0, .offset = 0 });

        std.debug.print("barrel {d:.0}: air {d:.2} turns {d:.2} unrolled {d:.3} kept {d:.3}\n", .{ c[0], o.air, o.turns, o.unrolled, o.touch });

        try std.testing.expectApproxEqAbs(c[1], @round(o.turns), 0.01);
        try std.testing.expect(o.unrolled <= 0.02 and !o.bounce and o.touch >= 0.97);
    }
}

test "nitro races keep every vehicle on the road" {
    for ([_]terrain.Map{ .t6, .speedway }) |map| {
        for ([_][2]bool{ .{ false, false }, .{ true, false }, .{ true, true } }) |mode| {
            const kind = race.carKind(0);

            load(map);

            if (!mode[1]) ramps.clear();

            var state = race.State.init(.{ .laps = 3, .difficulty = .hard });
            var bots: racebot.Field = .{};
            var field: rush.Field = .{};
            var cars: [race.racer_count]vehicle.Vehicle = undefined;

            bots.init(state.config);

            for (&cars, 0..) |*car, i| {
                const pose = race.gridPose(i);

                car.* = vehicle.spawn(kind, pose.pos, pose.yaw);
                car.occupied = true;
                car.racing = true;
                vehicle.settle(car, world.pieces);
            }

            field.start(&cars);

            if (!mode[1]) {
                ramps.clear();
                field.bottle_count = 0;
            }

            var cursor: u32 = 0;
            var time: f32 = 0;
            var sunk: f32 = 0;
            var beyond: f32 = 99;
            var counts: [8]usize = @splat(0);
            var deep: [route.max_samples]bool = @splat(false);

            while (time < 150) : (time += dt) {
                field.prepare(&state, &cars);

                for (&cars, 0..) |*car, i| {
                    var input = bots.drive(&state, &cars, i, dt);
                    const ahead = state.racers[i].route_distance + @max(car.speed, 10) * 1.3;

                    if (mode[0]) field.botInput(&state, &cars, i, &input, bots.speed[route.track.indexAt(ahead)], dt);

                    const was = car.rush.air;

                    vehicle.step(car, input, world.pieces, dt);

                    if (i == 0) watch.see(car.*, was);

                    if (was != .none and car.rush.air == .none and terrain.rail(car.pos.x, car.pos.z) < -0.3) std.debug.print("  landed past barrier at {d:.0}\n", .{state.racers[i].route_distance});

                    if (terrain.rail(car.pos.x, car.pos.z) < -0.9 and car.rush.air == .none and !car.rush.wrecked()) deep[route.track.indexAt(state.racers[i].route_distance)] = true;
                }

                bots.step();
                field.step(&state, &cars, dt);
                state.step(&cars, dt);

                while (field.event(&cursor)) |e| {
                    counts[@intFromEnum(e.kind)] += 1;

                    if (e.kind == .stray) std.debug.print("  stray at {d:.0} lateral {d:.1}\n", .{ state.racers[e.from].route_distance, e.value });
                }

                for (cars) |car| {
                    if (car.rush.wrecked()) continue;

                    sunk = @max(sunk, terrain.height(car.pos.x, car.pos.z) - car.pos.y);
                    beyond = @min(beyond, terrain.rail(car.pos.x, car.pos.z));
                    try std.testing.expect(std.math.isFinite(car.pos.y) and std.math.isFinite(car.speed));
                }
            }

            var resets: usize = 0;
            var laps: usize = 0;

            for (state.racers) |r| {
                resets += r.resets;
                laps += r.lap;
            }

            for (0..route.track.count) |i| {
                if (deep[i] and (i == 0 or !deep[i - 1])) std.debug.print("  deep from {d:.0}\n", .{@as(f32, @floatFromInt(i)) * route.track.spacing});
            }

            std.debug.print("{s} {s}: below ground {d:.2} m, past barrier {d:.2} m, resets {d}, laps {d}, boosts {d} wrecks {d} jumps {d} strays {d}\n", .{ @tagName(map), if (!mode[0]) "no nitro" else if (!mode[1]) "nitro" else "nitro+ramps", sunk, -beyond, resets, laps, counts[0], counts[1], counts[4], counts[7] });

            try std.testing.expect(sunk < 0.4);
        }
    }
}

const Wild = struct { runs: usize = 0, lost: usize = 0, worst: f32 = 0 };

fn corridor(pos: Vec3, hint: *usize) f32 {
    const t = &route.track;
    var p = t.project(pos, hint.*, 12);

    if (p.gap > 144) p = t.locate(pos);

    hint.* = p.index;

    const s = t.at(p.index);

    return @max(-p.lateral - s.left, p.lateral - s.width_right);
}

fn wild(kind: u8, tier: rush.Tier, pattern: usize, d0: f32, report: *Wild) void {
    const t = &route.track;
    var hint: usize = t.indexAt(d0);
    var start = t.point(d0, 0);

    start.y = terrain.height(start.x, start.z);

    var cars: [1]vehicle.Vehicle = .{vehicle.spawn(kind, start, t.yawAt(hint))};
    const car = &cars[0];

    car.racing = true;
    car.occupied = true;
    vehicle.settle(car, world.pieces);
    car.speed = 20;

    var state = race.State.init(.{ .laps = 9 });

    state.phase = .running;
    state.racers[0].reset_pos = start;
    state.racers[0].reset_yaw = t.yawAt(hint);
    state.racers[0].hint = @intCast(hint);

    var time: f32 = 0;
    var off: f32 = 0;
    var sunk: f32 = 0;
    var air: f32 = 0;

    report.runs += 1;

    while (time < 9) : (time += dt) {
        const phase = @mod(time + @as(f32, @floatFromInt(pattern)) * 0.37, 2.2);
        const side: f32 = switch (pattern % 3) {
            0 => -1,
            1 => 1,
            else => if (@mod(time, 2.4) < 1.2) @as(f32, -1) else 1,
        };
        const input: vehicle.Input = .{ .throttle = 1, .steer = if (phase < 1.4) side else 0, .brake = pattern >= 3 and phase > 0.3 and phase < 0.9 };

        if (tier != .off and !car.rush.wrecked()) {
            car.rush.tier = tier;
            car.nitro = 1;
        }

        const was = car.rush.air;

        vehicle.step(car, input, world.pieces, dt);
        watch.see(car.*, was);
        state.step(&cars, dt);

        const out = corridor(car.pos, &hint);

        off = if (out > race.astray_margin and car.grounded) off + dt else 0;
        sunk = if (terrain.height(car.pos.x, car.pos.z) - car.pos.y > 0.5) sunk + dt else 0;
        air = if (car.grounded) 0 else air + dt;
        report.worst = @max(report.worst, out);

        if (off > 1.5 or sunk > 1.5 or air > 5) {
            report.lost += 1;
            std.debug.print("  lost {s} {s} pattern {d} from {d:.0}: off {d:.1} sunk {d:.1} air {d:.1} at {d:.0}\n", .{ if (vehicle.specs[kind].class == .bike) "bike" else "car", @tagName(tier), pattern, d0, off, sunk, air, t.at(hint).distance });

            return;
        }
    }
}

test "hard steering at every speed never leaves a vehicle off the track" {
    load(.t6);

    var report: Wild = .{};
    var d: f32 = 0;

    while (d < route.track.length) : (d += 50) {
        for ([_]u8{ race.carKind(0), bikeKind() }) |kind| {
            for ([_]rush.Tier{ .off, .yellow, .blue, .orange, .shock }) |tier| {
                for (0..6) |pattern| wild(kind, tier, pattern, d, &report);
            }
        }
    }

    std.debug.print("wild driving: runs {d}, lost {d}, furthest {d:.1} m past the edge\n", .{ report.runs, report.lost, report.worst });

    try std.testing.expectEqual(@as(usize, 0), report.lost);
}

fn calm(w: Watch) !void {
    std.debug.print("  rolls {d}, off barrel ramps {d}, broken {d}, most turns {d:.0}, peak rate {d:.2} turns/s, uneven {d:.3}, late {d}, touchdown tilt {d:.3}\n", .{ w.rolls, w.stray, w.broken, w.turns, w.fastest / std.math.tau, w.uneven, w.late, w.tilted });

    try std.testing.expectEqual(@as(usize, 0), w.stray);
    try std.testing.expectEqual(@as(usize, 0), w.broken);
    try std.testing.expect(w.turns <= rush.roll_cap + 0.001);
    try std.testing.expect(w.fastest <= std.math.degreesToRadians(386));
    try std.testing.expect(w.uneven <= 0.03);
    try std.testing.expectEqual(@as(usize, 0), w.late);
    try std.testing.expect(w.tilted <= 0.15);
}

test "only barrel ramps roll: whole turns that never speed up, done before a level touchdown on every ramp, edge, speed and hop" {
    load(.t6);

    var landed_rolled: usize = 0;
    var runs: usize = 0;

    watch = .{};

    for (0..ramps.count) |i| {
        const r = ramps.list[i];

        for ([_]u8{ race.carKind(0), bikeKind() }) |kind| {
            for ([_]f32{ 14, 28, 40, 50, 60 }) |speed| {
                for ([_]f32{ 0, 0.17, -0.32 }) |angle| {
                    for ([_]f32{ 0, -0.6, 0.6, -0.2, 0.2, 0.8, -0.8 }) |edge| {
                        const offset = if (edge == 0) 0 else std.math.sign(edge) * (r.width * 0.5 + (@abs(edge) - 0.5));
                        const o = run(.{ .ramp = i, .kind = kind, .speed = speed, .angle = angle, .offset = offset });

                        runs += 1;

                        if (o.launched and o.unrolled > 0.05) landed_rolled += 1;
                    }
                }
            }
        }
    }

    std.debug.print("ramp roll sweep: runs {d}, landed rolled {d}\n", .{ runs, landed_rolled });

    try calm(watch);
    try std.testing.expect(watch.rolls > 0);
    try std.testing.expectEqual(@as(usize, 0), landed_rolled);

    watch = .{};

    var report: Wild = .{};
    var d: f32 = 0;

    while (d < route.track.length) : (d += 100) {
        for ([_]u8{ race.carKind(0), bikeKind() }) |kind| {
            for ([_]rush.Tier{ .off, .shock }) |tier| {
                for (0..6) |pattern| wild(kind, tier, pattern, d, &report);
            }
        }
    }

    std.debug.print("hop and bounce sweep: runs {d}\n", .{report.runs});

    try calm(watch);
}

const Pace = struct { hit: [4]f32, peak: f32, end: f32, at2: f32 };

fn pace(taps: u8, from: f32, seconds: f32) Pace {
    const t = &route.track;
    var d: f32 = 40;
    var start = t.point(d, 0);

    start.y = terrain.height(start.x, start.z);

    var car = vehicle.spawn(race.carKind(0), start, 0);
    var time: f32 = 0;
    var out: Pace = .{ .hit = @splat(-1), .peak = 0, .end = 0, .at2 = 0 };

    car.racing = true;
    car.occupied = true;
    vehicle.settle(&car, &.{});
    car.speed = from;
    car.nitro = if (taps == 0) 0 else 1;

    while (time < seconds) : (time += dt) {
        const here = t.point(d, 0);
        const ahead = t.point(d + 2, 0);
        const tap = time < 0.05 or (taps == 2 and time > 0.1 and time < 0.15);

        car.pos.x = here.x;
        car.pos.z = here.z;
        car.yaw = std.math.atan2(ahead.x - here.x, ahead.z - here.z);
        car.side = 0;
        car.yaw_rate = 0;
        vehicle.step(&car, .{ .throttle = 1, .boost = taps != 0 and tap }, &.{}, dt);
        d += car.speed * dt;

        const now = shown(car.speed);

        out.peak = @max(out.peak, now);

        if (out.at2 == 0 and time >= 2) out.at2 = now;

        for ([_]f32{ 100, 180, 220, 250 }, &out.hit) |m, *h| {
            if (h.* < 0 and now >= m) h.* = time;
        }
    }

    out.end = shown(car.speed);

    std.debug.print("from {d:.0} dial, {d} taps: 100 {d:.2} s, 180 {d:.2} s, 220 {d:.2} s, 250 {d:.2} s, at 2 s {d:.0}, peak {d:.0}, end {d:.0}\n", .{ shown(from), taps, out.hit[0], out.hit[1], out.hit[2], out.hit[3], out.at2, out.peak, out.end });

    return out;
}

fn shown(speed: f32) f32 {
    return speed * 3.6 * 1.6;
}

test "asphalt pace: launch, top end, nitro push and fall back" {
    load(.t6);

    const launch = pace(0, 0, 20);

    try std.testing.expect(launch.hit[0] > 2 and launch.hit[0] < 3);
    try std.testing.expect(launch.hit[1] > 5.5 and launch.hit[1] < 7);
    try std.testing.expect(launch.hit[2] > 0 and launch.hit[2] < 13);
    try std.testing.expect(launch.end < 231);

    const yellow = pace(1, dial(207), 8);

    try std.testing.expect(yellow.at2 - 207 > 40);
    try std.testing.expect(yellow.peak < 282);

    const shock = pace(2, dial(207), 8);

    try std.testing.expect(shock.peak > 300 and shock.peak < 345);
    try std.testing.expect(shock.end < 236);
}
