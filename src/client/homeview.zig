const std = @import("std");
const builtin = @import("builtin");
const rl = @import("raylib");
const shared = @import("shared");
const theme = @import("theme.zig");
const slant = @import("slant.zig");
const profile = @import("profile.zig");
const net = @import("net.zig");
const menustage = @import("menustage.zig");
const settings = @import("settings.zig");
const kit = @import("kit.zig");
const portrait = @import("portrait.zig");
const frame = @import("frame.zig");

const Point = slant.Point;
const Paint = slant.Paint;
const View = theme.View;

pub const Choice = enum { play, online, settings, profile, leaderboard, exit, loadout };

const android = builtin.abi.isAndroid();

const ink = kit.navy;
const cream = kit.cream;
const red = kit.red;
const ember = theme.mix(kit.red, kit.navy, 0.2);
const wine = theme.mix(kit.red, kit.navy, 0.55);
const gold = kit.yellow;
const steel = kit.faint;
const track = kit.line;
const face_top = theme.fade(kit.raised, 0.87);
const face_low = theme.fade(kit.slab, 0.9);
const edge_top = theme.fade(theme.mix(kit.cream, kit.navy, 0.16), 0.91);
const edge_low = theme.fade(theme.mix(kit.cream, kit.navy, 0.36), 0.86);

const design_w: f32 = 1534;
const design_h: f32 = 1022;
const narrowest: f32 = design_h * 4 / 3;
const shear: f32 = 0.2;
const slope: f32 = 0.26;
const broad: f32 = 1.12;
const lean_ratio: f32 = 0.45;

const icon_d: f32 = 52;

const order = [_]Choice{ .play, .online, .profile, .leaderboard, .settings, .loadout, .exit };

pub fn step(sel: usize, by: i32) usize {
    var list: [order.len]Choice = undefined;
    var n: usize = 0;
    var at: usize = 0;

    for (order) |c| {
        if (c == .exit and android) continue;

        if (@backingInt(c) == sel) at = n;

        list[n] = c;
        n += 1;
    }

    return @backingInt(list[@intCast(@mod(@as(i32, @intCast(at)) + by, @as(i32, @intCast(n))))]);
}

const Layout = struct {
    w: f32,
    h: f32,
    u: f32,
    off: f32,
    inset: [4]f32,
    touch: bool,
    finger: f32,

    fn left(l: Layout, d: f32) f32 {
        return l.inset[0] + d * l.u;
    }

    fn right(l: Layout, d: f32) f32 {
        return l.w - l.inset[2] - (design_w - d) * l.u;
    }

    fn top(l: Layout, d: f32) f32 {
        return l.inset[1] + d * l.u;
    }

    fn mid(l: Layout, d: f32) f32 {
        return l.off + d * l.u;
    }

    fn low(l: Layout, d: f32) f32 {
        return l.h - l.inset[3] - (design_h - d) * l.u;
    }
};

fn layout() Layout {
    const v = theme.screenView();
    const inset = theme.safeInsets();
    const u = @min(v.h / design_h, v.w / narrowest);

    return .{ .w = v.w, .h = v.h, .u = u, .off = @max(0, (v.h - design_h * u) / 2), .inset = inset, .touch = v.touch, .finger = if (v.touch) 9.2 * v.mm else 0 };
}

pub const Stand = struct {
    feet: Point,
    height: f32,
};

pub fn stand() Stand {
    const l = layout();
    const tall = design_h * l.u;
    const free = l.right(925) - l.inset[0];
    const x = l.inset[0] + std.math.clamp(free * 0.53, tall * 0.3, tall * 0.66);

    return .{ .feet = .{ .x = x, .y = l.mid(866) }, .height = tall * 0.755 };
}

const Picker = struct {
    sel: *usize,
    chosen: ?Choice = null,

    fn on(p: Picker, which: Choice) bool {
        return p.sel.* == @backingInt(which);
    }

    fn touch(p: *Picker, which: Choice, r: rl.Rectangle) theme.Feel {
        const feel = theme.touched(theme.tag("home", @backingInt(which)), r, p.on(which));

        if (feel.hot and theme.settled()) p.sel.* = @backingInt(which);
        if (feel.click) p.chosen = which;

        return feel;
    }
};

fn faded(c: rl.Color, a: f32) rl.Color {
    return theme.fade(c, a);
}

fn quad(a: Point, b: Point, c: Point, d: Point, paint: Paint) void {
    slant.fill(slant.Path.from(&.{ a, b, c, d }), paint);
}

fn shade(l: Layout) void {
    const far = l.h;
    const edge_a = l.right(967);
    const edge_b = edge_a - far * 0.24;
    const soft = 217 * l.u;
    const clear = faded(ink, 0);
    const thick = faded(ink, 0.66);
    const deep = faded(ink, 0.88);

    slant.soft(&.{ .{ .x = edge_a - soft, .y = 0 }, .{ .x = edge_a + soft * 0.6, .y = 0 }, .{ .x = edge_b + soft * 0.6, .y = far }, .{ .x = edge_b - soft, .y = far } }, &.{ clear, thick, thick, clear });
    slant.soft(&.{ .{ .x = edge_a + soft * 0.6, .y = 0 }, .{ .x = l.w, .y = 0 }, .{ .x = l.w, .y = far }, .{ .x = edge_b + soft * 0.6, .y = far } }, &.{ thick, deep, deep, thick });

    const sheen = faded(kit.cream, 0.04);

    slant.soft(&.{ .{ .x = edge_a - soft * 0.2, .y = 0 }, .{ .x = edge_a + soft * 0.5, .y = 0 }, .{ .x = edge_a + soft * 0.5 - far * 0.53, .y = far }, .{ .x = edge_a - soft * 0.2 - far * 0.53, .y = far } }, &.{ sheen, sheen, faded(sheen, 0), faded(sheen, 0) });

    const upper = l.left(465);
    const knee = l.top(600);
    const bend = upper - knee * 0.526;

    slant.soft(&.{ .{ .x = 0, .y = 0 }, .{ .x = upper, .y = 0 }, .{ .x = bend, .y = knee }, .{ .x = 0, .y = knee } }, &.{ faded(ink, 0.68), faded(ink, 0.52), faded(ink, 0.22), faded(ink, 0.4) });
    slant.soft(&.{ .{ .x = 0, .y = knee }, .{ .x = bend, .y = knee }, .{ .x = @max(0, upper - far * 0.526), .y = far }, .{ .x = 0, .y = far } }, &.{ faded(ink, 0.4), faded(ink, 0.22), faded(ink, 0.08), faded(ink, 0.3) });

    const floor = l.low(790);

    slant.soft(&.{ .{ .x = 0, .y = floor }, .{ .x = l.w, .y = floor }, .{ .x = l.w, .y = l.h }, .{ .x = 0, .y = l.h } }, &.{ clear, clear, faded(ink, 0.26), faded(ink, 0.26) });
}

fn stripe(l: Layout, a: f32) void {
    const y = l.top(0);
    const near = l.left(244);
    const far = l.left(258);
    const near_end = y + near * 399.0 / 244.0;
    const far_end = y + far * 421.0 / 258.0;
    const glow_a = faded(wine, 0.1 * a);
    const glow_b = faded(wine, 0.55 * a);

    slant.soft(&.{ .{ .x = 0, .y = y }, .{ .x = near, .y = y }, .{ .x = 0, .y = near_end } }, &.{ glow_a, glow_a, glow_b });
    quad(.{ .x = near, .y = y }, .{ .x = far, .y = y }, .{ .x = 0, .y = far_end }, .{ .x = 0, .y = near_end }, Paint.down(y, far_end, faded(red, a), faded(ember, a)));
}

const emblem_wing = [_][2]f32{ .{ 62, 82 }, .{ 374, 82 }, .{ 412, 112 }, .{ 434, 152 }, .{ 444, 240 }, .{ 392, 206 }, .{ 346, 186 }, .{ 332, 170 }, .{ 138, 170 } };
const emblem_gem = [_][2]f32{ .{ 481, 50 }, .{ 522, 80 }, .{ 481, 160 }, .{ 441, 80 } };
const emblem_chevron = [_][2]f32{ .{ 170, 208 }, .{ 372, 208 }, .{ 481, 320 }, .{ 590, 208 }, .{ 792, 208 }, .{ 698, 310 }, .{ 622, 312 }, .{ 481, 434 }, .{ 340, 312 }, .{ 264, 310 } };

const rifle_shape = [_][2]f32{ .{ 80, 187 }, .{ 228, 185 }, .{ 240, 165 }, .{ 280, 150 }, .{ 282, 120 }, .{ 300, 112 }, .{ 306, 125 }, .{ 296, 133 }, .{ 300, 150 }, .{ 590, 147 }, .{ 600, 138 }, .{ 615, 138 }, .{ 620, 180 }, .{ 700, 182 }, .{ 702, 152 }, .{ 718, 152 }, .{ 722, 182 }, .{ 748, 183 }, .{ 748, 198 }, .{ 620, 202 }, .{ 608, 212 }, .{ 590, 216 }, .{ 470, 222 }, .{ 436, 232 }, .{ 446, 290 }, .{ 466, 362 }, .{ 410, 382 }, .{ 386, 330 }, .{ 368, 268 }, .{ 352, 262 }, .{ 318, 276 }, .{ 298, 268 }, .{ 276, 338 }, .{ 228, 320 }, .{ 252, 270 }, .{ 262, 240 }, .{ 230, 228 }, .{ 82, 308 } };

fn art(outline: []const [2]f32, from: Point, at: Point, k: f32, color: rl.Color) void {
    var path: slant.Path = .{};

    for (outline) |p| path.add(.{ .x = at.x + (p[0] - from.x) * k, .y = at.y + (p[1] - from.y) * k });

    slant.fill(path, Paint.solid(color));
}

fn emblem(at: Point, width: f32, color: rl.Color) void {
    const middle: Point = .{ .x = 481, .y = 242 };
    const k = width / 838;
    var mirrored: [emblem_wing.len][2]f32 = undefined;

    for (emblem_wing, 0..) |p, i| mirrored[i] = .{ middle.x * 2 - p[0], p[1] };

    art(&emblem_wing, middle, at, k, color);
    art(&mirrored, middle, at, k, color);
    art(&emblem_gem, middle, at, k, color);
    art(&emblem_chevron, middle, at, k, color);
}

fn centred(font: rl.Font, str: [:0]const u8, x: f32, cy: f32, size: f32, color: rl.Color) void {
    slant.italic(font, str, x - theme.measure(font, str, size) / 2, cy, size, shear, color);
}

fn sized(font: rl.Font, cap: f32) f32 {
    return cap / theme.capRatio(font);
}

fn stack(cy: f32, upper_size: f32, lower_size: f32) theme.Lines {
    const a = theme.capHeight(theme.bold, upper_size);
    const b = theme.capHeight(theme.bold, lower_size);
    const between = theme.pairGap(theme.view());
    const top = @round(cy - (a + between + b) / 2);

    return .{ .title = top + a / 2, .sub = top + a + between + b / 2 };
}

var name_buf: [40]u8 = undefined;

const Who = struct {
    name: [:0]const u8,
    frac: ?f32 = null,
    rank: u32 = 0,
    note: [:0]const u8 = "",
};

fn who() Who {
    const c = &profile.card;
    const name = std.fmt.bufPrintSentinel(&name_buf, "{s}", .{net.nameText()}, 0) catch "";
    const known = (profile.state == .ready or c.totals.joined != 0) and std.ascii.eqlIgnoreCase(shared.net.nameSlice(&c.name), net.nameText());

    if (profile.signedIn() and known) {
        const prog = shared.profile.progress(c.totals.xp());

        return .{ .name = name, .frac = prog.fraction(), .rank = c.rank };
    }

    const note: [:0]const u8 = if (!profile.signedIn()) "Log in for stats" else if (profile.state == .failed) "Open profile for stats" else "Loading stats";

    return .{ .name = name, .note = note };
}

fn iconSlot(l: Layout, p: *Picker, which: Choice, glyph: theme.Icon, x: f32, a: f32) void {
    const side = if (android) @max(92 * l.u, l.finger) else 84 * l.u;
    const r: rl.Rectangle = .{ .x = x - side / 2, .y = 0, .width = side, .height = @max(l.top(109), l.finger) };
    const focusable = which == .exit;
    const feel = theme.touched(theme.tag("homeicon", @backingInt(which)), r, focusable and p.on(which));
    const over = theme.pointer.over(r) and !l.touch;

    if (feel.hot and focusable and theme.settled()) p.sel.* = @backingInt(which);
    if (feel.click) p.chosen = which;

    const lit = @max(feel.lit, if (over) @as(f32, 1) else 0);

    if (lit > 0.01) slant.fill(slant.slab(.{ .x = x - 36 * l.u, .y = l.top(26), .width = 72 * l.u, .height = 70 * l.u }, 17 * l.u, 8 * l.u), Paint.down(l.top(26), l.top(96), faded(red, a * lit), faded(ember, a * lit)));

    theme.icon(glyph, x, l.top(61), @round(icon_d * l.u * (1 - 0.08 * feel.sunk)), faded(cream, a));
}

fn picture(l: Layout, r: rl.Rectangle, a: f32) void {
    rl.DrawRectangleRec(r, faded(kit.slab, a));
    portrait.draw(settings.portrait, r, a);
    rl.DrawRectangleLinesEx(theme.grow(r, @max(1, @round(2 * l.u))), @max(1, @round(2 * l.u)), faded(kit.line, a));
}

fn account(l: Layout, p: *Picker, a: f32) void {
    const hit: rl.Rectangle = .{ .x = l.left(262), .y = 0, .width = l.left(692) - l.left(262), .height = @max(l.top(109), l.finger) };
    const feel = theme.touched(theme.tag("homechip", 0), hit, false);
    const over = theme.pointer.over(hit) and !l.touch;

    if (feel.click) p.chosen = .profile;

    const lit = @max(feel.sunk, if (over) @as(f32, 1) else 0);

    if (lit > 0.01 and profile.signedIn()) slant.fill(slant.slab(.{ .x = l.left(262), .y = l.top(6), .width = 428 * l.u, .height = 97 * l.u }, 22 * l.u, 8 * l.u), Paint.solid(faded(cream, 0.07 * a * lit)));

    const side = @round(95 * l.u);
    const spot: rl.Rectangle = .{ .x = @round(l.left(270)), .y = @round(l.top(7)), .width = side, .height = side };

    picture(l, theme.grow(spot, -@round(feel.sunk * 3 * l.u)), a);

    const x = l.left(390);
    const end = l.left(678);

    if (!profile.signedIn()) {
        const tall = 66 * l.u;
        const pad = (side - tall) / 2;
        const slot: rl.Rectangle = .{ .x = x - 8 * l.u, .y = spot.y + pad, .width = end - x + 8 * l.u, .height = tall };

        frame.slim(slot, l.u * 1.2, "Log in", .{ .hover = over or feel.sunk > 0 }, a);

        return;
    }

    const w = who();
    const size = theme.fit(theme.bold, w.name, sized(theme.bold, 27 * l.u), end - x);

    slant.italic(theme.bold, w.name, x, l.top(33), size, shear, faded(cream, a));

    const cy = l.top(74);
    const from = x - 4 * l.u;

    if (w.frac) |frac| {
        const slot: rl.Rectangle = .{ .x = from, .y = cy - 7 * l.u, .width = end - from, .height = 14 * l.u };
        const lean = slot.height * shear * 2;

        slant.fill(slant.slab(slot, lean, 3 * l.u), Paint.solid(faded(track, a)));

        if (frac > 0) slant.fill(slant.slab(.{ .x = slot.x, .y = slot.y, .width = @max(lean * 2, slot.width * frac), .height = slot.height }, lean, 3 * l.u), Paint.solid(faded(gold, a)));
    } else {
        slant.italic(theme.bold, w.note, from, cy, theme.fit(theme.bold, w.note, sized(theme.bold, 17 * l.u), end - from), shear, faded(kit.muted, a));
    }
}

fn rankMark(l: Layout, p: *Picker) void {
    const e = theme.reveal(1);
    const hit: rl.Rectangle = .{ .x = l.left(60), .y = l.top(300), .width = 190 * l.u, .height = @max(200 * l.u, l.finger) };
    const feel = theme.touched(theme.tag("homerank", 0), hit, false);
    const over = theme.pointer.over(hit) and !l.touch;

    if (feel.click) p.chosen = .leaderboard;

    const w = who();
    var buf: [16]u8 = undefined;
    const rank: [:0]const u8 = if (w.rank == 0) "--" else std.fmt.bufPrintSentinel(&buf, "#{d}", .{w.rank}, 0) catch "--";
    const x = l.left(77) - e.dy;
    const label = sized(theme.body, 25 * l.u);
    const big = theme.fit(theme.bold, rank, sized(theme.bold, 88 * l.u), 150 * l.u);

    slant.italic(theme.body, "RANK", x, l.top(320), label, 0, faded(kit.muted, e.a));
    slant.italic(theme.bold, rank, x, l.top(400), big, 0, faded(if (over or feel.sunk > 0) gold else cream, e.a));
    quad(.{ .x = x, .y = l.top(466) }, .{ .x = x + 60 * l.u, .y = l.top(466) }, .{ .x = x + 60 * l.u, .y = l.top(474) }, .{ .x = x, .y = l.top(474) }, Paint.solid(faded(kit.red, e.a)));
}

fn topBar(l: Layout, p: *Picker) void {
    const e = theme.reveal(0);
    const a = e.a;
    const bar = faded(kit.navy, 0.93 * a);
    const drop = l.top(109);
    const hair = @max(1, 2 * l.u);

    slant.fill(slant.rounded(&.{ .{ .x = -12 * l.u, .y = -12 * l.u }, .{ .x = l.left(764), .y = -12 * l.u }, .{ .x = l.left(693), .y = drop }, .{ .x = -12 * l.u, .y = drop } }, 8 * l.u), Paint.solid(bar));
    quad(.{ .x = l.left(214), .y = drop - hair }, .{ .x = l.left(690), .y = drop - hair }, .{ .x = l.left(690), .y = drop }, .{ .x = l.left(214), .y = drop }, Paint.across(l.left(214), l.left(690), faded(steel, 0.5 * a), faded(steel, 0.16 * a)));
    stripe(l, a);
    emblem(.{ .x = l.left(107), .y = l.top(61) }, 122 * l.u, faded(cream, a));
    account(l, p, a);

    const gear: f32 = if (android) 1439 else 1347;

    slant.fill(slant.rounded(&.{ .{ .x = l.right(gear - 15), .y = -12 * l.u }, .{ .x = l.right(1504), .y = -12 * l.u }, .{ .x = l.right(1470), .y = drop }, .{ .x = l.right(gear - 77), .y = drop } }, 8 * l.u), Paint.solid(bar));
    iconSlot(l, p, .settings, .gear, l.right(gear), a);

    if (!android) iconSlot(l, p, .exit, .exit, l.right(1434), a);
}

fn lockup(l: Layout) void {
    const first = theme.reveal(0.5);
    const second = theme.reveal(1);
    const k: f32 = if (l.touch) 0.92 else 1;
    const head: f32 = if (l.touch) 160 else 170;
    const at = struct {
        fn x(lay: Layout, scale: f32, d: f32) f32 {
            return lay.right(1450) - (1450 - d) * scale * lay.u;
        }

        fn y(lay: Layout, scale: f32, from: f32, d: f32) f32 {
            return lay.mid(from + (d - 170) * scale);
        }
    };
    const cap = 71 * k * l.u;
    const heavy = theme.titleFont(sized(theme.heavy, cap));
    const shift = first.dy;

    slant.stretched(heavy, "DRONEFIRE", at.x(l, k, 847) + shift, at.y(l, k, head, 206), 566 * k * l.u, cap, 0.4, faded(cream, first.a));

    const move = second.dy;
    const top = at.y(l, k, head, 258);
    const base = at.y(l, k, head, 335);
    const banner = slant.rounded(&.{ .{ .x = at.x(l, k, 874) + move, .y = top }, .{ .x = at.x(l, k, 1311) + move, .y = top }, .{ .x = at.x(l, k, 1278) + move, .y = base }, .{ .x = at.x(l, k, 841) + move, .y = base } }, 3 * l.u);
    const paint = Paint.down(top, base, faded(red, second.a), faded(kit.red, second.a));

    slant.fill(banner, paint);

    for ([_]f32{ 1321, 1345.5, 1370 }) |x| {
        quad(.{ .x = at.x(l, k, x) + move, .y = top }, .{ .x = at.x(l, k, x + 13.5) + move, .y = top }, .{ .x = at.x(l, k, x - 19.5) + move, .y = base }, .{ .x = at.x(l, k, x - 33) + move, .y = base }, paint);
    }

    const small = 50 * k * l.u;

    slant.spaced(theme.titleFont(sized(theme.heavy, small)), "BATTLE", at.x(l, k, 894) + move, at.y(l, k, head, 297), 355 * k * l.u, small, 0.34, faded(cream, second.a));
}

const Slab = struct {
    r: rl.Rectangle,
    lean: f32,

    fn edge(s: Slab, y: f32) f32 {
        return s.r.x + s.r.width - s.lean * (y - s.r.y) / s.r.height;
    }
};

fn shape(r: rl.Rectangle, feel: theme.Feel, l: Layout, e: theme.Reveal) Slab {
    const sink = feel.sunk * 4 * l.u;
    const slid = rl.Rectangle{ .x = r.x + e.dy - feel.lit * 16 * l.u + sink, .y = r.y + sink / 2, .width = r.width - sink * 2, .height = r.height - sink };

    return .{ .r = slid, .lean = slid.height * lean_ratio };
}

fn endCap(s: Slab, width: f32, paint: Paint) void {
    const y0 = s.r.y;
    const y1 = s.r.y + s.r.height;
    const round = @min(width * 0.5, s.r.height * 0.1);

    slant.fill(slant.rounded(&.{ .{ .x = s.edge(y0) - width, .y = y0 }, .{ .x = s.edge(y0), .y = y0 }, .{ .x = s.edge(y1), .y = y1 }, .{ .x = s.edge(y1) - width, .y = y1 } }, round), paint);
}

fn darkFace(l: Layout, s: Slab, lit: f32, a: f32) void {
    const path = slant.slab(s.r, s.lean, 20 * l.u);
    const y0 = s.r.y;
    const y1 = y0 + s.r.height;
    const top = theme.mix(face_top, theme.fade(theme.mix(kit.red, kit.navy, 0.36), 0.91), lit);
    const low = theme.mix(face_low, theme.fade(theme.mix(kit.red, kit.navy, 0.62), 0.93), lit);

    slant.fill(path, Paint.down(y0, y1, faded(top, a), faded(low, a)));

    const from = y0 + s.r.height * 0.42;
    const to = y1 - 7 * l.u;

    quad(.{ .x = s.edge(from) - 13 * l.u, .y = from }, .{ .x = s.edge(from) - 10 * l.u, .y = from }, .{ .x = s.edge(to) - 10 * l.u, .y = to }, .{ .x = s.edge(to) - 24 * l.u, .y = to }, Paint.down(from, to, faded(red, 0), faded(red, 0.8 * a * (1 - lit))));
    slant.stroke(path, (2.6 + 0.8 * lit) * l.u, Paint.down(y0, y1, faded(theme.mix(edge_top, kit.cream, lit), a), faded(theme.mix(edge_low, cream, lit), a)));
}

fn playButton(l: Layout, p: *Picker, r: rl.Rectangle, e: theme.Reveal) void {
    const feel = p.touch(.play, r);
    const sink = feel.sunk * 4 * l.u;
    const slid: rl.Rectangle = .{ .x = r.x + e.dy + sink, .y = r.y + sink / 2, .width = r.width - sink * 2, .height = r.height - sink };
    const path = slant.slab(slid, slid.height * lean_ratio, 22 * l.u);
    const y0 = slid.y;
    const h = slid.height;
    const mid = y0 + h / 2;
    const x = slid.x;
    const k = h / 98;
    const top = theme.mix(theme.mix(kit.red, kit.navy, 0.08), red, feel.lit);
    const low = theme.mix(theme.mix(kit.red, kit.navy, 0.27), ember, feel.lit);

    slant.fill(path, Paint.down(y0, y0 + h, faded(top, e.a), faded(low, e.a)));

    const end = slid.x + slid.width;

    for (0..3) |i| {
        const sx = end - (94 - 25 * @as(f32, @floatFromInt(i))) * l.u;
        const half = 27 * k * l.u;
        const run = 30 * k * l.u;

        quad(.{ .x = sx, .y = mid - half }, .{ .x = sx + 13 * l.u, .y = mid - half }, .{ .x = sx + 13 * l.u - run, .y = mid + half }, .{ .x = sx - run, .y = mid + half }, Paint.solid(faded(wine, 0.46 * e.a)));
    }

    const shine: Paint = .{ .from = faded(theme.mix(kit.red, kit.cream, 0.4), (0.5 + 0.5 * feel.lit) * e.a), .to = faded(ember, e.a), .a = .{ .x = x, .y = y0 }, .b = .{ .x = x + slid.width * 0.42, .y = y0 + h } };

    slant.stroke(path, 2.4 * l.u, shine);

    const from = x + slid.width * 0.34;
    const to = x + slid.width * 0.9;

    quad(.{ .x = from, .y = y0 - l.u }, .{ .x = to, .y = y0 - l.u }, .{ .x = to, .y = y0 + 2.5 * l.u }, .{ .x = from, .y = y0 + 2.5 * l.u }, Paint.across(from, to, faded(cream, 0.2 * e.a), faded(cream, 0.85 * e.a)));
    slant.fill(slant.rounded(&.{ .{ .x = x + 89 * l.u, .y = mid - 27 * l.u }, .{ .x = x + 133 * l.u, .y = mid }, .{ .x = x + 89 * l.u, .y = mid + 27 * l.u } }, 6 * l.u), Paint.solid(faded(cream, e.a)));

    const tx = x + 166 * l.u;

    const title_size = sized(theme.bold, 42 * l.u);

    slant.wide(theme.bold, "PLAY", tx, mid, title_size, broad, slope, faded(cream, e.a));
}

fn rowButton(l: Layout, p: *Picker, which: Choice, glyph: theme.Icon, label: [:0]const u8, r: rl.Rectangle, reach: f32, e: theme.Reveal) void {
    const feel = p.touch(which, .{ .x = r.x, .y = r.y - reach, .width = r.width, .height = r.height + reach * 2 });
    const s = shape(r, feel, l, e);
    const mid = s.r.y + s.r.height / 2;

    darkFace(l, s, feel.lit, e.a);
    theme.icon(glyph, s.r.x + 113 * l.u, mid, @round(icon_d * l.u), faded(cream, e.a));
    slant.wide(theme.bold, label, s.r.x + 192 * l.u, mid, sized(theme.bold, 31 * l.u), broad, slope, faded(cream, e.a));
}

fn column(l: Layout, p: *Picker) void {
    const x = l.right(925);
    const width = l.right(1464) - x;
    const play_y: f32 = if (l.touch) 372 else 382;
    const play_h: f32 = if (l.touch) 108 else 98;
    const row_h: f32 = if (l.touch) 96 else 86;
    const pitch: f32 = if (l.touch) 108 else 101;
    const row_y = play_y + play_h + pitch - row_h;

    playButton(l, p, .{ .x = x, .y = l.mid(play_y), .width = width, .height = play_h * l.u }, theme.reveal(1.5));

    for ([_]Choice{ .online, .profile, .leaderboard, .settings }, [_]theme.Icon{ .signal, .person, .bars, .gear }, [_][:0]const u8{ "ONLINE", "PROFILE", "LEADERBOARD", "SETTINGS" }, 0..) |which, glyph, label, i| {
        const fi: f32 = @floatFromInt(i);

        rowButton(l, p, which, glyph, label, .{ .x = x, .y = l.mid(row_y + pitch * fi), .width = width, .height = row_h * l.u }, (pitch - row_h) / 2 * l.u, theme.reveal(2 + fi * 0.5));
    }
}

fn tagRect(l: Layout) rl.Rectangle {
    const h: f32 = if (l.touch) 98 else 68;

    return .{ .x = l.left(48), .y = l.low(980 - h), .width = 336 * l.u, .height = h * l.u };
}

fn weaponTag(l: Layout, p: *Picker) void {
    const e = theme.reveal(3);
    const r = tagRect(l);
    const feel = p.touch(.loadout, r);
    const slid: rl.Rectangle = .{ .x = r.x - e.dy + feel.lit * 14 * l.u, .y = r.y + feel.sunk * 2 * l.u, .width = r.width, .height = r.height };
    const s: Slab = .{ .r = slid, .lean = slid.height * lean_ratio };
    const y1 = slid.y + slid.height;
    const mid = slid.y + slid.height / 2;

    darkFace(l, s, feel.lit, e.a);
    endCap(s, 20 * l.u, Paint.down(slid.y, y1, faded(red, e.a), faded(ember, e.a)));
    art(&rifle_shape, .{ .x = 414, .y = 247 }, .{ .x = slid.x + 78 * l.u, .y = mid }, 84.0 / 668.0 * l.u, faded(cream, e.a));

    const tx = slid.x + 142 * l.u;
    const chevron = s.edge(mid) - 46 * l.u;
    const name = menustage.weaponName();
    const size = theme.fit(theme.bold, name, sized(theme.bold, 25 * l.u), chevron - tx - 20 * l.u);
    const note_size = sized(theme.bold, 14 * l.u);
    const at = stack(mid, size, note_size);

    slant.italic(theme.bold, name, tx, at.title, size, slope, faded(cream, e.a));
    slant.italic(theme.bold, "PRIMARY", tx - 4 * l.u, at.sub, note_size, slope, faded(cream, 0.66 * e.a));
    theme.icon(.chevron, chevron, mid, @round(30 * l.u), faded(cream, 0.8 * e.a));
}

fn corner(l: Layout) void {
    const a = theme.reveal(2).a;
    const rise = l.h - 290 * l.u;

    slant.fill(slant.Path.from(&.{ .{ .x = l.w, .y = rise }, .{ .x = l.w, .y = l.h }, .{ .x = l.w - 148 * l.u, .y = l.h } }), Paint.down(rise, l.h, faded(red, a), faded(wine, a)));

    for ([_]f32{ 1318, 1346, 1374 }) |x| {
        quad(.{ .x = l.right(x), .y = l.low(941) }, .{ .x = l.right(x + 16), .y = l.low(941) }, .{ .x = l.right(x - 3), .y = l.low(970) }, .{ .x = l.right(x - 19), .y = l.low(970) }, Paint.solid(faded(cream, a)));
    }

    for ([_]f32{ 1425, 1448 }) |x| {
        quad(.{ .x = l.right(x), .y = l.low(941) }, .{ .x = l.right(x + 11), .y = l.low(941) }, .{ .x = l.right(x - 8), .y = l.low(970) }, .{ .x = l.right(x - 19), .y = l.low(970) }, Paint.solid(faded(wine, 0.55 * a)));
    }
}

const key_hints = [_]theme.Hint{ .{ .key = "Arrows", .label = "Choose" }, .{ .key = "Enter", .label = "Select" }, .{ .key = "L", .label = "Loadout" }, .{ .key = "Tab", .label = "Settings" } };
const pad_hints = [_]theme.Hint{ .{ .key = "D-pad", .label = "Choose" }, .{ .key = "A", .label = "Select" }, .{ .key = "Y", .label = "Settings" } };

fn hints(l: Layout) void {
    const v = theme.view();
    const a = theme.reveal(6).a;
    const items: []const theme.Hint = if (theme.pad_live) &pad_hints else &key_hints;
    const from = l.left(430);
    const room = l.right(1270) - from;
    const key_px = kit.size(v, .caption);
    const label_px = kit.size(v, .body);
    const key_h = kit.keycapHeight(v);
    const lean = @round(key_h * 0.25);
    var total: f32 = 0;

    for (items, 0..) |h, i| {
        total += kit.keycapWidth(v, h.key) + lean + kit.tight(v) + theme.inkWidth(theme.body, h.label, label_px);

        if (i + 1 < items.len) total += kit.pad(v);
    }

    const scale = @min(1, room / @max(1, total));
    var x = @round(from + (room - total * scale) / 2);
    const cy = l.low(955);

    for (items) |h| {
        const w = @round((kit.keycapWidth(v, h.key) + lean) * scale);
        const cap = slant.slab(.{ .x = x, .y = @round(cy - key_h * scale / 2), .width = w, .height = key_h * scale }, lean * scale, kit.hair(v));

        slant.fill(cap, Paint.solid(faded(ink, 0.88 * a)));
        slant.stroke(cap, kit.border(v), Paint.solid(faded(cream, 0.55 * a)));
        centred(theme.bold, h.key, x + w / 2, cy, key_px * scale, faded(cream, a));
        x += w + @round(kit.tight(v) * scale);
        theme.writeInk(theme.body, h.label, x, cy, label_px * scale, faded(cream, 0.86 * a));
        x += @round((theme.inkWidth(theme.body, h.label, label_px) + kit.pad(v)) * scale);
    }
}

pub fn draw(v: View, sel: *usize) ?Choice {
    var p: Picker = .{ .sel = sel };
    const l = layout();

    shade(l);
    corner(l);
    topBar(l, &p);
    rankMark(l, &p);
    lockup(l);
    column(l, &p);
    weaponTag(l, &p);

    if (v.keyed()) hints(l);

    const bar = l.top(109);

    menustage.area = .{ .x = 0, .y = bar, .width = l.right(900), .height = tagRect(l).y - bar };

    return p.chosen;
}
