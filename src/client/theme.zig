const std = @import("std");
const rl = @import("raylib");
const ui = @import("ui.zig");
const assets = @import("assets.zig");
const touch = @import("touch.zig");
const pads = @import("pads.zig");
const mips = @import("mips.zig");

const rgba = ui.rgba;
const v2 = ui.v2;

pub const navy = rgba(25, 42, 68, 255);
pub const night = rgba(13, 24, 42, 255);
const abyss = rgba(8, 34, 66, 255);
pub const slate = rgba(46, 66, 96, 255);
pub const cream = rgba(255, 244, 220, 255);
pub const sand = rgba(240, 220, 182, 255);
pub const dune = rgba(206, 172, 122, 255);
pub const soft = rgba(98, 100, 116, 255);
pub const coral = rgba(238, 92, 56, 255);
pub const rust = rgba(164, 50, 32, 255);
pub const sun = rgba(255, 194, 60, 255);
pub const amber = rgba(198, 126, 22, 255);
pub const teal = rgba(24, 146, 146, 255);
pub const deep = rgba(13, 90, 100, 255);
pub const leaf = rgba(86, 160, 82, 255);
pub const moss = rgba(48, 104, 56, 255);
pub const brick = rgba(206, 64, 52, 255);
pub const clay = rgba(138, 36, 34, 255);
pub const silver = rgba(196, 204, 214, 255);
pub const bronze = rgba(204, 132, 74, 255);
pub const surface = night;
pub const raised = slate;
pub const lifted = rgba(62, 86, 122, 255);
pub const mist = rgba(150, 166, 190, 255);

pub const Tone = struct {
    face: rl.Color,
    edge: rl.Color,
    ink: rl.Color,
    ring: rl.Color,
};

pub const tones = struct {
    pub const coral_tone: Tone = .{ .face = coral, .edge = rust, .ink = cream, .ring = sun };
    pub const teal_tone: Tone = .{ .face = teal, .edge = deep, .ink = cream, .ring = sun };
    pub const cream_tone: Tone = .{ .face = slate, .edge = night, .ink = cream, .ring = sun };
    pub const sun_tone: Tone = .{ .face = sun, .edge = amber, .ink = navy, .ring = cream };
    pub const sand_tone: Tone = .{ .face = rgba(36, 54, 82, 255), .edge = night, .ink = cream, .ring = sun };
    pub const dim_tone: Tone = .{ .face = rgba(32, 48, 74, 255), .edge = night, .ink = rgba(98, 114, 140, 255), .ring = sun };
    pub const navy_tone: Tone = .{ .face = slate, .edge = night, .ink = cream, .ring = sun };
};

const semi_data = @embedFile("assets/BarlowCondensed-SemiBold.ttf");
const bold_data = @embedFile("assets/BarlowCondensed-Bold.ttf");
const display_data = @embedFile("assets/RussoOne-Regular.ttf");
const logo_data = @embedFile("assets/BlackOpsOne-Regular.ttf");
const display_set = blk: {
    var set: [37]c_int = undefined;

    for ("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 ", 0..) |ch, i| set[i] = ch;

    break :blk set;
};

const banner_set = blk: {
    var set: [11]c_int = undefined;

    for ("DRONEFIBATL", 0..) |ch, i| set[i] = ch;

    break :blk set;
};

const cell: usize = 128;
const sheet_cols: usize = 4;

pub const Icon = enum { play, signal, gear, exit, back, flag, join, pin, blaster, home, check, chevron, rank, shield, hexagon, crosshair, target, ratio, heart, clock, flame, star, trophy, calendar, refresh, person, bars };

const icon_count = @typeInfo(Icon).@"enum".field_names.len;
const sheet_rows = (icon_count + sheet_cols - 1) / sheet_cols;

pub var body: rl.Font = undefined;
pub var bold: rl.Font = undefined;
pub var heavy: rl.Font = undefined;

const Sized = struct {
    data: []const u8,
    set: []const c_int,
    font: ?rl.Font = null,
    px: c_int = 0,

    fn get(s: *Sized, px: f32) rl.Font {
        const want: c_int = @intFromFloat(std.math.clamp(@ceil(px), 64, 420));

        if (s.font) |f| {
            if (s.px >= want and s.px < want * 2) return f;

            rl.UnloadFont(f);
        }

        s.font = load(s.data, want, s.set);
        s.px = want;

        return s.font.?;
    }

    fn drop(s: *Sized) void {
        if (s.font) |f| rl.UnloadFont(f);

        s.font = null;
        s.px = 0;
    }
};

var display: Sized = .{ .data = logo_data, .set = &display_set };
var banner: Sized = .{ .data = display_data, .set = &banner_set };
var disc: rl.Texture2D = undefined;
var hollow: rl.Texture2D = undefined;
var sheet: rl.Texture2D = undefined;
var ready = false;

fn load(data: []const u8, px: c_int, set: ?[]const c_int) rl.Font {
    const points: [*c]c_int = if (set) |s| @constCast(s.ptr) else null;
    const font = mips.font(data, px, points, if (set) |s| @intCast(s.len) else 0);

    rl.SetTextureFilter(font.texture, rl.TEXTURE_FILTER_TRILINEAR);

    return font;
}

fn upload(pixels: []u8, w: usize, h: usize) rl.Texture2D {
    const img: rl.Image = .{ .data = pixels.ptr, .width = @intCast(w), .height = @intCast(h), .mipmaps = 1, .format = rl.PIXELFORMAT_UNCOMPRESSED_R8G8B8A8 };
    const tex = mips.upload(img);

    rl.SetTextureFilter(tex, rl.TEXTURE_FILTER_TRILINEAR);
    rl.SetTextureWrap(tex, rl.TEXTURE_WRAP_CLAMP);

    return tex;
}

fn put(pixels: []u8, at: usize, cover: f32) void {
    pixels[at * 4] = 255;
    pixels[at * 4 + 1] = 255;
    pixels[at * 4 + 2] = 255;
    pixels[at * 4 + 3] = @intFromFloat(std.math.clamp(cover, 0, 1) * 255);
}

fn makeCorner(inverse: bool) rl.Texture2D {
    const n = 256;
    const gpa = std.heap.page_allocator;
    const pixels = gpa.alloc(u8, n * n * 4) catch return std.mem.zeroes(rl.Texture2D);

    defer gpa.free(pixels);

    for (0..n) |y| {
        for (0..n) |x| {
            const dx = @as(f32, @floatFromInt(x)) + 0.5 - n / 2;
            const dy = @as(f32, @floatFromInt(y)) + 0.5 - n / 2;
            const cover = std.math.clamp(@as(f32, n / 2) - @sqrt(dx * dx + dy * dy) + 0.5, 0, 1);

            put(pixels, y * n + x, if (inverse) 1 - cover else cover);
        }
    }

    return upload(pixels, n, n);
}

const P = struct { x: f32, y: f32 };

fn circle(p: P, cx: f32, cy: f32, r: f32) f32 {
    return @sqrt((p.x - cx) * (p.x - cx) + (p.y - cy) * (p.y - cy)) - r;
}

fn box(p: P, x0: f32, y0: f32, x1: f32, y1: f32, r: f32) f32 {
    const qx = @abs(p.x - (x0 + x1) / 2) - ((x1 - x0) / 2 - r);
    const qy = @abs(p.y - (y0 + y1) / 2) - ((y1 - y0) / 2 - r);
    const ox = @max(qx, 0);
    const oy = @max(qy, 0);

    return @sqrt(ox * ox + oy * oy) + @min(@max(qx, qy), 0) - r;
}

fn line(p: P, ax: f32, ay: f32, bx: f32, by: f32, half: f32) f32 {
    const dx = bx - ax;
    const dy = by - ay;
    const t = std.math.clamp(((p.x - ax) * dx + (p.y - ay) * dy) / (dx * dx + dy * dy), 0, 1);

    return circle(p, ax + dx * t, ay + dy * t, half);
}

fn poly(p: P, pts: []const [2]f32, bevel: f32) f32 {
    var d: f32 = 1e9;
    var inside = false;
    var j = pts.len - 1;

    for (pts, 0..) |a, i| {
        const b = pts[j];

        d = @min(d, line(p, a[0], a[1], b[0], b[1], 0));

        if ((a[1] > p.y) != (b[1] > p.y) and p.x < (b[0] - a[0]) * (p.y - a[1]) / (b[1] - a[1]) + a[0]) inside = !inside;

        j = i;
    }

    return (if (inside) -d else d) - bevel;
}

fn glyph(which: Icon, p: P) f32 {
    switch (which) {
        .play => return poly(p, &.{ .{ 42, 30 }, .{ 100, 64 }, .{ 42, 98 } }, 8),
        .signal => {
            var d = circle(p, 64, 96, 13);
            const dx = p.x - 64;
            const dy = p.y - 96;
            const r = @sqrt(dx * dx + dy * dy);
            const wedge = @abs(dx) * 0.7 + dy * 0.7;

            for ([_]f32{ 38, 68 }) |ring| {
                d = @min(d, @max(@abs(r - ring) - 8, wedge));
            }

            return d;
        },
        .gear => {
            const dx = p.x - 64;
            const dy = p.y - 64;
            var d = circle(p, 64, 64, 40);
            var k: f32 = 0;

            while (k < 8) : (k += 1) {
                const a = k * std.math.pi / 4;
                const q: P = .{ .x = dx * @cos(a) + dy * @sin(a), .y = -dx * @sin(a) + dy * @cos(a) };

                d = @min(d, box(q, 30, -11, 56, 11, 5));
            }

            return @max(d, -circle(p, 64, 64, 18));
        },
        .exit => {
            const frame = @max(box(p, 18, 18, 80, 110, 12), -box(p, 32, 32, 66, 96, 4));
            const gap = @max(frame, -box(p, 56, 44, 100, 84, 0));
            const shaft = line(p, 56, 64, 106, 64, 8);
            const head = @min(line(p, 108, 64, 88, 44, 8), line(p, 108, 64, 88, 84, 8));

            return @min(gap, @min(shaft, head));
        },
        .back => return @min(line(p, 40, 64, 76, 28, 11), line(p, 40, 64, 76, 100, 11)),
        .chevron => return @min(line(p, 88, 64, 52, 28, 11), line(p, 88, 64, 52, 100, 11)),
        .flag => {
            const pole = line(p, 32, 20, 32, 112, 8);
            const cloth = poly(p, &.{ .{ 40, 22 }, .{ 62, 18 }, .{ 82, 30 }, .{ 106, 24 }, .{ 106, 66 }, .{ 82, 74 }, .{ 62, 62 }, .{ 40, 68 } }, 3);

            return @min(pole, cloth);
        },
        .join => {
            const frame = @max(box(p, 48, 18, 110, 110, 12), -box(p, 62, 32, 96, 96, 4));
            const gap = @max(frame, -box(p, 28, 44, 70, 84, 0));
            const shaft = line(p, 18, 64, 74, 64, 8);
            const head = @min(line(p, 76, 64, 56, 44, 8), line(p, 76, 64, 56, 84, 8));

            return @min(gap, @min(shaft, head));
        },
        .pin => {
            const head = circle(p, 64, 50, 34);
            const tip = poly(p, &.{ .{ 35, 66 }, .{ 93, 66 }, .{ 64, 112 } }, 3);

            return @max(@min(head, tip), -circle(p, 64, 50, 13));
        },
        .blaster => {
            var d = box(p, 12, 44, 100, 68, 7);

            d = @min(d, box(p, 94, 49, 120, 59, 3));
            d = @min(d, poly(p, &.{ .{ 26, 66 }, .{ 46, 66 }, .{ 36, 98 }, .{ 18, 94 } }, 3));
            d = @min(d, poly(p, &.{ .{ 62, 66 }, .{ 80, 66 }, .{ 90, 92 }, .{ 74, 96 } }, 3));
            d = @min(d, box(p, 40, 30, 70, 40, 3));

            return d;
        },
        .home => {
            const roof = poly(p, &.{ .{ 64, 20 }, .{ 112, 62 }, .{ 16, 62 } }, 6);
            const walls = box(p, 30, 58, 98, 108, 6);

            return @max(@min(roof, walls), -box(p, 52, 76, 76, 116, 4));
        },
        .check => return @min(line(p, 28, 66, 52, 92, 11), line(p, 52, 92, 102, 38, 11)),
        .rank => {
            const shield = poly(p, &.{ .{ 22, 16 }, .{ 106, 16 }, .{ 106, 60 }, .{ 96, 84 }, .{ 64, 114 }, .{ 32, 84 }, .{ 22, 60 } }, 4);
            const upper = @min(line(p, 42, 42, 64, 60, 8), line(p, 64, 60, 86, 42, 8));
            const lower = @min(line(p, 42, 68, 64, 86, 8), line(p, 64, 86, 86, 68, 8));

            return @max(shield, -@min(upper, lower));
        },
        .shield => return poly(p, &.{ .{ 16, 12 }, .{ 112, 12 }, .{ 112, 62 }, .{ 101, 88 }, .{ 64, 118 }, .{ 27, 88 }, .{ 16, 62 } }, 6),
        .crosshair => {
            var d = @abs(circle(p, 64, 64, 38)) - 8;

            d = @min(d, line(p, 64, 10, 64, 38, 7));
            d = @min(d, line(p, 64, 90, 64, 118, 7));
            d = @min(d, line(p, 10, 64, 38, 64, 7));
            d = @min(d, line(p, 90, 64, 118, 64, 7));

            return @min(d, circle(p, 64, 64, 9));
        },
        .target => return @min(@min(@abs(circle(p, 64, 64, 48)) - 8, @abs(circle(p, 64, 64, 26)) - 8), circle(p, 64, 64, 9)),
        .ratio => return @min(@min(circle(p, 38, 38, 15), circle(p, 90, 90, 15)), line(p, 96, 22, 32, 106, 8)),
        .heart => {
            const shape = @min(@min(circle(p, 44, 50, 27), circle(p, 84, 50, 27)), poly(p, &.{ .{ 20, 62 }, .{ 108, 62 }, .{ 64, 108 } }, 4));
            const crack = @min(@min(line(p, 66, 26, 56, 56, 4), line(p, 56, 56, 72, 72, 4)), line(p, 72, 72, 62, 100, 4));

            return @max(shape, -crack);
        },
        .clock => return @min(@min(@abs(circle(p, 64, 64, 46)) - 9, line(p, 64, 64, 64, 34, 7)), line(p, 64, 64, 86, 76, 7)),
        .flame => {
            const outer = @min(circle(p, 64, 82, 32), poly(p, &.{ .{ 33, 80 }, .{ 58, 10 }, .{ 76, 44 }, .{ 88, 30 }, .{ 95, 80 } }, 2));

            return @max(outer, -@min(circle(p, 64, 92, 13), poly(p, &.{ .{ 52, 92 }, .{ 64, 60 }, .{ 76, 92 } }, 0)));
        },
        .star => return poly(p, &.{ .{ 64, 10 }, .{ 78, 49 }, .{ 119, 50 }, .{ 87, 75 }, .{ 98, 115 }, .{ 64, 92 }, .{ 30, 115 }, .{ 41, 75 }, .{ 9, 50 }, .{ 50, 49 } }, 3),
        .trophy => {
            const cup = @max(circle(p, 64, 30, 38), 14 - p.y);
            const handles = @max(@min(@abs(circle(p, 30, 38, 15)) - 6, @abs(circle(p, 98, 38, 15)) - 6), -@abs(p.x - 64) + 26);
            const stem = box(p, 56, 64, 72, 96, 2);
            const base = box(p, 36, 94, 92, 114, 6);

            return @min(@min(cup, handles), @min(stem, base));
        },
        .calendar => {
            const frame = @max(box(p, 16, 26, 112, 112, 12), -box(p, 30, 54, 98, 98, 4));
            const rings = @min(line(p, 42, 14, 42, 34, 7), line(p, 86, 14, 86, 34, 7));

            return @min(@min(frame, rings), box(p, 40, 64, 60, 84, 3));
        },
        .refresh => {
            const dx = p.x - 64;
            const dy = p.y - 64;
            const ring = @abs(@sqrt(dx * dx + dy * dy) - 40) - 9;
            const gap = @max(4 - dx, dy);
            const head = poly(p, &.{ .{ 60, 6 }, .{ 92, 24 }, .{ 60, 42 } }, 3);

            return @min(@max(ring, -gap), head);
        },
        .person => {
            const head = circle(p, 64, 38, 25);
            const body_shape = @max(circle(p, 64, 118, 48), p.y - 112);

            return @min(head, @max(body_shape, -circle(p, 64, 38, 33)));
        },
        .bars => return @min(@min(box(p, 16, 70, 42, 112, 4), box(p, 51, 44, 77, 112, 4)), box(p, 86, 16, 112, 112, 4)),
        .hexagon => return poly(p, &.{ .{ 64, 10 }, .{ 113, 37 }, .{ 113, 91 }, .{ 64, 118 }, .{ 15, 91 }, .{ 15, 37 } }, 6),
    }
}

fn makeSheet() rl.Texture2D {
    const w = cell * sheet_cols;
    const h = cell * sheet_rows;
    const gpa = std.heap.page_allocator;
    const pixels = gpa.alloc(u8, w * h * 4) catch return std.mem.zeroes(rl.Texture2D);

    defer gpa.free(pixels);

    for (0..h) |y| {
        for (0..w) |x| put(pixels, y * w + x, 0);
    }

    for (0..icon_count) |i| {
        const which: Icon = @fromBackingInt(@intCast(i));

        for (0..cell) |y| {
            for (0..cell) |x| {
                const d = glyph(which, .{ .x = @as(f32, @floatFromInt(x)) + 0.5, .y = @as(f32, @floatFromInt(y)) + 0.5 });
                const at = (i / sheet_cols * cell + y) * w + (i % sheet_cols) * cell + x;

                put(pixels, at, 0.5 - d);
            }
        }
    }

    return upload(pixels, w, h);
}

pub fn init() void {
    if (ready) return;

    ready = true;
    body = load(semi_data, 96, null);
    bold = load(bold_data, 128, null);
    heavy = load(display_data, 144, null);
    disc = makeCorner(false);
    hollow = makeCorner(true);
    sheet = makeSheet();
}

pub fn displayFont(px: f32) rl.Font {
    return display.get(px);
}

pub fn titleFont(px: f32) rl.Font {
    return banner.get(px);
}

pub fn dropDisplay() void {
    display.drop();
    banner.drop();
}

pub const View = struct {
    w: f32,
    h: f32,
    u: f32,
    left: f32,
    top: f32,
    right: f32,
    bottom: f32,
    mm: f32,
    touch: bool,
    unit: f32,

    pub fn tap(v: View, design: f32) f32 {
        return @round(if (v.touch) @max(design * v.u, 9.2 * v.mm) else design * v.u);
    }

    pub fn sp(v: View, design: f32) f32 {
        return @round(design / 4) * v.unit;
    }

    pub fn up(v: View, px: f32) f32 {
        return @ceil(px / v.unit - 0.01) * v.unit;
    }

    pub fn down(v: View, px: f32) f32 {
        return @floor(px / v.unit + 0.01) * v.unit;
    }

    pub fn fs(v: View, design: f32) f32 {
        const scale = if (v.touch) std.math.clamp(9.2 * v.mm / (72 * v.u), 1, 1.3) else 1;

        return @round(design * v.u * scale);
    }

    pub fn width(v: View) f32 {
        return v.right - v.left;
    }

    pub fn height(v: View) f32 {
        return v.bottom - v.top;
    }

    pub fn cramped(v: View) bool {
        return v.touch and v.height() < 100 * v.mm;
    }

    pub fn keyed(v: View) bool {
        return !v.touch or pad_live;
    }

    pub fn cx(v: View) f32 {
        return (v.left + v.right) / 2;
    }
};

var forced_mm: ?f32 = null;
var forced_mobile: ?bool = null;

fn millimetre() f32 {
    if (forced_mm == null) forced_mm = if (std.c.getenv("DF_DPI")) |t| (std.fmt.parseFloat(f32, std.mem.sliceTo(t, 0)) catch 0) / 25.4 else 0;

    return if (forced_mm.? > 0) forced_mm.? else touch.pxPerMm();
}

fn handheld() bool {
    if (assets.mobile) return true;

    if (forced_mobile == null) forced_mobile = std.c.getenv("DF_MOBILE_UI") != null;

    return forced_mobile.?;
}

pub var region: ?rl.Rectangle = null;

pub fn view() View {
    var v = screenView();

    if (region) |r| {
        v.left = r.x;
        v.top = r.y;
        v.right = r.x + r.width;
        v.bottom = r.y + r.height;
    }

    return v;
}

pub fn screenView() View {
    const w: f32 = @floatFromInt(rl.GetScreenWidth());
    const h: f32 = @floatFromInt(rl.GetScreenHeight());
    const mobile = handheld();
    const u = if (mobile) @min(h / 780, w / 1380) else @min(h / 900, w / 1440);
    const unit = @max(2, @round(4 * u));
    const margin = unit * 8;
    const safe = unit * 2;
    const in = insets;

    return .{
        .w = w,
        .h = h,
        .u = u,
        .left = @max(margin, @round(in[0]) + safe),
        .top = @max(margin, @round(in[1]) + safe),
        .right = w - @max(margin, @round(in[2]) + safe),
        .bottom = h - @max(margin, @round(in[3]) + safe),
        .mm = millimetre(),
        .touch = touch.active(),
        .unit = unit,
    };
}

pub fn sp(design: f32) f32 {
    return view().sp(design);
}

pub fn fs(design: f32) f32 {
    return view().fs(design);
}

pub fn snap(r: rl.Rectangle) rl.Rectangle {
    const x0 = @round(r.x);
    const y0 = @round(r.y);

    return .{ .x = x0, .y = y0, .width = @round(r.x + r.width) - x0, .height = @round(r.y + r.height) - y0 };
}

var insets: [4]f32 = @splat(0);
var inset_next: f64 = 0;

fn refreshInsets() void {
    if (!assets.mobile or rl.GetTime() < inset_next) return;

    inset_next = rl.GetTime() + 2;

    if (readInsets()) |in| insets = in;
}

pub fn bottomInset() f32 {
    refreshInsets();

    return insets[3];
}

pub fn safeInsets() [4]f32 {
    refreshInsets();

    return insets;
}

const Callback = ?*const anyopaque;

const Focus = *const fn (*Activity, c_int) callconv(.c) void;

const Callbacks = extern struct {
    start: Callback,
    resumed: Callback,
    save: Callback,
    pause: Callback,
    stop: Callback,
    destroy: Callback,
    focus: ?Focus,
};

var previous_focus: ?Focus = null;

pub fn keepImmersive() void {
    if (!assets.mobile) return;

    const app: *App = @ptrCast(@alignCast(GetAndroidApp() orelse return));
    const activity = app.activity orelse return;
    const callbacks = activity.callbacks orelse return;

    previous_focus = callbacks.focus;
    callbacks.focus = onFocus;
}

fn onFocus(activity: *Activity, focused: c_int) callconv(.c) void {
    if (previous_focus) |next| next(activity, focused);

    if (focused != 0) hideSystemBars(activity);
}

fn hideSystemBars(activity: *Activity) void {
    const j: Java = .{ .env = @ptrCast(@alignCast(activity.env orelse return)) };
    const window = j.object(activity.clazz orelse return, "getWindow", "()Landroid/view/Window;") orelse return;
    const decor = j.object(window, "getDecorView", "()Landroid/view/View;") orelse return;
    const found = j.method(decor, "setSystemUiVisibility", "(I)V") orelse return;
    const flags = [_]i64{0x1606};

    j.at(63, *const fn (Env, ?*anyopaque, ?*anyopaque, ?*const anyopaque) callconv(.c) void)(j.env, decor, found, &flags);

    if (j.at(228, *const fn (Env) callconv(.c) u8)(j.env) != 0) j.at(17, *const fn (Env) callconv(.c) void)(j.env);
}

const Activity = extern struct {
    callbacks: ?*Callbacks,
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

const Env = *const *const [240]?*const anyopaque;

const Java = struct {
    env: Env,

    fn at(j: Java, index: usize, comptime T: type) T {
        return @ptrCast(@alignCast(j.env.*[index].?));
    }

    fn method(j: Java, target: *anyopaque, name: [*:0]const u8, sig: [*:0]const u8) ?*anyopaque {
        const getClass = j.at(31, *const fn (Env, ?*anyopaque) callconv(.c) ?*anyopaque);
        const getMethod = j.at(33, *const fn (Env, ?*anyopaque, [*:0]const u8, [*:0]const u8) callconv(.c) ?*anyopaque);
        const found = getMethod(j.env, getClass(j.env, target), name, sig);

        if (j.at(228, *const fn (Env) callconv(.c) u8)(j.env) != 0) {
            j.at(17, *const fn (Env) callconv(.c) void)(j.env);

            return null;
        }

        return found;
    }

    fn object(j: Java, target: *anyopaque, name: [*:0]const u8, sig: [*:0]const u8) ?*anyopaque {
        const found = j.method(target, name, sig) orelse return null;

        return j.at(36, *const fn (Env, ?*anyopaque, ?*anyopaque, ?*const anyopaque) callconv(.c) ?*anyopaque)(j.env, target, found, null);
    }

    fn int(j: Java, target: *anyopaque, name: [*:0]const u8) f32 {
        const found = j.method(target, name, "()I") orelse return 0;
        const value = j.at(51, *const fn (Env, ?*anyopaque, ?*anyopaque, ?*const anyopaque) callconv(.c) i32)(j.env, target, found, null);

        return @floatFromInt(@max(0, value));
    }
};

fn readInsets() ?[4]f32 {
    const app: *App = @ptrCast(@alignCast(GetAndroidApp() orelse return null));
    const activity = app.activity orelse return null;
    const attach: *const fn (*const anyopaque, *?Env, ?*anyopaque) callconv(.c) c_int = @ptrCast(@alignCast(activity.vm.*[4].?));
    const detach: *const fn (*const anyopaque) callconv(.c) c_int = @ptrCast(@alignCast(activity.vm.*[5].?));
    var env: ?Env = null;

    if (attach(@ptrCast(activity.vm), &env, null) != 0) return null;

    defer _ = detach(@ptrCast(activity.vm));

    const j: Java = .{ .env = env orelse return null };
    const window = j.object(activity.clazz orelse return null, "getWindow", "()Landroid/view/Window;") orelse return null;
    const decor = j.object(window, "getDecorView", "()Landroid/view/View;") orelse return null;
    const all = j.object(decor, "getRootWindowInsets", "()Landroid/view/WindowInsets;") orelse return null;
    var out = [4]f32{
        j.int(all, "getSystemWindowInsetLeft"),
        j.int(all, "getSystemWindowInsetTop"),
        j.int(all, "getSystemWindowInsetRight"),
        j.int(all, "getSystemWindowInsetBottom"),
    };

    if (j.object(all, "getDisplayCutout", "()Landroid/view/DisplayCutout;")) |cut| {
        out[0] = @max(out[0], j.int(cut, "getSafeInsetLeft"));
        out[1] = @max(out[1], j.int(cut, "getSafeInsetTop"));
        out[2] = @max(out[2], j.int(cut, "getSafeInsetRight"));
        out[3] = @max(out[3], j.int(cut, "getSafeInsetBottom"));
    }

    return out;
}

pub const Pointer = struct {
    at: rl.Vector2 = .{ .x = -1, .y = -1 },
    moved: bool = false,
    pressed: bool = false,
    down: bool = false,
    released: bool = false,

    pub fn over(p: Pointer, r: rl.Rectangle) bool {
        return rl.CheckCollisionPointRec(p.at, r);
    }
};

pub var pointer: Pointer = .{};
pub var delta: f32 = 0;
var armed: u32 = 0;
pub var pad_live: bool = false;
pub var pad_id: ?c_int = null;
var pad_since: f64 = 0;
const pad_settle: f64 = 0.75;
var age: f32 = 0;
var scene: u32 = 0;

const Anim = struct {
    id: u32 = 0,
    hot: f32 = 0,
    press: f32 = 0,
};

var anims: [192]Anim = @splat(.{});
var anim_next: usize = 0;

fn anim(id: u32) *Anim {
    for (&anims) |*a| {
        if (a.id == id) return a;
    }

    const slot = &anims[anim_next];

    anim_next = (anim_next + 1) % anims.len;
    slot.* = .{ .id = id };

    return slot;
}

pub fn begin(dt: f32) void {
    const d = rl.GetMouseDelta();

    delta = @min(dt, 0.05);
    age += delta;
    pointer = .{
        .at = rl.GetMousePosition(),
        .moved = (d.x != 0 or d.y != 0) and (!assets.mobile or rl.GetTouchPointCount() > 0),
        .pressed = rl.IsMouseButtonPressed(rl.MOUSE_BUTTON_LEFT),
        .down = rl.IsMouseButtonDown(rl.MOUSE_BUTTON_LEFT),
        .released = rl.IsMouseButtonReleased(rl.MOUSE_BUTTON_LEFT),
    };

    if (!pointer.down and !pointer.released) armed = 0;

    trackDevice();

    refreshInsets();
}

pub fn syncPad() ?c_int {
    const found = pads.find();

    if ((found != null) != (pad_id != null)) {
        pad_live = found != null;
        pad_since = rl.GetTime();
    }

    pad_id = found;

    return found;
}

pub fn mouseMoved(d: rl.Vector2) bool {
    if (assets.mobile) return false;

    return d.x * d.x + d.y * d.y > 4 and rl.GetTime() - pad_since > pad_settle;
}

fn trackDevice() void {
    var i: c_int = 0;

    if (mouseMoved(rl.GetMouseDelta()) or pointer.pressed) pad_live = false;

    for ([_]c_int{ rl.KEY_UP, rl.KEY_DOWN, rl.KEY_LEFT, rl.KEY_RIGHT, rl.KEY_ENTER, rl.KEY_ESCAPE, rl.KEY_TAB, rl.KEY_SPACE }) |key| {
        if (rl.IsKeyPressed(key)) pad_live = false;
    }

    while (i < 4) : (i += 1) {
        if (!rl.IsGamepadAvailable(i) or !pads.real(pads.name(i))) continue;

        var b: c_int = 1;

        while (b < 18) : (b += 1) {
            if (rl.IsGamepadButtonPressed(i, b)) pad_live = true;
        }

        for ([_]c_int{ rl.GAMEPAD_AXIS_LEFT_X, rl.GAMEPAD_AXIS_LEFT_Y, rl.GAMEPAD_AXIS_RIGHT_X, rl.GAMEPAD_AXIS_RIGHT_Y }) |ax| {
            if (@abs(rl.GetGamepadAxisMovement(i, ax)) > 0.6) pad_live = true;
        }

        if (pads.trigger(i, rl.GAMEPAD_AXIS_LEFT_TRIGGER) > 0.6 or pads.trigger(i, rl.GAMEPAD_AXIS_RIGHT_TRIGGER) > 0.6) pad_live = true;
    }

    _ = syncPad();
}

pub fn enterScene(id: u32) void {
    if (id == scene) return;

    scene = id;
    age = 0;
    armed = 0;
    anims = @splat(.{});
    anim_next = 0;
}

pub fn settled() bool {
    return age > 0.25;
}

pub const Reveal = struct {
    a: f32 = 1,
    dy: f32 = 0,

    pub fn move(e: Reveal, r: rl.Rectangle) rl.Rectangle {
        return .{ .x = r.x, .y = r.y + e.dy, .width = r.width, .height = r.height };
    }
};

pub fn reveal(order: f32) Reveal {
    const t = std.math.clamp((age - order * 0.05) / 0.34, 0, 1);
    const k = 1 - t;
    const eased = 1 - k * k * k;

    return .{ .a = std.math.clamp(t * 1.8, 0, 1), .dy = (1 - eased) * 34 * view().u };
}

pub fn tag(comptime name: []const u8, index: usize) u32 {
    const base = comptime std.hash.Fnv1a_32.hash(name);

    return base +% @as(u32, @intCast(index)) +% 1;
}

pub fn fade(c: rl.Color, a: f32) rl.Color {
    return ui.fade(c, a);
}

pub fn mix(a: rl.Color, b: rl.Color, t: f32) rl.Color {
    const k = std.math.clamp(t, 0, 1);
    const one = struct {
        fn of(x: u8, y: u8, m: f32) u8 {
            return @intFromFloat(@as(f32, @floatFromInt(x)) + (@as(f32, @floatFromInt(y)) - @as(f32, @floatFromInt(x))) * m);
        }
    }.of;

    return .{ .r = one(a.r, b.r, k), .g = one(a.g, b.g, k), .b = one(a.b, b.b, k), .a = one(a.a, b.a, k) };
}

pub fn grow(r: rl.Rectangle, by: f32) rl.Rectangle {
    return .{ .x = r.x - by, .y = r.y - by, .width = r.width + by * 2, .height = r.height + by * 2 };
}

pub fn offset(r: rl.Rectangle, dx: f32, dy: f32) rl.Rectangle {
    return .{ .x = r.x + dx, .y = r.y + dy, .width = r.width, .height = r.height };
}

fn piece(tex: rl.Texture2D, sx: f32, sy: f32, sw: f32, sh: f32, x: f32, y: f32, w: f32, h: f32, color: rl.Color) void {
    if (w <= 0 or h <= 0) return;

    rl.DrawTexturePro(tex, .{ .x = sx, .y = sy, .width = sw, .height = sh }, .{ .x = x, .y = y, .width = w, .height = h }, .{ .x = 0, .y = 0 }, 0, color);
}

pub fn round(r: rl.Rectangle, radius: f32, color: rl.Color) void {
    if (color.a == 0) return;

    const x0 = @round(r.x);
    const y0 = @round(r.y);
    const x3 = @round(r.x + r.width);
    const y3 = @round(r.y + r.height);
    const k = @max(0, @min(@round(radius), @floor(@min(x3 - x0, y3 - y0) / 2)));
    const x1 = x0 + k;
    const x2 = x3 - k;
    const y1 = y0 + k;
    const y2 = y3 - k;

    piece(disc, 0, 0, 128, 128, x0, y0, k, k, color);
    piece(disc, 128, 0, 128, 128, x2, y0, k, k, color);
    piece(disc, 0, 128, 128, 128, x0, y2, k, k, color);
    piece(disc, 128, 128, 128, 128, x2, y2, k, k, color);
    piece(disc, 127, 127, 2, 2, x1, y0, x2 - x1, k, color);
    piece(disc, 127, 127, 2, 2, x1, y2, x2 - x1, k, color);
    piece(disc, 127, 127, 2, 2, x0, y1, x3 - x0, y2 - y1, color);
}

pub fn notch(r: rl.Rectangle, radius: f32, color: rl.Color) void {
    const k = @round(radius);
    const x0 = @round(r.x);
    const y0 = @round(r.y);
    const x2 = @round(r.x + r.width) - k;
    const y2 = @round(r.y + r.height) - k;

    piece(hollow, 0, 0, 128, 128, x0, y0, k, k, color);
    piece(hollow, 128, 0, 128, 128, x2, y0, k, k, color);
    piece(hollow, 0, 128, 128, 128, x0, y2, k, k, color);
    piece(hollow, 128, 128, 128, 128, x2, y2, k, k, color);
}

pub fn dot(x: f32, y: f32, r: f32, color: rl.Color) void {
    piece(disc, 0, 0, 256, 256, x - r, y - r, r * 2, r * 2, color);
}

pub fn panel(r: rl.Rectangle, radius: f32, face: rl.Color, a: f32) void {
    round(r, radius, fade(face, a));
}

pub fn icon(which: Icon, cx: f32, cy: f32, size: f32, color: rl.Color) void {
    const i: usize = @backingInt(which);
    const sx: f32 = @floatFromInt(i % sheet_cols * cell);
    const sy: f32 = @floatFromInt(i / sheet_cols * cell);

    piece(sheet, sx, sy, cell, cell, @round(cx - size / 2), @round(cy - size / 2), size, size, color);
}

pub fn measure(font: rl.Font, str: [:0]const u8, size: f32) f32 {
    return rl.MeasureTextEx(font, str.ptr, size, size * 0.012).x;
}

const Metrics = struct { mid: f32, cap: f32 };

fn metrics(font: rl.Font) Metrics {
    if (font.texture.id == heavy.texture.id or font.texture.id == (if (banner.font) |f| f.texture.id else 0)) return .{ .mid = 0.478, .cap = 0.581 };

    if (font.texture.id == body.texture.id or font.texture.id == bold.texture.id) return .{ .mid = 0.5417, .cap = 0.5833 };

    return .{ .mid = 0.4716, .cap = 0.518 };
}

pub fn capRatio(font: rl.Font) f32 {
    return metrics(font).cap;
}

pub fn capHeight(font: rl.Font, size: f32) f32 {
    return @round(size * metrics(font).cap);
}

pub fn write(font: rl.Font, str: [:0]const u8, x: f32, cy: f32, size: f32, color: rl.Color) void {
    rl.DrawTextEx(font, str.ptr, v2(@round(x), @round(cy - size * metrics(font).mid)), size, size * 0.012, color);
}

pub fn writeRight(font: rl.Font, str: [:0]const u8, right: f32, cy: f32, size: f32, color: rl.Color) void {
    write(font, str, right - measure(font, str, size), cy, size, color);
}

pub const Lines = struct {
    title: f32,
    sub: f32,
};

pub fn lines(cy: f32, title_size: f32, sub_size: f32, gap: f32) Lines {
    const a = capHeight(heavy, title_size);
    const b = capHeight(body, sub_size);
    const top = cy - (a + gap + b) / 2;

    return .{ .title = top + a / 2, .sub = top + a + gap + b / 2 };
}

pub fn center(font: rl.Font, str: [:0]const u8, cx: f32, cy: f32, size: f32, color: rl.Color) void {
    write(font, str, cx - measure(font, str, size) / 2, cy, size, color);
}

pub fn fit(font: rl.Font, str: [:0]const u8, size: f32, max: f32) f32 {
    const w = measure(font, str, size);

    return if (w > max) size * max / w else size;
}

pub fn shadowed(font: rl.Font, str: [:0]const u8, x: f32, cy: f32, size: f32, color: rl.Color) void {
    write(font, str, x, cy, size, color);
}

pub fn extruded(font: rl.Font, str: [:0]const u8, x: f32, cy: f32, size: f32, color: rl.Color, a: f32) void {
    write(font, str, x, cy, size, fade(color, a));
}

pub const Hit = struct {
    click: bool = false,
    hot: bool = false,
    face: rl.Rectangle,
};

pub fn disarm() void {
    armed = 0;
}

pub fn press(key: u32, r: rl.Rectangle) bool {
    const over = pointer.over(r);

    if (over and pointer.pressed and settled()) armed = key;

    if (over and pointer.released and armed == key) {
        armed = 0;

        return true;
    }

    return false;
}

pub const Feel = struct {
    click: bool,
    hot: bool,
    lit: f32,
    sunk: f32,
};

pub fn touched(key: u32, r: rl.Rectangle, focused: bool) Feel {
    const click = press(key, r);
    const over = pointer.over(r);
    const held = armed == key and over and pointer.down;
    const a = anim(key);

    a.hot += ((if (focused) @as(f32, 1) else 0) - a.hot) * @min(1, delta * 18);
    a.press += ((if (held) @as(f32, 1) else 0) - a.press) * @min(1, delta * 34);

    return .{ .click = click, .hot = over and pointer.moved, .lit = a.hot, .sunk = a.press };
}

pub fn button(key: u32, r: rl.Rectangle, radius: f32, tone: Tone, focused: bool, e: Reveal) Hit {
    const u = view().u;
    const feel = touched(key, r, focused);
    const base = snap(e.move(r));
    const shrink = @round(feel.sunk * @min(5 * u, r.height * 0.04));
    const face = grow(base, -shrink);
    const ring = view().unit;

    if (feel.lit > 0.02) round(grow(face, ring), radius + ring, fade(tone.ring, e.a * feel.lit));

    round(face, radius, fade(tone.face, e.a));

    return .{ .click = feel.click, .hot = feel.hot, .face = face };
}

pub fn iconTile(face: rl.Rectangle, radius: f32, tone: Tone, which: Icon, a: f32) rl.Rectangle {
    const v = view();
    const inset = @max(v.sp(12), @floor((face.height - v.sp(64)) / 2));
    const side = face.height - inset * 2;
    const tile: rl.Rectangle = .{ .x = face.x + inset, .y = face.y + inset, .width = side, .height = side };

    round(tile, @max(v.unit, radius - inset), fade(tone.edge, 0.55 * a));
    icon(which, tile.x + side / 2, tile.y + side / 2, @round(side * 0.62), fade(tone.ink, a));

    return tile;
}

pub fn action(key: u32, r: rl.Rectangle, tone: Tone, focused: bool, e: Reveal, which: ?Icon, title: [:0]const u8, sub: [:0]const u8, title_size: f32) Hit {
    const v = view();
    const radius = v.sp(16);
    const b = button(key, r, radius, tone, focused, e);
    const f = b.face;
    const mid = f.y + f.height / 2;
    var tx = f.x + v.sp(24);
    var pad = v.sp(24);

    if (which) |w| {
        const tile = iconTile(f, radius, tone, w, e.a);

        pad = tile.x - f.x;
        tx = tile.x + tile.width + v.sp(16);
    }

    const room = f.x + f.width - pad - tx;
    const ts = fit(heavy, title, title_size, room);

    if (sub.len == 0) {
        write(heavy, title, tx, mid, ts, fade(tone.ink, e.a));
    } else {
        const ss = fit(body, sub, @max(@round(title_size * 0.42), v.fs(21)), room);
        const at = lines(mid, ts, ss, v.sp(8));

        write(heavy, title, tx, at.title, ts, fade(tone.ink, e.a));
        write(body, sub, tx, at.sub, ss, fade(tone.ink, 0.86 * e.a));
    }

    return b;
}

pub fn iconButton(key: u32, r: rl.Rectangle, tone: Tone, focused: bool, e: Reveal, which: Icon) Hit {
    const b = button(key, r, view().sp(16), tone, focused, e);

    icon(which, b.face.x + b.face.width / 2, b.face.y + b.face.height / 2, @round(b.face.height * 0.5), fade(tone.ink, e.a));

    return b;
}

pub fn scrim(a: f32) void {
    const v = view();

    rl.DrawRectangle(0, 0, @intFromFloat(v.w), @intFromFloat(v.h), fade(abyss, a));
}

var dimmed: f32 = 0;

pub fn dim(target: f32) void {
    dimmed += (target - dimmed) * @min(1, delta * 11);

    if (dimmed > 0.004) scrim(dimmed);
}

pub const Hint = struct {
    key: [:0]const u8,
    label: [:0]const u8,
};

fn keyWidth(key: []const u8, size: f32) f32 {
    const v = view();
    var buf: [16:0]u8 = @splat(0);
    const n = @min(key.len, 15);

    @memcpy(buf[0..n], key[0..n]);

    return @max(hintHeight(v), @round(measure(heavy, buf[0..n :0], size)) + v.sp(16));
}

pub fn hintHeight(v: View) f32 {
    return v.sp(28);
}

fn hintSize(v: View) f32 {
    return v.fs(16);
}

pub fn hintsWidth(items: []const Hint, size_in: f32) f32 {
    const v = view();
    const size = hintSize(v);
    var total: f32 = 0;

    _ = size_in;

    for (items, 0..) |h, i| {
        total += keyWidth(h.key, size) + v.sp(8) + @round(measure(body, h.label, size * 1.25));

        if (i + 1 < items.len) total += v.sp(24);
    }

    return total;
}

pub fn hints(items: []const Hint, x: f32, cy: f32, size_in: f32, a: f32) void {
    const v = view();
    const size = hintSize(v);
    const h = hintHeight(v);
    const top = @round(cy - h / 2);
    var at = @round(x);

    _ = size_in;

    for (items) |item| {
        const kw = keyWidth(item.key, size);
        const r: rl.Rectangle = .{ .x = at, .y = top, .width = kw, .height = h };

        round(r, v.sp(8), fade(slate, a));
        center(heavy, item.key, at + kw / 2, top + h / 2, size, fade(cream, a));
        at += kw + v.sp(8);
        write(body, item.label, at, top + h / 2, size * 1.25, fade(cream, a));
        at += @round(measure(body, item.label, size * 1.25)) + v.sp(24);
    }
}

pub fn footerHeight(v: View) f32 {
    return if (v.keyed()) hintHeight(v) + v.sp(24) else 0;
}

pub fn footer(v: View, keys: []const Hint, pad: []const Hint) void {
    if (!v.keyed()) return;

    const items = if (pad_live) pad else keys;
    const size = hintSize(v);

    hints(items, @round(v.cx() - hintsWidth(items, size) / 2), v.bottom - hintHeight(v) / 2, size, reveal(4).a);
}

pub fn bodyTop(v: View) f32 {
    return v.top + headerHeight(v) + v.sp(24);
}

pub fn bodyBottom(v: View) f32 {
    return v.bottom - footerHeight(v);
}

pub fn spinner(cx: f32, cy: f32, r: f32, track: rl.Color, fill: rl.Color) void {
    const t: f32 = @floatCast(rl.GetTime());
    const head = @mod(t * 300, 360);
    const span = 100 + 50 * @sin(t * 3);

    rl.DrawRing(v2(cx, cy), r * 0.74, r, 0, 360, 64, track);
    rl.DrawRing(v2(cx, cy), r * 0.74, r, head, head + span, 48, fill);

    for ([_]f32{ head, head + span }) |deg| {
        const a = deg * std.math.pi / 180;

        dot(cx + @cos(a) * r * 0.87, cy + @sin(a) * r * 0.87, r * 0.13, fill);
    }
}

pub fn headerHeight(v: View) f32 {
    return v.up(v.tap(64));
}

pub fn titleSize(v: View) f32 {
    return v.fs(48);
}

pub fn subSize(v: View) f32 {
    return v.fs(22);
}

pub fn backButton(v: View, e: Reveal) Hit {
    const s = headerHeight(v);
    const r: rl.Rectangle = .{ .x = v.left, .y = v.top, .width = s, .height = s };

    return iconButton(tag("back", 0), r, tones.cream_tone, pointer.over(r), e, .back);
}

pub fn headerTitle(v: View, x: f32, title: [:0]const u8, sub: [:0]const u8, e: Reveal) void {
    const mid = v.top + headerHeight(v) / 2 + e.dy;

    if (sub.len == 0) {
        write(heavy, title, x, mid, titleSize(v), fade(cream, e.a));
    } else {
        const at = lines(mid, titleSize(v), subSize(v), v.sp(12));

        write(heavy, title, x, at.title, titleSize(v), fade(cream, e.a));
        write(body, sub, x, at.sub, subSize(v), fade(cream, 0.72 * e.a));
    }
}

pub fn header(title: [:0]const u8, sub: [:0]const u8) bool {
    const v = view();
    const e = reveal(0);
    const b = backButton(v, e);

    headerTitle(v, v.left + headerHeight(v) + v.sp(24), title, sub, e);

    return b.click;
}

fn lockupCaps(width: f32) [2]f32 {
    const font = displayFont(width * 0.22);
    const one = width * 100 / measure(font, "DRONEFIRE", 100);
    const two = width * 100 / measure(font, "BATTLE", 100);

    return .{ one, two };
}

fn bearing(font: rl.Font, letter: c_int, size: f32) f32 {
    const info = rl.GetGlyphInfo(font, letter);

    return @as(f32, @floatFromInt(info.offsetX)) * size / @as(f32, @floatFromInt(font.baseSize));
}

pub fn lockupHeight(width: f32) f32 {
    const s = lockupCaps(width);

    return @round(s[0] * 0.518) + @round(s[0] * 0.518 * 0.3) + @round(s[1] * 0.518);
}

pub fn lockup(x_in: f32, y: f32, width: f32, first: Reveal, second: Reveal) void {
    const s = lockupCaps(width);
    const font = displayFont(s[1]);
    const one = @round(s[0] * 0.518);
    const gap = @round(one * 0.3);
    const two = @round(s[1] * 0.518);
    const x = @round(x_in - bearing(font, 'D', s[0]));

    write(font, "DRONEFIRE", x, @round(y) + one / 2 + first.dy, s[0], fade(cream, first.a));
    write(font, "BATTLE", x, @round(y) + one + gap + two / 2 + second.dy, s[1], fade(sun, second.a));
}
