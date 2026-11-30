const std = @import("std");
const rl = @import("raylib");
const assets = @import("assets.zig");

const scan_every: f64 = 0.25;
const source_gamepad: i32 = 0x00000401;
const source_joystick: i32 = 0x01000010;

var started = false;
var blocked = false;
var fake: ?[2]f64 = null;
var scanned_at: f64 = -1;
var attached: ?bool = null;
var attached_name: [128]u8 = @splat(0);

pub fn find() ?c_int {
    start();

    if (blocked) return null;

    if (fake) |span| {
        const t = rl.GetTime();

        if (t >= span[0] and (span[1] <= span[0] or t < span[1])) return 0;
    }

    if (assets.mobile) {
        scan();

        if (attached) |present| return if (present) 0 else null;
    }

    var i: c_int = 0;

    while (i < 4) : (i += 1) {
        if (rl.IsGamepadAvailable(i) and real(std.mem.span(rl.GetGamepadName(i)))) return i;
    }

    return null;
}

pub fn name(id: c_int) []const u8 {
    if (assets.mobile) return std.mem.sliceTo(&attached_name, 0);

    return std.mem.span(rl.GetGamepadName(id));
}

pub fn trigger(id: c_int, axis: c_int) f32 {
    const raw = rl.GetGamepadAxisMovement(id, axis);

    if (assets.mobile and raw == 0) return 0;

    return std.math.clamp((raw + 1) / 2, 0, 1);
}

pub fn real(device: []const u8) bool {
    const skip = [_][]const u8{ "touchpad", "mouse", "keyboard", "consumer control", "system control", "power button", "video bus", "fingerprint", "uinput", "gpio", "accelerometer", "sensor" };
    var low: [128]u8 = undefined;
    const n = @min(device.len, low.len);

    for (device[0..n], 0..) |c, k| low[k] = std.ascii.toLower(c);

    for (skip) |word| {
        if (std.mem.indexOf(u8, low[0..n], word) != null) return false;
    }

    return true;
}

fn start() void {
    if (started) return;

    started = true;
    blocked = std.c.getenv("DF_NOPAD") != null;

    var prop: [92]u8 = @splat(0);
    var text: []const u8 = if (std.c.getenv("DF_FAKEPAD")) |env| std.mem.sliceTo(env, 0) else "";

    if (assets.mobile and __system_property_get("debug.df.fakepad", &prop) > 0) text = std.mem.sliceTo(&prop, 0);

    if (text.len == 0 or std.mem.eql(u8, text, "off")) return;

    var it = std.mem.splitScalar(u8, text, ',');
    const on = std.fmt.parseFloat(f64, it.next() orelse "0") catch 0;
    const off = std.fmt.parseFloat(f64, it.next() orelse "0") catch 0;

    fake = .{ on, off };
}

fn scan() void {
    const now = rl.GetTime();

    if (scanned_at >= 0 and now - scanned_at < scan_every) return;

    scanned_at = now;

    const before = attached;

    attached = devices();

    if (attached != before) rl.TraceLog(rl.LOG_INFO, "pads: connected %d name %s", @as(c_int, @intFromBool(attached orelse false)), @as([*:0]const u8, @ptrCast(&attached_name)));
}

const Env = *const *const [240]?*const anyopaque;

const Activity = extern struct {
    callbacks: ?*anyopaque,
    vm: *const *const [8]?*const anyopaque,
    env: ?*anyopaque,
    clazz: ?*anyopaque,
};

const App = extern struct {
    user_data: ?*anyopaque,
    on_app_cmd: ?*anyopaque,
    on_input_event: ?*anyopaque,
    activity: ?*Activity,
};

extern fn GetAndroidApp() ?*anyopaque;
extern fn __system_property_get(name: [*:0]const u8, value: [*]u8) c_int;

fn jni(env: Env, index: usize, comptime T: type) T {
    return @ptrCast(@alignCast(env.*[index].?));
}

fn failed(env: Env) bool {
    if (jni(env, 228, *const fn (Env) callconv(.c) u8)(env) == 0) return false;

    jni(env, 17, *const fn (Env) callconv(.c) void)(env);

    return true;
}

const Vm = *const *const [8]?*const anyopaque;

var thread_vm: ?Vm = null;
var exit_key: c_uint = 0;
var exit_key_made = false;

extern fn pthread_key_create(key: *c_uint, destructor: ?*const fn (?*anyopaque) callconv(.c) void) c_int;
extern fn pthread_setspecific(key: c_uint, value: ?*const anyopaque) c_int;

fn detachAtExit(_: ?*anyopaque) callconv(.c) void {
    const vm = thread_vm orelse return;
    const detach: *const fn (Vm) callconv(.c) c_int = @ptrCast(@alignCast(vm.*[5].?));

    _ = detach(vm);
}

fn threadEnv() ?Env {
    const app: *App = @ptrCast(@alignCast(GetAndroidApp() orelse return null));
    const activity = app.activity orelse return null;
    const vm: Vm = activity.vm;
    const get_env: *const fn (Vm, *?Env, i32) callconv(.c) i32 = @ptrCast(@alignCast(vm.*[6].?));
    const attach: *const fn (Vm, *?Env, ?*anyopaque) callconv(.c) c_int = @ptrCast(@alignCast(vm.*[4].?));
    var raw: ?Env = null;

    if (get_env(vm, &raw, 0x00010006) == 0 and raw != null) return raw;

    if (attach(vm, &raw, null) != 0) return null;

    thread_vm = vm;

    if (!exit_key_made) exit_key_made = pthread_key_create(&exit_key, &detachAtExit) == 0;

    if (exit_key_made) _ = pthread_setspecific(exit_key, @ptrCast(vm));

    return raw;
}

fn devices() ?bool {
    if (!assets.mobile) return null;

    const env = threadEnv() orelse return null;

    if (jni(env, 19, *const fn (Env, i32) callconv(.c) i32)(env, 64) != 0) return null;

    defer _ = jni(env, 20, *const fn (Env, ?*anyopaque) callconv(.c) ?*anyopaque)(env, null);

    return gamepad(env);
}

fn gamepad(env: Env) ?bool {
    const Find = *const fn (Env, [*:0]const u8) callconv(.c) ?*anyopaque;
    const GetId = *const fn (Env, ?*anyopaque, [*:0]const u8, [*:0]const u8) callconv(.c) ?*anyopaque;
    const CallObject = *const fn (Env, ?*anyopaque, ?*anyopaque, ?*const anyopaque) callconv(.c) ?*anyopaque;
    const CallInt = *const fn (Env, ?*anyopaque, ?*anyopaque, ?*const anyopaque) callconv(.c) i32;
    const CallBool = *const fn (Env, ?*anyopaque, ?*anyopaque, ?*const anyopaque) callconv(.c) u8;
    const Length = *const fn (Env, ?*anyopaque) callconv(.c) i32;
    const Region = *const fn (Env, ?*anyopaque, i32, i32, [*]i32) callconv(.c) void;
    const Chars = *const fn (Env, ?*anyopaque, ?*u8) callconv(.c) ?[*:0]const u8;
    const Release = *const fn (Env, ?*anyopaque, [*:0]const u8) callconv(.c) void;
    const Drop = *const fn (Env, ?*anyopaque) callconv(.c) void;

    const kind = jni(env, 6, Find)(env, "android/view/InputDevice") orelse return null;
    const static = jni(env, 113, GetId);
    const ids_of = static(env, kind, "getDeviceIds", "()[I") orelse return null;
    const device_of = static(env, kind, "getDevice", "(I)Landroid/view/InputDevice;") orelse return null;
    const method = jni(env, 33, GetId);
    const sources_of = method(env, kind, "getSources", "()I") orelse return null;
    const virtual_of = method(env, kind, "isVirtual", "()Z") orelse return null;
    const name_of = method(env, kind, "getName", "()Ljava/lang/String;") orelse return null;
    const list = jni(env, 116, CallObject)(env, kind, ids_of, null) orelse return null;

    if (failed(env)) return null;

    var ids: [64]i32 = undefined;
    const count: usize = @intCast(std.math.clamp(jni(env, 171, Length)(env, list), 0, ids.len));

    jni(env, 203, Region)(env, list, 0, @intCast(count), &ids);

    for (ids[0..count]) |id| {
        const arg = [_]i64{id};
        const device = jni(env, 116, CallObject)(env, kind, device_of, &arg) orelse continue;

        if (failed(env)) continue;

        defer jni(env, 23, Drop)(env, device);

        const sources = jni(env, 51, CallInt)(env, device, sources_of, null);

        if (sources & source_gamepad != source_gamepad and sources & source_joystick != source_joystick) continue;
        if (jni(env, 39, CallBool)(env, device, virtual_of, null) != 0) continue;

        const text = jni(env, 36, CallObject)(env, device, name_of, null) orelse continue;

        defer jni(env, 23, Drop)(env, text);

        const chars = jni(env, 169, Chars)(env, text, null) orelse continue;

        defer jni(env, 170, Release)(env, text, chars);

        const device_name = std.mem.span(chars);

        if (!real(device_name)) continue;

        const n = @min(device_name.len, attached_name.len - 1);

        attached_name = @splat(0);
        @memcpy(attached_name[0..n], device_name[0..n]);

        return true;
    }

    return false;
}
