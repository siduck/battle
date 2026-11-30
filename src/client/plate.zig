const rl = @import("raylib");
const assets = @import("assets.zig");
const etc = @import("etc.zig");
const mips = @import("mips.zig");
const theme = @import("theme.zig");

const anchor: rl.Vector2 = .{ .x = 0.301, .y = 0.847 };
pub const focal: f32 = 1.7437;
pub const pitch: f32 = -0.063;

var texture: ?rl.Texture2D = null;
var tried = false;

fn open() ?rl.Texture2D {
    var buf: [512]u8 = undefined;

    if (assets.mobile) {
        const path = assets.file(&buf, "ui/menu/background.etc");

        if (assets.exists(path)) if (etc.load(path)) |t| return t;
    }

    const t = mips.load(assets.file(&buf, "ui/menu/background.jpg").ptr);

    if (t.id == 0) return null;

    rl.SetTextureFilter(t, rl.TEXTURE_FILTER_TRILINEAR);

    return t;
}

fn image() ?rl.Texture2D {
    if (!tried) {
        tried = true;
        texture = open();

        if (texture) |t| rl.SetTextureWrap(t, rl.TEXTURE_WRAP_CLAMP);
    }

    return texture;
}

pub fn unload() void {
    if (texture) |t| rl.UnloadTexture(t);

    texture = null;
    tried = false;
}

pub fn place(w: f32, h: f32, feet: rl.Vector2) rl.Rectangle {
    const aspect: f32 = if (texture) |t| @as(f32, @floatFromInt(t.width)) / @as(f32, @floatFromInt(t.height)) else 2.4;
    var tall = @max(h, feet.x / (anchor.x * aspect));

    tall = @max(tall, (w - feet.x) / ((1 - anchor.x) * aspect));
    tall = @max(tall, @max(feet.y / anchor.y, (h - feet.y) / (1 - anchor.y)));

    return .{ .x = feet.x - anchor.x * aspect * tall, .y = feet.y - anchor.y * tall, .width = aspect * tall, .height = tall };
}

pub fn around(w: f32, h: f32, feet: rl.Vector2, least: f32) rl.Rectangle {
    const aspect: f32 = if (texture) |t| @as(f32, @floatFromInt(t.width)) / @as(f32, @floatFromInt(t.height)) else 2.4;
    const sides = @max(feet.x / (anchor.x * aspect), (w - feet.x) / ((1 - anchor.x) * aspect));
    const tall = @max(least, @max(sides, @min(h, feet.y) / anchor.y));

    return .{ .x = feet.x - anchor.x * aspect * tall, .y = feet.y - anchor.y * tall, .width = aspect * tall, .height = tall };
}

pub fn draw(dst: rl.Rectangle, a: f32) void {
    const t = image() orelse return;
    const src: rl.Rectangle = .{ .x = 0, .y = 0, .width = @floatFromInt(t.width), .height = @floatFromInt(t.height) };

    rl.DrawTexturePro(t, src, dst, .{ .x = 0, .y = 0 }, 0, theme.fade(rl.WHITE, a));
}
