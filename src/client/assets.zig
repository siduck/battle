const std = @import("std");
const builtin = @import("builtin");
const rl = @import("raylib");
const pack = @import("pack.zig");

pub const mobile = builtin.abi.isAndroid();

const share = if (builtin.os.tag == .macos) "../Resources" else "../share/dronefire";

pub fn dir(buf: []u8, sub: []const u8) []const u8 {
    if (mobile) return sub;

    const app = std.mem.span(rl.GetApplicationDirectory());

    return std.fmt.bufPrint(buf, "{s}" ++ share ++ "/{s}", .{ app, sub }) catch sub;
}

pub fn file(buf: []u8, sub: []const u8) [:0]const u8 {
    if (mobile) return std.fmt.bufPrintSentinel(buf, "{s}", .{sub}, 0) catch "";

    const app = std.mem.span(rl.GetApplicationDirectory());

    return std.fmt.bufPrintSentinel(buf, "{s}" ++ share ++ "/{s}", .{ app, sub }, 0) catch "";
}

pub fn exists(path: [:0]const u8) bool {
    return pack.exists(path);
}
