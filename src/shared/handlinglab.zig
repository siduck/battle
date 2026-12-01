const std = @import("std");
const math = @import("math.zig");
const vehicle = @import("vehicle.zig");
const race = @import("race.zig");
const movement = @import("movement.zig");
const terrain = @import("terrain.zig");
const world = @import("world.zig");
const steering = @import("steering.zig");

const Vec3 = math.Vec3;
const dt = movement.dt;
const route = race.route;
const car_kind: u8 = 0;
const bike_kind: u8 = 4;

const Device = steering.Device;

const Pilot = struct {
    inner: steering.Pilot = .{},

    fn shape(p: *Pilot, raw: f32, device: Device, speed: f32) f32 {
        return p.inner.shape(raw, device, speed, dt);
    }
};

fn assistOf(device: Device) f32 {
    return steering.feel(device).assist;
}

const Run = struct {
    car: vehicle.Vehicle,
    pilot: Pilot = .{},
    origin: Vec3,
    ahead: Vec3,
    side: Vec3,
    time: f32 = 0,

    fn start(kind: u8, map: terrain.Map, x: f32, pace: f32) Run {
        terrain.current = map;
        terrain.configure();

        var car = vehicle.spawn(kind, .{ .x = x, .y = terrain.height(x, -20), .z = -20 }, 0);

        car.racing = true;
        car.occupied = true;
        vehicle.settle(&car, &.{});
        car.speed = pace;

        return .{ .car = car, .origin = car.pos, .ahead = car.forward(), .side = car.right() };
    }

    fn lateral(r: Run) f32 {
        return r.car.pos.sub(r.origin).dot(r.side);
    }

    fn heading(r: Run) f32 {
        const f = r.car.forward();

        return std.math.atan2(f.dot(r.side), f.dot(r.ahead)) * 180 / std.math.pi;
    }

    fn tick(r: *Run, raw: f32, throttle: f32, brake: bool, device: Device) void {
        const steer = r.pilot.shape(raw, device, r.car.speed);

        vehicle.step(&r.car, .{ .throttle = throttle, .steer = steer, .brake = brake, .assist = assistOf(device) }, &.{}, dt);
        r.time += dt;
    }

    fn slip(r: Run) f32 {
        return std.math.atan2(@abs(r.car.side), @max(@abs(r.car.speed), 0.5)) * 180 / std.math.pi;
    }
};

const Driver = struct {
    react: f32 = 0.18,
    timer: f32 = 0,
    key: f32 = 0,
    dead: f32 = 2.5,

    fn press(d: *Driver, err: f32, rate: f32, device: Device) f32 {
        d.timer -= dt;

        if (d.timer <= 0) {
            d.timer = d.react;

            const predicted = err - rate * d.react;

            d.key = if (device == .keys) (if (@abs(predicted) < d.dead) 0 else std.math.sign(predicted)) else std.math.clamp(predicted / 14, -1, 1);
        }

        return d.key;
    }
};

fn turnRate(a: f32, b: f32) f32 {
    var d = b - a;

    if (d > 180) d -= 360;
    if (d < -180) d += 360;

    return d / dt;
}

fn tapTest(kind: u8, hold: f32, boost: bool) void {
    var r = Run.start(kind, .facility, 0, 34);

    if (boost) r.car.nitro = 1;

    var peak: f32 = 0;
    var last = r.heading();

    while (r.time < 1.5) {
        const raw: f32 = if (r.time < hold) 1 else 0;
        const steer = r.pilot.shape(raw, .keys, r.car.speed);

        vehicle.step(&r.car, .{ .throttle = 1, .steer = steer, .boost = boost and r.time < 0.05 }, &.{}, dt);
        r.time += dt;
        peak = @max(peak, @abs(turnRate(last, r.heading())));
        last = r.heading();
    }

    std.debug.print("  tap {d:.2}s{s}: heading {d:.1} deg, lateral {d:.2} m after 1.5s, peak yaw {d:.0} deg/s, speed {d:.1}\n", .{ hold, if (boost) " boost" else "", r.heading(), r.lateral(), peak, r.car.speed });
}

fn holdTest(kind: u8, pace: f32, device: Device, raw: f32) void {
    var r = Run.start(kind, .facility, 0, pace);
    var last = r.heading();
    var rate: f32 = 0;
    var rise: f32 = -1;
    var max_slip: f32 = 0;
    var rates: [90]f32 = @splat(0);
    var leans: [90]f32 = @splat(0);

    for (&rates, &leans) |*sample, *leaning| {
        r.tick(raw, if (r.car.speed < pace) 1 else 0.3, false, device);
        rate = turnRate(last, r.heading());
        last = r.heading();
        sample.* = rate;
        leaning.* = r.car.lean;
        max_slip = @max(max_slip, r.slip());
    }

    for (rates, 0..) |s, i| {
        if (rise < 0 and @abs(s) >= @abs(rates[89]) * 0.9) rise = @as(f32, @floatFromInt(i + 1)) * dt;
    }

    var leaned: f32 = -1;

    for (leans, 0..) |l, i| {
        if (leaned < 0 and @abs(l) >= @abs(leans[89]) * 0.9) leaned = @as(f32, @floatFromInt(i + 1)) * dt;
    }

    if (r.car.twoWheeled()) std.debug.print("  bike lean {s} {d:.2} at {d:.0}: {d:.2} rad, 90% in {d:.2}s\n", .{ @tagName(device), raw, pace, leans[89], leaned });

    const radius = if (@abs(rate) > 0.5) @abs(r.car.speed) / (@abs(rate) * std.math.pi / 180) else 999;

    std.debug.print("  hold {s} {d:.2} at {d:.0}: yaw {d:.1} deg/s, 90% in {d:.2}s, radius {d:.0} m, slip {d:.1}, speed {d:.1} after 1.5s\n", .{ @tagName(device), raw, pace, rate, rise, radius, max_slip, r.car.speed });
}

fn laneTest(kind: u8, device: Device, react: f32, boost: bool, flat: ?usize) void {
    var r = Run.start(kind, .facility, 0, 32);
    var d: Driver = .{ .react = react };
    var last = r.heading();
    var over: f32 = 0;
    var settle: f32 = -1;
    var worst: f32 = 0;
    var flips: u32 = 0;
    var previous: f32 = 0;
    const target: f32 = if (flat == null) 4 else 0;

    if (flat) |w| _ = r.car.puncture(w);

    if (boost) r.car.nitro = 1;

    while (r.time < 4) {
        const want = std.math.atan2(target - r.lateral(), @max(r.car.speed * 0.7, 10)) * 180 / std.math.pi;
        const rate = turnRate(last, r.heading());

        last = r.heading();

        const key = d.press(want - r.heading(), rate, device);
        const steer = r.pilot.shape(key, device, r.car.speed);

        vehicle.step(&r.car, .{ .throttle = 1, .steer = steer, .boost = boost and r.time < 0.05 }, &.{}, dt);
        r.time += dt;

        if (flat == null) over = @max(over, r.lateral() - target);

        worst = @max(worst, @abs(r.lateral() - target));

        if (key != 0 and previous != 0 and key * previous < 0) flips += 1;
        if (key != 0) previous = key;

        const calm = @abs(r.lateral() - target) < 0.6 and @abs(r.heading()) < 2.5;

        if (calm and settle < 0) settle = r.time;
        if (!calm) settle = -1;
    }

    std.debug.print("  {s} {s} react {d:.2}{s}: overshoot {d:.2} m, settled {d:.2}s, max error {d:.2} m, reversals {d}, speed {d:.1}\n", .{ if (flat != null) "flat tyre hold" else "lane change 4 m", @tagName(device), react, if (boost) " boost" else "", over, settle, worst, flips, r.car.speed });
}

fn flatFree(kind: u8, wheel: usize) void {
    var r = Run.start(kind, .facility, 0, 30);

    _ = r.car.puncture(wheel);

    while (r.time < 1.5) r.tick(0, 1, false, .keys);

    std.debug.print("  flat {d} hands off 1.5s: drift {d:.2} m, heading {d:.1} deg, speed {d:.1}, down {d:.1}\n", .{ wheel, r.lateral(), r.heading(), r.car.speed, r.car.down });
}

fn driftTest(kind: u8, steer_hold: f32, recover: bool) void {
    var r = Run.start(kind, .facility, 0, 30);
    var d: Driver = .{ .react = 0.2, .dead = 4 };
    var peak: f32 = 0;
    var heading_peak: f32 = 0;
    var clean: f32 = -1;
    var last = r.heading();
    var exit_heading: f32 = 0;

    while (r.time < 4) {
        const braking = r.time < steer_hold;
        var raw: f32 = if (r.time < steer_hold) 1 else 0;

        if (r.time >= steer_hold and r.time - steer_hold < dt) exit_heading = r.heading();

        if (r.time >= steer_hold and recover) {
            const rate = turnRate(last, r.heading());
            const vel = r.car.forward().scale(r.car.speed).add(r.car.right().scale(r.car.side));
            const course = std.math.atan2(vel.dot(r.side), vel.dot(r.ahead)) * 180 / std.math.pi;

            raw = d.press(course - r.heading(), rate, .keys);
        }

        last = r.heading();
        r.tick(raw, 1, braking, .keys);
        peak = @max(peak, r.slip());
        heading_peak = @max(heading_peak, @abs(r.heading()));

        if (r.time > steer_hold) {
            if (r.slip() < 3 and @abs(r.car.yaw_rate) < 0.15) {
                if (clean < 0) clean = r.time - steer_hold;
            } else clean = -1;
        }
    }

    std.debug.print("  drift {d:.1}s {s}: peak slip {d:.0} deg, turned {d:.0} deg (at release {d:.0}), straight again {d:.2}s after release, speed {d:.1}, down {d:.1}\n", .{ steer_hold, if (recover) "casual counter-steer" else "let go", peak, heading_peak, exit_heading, clean, r.car.speed, r.car.down });
}

fn grassTest(kind: u8) void {
    var r = Run.start(kind, .desert, 60, 30);
    var last = r.heading();
    var peak: f32 = 0;

    while (r.time < 2) {
        r.tick(if (r.time > 0.5 and r.time < 0.8) 1 else 0, 1, false, .keys);
        peak = @max(peak, @abs(turnRate(last, r.heading())));
        last = r.heading();
    }

    std.debug.print("  grass 2s with 0.3s tap: speed {d:.1}, heading {d:.1}, slip end {d:.1}, peak yaw {d:.0}\n", .{ r.car.speed, r.heading(), r.slip(), peak });
}

fn landingTest(kind: u8, yaw_off: f32) void {
    var r = Run.start(kind, .facility, 0, 30);

    r.car.grounded = false;
    r.car.pos.y += 1.6;
    r.car.vy = -2;
    r.car.yaw += yaw_off * std.math.pi / 180.0;
    const vel = r.ahead.scale(30);

    r.car.speed = vel.dot(r.car.forward());
    r.car.side = vel.dot(r.car.right());

    var landed: f32 = -1;
    var peak: f32 = 0;
    var clean: f32 = -1;

    while (r.time < 3) {
        r.tick(0, 1, false, .keys);

        if (r.car.grounded and landed < 0) landed = r.time;

        if (landed >= 0) {
            peak = @max(peak, @abs(r.car.yaw_rate));

            if (r.slip() < 2) {
                if (clean < 0) clean = r.time - landed;
            } else clean = -1;
        }
    }

    std.debug.print("  landing {d:.0} deg crooked: peak yaw {d:.2} rad/s, aligned {d:.2}s after touchdown, drift {d:.1} m, speed {d:.1}, down {d:.1}\n", .{ yaw_off, peak, clean, r.lateral(), r.car.speed, r.car.down });
}

fn loadTrack(map: terrain.Map) void {
    terrain.current = map;
    terrain.configure();
    terrain.bakeHeights(std.heap.page_allocator);
    world.build(std.heap.page_allocator);
    _ = race.State.init(.{ .laps = 1, .difficulty = .normal });
}

fn straightSample() usize {
    const t = &route.track;
    var best: usize = 0;
    var best_curve: f32 = 1e9;

    for (0..t.count) |i| {
        var sum: f32 = 0;

        for (0..30) |k| sum += @abs(t.at(i + k).curve);

        if (sum < best_curve) {
            best_curve = sum;
            best = i;
        }
    }

    return best;
}

fn wallTest(kind: u8, angle: f32) void {
    const t = &route.track;
    const s = t.at(straightSample());
    const heading = std.math.atan2(s.tangent.x, s.tangent.z);
    const off = angle * std.math.pi / 180.0;
    const edge = s.width_right - 2.0;
    const start = s.pos.add(s.right.scale(edge));
    const probe = vehicle.spawn(kind, start, heading);
    const toward: f32 = if (probe.right().dot(s.right) > 0) -1 else 1;
    var car = vehicle.spawn(kind, .{ .x = start.x, .y = terrain.height(start.x, start.z), .z = start.z }, heading + toward * off);

    car.racing = true;
    car.occupied = true;
    vehicle.settle(&car, world.pieces);
    car.speed = 30;

    var time: f32 = 0;
    var touched: f32 = -1;
    var impact: f32 = 0;
    var speed_after: f32 = 0;
    var heading_after: f32 = 0;
    var low: f32 = 30;

    while (time < 3) : (time += dt) {
        vehicle.step(&car, .{ .throttle = 1 }, world.pieces, dt);
        impact = @max(impact, car.impact);

        if (car.impact > 0.05 and touched < 0) touched = time;

        if (touched >= 0 and time - touched < 1) {
            low = @min(low, car.speed);
            speed_after = car.speed;

            const along = car.forward().dot(s.tangent);

            heading_after = std.math.acos(std.math.clamp(along, -1, 1)) * 180 / std.math.pi;
        }
    }

    std.debug.print("  wall {d:.0} deg at 30: lowest speed {d:.1}, speed after 1s {d:.1}, heading off track {d:.0} deg, impact {d:.2}, down {d:.1}\n", .{ angle, low, speed_after, heading_after, impact, car.down });
}

fn wallInto(v: vehicle.Vehicle) f32 {
    const s = v.spec();
    const vel = v.forward().scale(v.speed).add(v.right().scale(v.side));
    var worst: f32 = 0;

    for ([_][2]f32{ .{ 0.5, 0.5 }, .{ 0.5, -0.5 }, .{ -0.5, 0.5 }, .{ -0.5, -0.5 }, .{ 0.5, 0 } }) |o| {
        const p = v.pos.add(v.forward().scale(o[0] * s.length)).add(v.right().scale(o[1] * s.width));

        if (terrain.rail(p.x, p.z) > 0.35) continue;

        const e: f32 = 0.25;
        const n = Vec3{ .x = terrain.rail(p.x + e, p.z) - terrain.rail(p.x - e, p.z), .z = terrain.rail(p.x, p.z + e) - terrain.rail(p.x, p.z - e) };
        const len = @max(n.length(), 1e-4);

        worst = @max(worst, -(vel.x * n.x + vel.z * n.z) / len);
    }

    return worst;
}

const Lap = struct { time: f32, hits: u32, resets: u16, offroad: f32, spins: u32, falls: u32 };

fn casualLap(map: terrain.Map, kind: u8, device: Device, react: f32, brakes: bool) Lap {
    loadTrack(map);

    var state = race.State.init(.{ .laps = 1, .difficulty = .normal });
    var cars: [race.racer_count]vehicle.Vehicle = undefined;

    for (&cars, 0..) |*car, i| {
        const pose = race.gridPose(i);

        car.* = vehicle.spawn(kind, pose.pos, pose.yaw);
        car.occupied = true;
        car.racing = true;
        vehicle.settle(car, world.pieces);
    }

    for (cars[1..], 1..) |*car, i| {
        car.pos = .{ .x = 4000 + @as(f32, @floatFromInt(i)) * 20, .z = 4000 };
        car.prev = car.pos;
    }

    var pilot: Pilot = .{};
    var d: Driver = .{ .react = react, .dead = 3 };
    var out: Lap = .{ .time = -1, .hits = 0, .resets = 0, .offroad = 0, .spins = 0, .falls = 0 };
    var time: f32 = 0;
    var hitting = false;
    var spinning = false;
    var fallen = false;
    var ticks: u32 = 0;
    var off: u32 = 0;
    var last_yaw = cars[0].yaw;
    const t = &route.track;

    while (time < 400 and state.racers[0].finish_place == 0) : (time += dt) {
        for (state.racers[1..]) |*other| other.route_distance = state.racers[0].route_distance - 100;

        const v = &cars[0];
        const racer = state.racers[0];
        const here = racer.route_distance;
        const aim = t.point(here + std.math.clamp(v.speed * 0.55, 9, 24), 0);
        const to = aim.sub(v.pos);
        const err = std.math.atan2(to.dot(v.right()), to.dot(v.forward())) * 180 / std.math.pi;
        const rate = turnRate(last_yaw, v.yaw) * 180 / std.math.pi;
        last_yaw = v.yaw;

        const key = d.press(err, -rate, device);
        var worst: f32 = 0;

        for ([_]f32{ 12, 24, 36 }) |along| worst = @max(worst, @abs(t.at(t.indexAt(here + along)).curve));

        const corner = @sqrt(20.0 / @max(worst, 1e-4));
        const waiting = state.phase == .countdown;
        const throttle: f32 = if (waiting) 0 else if (brakes and v.speed > corner * 1.2) -1 else 1;
        const steer = pilot.shape(if (waiting) 0 else key, device, v.speed);

        vehicle.step(v, .{ .throttle = throttle, .steer = steer, .assist = assistOf(device) }, world.pieces, dt);

        const struck = wallInto(v.*) > 4 or v.impact > 0.2;

        state.step(&cars, dt);

        if (state.phase == .countdown) continue;

        ticks += 1;
        if (!v.paved) off += 1;

        const hit = struck;

        if (hit and !hitting) out.hits += 1;



        hitting = hit;

        const spin = @abs(v.side) > @abs(v.speed) and @abs(v.side) > 6;

        if (spin and !spinning) out.spins += 1;

        spinning = spin;

        if (v.down > 0 and !fallen) out.falls += 1;

        fallen = v.down > 0;

        if (state.racers[0].finish_place != 0) out.time = state.racers[0].best_lap;
    }

    out.resets = state.racers[0].resets;
    out.offroad = @as(f32, @floatFromInt(off)) * 100 / @as(f32, @floatFromInt(@max(ticks, 1)));

    return out;
}

test "a casual keyboard driver laps t6 without spinning, falling or resetting" {
    for ([_]terrain.Map{.t6}) |map| {
        for ([_]u8{ car_kind, bike_kind }) |kind| {
            const lap = casualLap(map, kind, .keys, 0.25, true);

            try std.testing.expect(lap.time > 0);
            try std.testing.expectEqual(@as(u16, 0), lap.resets);
            try std.testing.expectEqual(@as(u32, 0), lap.falls);
            try std.testing.expect(lap.spins == 0);
            try std.testing.expect(lap.hits <= 20);
        }
    }
}

test "handling lab" {
    if (comptime !@import("builtin").link_libc) return;
    if (std.c.getenv("DF_LAB") == null) return;

    for ([_]terrain.Map{.t6}) |map| {
        const racebot = @import("racebot.zig");

        std.debug.print("bot solo lap {s}: car {d:.2}s, bike {d:.2}s\n", .{ @tagName(map), racebot.soloLap(map, car_kind) catch -1, racebot.soloLap(map, bike_kind) catch -1 });
    }

    for ([_]u8{ car_kind, bike_kind }) |kind| {
        std.debug.print("\n== {s}\n", .{vehicle.specs[kind].name});
        tapTest(kind, 0.1, false);
        tapTest(kind, 0.25, false);
        tapTest(kind, 0.25, true);

        for ([_]f32{ 12, 22, 33 }) |pace| holdTest(kind, pace, .keys, 1);

        for ([_]f32{ 0.25, 0.5, 0.75 }) |raw| holdTest(kind, 30, .pad, raw);

        laneTest(kind, .keys, 0.18, false, null);
        laneTest(kind, .keys, 0.28, false, null);
        laneTest(kind, .pad, 0.18, false, null);
        laneTest(kind, .keys, 0.18, true, null);
        driftTest(kind, 0.5, false);
        driftTest(kind, 1.2, false);
        driftTest(kind, 1.2, true);
        grassTest(kind);

        for ([_]usize{ 0, 1 }) |w| flatFree(kind, w);

        laneTest(kind, .keys, 0.18, false, 0);
        laneTest(kind, .keys, 0.18, false, 1);

        for ([_]f32{ 12, 25 }) |a| landingTest(kind, a);

        loadTrack(.t6);

        for ([_]f32{ 8, 20, 40 }) |a| wallTest(kind, a);

        for ([_]terrain.Map{.t6}) |map| {
            for ([_]struct { device: Device, react: f32, brakes: bool }{
                .{ .device = .keys, .react = 0.15, .brakes = true },
                .{ .device = .keys, .react = 0.25, .brakes = true },
                .{ .device = .keys, .react = 0.25, .brakes = false },
                .{ .device = .pad, .react = 0.22, .brakes = false },
                .{ .device = .touch, .react = 0.25, .brakes = false },
            }) |c| {
                const lap = casualLap(map, kind, c.device, c.react, c.brakes);

                std.debug.print("  casual {s} {s} react {d:.2} {s}: lap {d:.1}s, wall hits {d}, resets {d}, off road {d:.1}%, spins {d}, falls {d}\n", .{ @tagName(map), @tagName(c.device), c.react, if (c.brakes) "brakes" else "no brake", lap.time, lap.hits, lap.resets, lap.offroad, lap.spins, lap.falls });
            }
        }
    }
}
