const std = @import("std");
const glb = @import("glb.zig");
const png = @import("png.zig");
const hdr = @import("hdr.zig");

const Io = std.Io;
const Allocator = std.mem.Allocator;

const Platform = enum { desktop, android };

const Ctx = struct {
    gpa: Allocator,
    io: Io,
    src: Io.Dir,
    out: Io.Dir,
    platform: Platform,
};

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);

    if (args.len == 3 and std.mem.eql(u8, args[1], "clean")) return clean(init.io, args[2]);

    if (args.len < 5) std.process.fatal("usage: assetpack <desktop|android> <assets dir> <out dir> <pack|loose>\n       assetpack clean <installed share/dronefire>", .{});

    const platform = std.meta.stringToEnum(Platform, args[1]) orelse std.process.fatal("unknown platform {s}", .{args[1]});
    const cwd = Io.Dir.cwd();
    var src = try cwd.openDir(init.io, args[2], .{ .iterate = true });

    defer src.close(init.io);

    try cwd.createDirPath(init.io, args[3]);

    var out = try cwd.openDir(init.io, args[3], .{ .iterate = true });

    defer out.close(init.io);

    var ctx: Ctx = .{ .gpa = init.gpa, .io = init.io, .src = src, .out = out, .platform = platform };
    var walker = try src.walk(arena);

    defer walker.deinit();

    while (try walker.next(init.io)) |entry| {
        if (entry.kind != .file) continue;

        const rel = try arena.dupe(u8, entry.path);

        try process(&ctx, rel);
    }

    if (std.mem.eql(u8, args[4], "pack")) {
        try packProps(&ctx, arena);
        try packFiles(&ctx, arena);
    }
}

fn clean(io: Io, installed: []const u8) !void {
    try Io.Dir.cwd().deleteTree(io, installed);
}

fn packProps(ctx: *Ctx, arena: Allocator) !void {
    var props = ctx.out.openDir(ctx.io, "props", .{ .iterate = true }) catch return;

    defer props.close(ctx.io);

    var kits: std.ArrayList([]const u8) = .empty;
    var it = props.iterate();

    while (try it.next(ctx.io)) |entry| {
        if (entry.kind == .directory) try kits.append(arena, try arena.dupe(u8, entry.name));
    }

    for (kits.items) |kit| try packFolder(ctx, arena, props, kit);
}

fn packFolder(ctx: *Ctx, arena: Allocator, parent: Io.Dir, folder: []const u8) !void {
    var dir = parent.openDir(ctx.io, folder, .{ .iterate = true }) catch return;
    var files: std.ArrayList([]const u8) = .empty;
    var walker = try dir.walk(arena);

    while (try walker.next(ctx.io)) |entry| {
        if (entry.kind == .file) try files.append(arena, try arena.dupe(u8, entry.path));
    }

    walker.deinit();
    std.mem.sort([]const u8, files.items, {}, lessThan);

    var tar_bytes: Io.Writer.Allocating = .init(arena);
    var tar: std.tar.Writer = .{ .underlying_writer = &tar_bytes.writer };

    for (files.items) |file| {
        const data = try dir.readFileAlloc(ctx.io, file, arena, .unlimited);

        try tar.writeFileBytes(file, data, .{});
    }

    try tar.finishPedantically();
    dir.close(ctx.io);

    const tar_name = try std.fmt.allocPrint(arena, "{s}.tar", .{folder});
    const zst_name = try std.fmt.allocPrint(arena, "{s}.tar.zst", .{folder});

    try parent.writeFile(ctx.io, .{ .sub_path = tar_name, .data = tar_bytes.written() });

    const result = std.process.run(arena, ctx.io, .{
        .argv = &.{ "zstd", "-19", "-q", "-f", "--rm", tar_name, "-o", zst_name },
        .cwd = .{ .dir = parent },
    }) catch |err| {
        say(ctx.io, "zstd not available ({s}), {s} stays loose", .{ @errorName(err), folder });
        parent.deleteFile(ctx.io, tar_name) catch {};

        return;
    };

    if (!result.term.success()) {
        say(ctx.io, "zstd failed on {s}, it stays loose: {s}", .{ folder, result.stderr });
        parent.deleteFile(ctx.io, tar_name) catch {};

        return;
    }

    try parent.deleteTree(ctx.io, folder);
}

const packed_types = [_][]const u8{ ".glb", ".gltf", ".etc", ".bin", ".ao" };
const min_packed_size = 4096;
const zstd_jobs = 8;

fn packable(ctx: *Ctx, rel: []const u8) bool {
    if (std.mem.startsWith(u8, rel, "props/")) return false;

    const ext = std.fs.path.extension(rel);

    for (packed_types) |t| {
        if (!std.mem.eql(u8, ext, t)) continue;

        const stat = ctx.out.statFile(ctx.io, rel, .{}) catch return false;

        return stat.size >= min_packed_size;
    }

    return false;
}

fn packFiles(ctx: *Ctx, arena: Allocator) !void {
    var files: std.ArrayList([]const u8) = .empty;
    var walker = try ctx.out.walk(arena);

    while (try walker.next(ctx.io)) |entry| {
        if (entry.kind == .file and packable(ctx, entry.path)) try files.append(arena, try arena.dupe(u8, entry.path));
    }

    walker.deinit();

    if (files.items.len == 0) return;

    var children: [zstd_jobs]?std.process.Child = @splat(null);

    for (&children, 0..) |*child, job| {
        if (job >= files.items.len) break;

        var argv: std.ArrayList([]const u8) = .empty;
        var i = job;

        try argv.appendSlice(arena, &.{ "zstd", "-19", "-q", "-f", "-k" });

        while (i < files.items.len) : (i += zstd_jobs) try argv.append(arena, files.items[i]);

        child.* = std.process.spawn(ctx.io, .{ .argv = argv.items, .cwd = .{ .dir = ctx.out }, .stdin = .ignore }) catch |err| {
            say(ctx.io, "zstd not available ({s}), files stay loose", .{@errorName(err)});

            return;
        };
    }

    var ok = true;

    for (&children) |*child| {
        const c = if (child.*) |*c| c else continue;
        const term = c.wait(ctx.io) catch {
            ok = false;

            continue;
        };

        if (!term.success()) ok = false;
    }

    for (files.items) |rel| {
        const zst = try std.fmt.allocPrint(arena, "{s}.zst", .{rel});
        const plain = ctx.out.statFile(ctx.io, rel, .{}) catch continue;
        const small = ctx.out.statFile(ctx.io, zst, .{}) catch continue;

        if (ok and small.size < plain.size) {
            try ctx.out.deleteFile(ctx.io, rel);
        } else {
            ctx.out.deleteFile(ctx.io, zst) catch {};
        }
    }

    if (!ok) say(ctx.io, "zstd failed, files stay loose", .{});
}

fn lessThan(_: void, a: []const u8, b: []const u8) bool {
    return std.mem.lessThan(u8, a, b);
}

fn say(io: Io, comptime format: []const u8, args: anytype) void {
    var buf: [1024]u8 = undefined;
    const line = std.fmt.bufPrint(&buf, format ++ "\n", args) catch return;

    Io.File.stdout().writeStreamingAll(io, line) catch {};
}

fn process(ctx: *Ctx, rel: []const u8) !void {
    const gpa = ctx.gpa;

    if (std.mem.endsWith(u8, rel, ".etc") and ctx.platform == .desktop) return;

    if (ctx.platform == .android and (std.mem.endsWith(u8, rel, ".png") or std.mem.endsWith(u8, rel, ".jpg")) and hasEtc(ctx, rel)) return;

    if (ctx.platform == .android and std.mem.startsWith(u8, rel, "ui/menu/") and std.mem.endsWith(u8, rel, ".jpg") and hasEtc(ctx, rel)) return;

    const data = try ctx.src.readFileAlloc(ctx.io, rel, gpa, .unlimited);

    defer gpa.free(data);

    var arena_state: std.heap.ArenaAllocator = .init(gpa);

    defer arena_state.deinit();

    const arena = arena_state.allocator();
    const converted = convert(ctx, arena, rel, data) catch |err| blk: {
        say(ctx.io, "{s}: kept as is ({s})", .{ rel, @errorName(err) });

        break :blk null;
    };
    const bytes = converted orelse data;

    if (std.fs.path.dirname(rel)) |dir| try ctx.out.createDirPath(ctx.io, dir);

    try ctx.out.writeFile(ctx.io, .{ .sub_path = rel, .data = bytes });
}

fn hasEtc(ctx: *Ctx, rel: []const u8) bool {
    var buf: [512]u8 = undefined;
    const etc = std.fmt.bufPrint(&buf, "{s}.etc", .{rel[0 .. rel.len - 4]}) catch return false;

    ctx.src.access(ctx.io, etc, .{}) catch return false;

    return true;
}

fn convert(ctx: *Ctx, arena: Allocator, rel: []const u8, data: []const u8) !?[]const u8 {
    const ext = std.fs.path.extension(rel);

    if (std.mem.eql(u8, ext, ".glb")) return glb.convert(.{ .io = ctx.io, .src = ctx.src, .drop_etc_images = ctx.platform == .android }, arena, rel, data);
    if (std.mem.eql(u8, ext, ".png")) return png.crunch(arena, data);
    if (std.mem.eql(u8, ext, ".hdr")) return try hdr.shrink(arena, data, 8);

    return null;
}
