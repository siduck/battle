const std = @import("std");
const builtin = @import("builtin");
const rl = @import("raylib");
const rlgl = @import("rlgl");
const shared = @import("shared");
const gfx = @import("gfx.zig");
const settings = @import("settings.zig");
const mesh = @import("mesh.zig");

const props = shared.props;
const world = shared.world;
const Vec3 = shared.math.Vec3;
const pvs = @import("pvs.zig");
const assets = @import("assets.zig");
const occlude = @import("occlude.zig");

const kind_count = props.kind_capacity;

const Slot = struct {
    model: ?rl.Model = null,
    lod: ?rl.Model = null,
    steps: [2]u16 = .{ 0, 0 },
    step_err: [2]f32 = .{ 0, 0 },
    all: []rl.Matrix = &.{},
    spots: []Vec3 = &.{},
    visible: []rl.Matrix = &.{},
    count: usize = 0,
    vbo: c_uint = 0,
    cells: []Cell = &.{},
    size: f32 = 0,
    extent: f32 = 0,
};

const Bounds = struct {
    spheres: []Sphere = &.{},
    flat: [][16]f32 = &.{},
    min: Vec3 = .{},
    max: Vec3 = .{},
    rects: [4][]occlude.Box = @splat(&.{}),
};

var bounds: [kind_count]Bounds = @splat(.{});

const Sphere = struct {
    center: Vec3,
    radius: f32,
};

const Batch = struct {
    kind: u16,
    level: u8,
    start: u32,
    count: u32,
};

var stage: [][16]f32 = &.{};
var stream: [3][2]c_uint = @splat(@splat(0));
var stream_frame: usize = 0;
var batches: [kind_count * 4]Batch = undefined;
const max_cells = 256;
var chosen: [kind_count][max_cells]u8 = undefined;




const Cell = struct {
    start: u32,
    count: u32,
    center: Vec3,
    radius: f32,
    bound: Vec3,
    bound_radius: f32,
};

const cell_size: f32 = 32;
const min_pixels: f32 = 5;
pub var lod_pixels: f32 = 100;
pub var lod_tolerance: f32 = 1;

var step_pool: [kind_count * 2]rl.Model = undefined;
var step_used: usize = 0;

pub var tri_count: [kind_count]u64 = @splat(0);

fn modelTris(m: rl.Model) u64 {
    var t: u64 = 0;

    for (m.meshes[0..@intCast(m.meshCount)]) |me| t += @intCast(me.triangleCount);

    return t;
}

pub fn dumpTris() void {
    var order: [kind_count]usize = undefined;

    for (&order, 0..) |*o, i| o.* = i;

    std.mem.sort(usize, &order, {}, struct {
        fn less(_: void, a: usize, b: usize) bool {
            return tri_count[a] > tri_count[b];
        }
    }.less);

    var total: u64 = 0;

    for (tri_count) |t| total += t;

    std.debug.print("props tris total {d}\n", .{total});

    for (order[0..12]) |k| std.debug.print("  {s} {d}\n", .{ props.info(@fromBackingInt(@intCast(k))).file, tri_count[k] });
}

fn cellKey(p: Vec3) i64 {
    const cx: i64 = @intFromFloat(@floor(p.x / cell_size));
    const cz: i64 = @intFromFloat(@floor(p.z / cell_size));

    return (cz + 4096) * 8192 + (cx + 4096);
}

fn buildCells(gpa: std.mem.Allocator, slot: *Slot, scales: []const f32) void {
    const n = slot.count;

    if (n == 0) return;

    const order = gpa.alloc(u32, n) catch return;

    defer gpa.free(order);

    for (order, 0..) |*o, i| o.* = @intCast(i);

    const Ctx = struct {
        spots: []const Vec3,

        fn less(ctx: @This(), a: u32, b: u32) bool {
            return cellKey(ctx.spots[a]) < cellKey(ctx.spots[b]);
        }
    };

    std.mem.sort(u32, order, Ctx{ .spots = slot.spots[0..n] }, Ctx.less);

    const all = gpa.dupe(rl.Matrix, slot.all[0..n]) catch return;
    const spots = gpa.dupe(Vec3, slot.spots[0..n]) catch return;

    defer gpa.free(all);
    defer gpa.free(spots);

    var max_scale: f32 = 0;

    for (order, 0..) |o, i| {
        slot.all[i] = all[o];
        slot.spots[i] = spots[o];
        max_scale = @max(max_scale, scales[o]);
    }

    const margin = slot.extent * max_scale;

    slot.size = margin;
    var cells: std.ArrayList(Cell) = .empty;
    var i: usize = 0;

    while (i < n) {
        const key = cellKey(slot.spots[i]);
        var j = i;
        var lo_y: f32 = 1e9;
        var hi_y: f32 = -1e9;
        var lo_x: f32 = 1e9;
        var hi_x: f32 = -1e9;
        var lo_z: f32 = 1e9;
        var hi_z: f32 = -1e9;

        while (j < n and cellKey(slot.spots[j]) == key) : (j += 1) {
            lo_x = @min(lo_x, slot.spots[j].x);
            hi_x = @max(hi_x, slot.spots[j].x);
            lo_y = @min(lo_y, slot.spots[j].y);
            hi_y = @max(hi_y, slot.spots[j].y);
            lo_z = @min(lo_z, slot.spots[j].z);
            hi_z = @max(hi_z, slot.spots[j].z);
        }

        const cx = (@floor(slot.spots[i].x / cell_size) + 0.5) * cell_size;
        const cz = (@floor(slot.spots[i].z / cell_size) + 0.5) * cell_size;
        const half_y = (hi_y - lo_y) / 2;
        const half_x = (hi_x - lo_x) / 2;
        const half_z = (hi_z - lo_z) / 2;
        const center: Vec3 = .{ .x = cx, .y = (lo_y + hi_y) / 2, .z = cz };
        const radius = @sqrt(cell_size * cell_size / 2 + half_y * half_y) + margin;
        const bound: Vec3 = .{ .x = (lo_x + hi_x) / 2, .y = center.y, .z = (lo_z + hi_z) / 2 };
        const bound_radius = @sqrt(half_x * half_x + half_y * half_y + half_z * half_z) + margin;

        cells.append(gpa, .{
            .start = @intCast(i),
            .count = @intCast(j - i),
            .center = center,
            .radius = radius,
            .bound = bound,
            .bound_radius = bound_radius,
        }) catch return;
        i = j;
    }

    slot.cells = cells.toOwnedSlice(gpa) catch &.{};
}

fn buildSpheres(gpa: std.mem.Allocator, slot: *const Slot, bound: *Bounds) void {
    const spheres = gpa.alloc(Sphere, slot.count) catch return;
    const flat = gpa.alloc([16]f32, slot.count) catch return gpa.free(spheres);

    for (slot.all[0..slot.count], spheres, flat) |m, *s, *f| {
        const c = bound.min.add(bound.max).scale(0.5);
        const scale = (Vec3{ .x = m.m0, .y = m.m1, .z = m.m2 }).length();

        s.* = .{
            .center = .{
                .x = m.m0 * c.x + m.m4 * c.y + m.m8 * c.z + m.m12,
                .y = m.m1 * c.x + m.m5 * c.y + m.m9 * c.z + m.m13,
                .z = m.m2 * c.x + m.m6 * c.y + m.m10 * c.z + m.m14,
            },
            .radius = (bound.max.sub(bound.min).length() / 2 + slot.extent * 0.021) * scale + 0.1,
        };
        f.* = .{ m.m0, m.m1, m.m2, m.m3, m.m4, m.m5, m.m6, m.m7, m.m8, m.m9, m.m10, m.m11, m.m12, m.m13, m.m14, m.m15 };
    }

    bound.spheres = spheres;
    bound.flat = flat;
}

fn widen(bound: *Bounds, model: rl.Model) void {
    const box = rl.GetModelBoundingBox(model);

    bound.min = .{ .x = @min(bound.min.x, box.min.x), .y = @min(bound.min.y, box.min.y), .z = @min(bound.min.z, box.min.z) };
    bound.max = .{ .x = @max(bound.max.x, box.max.x), .y = @max(bound.max.y, box.max.y), .z = @max(bound.max.z, box.max.z) };
}

fn occluder(i: usize) bool {
    const info = props.info(@fromBackingInt(@intCast(i)));

    return !info.foliage and !glassy(i) and std.mem.startsWith(u8, info.file, "japan/") and switch (info.group) {
        .tree, .bush, .ground => false,
        else => true,
    };
}

fn loadSteps(slot: *Slot, dir: []const u8, stem: []const u8, file: []const u8, bound: *Bounds, solid: bool) void {
    var buf: [512]u8 = undefined;
    const errs_path = std.fmt.bufPrintSentinel(&buf, "{s}/{s}.lods", .{ dir, stem }, 0) catch return;

    if (!assets.exists(errs_path)) return;

    const text = rl.LoadFileText(errs_path.ptr);

    if (text == null) return;

    defer rl.UnloadFileText(text);

    var it = std.mem.tokenizeAny(u8, std.mem.sliceTo(text, 0), " \n");
    var k: usize = 0;

    while (it.next()) |tok| : (k += 1) {
        if (k >= slot.steps.len) break;

        const err = std.fmt.parseFloat(f32, tok) catch break;
        var path_buf: [512]u8 = undefined;
        const path = std.fmt.bufPrintSentinel(&path_buf, "{s}/{s}.lod{d}.glb", .{ dir, stem, k + 1 }, 0) catch break;

        if (!assets.exists(path)) break;

        const model = rl.LoadModel(path.ptr);

        if (model.meshCount == 0) break;

        if (step_used == step_pool.len) break;

        tint(model, file);

        if (solid) bound.rects[k + 1] = occlude.extract(std.heap.page_allocator, model);

        widen(bound, model);
        mesh.dropCpu(model);
        step_pool[step_used] = model;
        step_used += 1;
        slot.steps[k] = @intCast(step_used);
        slot.step_err[k] = err;
    }
}

fn pickLevel(slot: *const Slot, flat: f32, lod_from: f32) usize {
    if (flat >= lod_from) return 3;

    const scale = slot.size / @max(slot.extent, 0.001);
    const allowed = @max(flat, 0) * gfx.pixelAngle() * lod_tolerance;
    var level: usize = 0;

    for (slot.steps, slot.step_err, 0..) |step, err, k| {
        if (step != 0 and err * scale <= allowed) level = k + 1;
    }

    return level;
}

fn levelModel(slot: *const Slot, model: rl.Model, level: usize) ?rl.Model {
    return switch (level) {
        0 => model,
        1, 2 => if (slot.steps[level - 1] == 0) null else step_pool[slot.steps[level - 1] - 1],
        else => slot.lod,
    };
}

const deep_footing: f32 = -10;

fn drawnLate(i: usize) bool {
    return props.info(@fromBackingInt(@intCast(i))).min[1] < deep_footing;
}

fn dropModel(model: rl.Model) void {
    for (model.materials[0..@intCast(model.materialCount)]) |m| {
        for (m.maps[0..11]) |map| {
            if (map.texture.id > 0 and map.texture.id != rlgl.rlGetTextureIdDefault()) rl.UnloadTexture(map.texture);
        }
    }

    rl.UnloadModel(model);
}

fn glassy(i: usize) bool {
    return std.mem.startsWith(u8, props.info(@fromBackingInt(@intCast(i))).file, "prism/glass_pane");
}

pub const Props = struct {
    slots: [kind_count]Slot = @splat(.{}),

    pub fn unload(p: *Props, gpa: std.mem.Allocator) void {
        for (&p.slots) |*slot| {
            if (slot.model) |m| dropModel(m);

            if (slot.lod) |m| dropModel(m);

            if (slot.vbo != 0) rlgl.rlUnloadVertexBuffer(slot.vbo);

            gpa.free(slot.all);
            gpa.free(slot.spots);
            gpa.free(slot.visible);
            gpa.free(slot.cells);
            slot.* = .{};
        }

        for (&bounds) |*b| {
            gpa.free(b.spheres);
            gpa.free(b.flat);

            for (b.rects) |list| gpa.free(list);

            b.* = .{};
        }

        gpa.free(stage);
        stage = &.{};

        for (&stream) |*pair| {
            for (pair) |*vbo| {
                if (vbo.* != 0) rlgl.rlUnloadVertexBuffer(vbo.*);

                vbo.* = 0;
            }
        }

        for (step_pool[0..step_used]) |m| dropModel(m);

        step_used = 0;
    }

    pub fn load(p: *Props, gpa: std.mem.Allocator, dir: []const u8) void {
        step_used = 0;
        p.* = .{};

        var counts: [kind_count]usize = @splat(0);

        for (world.placements) |pl| counts[@backingInt(pl.kind)] += 1;

        for (&p.slots, 0..) |*slot, i| {
            if (counts[i] == 0) continue;

            var buf: [512]u8 = undefined;
            const path = std.fmt.bufPrintSentinel(&buf, "{s}/{s}", .{ dir, props.info(@fromBackingInt(@intCast(i))).file }, 0) catch continue;
            const model = rl.LoadModel(path.ptr);

            if (model.meshCount == 0) continue;

            const file = props.info(@fromBackingInt(@intCast(i))).file;

            if (std.mem.endsWith(u8, std.mem.sliceTo(file, 0), ".glb")) {
                var lod_buf: [512]u8 = undefined;
                const name = std.mem.sliceTo(file, 0);
                const lod_path = std.fmt.bufPrintSentinel(&lod_buf, "{s}/{s}.lod.glb", .{ dir, name[0 .. name.len - 4] }, 0) catch "";

                loadSteps(slot, dir, name[0 .. name.len - 4], std.mem.sliceTo(file, 0), &bounds[i], occluder(i));

                if (lod_path.len > 0 and assets.exists(lod_path)) {
                    const lod = rl.LoadModel(lod_path.ptr);

                    if (lod.meshCount > 0) {
                        tint(lod, std.mem.sliceTo(file, 0));

                        if (occluder(i)) bounds[i].rects[3] = occlude.extract(gpa, lod);

                        widen(&bounds[i], lod);
                        mesh.dropCpu(lod);
                        slot.lod = lod;
                    }
                }
            }

            tint(model, std.mem.sliceTo(props.info(@fromBackingInt(@intCast(i))).file, 0));

            const box = rl.GetModelBoundingBox(model);

            slot.extent = (Vec3{ .x = @max(@abs(box.min.x), @abs(box.max.x)), .y = @max(@abs(box.min.y), @abs(box.max.y)), .z = @max(@abs(box.min.z), @abs(box.max.z)) }).length();
            if (occluder(i)) bounds[i].rects[0] = occlude.extract(gpa, model);

            widen(&bounds[i], model);
            mesh.dropCpu(model);
            slot.model = model;
            slot.all = gpa.alloc(rl.Matrix, counts[i]) catch continue;
            slot.spots = gpa.alloc(Vec3, counts[i]) catch continue;
            slot.visible = gpa.alloc(rl.Matrix, counts[i]) catch continue;
            slot.count = 0;
        }

        var scales: [kind_count][]f32 = @splat(&.{});

        for (&p.slots, 0..) |*slot, i| {
            if (slot.model != null) scales[i] = gpa.alloc(f32, slot.all.len) catch &.{};
        }

        for (world.placements) |pl| {
            const k = @backingInt(pl.kind);
            const slot = &p.slots[k];

            if (slot.model == null or slot.count >= slot.all.len) continue;

            slot.all[slot.count] = mesh.transform(pl.pos, mesh.Basis.yawed(pl.yaw), pl.scale);
            slot.spots[slot.count] = pl.pos;

            if (slot.count < scales[k].len) scales[k][slot.count] = pl.scale;

            slot.count += 1;
        }

        for (&p.slots, 0..) |*slot, i| {
            if (slot.model == null or glassy(i)) continue;

            buildCells(gpa, slot, scales[i]);
            buildSpheres(gpa, slot, &bounds[i]);
        }

        var total: usize = 0;

        for (bounds) |b| total += b.spheres.len;

        stage = gpa.alloc([16]f32, total) catch &.{};

        for (scales) |sc| gpa.free(sc);

    }

    fn reach(group: props.Group, shadow: bool) f32 {
        const base: f32 = switch (group) {
            .ground => 55,
            .bush => 90,
            .rock => 220,
            .street => 160,
            else => 1000,
        };

        return if (shadow) @min(base, if (group == .bush) @as(f32, 30) else @as(f32, 75)) else base;
    }


    pub fn drawGlass(p: *Props, r: *gfx.Renderer, eye: Vec3, forward: Vec3) void {
        if (r.phase == .shadow) return;

        r.setGlass(0.22);
        p.drawWhere(r, eye, forward, true, false);
        r.setGlass(0);
    }

    pub fn draw(p: *Props, r: *gfx.Renderer, eye: Vec3, forward: Vec3) void {
        p.drawWhere(r, eye, forward, false, false);
    }

    pub fn drawFootings(p: *Props, r: *gfx.Renderer, eye: Vec3, forward: Vec3) void {
        p.drawWhere(r, eye, forward, false, true);
    }

    fn pickCells(p: *Props, eye: Vec3, aim: Vec3) void {
        _ = aim;

        for (&p.slots, 0..) |*slot, i| {
            const model = slot.model orelse continue;
            const info = props.info(@fromBackingInt(@intCast(i)));
            const bound = &bounds[i];

            if (glassy(i) or bound.spheres.len == 0) continue;

            const limit = reach(info.group, false) * settings.view_dist;
            const pixel_limit = gfx.pixelAngle() * min_pixels;
            const lod_from = if (slot.lod != null) slot.size / (gfx.pixelAngle() * lod_pixels) else 1e9;
            const cells = slot.cells[0..@min(slot.cells.len, max_cells)];

            for (cells, 0..) |c, ci| {
                const d = c.center.sub(eye);
                const flat = @sqrt(d.x * d.x + d.z * d.z) - c.radius;

                chosen[i][ci] = 255;

                if (!(flat < limit and slot.size > pixel_limit * @max(flat, 1) and gfx.sphereVisible(c.bound, c.bound_radius) and pvs.visible(eye, c.bound, c.bound_radius))) continue;

                const level = pickLevel(slot, flat, lod_from);

                if (levelModel(slot, model, level) == null) continue;

                chosen[i][ci] = @intCast(level);

                if (bound.rects[level].len == 0) continue;

                for (c.start..c.start + c.count) |k| {
                    const s = bound.spheres[k];
                    const to = s.center.sub(eye);

                    if (to.dot(to) > s.radius * s.radius * 900 or !gfx.sphereVisible(s.center, s.radius)) continue;

                    occlude.add(bound.rects[level], &bound.flat[k]);
                }
            }
        }
    }

    fn drawCulled(p: *Props, r: *gfx.Renderer, eye: Vec3, late: bool) void {
        var batch_n: usize = 0;
        var n: usize = 0;

        if (!late) {
            const w: f32 = @floatFromInt(@max(1, rlgl.rlGetFramebufferWidth()));
            const h: f32 = @floatFromInt(@max(1, rlgl.rlGetFramebufferHeight()));

            occlude.begin(r.viewProjection(), eye, w / h);
            p.pickCells(eye, eye);
        }

        for (&p.slots, 0..) |*slot, i| {
            const model = slot.model orelse continue;
            const info = props.info(@fromBackingInt(@intCast(i)));
            const bound = &bounds[i];

            if (glassy(i) or drawnLate(i) != late or bound.spheres.len == 0) continue;

            const cells = slot.cells[0..@min(slot.cells.len, max_cells)];
            const sway: f32 = switch (info.group) {
                .tree => 1.0,
                .bush => 0.8,
                .ground => 0.6,
                else => 0,
            };
            const bend = sway * @max(bound.max.y, 0) * 0.015;
            const low = Vec3{ .x = bound.min.x - bend, .y = bound.min.y, .z = bound.min.z - bend };
            const high = Vec3{ .x = bound.max.x + bend, .y = bound.max.y, .z = bound.max.z + bend };

            tri_count[i] = 0;

            for (0..4) |level| {
                const m = levelModel(slot, model, level) orelse continue;
                const start = n;

                for (cells, 0..) |c, ci| {
                    if (chosen[i][ci] != level) continue;

                    for (c.start..c.start + c.count) |k| {
                        const s = bound.spheres[k];

                        if (n >= stage.len or !gfx.sphereVisible(s.center, s.radius)) continue;

                        if (occlude.hidden(low, high, &bound.flat[k])) continue;

                        stage[n] = bound.flat[k];
                        n += 1;
                    }
                }

                if (n == start) continue;

                tri_count[i] += (n - start) * modelTris(m);
                batches[batch_n] = .{ .kind = @intCast(i), .level = @intCast(level), .start = @intCast(start), .count = @intCast(n - start) };
                batch_n += 1;
            }
        }

        if (n == 0) return;

        const vbo = &stream[stream_frame][@intFromBool(late)];

        if (vbo.* == 0) vbo.* = rlgl.rlLoadVertexBuffer(null, @intCast(stage.len * 64), true);

        rlgl.rlUpdateVertexBuffer(vbo.*, stage.ptr, @intCast(n * 64), 0);

        var last: usize = kind_count;

        for (batches[0..batch_n]) |b| {
            const slot = &p.slots[b.kind];
            const model = slot.model orelse continue;
            const info = props.info(@fromBackingInt(@intCast(b.kind)));
            const m = levelModel(slot, model, b.level) orelse continue;

            if (last != b.kind) {
                last = b.kind;
                r.setSway(switch (info.group) {
                    .tree => 1.0,
                    .bush => 0.8,
                    .ground => 0.6,
                    else => 0,
                });
                r.setMatId(kitMaterial(b.kind));
            }

            r.drawStaticRange(m, vbo.*, b.start, b.count, info.foliage);
        }

        r.setMatId(-1);
    }

    fn drawWhere(p: *Props, r: *gfx.Renderer, eye: Vec3, forward: Vec3, glass: bool, late: bool) void {
        const shadow = r.phase == .shadow;

        if (!glass and !shadow) {
            if (!late) stream_frame = (stream_frame + 1) % stream.len;

            return p.drawCulled(r, eye, late);
        }

        for (&p.slots, 0..) |*slot, i| {
            const model = slot.model orelse continue;
            const info = props.info(@fromBackingInt(@intCast(i)));

            if (glassy(i) != glass or (!glass and drawnLate(i) != late)) continue;
            const limit = reach(info.group, shadow) * (if (shadow) @min(settings.view_dist, 1) else settings.view_dist);
            const limit2 = limit * limit;
            var n: usize = 0;

            if (shadow and (info.group == .road or info.group == .ground)) continue;

            for (slot.spots[0..slot.count], 0..) |spot, k| {
                if (glass and world.paneBroken(spot)) continue;

                const d = spot.sub(eye);
                const flat2 = d.x * d.x + d.z * d.z;

                if (flat2 > limit2) continue;

                if (!shadow and flat2 > 400) {
                    const len = @sqrt(flat2 + d.y * d.y);

                    if (d.dot(forward) < -len * 0.35 - 12) continue;
                }

                slot.visible[n] = slot.all[k];
                n += 1;
            }

            r.setSway(switch (info.group) {
                .tree => 1.0,
                .bush => 0.8,
                .ground => 0.6,
                else => 0,
            });
            r.setMatId(kitMaterial(i));
            r.drawInstanced(model, slot.visible[0..n], info.foliage or glass);
            r.setMatId(-1);
        }
    }
};

const KitMat = struct { prefix: []const u8, side: u8, top: u8 };

const kit_mats = [_]KitMat{
    .{ .prefix = "iv_hut", .side = 8, .top = 19 },
    .{ .prefix = "iv_hay", .side = 19, .top = 19 },
    .{ .prefix = "iv_compound", .side = 2, .top = 2 },
    .{ .prefix = "vl_house", .side = 4, .top = 7 },
    .{ .prefix = "iv_dock", .side = 8, .top = 8 },
    .{ .prefix = "iv_boardwalk", .side = 8, .top = 8 },
    .{ .prefix = "mil_barracks", .side = 11, .top = 11 },
    .{ .prefix = "mil_comms", .side = 10, .top = 12 },
    .{ .prefix = "mil_hangar_doors", .side = 11, .top = 11 },
    .{ .prefix = "sv_shop", .side = 0, .top = 12 },
    .{ .prefix = "sv_shed", .side = 11, .top = 11 },
    .{ .prefix = "sv_watertower", .side = 10, .top = 10 },
    .{ .prefix = "sv_fuel", .side = 12, .top = 12 },
    .{ .prefix = "fc_office", .side = 12, .top = 12 },
    .{ .prefix = "fc_workshop", .side = 11, .top = 11 },
    .{ .prefix = "fc_pipebridge", .side = 10, .top = 10 },
    .{ .prefix = "vl_paving", .side = 6, .top = 6 },
    .{ .prefix = "vl_fountain", .side = 4, .top = 4 },
    .{ .prefix = "iv_tower", .side = 2, .top = 2 },
    .{ .prefix = "iv_gate", .side = 2, .top = 2 },
    .{ .prefix = "iv_landmark", .side = 2, .top = 7 },
    .{ .prefix = "iv_bridge", .side = 8, .top = 8 },
    .{ .prefix = "iv_platform", .side = 8, .top = 8 },
    .{ .prefix = "iv_stall", .side = 8, .top = 8 },
    .{ .prefix = "iv_cart", .side = 8, .top = 8 },
    .{ .prefix = "iv_fence", .side = 8, .top = 8 },
    .{ .prefix = "iv_logs", .side = 8, .top = 8 },
    .{ .prefix = "iv_ruin", .side = 4, .top = 4 },
    .{ .prefix = "iv_terrace", .side = 4, .top = 16 },
    .{ .prefix = "iv_cliff", .side = 17, .top = 17 },
    .{ .prefix = "iv_ridge", .side = 17, .top = 17 },
    .{ .prefix = "iv_range", .side = 17, .top = 18 },
    .{ .prefix = "iv_rock", .side = 17, .top = 17 },
    .{ .prefix = "iv_under", .side = 17, .top = 15 },
    .{ .prefix = "mil_container", .side = 11, .top = 11 },
    .{ .prefix = "mil_hesco", .side = 11, .top = 16 },
    .{ .prefix = "mil_bunker", .side = 12, .top = 12 },
    .{ .prefix = "mil_trench", .side = 12, .top = 16 },
    .{ .prefix = "mil_checkpoint", .side = 12, .top = 12 },
    .{ .prefix = "mil_kerb", .side = 12, .top = 12 },
    .{ .prefix = "mil_barrier", .side = 12, .top = 12 },
    .{ .prefix = "mil_office", .side = 12, .top = 12 },
    .{ .prefix = "mil_warehouse", .side = 11, .top = 11 },
    .{ .prefix = "mil_quonset", .side = 11, .top = 11 },
    .{ .prefix = "mil_workshop", .side = 11, .top = 11 },
    .{ .prefix = "hangar_", .side = 11, .top = 11 },
    .{ .prefix = "mil_watchtower", .side = 8, .top = 11 },
    .{ .prefix = "mil_pallets", .side = 8, .top = 8 },
    .{ .prefix = "mil_powerpole", .side = 8, .top = 8 },
    .{ .prefix = "mil_fueltank", .side = 10, .top = 10 },
    .{ .prefix = "mil_pipe_rack", .side = 10, .top = 10 },
    .{ .prefix = "mil_generator", .side = 10, .top = 10 },
    .{ .prefix = "mil_forklift", .side = 10, .top = 10 },
    .{ .prefix = "mil_drums", .side = 10, .top = 10 },
    .{ .prefix = "mil_cable_drum", .side = 8, .top = 8 },
    .{ .prefix = "mil_light_tower", .side = 10, .top = 10 },
    .{ .prefix = "mil_mast", .side = 10, .top = 10 },
    .{ .prefix = "mil_rock", .side = 17, .top = 17 },
    .{ .prefix = "mil_outcrop", .side = 17, .top = 17 },
};

fn kitMaterial(i: usize) f32 {
    if (i >= props.named_kinds) return -1;

    const name = @tagName(@as(props.Kind, @fromBackingInt(@intCast(i))));

    for (kit_mats) |k| {
        if (std.mem.startsWith(u8, name, k.prefix)) return @floatFromInt(@as(u32, k.side) * 32 + k.top);
    }

    return -1;
}

fn tint(model: rl.Model, file: []const u8) void {
    const leaf: ?rl.Color = if (std.mem.indexOf(u8, file, "Pine") != null)
        .{ .r = 150, .g = 178, .b = 128, .a = 255 }
    else if (std.mem.indexOf(u8, file, "CommonTree") != null)
        .{ .r = 170, .g = 190, .b = 140, .a = 255 }
    else
        null;
    const plant: ?rl.Color = if (std.mem.indexOf(u8, file, "Grass") != null)
        .{ .r = 125, .g = 172, .b = 72, .a = 255 }
    else if (std.mem.indexOf(u8, file, "Fern") != null or std.mem.indexOf(u8, file, "Plant") != null)
        .{ .r = 120, .g = 160, .b = 80, .a = 255 }
    else
        null;
    const mats = model.materials[0..@intCast(model.materialCount)];

    if (shared.terrain.current == .desert and std.mem.indexOf(u8, file, "Rock") != null) {
        for (mats) |*m| m.maps[0].color = .{ .r = 222, .g = 188, .b = 146, .a = 255 };
    }

    if (std.mem.indexOf(u8, file, "japan/cherry") != null) {
        for (mats) |*m| m.maps[0].color = .{ .r = 255, .g = 202, .b = 216, .a = 255 };
    }

    if (std.mem.indexOf(u8, file, "Desertjar") != null) {
        for (mats, 0..) |*m, i| m.maps[0].color = if (i % 2 == 0) .{ .r = 196, .g = 112, .b = 70, .a = 255 } else .{ .r = 150, .g = 82, .b = 52, .a = 255 };
    }

    if (std.mem.indexOf(u8, file, "Cactus") != null) {
        for (mats) |*m| m.maps[0].color = .{ .r = 176, .g = 196, .b = 150, .a = 255 };
    }

    if (std.mem.indexOf(u8, file, "Brickwall") != null or std.mem.indexOf(u8, file, "Monument") != null) {
        for (mats) |*m| m.maps[0].color = .{ .r = 255, .g = 214, .b = 170, .a = 255 };
    }

    if (leaf) |c| {
        if (mats.len > 2) mats[2].maps[0].color = c;
    }

    if (plant) |c| {
        for (mats[1..]) |*m| m.maps[0].color = c;
    }
}
