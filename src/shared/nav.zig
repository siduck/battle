const std = @import("std");
const map = @import("map.zig");
const geom = @import("geom.zig");
const grid = @import("grid.zig");
const movement = @import("movement.zig");
const terrain = @import("terrain.zig");
const Vec3 = @import("math.zig").Vec3;

const max_side: usize = 200;
const rows_per_call: usize = 2;
const settle_cells: usize = 4;
const climb: f32 = movement.step_height + 0.05;
const drop: f32 = 3.5;
const unknown: u16 = 0xffff;
const blocked: f32 = -1e9;

const gpa = std.heap.page_allocator;

var built_ptr: usize = 0;
var built_len: usize = 0;
var built_map: terrain.Map = .facility;
var built_play: f32 = 0;
var rows_done: usize = 0;
var side: usize = 0;
var cell: f32 = 1;
var origin: f32 = 0;
var floor_y: []f32 = &.{};
var serial: u32 = 0;

fn release() void {
    gpa.free(floor_y);
    floor_y = &.{};
    side = 0;
    rows_done = 0;
}

fn standOn(pieces: []const map.Piece, x: f32, z: f32) f32 {
    const ground = terrain.height(x, z);
    const foot = geom.Rect.around(.{ .x = x, .y = ground, .z = z }, movement.radius);
    var best = ground;
    var pass: u8 = 0;

    while (pass < 3) : (pass += 1) {
        var raised = false;
        var near = grid.rect(pieces, foot);

        while (near.next()) |p| {
            const top = p.shape.topOver(foot) orelse continue;

            if (top > best and top <= best + climb) {
                best = top;
                raised = true;
            }
        }

        if (!raised) break;
    }

    const at: Vec3 = .{ .x = x, .y = best, .z = z };

    if (best < movement.kill_y + 6 or movement.solidAt(pieces, at) or movement.adrift(pieces, at)) return blocked;

    return best;
}

pub fn prepare(pieces: []const map.Piece, bounds: f32) void {
    if (@intFromPtr(pieces.ptr) != built_ptr or pieces.len != built_len or terrain.current != built_map or bounds != built_play) {
        release();
        built_ptr = @intFromPtr(pieces.ptr);
        built_len = pieces.len;
        built_map = terrain.current;
        built_play = bounds;
        serial +%= 1;

        const span = bounds * 2;

        cell = @max(1, span / @as(f32, @floatFromInt(max_side)));
        side = @intFromFloat(@ceil(span / cell));
        origin = -bounds;
        floor_y = gpa.alloc(f32, side * side) catch {
            side = 0;

            return;
        };
    }

    if (side == 0 or rows_done >= side) return;

    grid.prepare(pieces);

    const end = @min(side, rows_done + rows_per_call);

    for (rows_done..end) |z| {
        for (0..side) |x| floor_y[z * side + x] = standOn(pieces, centre(x), centre(z));
    }

    rows_done = end;
}

pub fn ready() bool {
    return side > 0 and rows_done >= side;
}

fn centre(i: usize) f32 {
    return origin + (@as(f32, @floatFromInt(i)) + 0.5) * cell;
}

fn cellOf(v: f32) ?usize {
    const f = @floor((v - origin) / cell);

    if (f < 0 or f >= @as(f32, @floatFromInt(side))) return null;

    return @intFromFloat(f);
}

fn index(pos: Vec3) ?usize {
    const x = cellOf(pos.x) orelse return null;
    const z = cellOf(pos.z) orelse return null;

    return z * side + x;
}

fn open(i: usize) bool {
    return floor_y[i] > blocked;
}

fn passable(from: usize, to: usize) bool {
    if (!open(from) or !open(to)) return false;

    const rise = floor_y[to] - floor_y[from];

    return rise <= climb and -rise <= drop;
}

const steps = [8][2]i32{ .{ 1, 0 }, .{ -1, 0 }, .{ 0, 1 }, .{ 0, -1 }, .{ 1, 1 }, .{ 1, -1 }, .{ -1, 1 }, .{ -1, -1 } };

fn neighbour(i: usize, k: usize) ?usize {
    const x: i32 = @intCast(i % side);
    const z: i32 = @intCast(i / side);
    const nx = x + steps[k][0];
    const nz = z + steps[k][1];
    const n: i32 = @intCast(side);

    if (nx < 0 or nz < 0 or nx >= n or nz >= n) return null;

    const j: usize = @intCast(nz * n + nx);

    if (k >= 4) {
        const a: usize = @intCast(z * n + nx);
        const b: usize = @intCast(nz * n + x);

        if (!open(a) or !open(b)) return null;
    }

    return j;
}

fn nearestOpen(pos: Vec3, reach: i32) ?usize {
    const cx: i32 = @intCast(cellOf(pos.x) orelse return null);
    const cz: i32 = @intCast(cellOf(pos.z) orelse return null);
    const n: i32 = @intCast(side);
    var best: ?usize = null;
    var best_d: i32 = 1 << 30;
    var dz: i32 = -reach;

    while (dz <= reach) : (dz += 1) {
        var dx: i32 = -reach;

        while (dx <= reach) : (dx += 1) {
            const x = cx + dx;
            const z = cz + dz;

            if (x < 0 or z < 0 or x >= n or z >= n) continue;

            const i: usize = @intCast(z * n + x);
            const d = dx * dx + dz * dz;

            if (open(i) and @abs(floor_y[i] - pos.y) < 2.5 and d < best_d) {
                best = i;
                best_d = d;
            }
        }
    }

    return best;
}

fn close(a: usize, b: usize) bool {
    const ax: i64 = @intCast(a % side);
    const az: i64 = @intCast(a / side);
    const bx: i64 = @intCast(b % side);
    const bz: i64 = @intCast(b / side);

    return @abs(ax - bx) < settle_cells and @abs(az - bz) < settle_cells;
}

pub const Field = struct {
    dist: []u16 = &.{},
    work: []u16 = &.{},
    queue: []u32 = &.{},
    head: usize = 0,
    tail: usize = 0,
    running: bool = false,
    goal: ?usize = null,
    pending: ?usize = null,
    valid: bool = false,
    serial: u32 = 0,

    fn own(f: *Field) bool {
        const n = side * side;

        if (f.serial == serial and f.dist.len == n) return true;

        gpa.free(f.dist);
        gpa.free(f.work);
        gpa.free(f.queue);
        f.* = .{};
        f.dist = gpa.alloc(u16, n) catch return false;
        f.work = gpa.alloc(u16, n) catch return false;
        f.queue = gpa.alloc(u32, n) catch return false;
        f.serial = serial;

        return true;
    }

    pub fn update(f: *Field, target: Vec3, budget: usize) void {
        if (!ready() or !f.own()) return;

        const seed = nearestOpen(target, 3);

        if (!f.running) {
            if (seed == null or (f.valid and f.goal != null and close(seed.?, f.goal.?))) return;

            @memset(f.work, unknown);
            f.work[seed.?] = 0;
            f.queue[0] = @intCast(seed.?);
            f.head = 0;
            f.tail = 1;
            f.pending = seed;
            f.running = true;
        }

        var left = budget;

        while (left > 0 and f.head < f.tail) : (left -= 1) {
            const at: usize = f.queue[f.head];

            f.head += 1;

            const d = f.work[at];

            for (0..8) |k| {
                const from = neighbour(at, k) orelse continue;

                if (f.work[from] != unknown or !passable(from, at)) continue;

                f.work[from] = @intCast(@min(@as(u32, d) + @as(u32, if (k >= 4) 3 else 2), unknown - 1));
                f.queue[f.tail] = @intCast(from);
                f.tail += 1;
            }
        }

        if (f.head < f.tail) return;

        std.mem.swap([]u16, &f.dist, &f.work);
        f.goal = f.pending;
        f.valid = true;
        f.running = false;
    }

    pub fn reaches(f: *const Field, pos: Vec3) bool {
        if (!f.valid or f.serial != serial) return false;

        const i = nearestOpen(pos, 1) orelse return false;

        return f.dist[i] != unknown;
    }

    pub fn toward(f: *const Field, pos: Vec3, look: usize) ?Vec3 {
        if (!f.valid or f.serial != serial) return null;

        var at = nearestOpen(pos, 2) orelse return null;

        if (f.dist[at] == unknown) return null;

        var hop: usize = 0;

        while (hop < look) : (hop += 1) {
            var best = at;

            for (0..8) |k| {
                const n = neighbour(at, k) orelse continue;

                if (f.dist[n] < f.dist[best] and passable(at, n)) best = n;
            }

            if (best == at) break;

            at = best;
        }

        const goal: Vec3 = .{ .x = centre(at % side), .y = floor_y[at], .z = centre(at / side) };
        const to = goal.sub(pos);

        if (to.flatLength() < 0.2) return null;

        return .{ .x = to.x, .z = to.z };
    }

    pub fn detour(pos: Vec3, pick: f32) ?Vec3 {
        if (!ready()) return null;

        const at = nearestOpen(pos, 1) orelse return null;
        var options: [8]usize = undefined;
        var count: usize = 0;

        for (0..8) |k| {
            const n = neighbour(at, k) orelse continue;

            if (passable(at, n)) {
                options[count] = k;
                count += 1;
            }
        }

        if (count == 0) return null;

        const k = options[@min(count - 1, @as(usize, @intFromFloat(pick * @as(f32, @floatFromInt(count)))))];

        return (Vec3{ .x = @floatFromInt(steps[k][0]), .z = @floatFromInt(steps[k][1]) }).normalize();
    }
};

pub fn Pool(comptime count: usize) type {
    return struct {
        slots: [count]Slot = @splat(.{}),
        tick: u64 = 0,
        left: usize = 0,
        per_field: usize,
        per_tick: usize,

        const Slot = struct { key: u32 = 0xffffffff, seen: u64 = 0, stepped: u64 = 0, field: Field = .{} };
        const Self = @This();

        pub fn get(p: *Self, key: u32, goal: Vec3, tick: u64) ?*Field {
            if (!ready()) return null;

            const now = tick +% 1;
            var pick: *Slot = &p.slots[0];

            for (&p.slots) |*s| {
                if (s.key == key) {
                    pick = s;

                    break;
                }

                if (s.seen < pick.seen) pick = s;
            } else {
                pick.key = key;
                pick.field.valid = false;
                pick.field.running = false;
                pick.field.goal = null;
            }

            pick.seen = now;

            if (p.tick != now) {
                p.tick = now;
                p.left = p.per_tick;
            }

            if (pick.stepped != now and p.left > 0) {
                const share = @min(p.left, p.per_field);

                pick.stepped = now;
                pick.field.update(goal, share);
                p.left -= share;
            }

            return &pick.field;
        }
    };
}
