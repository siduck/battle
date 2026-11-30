const std = @import("std");
const rl = @import("raylib");
const shared = @import("shared");
const theme = @import("theme.zig");
const ui = @import("ui.zig");
const net = @import("net.zig");
const touch = @import("touch.zig");
const driving = @import("driving.zig");
const air = @import("air.zig");
const game_mod = @import("game.zig");

const geom = shared.geom;
const movement = shared.movement;
const Vec3 = shared.math.Vec3;
const Game = game_mod.Game;

const slots = shared.net.max_slots;
const fade_from: f32 = 40;
const fade_to: f32 = 60;
const focus_range: f32 = 160;
const checks_per_frame = 2;
const none = std.math.maxInt(usize);

const Spot = struct {
    anchor: Vec3,
    head: Vec3,
    body: Vec3,
    car: usize = none,
    craft: usize = none,
};

const Mark = struct {
    spot: Spot,
    screen: rl.Vector2,
    dist: f32,
    aimed: bool,
    slot: usize,
};

const Tag = struct {
    seen: bool = false,
    alpha: f32 = 0,
    focus: f32 = 0,
};

var tags: [slots]Tag = @splat(.{});
var cursor: usize = 0;

fn spotOf(g: *const Game, b: game_mod.Bot) Spot {
    const pos = b.body.pos;

    if (b.riding) {
        if (b.seat) |k| {
            if (k < g.vehicles.len) {
                const car = g.vehicles[k];
                const seat = driving.riderPoint(car, 1, b.place);
                const rise: f32 = if (car.twoWheeled()) 1.75 else 0.8;
                const top = @max(car.pos.y + car.spec().height, seat.y + rise);

                return .{
                    .anchor = .{ .x = seat.x, .y = top + 0.35, .z = seat.z },
                    .head = .{ .x = seat.x, .y = top - 0.15, .z = seat.z },
                    .body = car.center(),
                    .car = k,
                };
            }
        }

        const mid = pos.add(.{ .y = 0.9 });

        for (air.crafts, 0..) |a, i| {
            if (!a.alive() or a.center().distance(mid) > 5) continue;

            const roof = a.center().add(.{ .y = a.spec().height * 0.55 });

            return .{ .anchor = roof.add(.{ .y = 0.6 }), .head = roof, .body = a.center(), .craft = i };
        }
    }

    return .{ .anchor = pos.add(.{ .y = 2.12 }), .head = pos.add(.{ .y = 1.68 }), .body = pos.add(.{ .y = 1.1 }) };
}

fn open(g: *const Game, eye: Vec3, at: Vec3, spot: Spot) bool {
    const to = at.sub(eye);
    const dist = to.length();

    if (dist < 0.6) return true;

    const dir = to.scale(1 / dist);
    const reach = dist - 0.35;

    if (movement.raycast(shared.world.pieces, eye, dir, reach) != null) return false;

    if (driving.hitVehicle(g, eye, dir, reach)) |h| {
        if (h.index != spot.car) return false;
    }

    if (air.hitCraft(eye, dir, reach, air.seat)) |h| {
        if (h.index != spot.craft) return false;
    }

    return true;
}

fn look(g: *const Game, eye: Vec3, m: Mark) bool {
    return open(g, eye, m.spot.head, m.spot) or open(g, eye, m.spot.body, m.spot);
}

fn underCross(g: *const Game, eye: Vec3, ahead: Vec3, spot: Spot, dist: f32) bool {
    const slack = dist * 0.006;
    const wide: f32 = if (spot.car != none or spot.craft != none) 1.2 else 0.45;
    const t = geom.raySphere(eye, ahead, focus_range, spot.head, 0.3 + slack) orelse geom.raySphere(eye, ahead, focus_range, spot.body, wide + slack) orelse return false;

    return open(g, eye, eye.add(ahead.scale(t)), spot);
}

pub fn draw(g: *const Game, cam: rl.Camera3D, dt: f32) void {
    const eye: Vec3 = .{ .x = cam.position.x, .y = cam.position.y, .z = cam.position.z };
    const target: Vec3 = .{ .x = cam.target.x, .y = cam.target.y, .z = cam.target.z };
    const ahead = target.sub(eye).normalize();
    const w: f32 = @floatFromInt(rl.GetScreenWidth());
    const h: f32 = @floatFromInt(rl.GetScreenHeight());
    var marks: [slots]Mark = undefined;
    var count: usize = 0;
    var live: [slots]bool = @splat(false);

    for (g.bots.items, 0..) |b, i| {
        if (i >= slots) break;
        if (!b.alive() or !b.remote or net.slotName(i).len == 0) continue;

        const spot = spotOf(g, b);
        const to = spot.anchor.sub(eye);
        const dist = to.length();

        if (dist > focus_range or to.dot(ahead) < 0.3) continue;

        const screen = rl.GetWorldToScreen(.{ .x = spot.anchor.x, .y = spot.anchor.y, .z = spot.anchor.z }, cam);

        if (screen.x < 0 or screen.x > w or screen.y < 0 or screen.y > h) continue;

        const aimed = underCross(g, eye, ahead, spot, dist);

        if (dist >= fade_to and !aimed) continue;

        marks[count] = .{ .spot = spot, .screen = screen, .dist = dist, .aimed = aimed, .slot = i };
        count += 1;
        live[i] = true;
    }

    for (&tags, live) |*t, on| {
        if (!on) t.* = .{};
    }

    for (marks[0..count]) |m| {
        if (m.aimed) tags[m.slot].seen = look(g, eye, m);
    }

    var checked: usize = 0;
    var step: usize = 0;
    const from = cursor;

    while (step < slots and checked < checks_per_frame) : (step += 1) {
        const slot = (from + step) % slots;

        for (marks[0..count]) |m| {
            if (m.slot != slot or m.aimed) continue;

            tags[slot].seen = look(g, eye, m);
            checked += 1;
            cursor = (slot + 1) % slots;
        }
    }

    var focus: usize = none;
    var nearest: f32 = focus_range;

    for (marks[0..count]) |m| {
        if (m.aimed and tags[m.slot].seen and m.dist < nearest) {
            nearest = m.dist;
            focus = m.slot;
        }
    }

    std.mem.sort(Mark, marks[0..count], focus, struct {
        fn under(top: usize, a: Mark, b: Mark) bool {
            if (a.slot == top) return false;
            if (b.slot == top) return true;

            return a.dist > b.dist;
        }
    }.under);

    const blocked: ?touch.Layout = if (touch.shown) touch.layout(w, h) else null;

    for (marks[0..count]) |m| {
        const t = &tags[m.slot];
        const ranged = std.math.clamp((fade_to - m.dist) / (fade_to - fade_from), 0, 1);
        const want: f32 = if (!t.seen) 0 else if (m.slot == focus) 1 else ranged * 0.92;
        const k = @min(1, dt * 14);

        t.alpha += (want - t.alpha) * k;
        t.focus += ((if (m.slot == focus) @as(f32, 1) else 0) - t.focus) * k;

        if (t.alpha < 0.02) continue;

        paint(g.bots.items[m.slot], m.slot, m.screen, t.*, blocked);
    }
}

fn touches(r: rl.Rectangle, l: touch.Layout) bool {
    for (l.buttons) |maybe| {
        const c = maybe orelse continue;

        if (rl.CheckCollisionCircleRec(.{ .x = c.x, .y = c.y }, c.r, r)) return true;
    }

    if (rl.CheckCollisionCircleRec(.{ .x = l.stick.x, .y = l.stick.y }, l.stick.r, r)) return true;

    return if (l.bar) |bar| rl.CheckCollisionRecs(bar, r) else false;
}

fn paint(b: game_mod.Bot, slot: usize, at: rl.Vector2, t: Tag, blocked: ?touch.Layout) void {
    const v = theme.screenView();
    var buf: [shared.net.name_len + 1]u8 = undefined;
    const name = std.mem.printSentinel(&buf, "{s}", .{net.slotName(slot)}, 0) catch return;
    const size = @round(std.math.lerp(v.fs(19), v.fs(23), t.focus));
    const pad_x = v.unit * 2;
    const pad_y = @round(v.unit * 1.5);
    const bar_h = @max(3, v.unit);
    const cap = theme.capHeight(theme.heavy, size);
    const width = @round(@max(theme.measure(theme.heavy, name, size) + pad_x * 2, v.sp(72)));
    const height = pad_y * 2 + cap + v.unit + bar_h;
    var r: rl.Rectangle = .{ .x = @round(at.x - width / 2), .y = @round(at.y - height), .width = width, .height = height };
    const clear = @max(28, 40 * @min(v.h / 900, v.w / 1500));
    const centre: rl.Rectangle = .{ .x = v.w / 2 - clear, .y = v.h / 2 - clear, .width = clear * 2, .height = clear * 2 };

    if (rl.CheckCollisionRecs(r, centre)) r.y = @round(centre.y - height - v.unit);

    if (blocked) |l| {
        if (touches(r, l)) return;
    }

    const a = t.alpha;
    const ring = @max(2, @round(v.unit / 2));

    if (t.focus > 0.05) theme.round(theme.grow(r, ring), v.sp(8) + ring, theme.fade(theme.sun, a * t.focus));

    theme.round(r, v.sp(8), theme.fade(theme.night, a * std.math.lerp(0.66, 0.94, t.focus)));

    const ink = if (net.slotBot(slot)) theme.mix(theme.mist, theme.cream, t.focus) else theme.cream;

    theme.center(theme.heavy, name, r.x + width / 2, r.y + pad_y + cap / 2, size, theme.fade(ink, a));

    const track: rl.Rectangle = .{ .x = r.x + pad_x, .y = r.y + pad_y + cap + v.unit, .width = width - pad_x * 2, .height = bar_h };
    const frac = std.math.clamp(b.hp / @max(1, b.max_hp), 0, 1);
    const hue = if (frac > 0.6) ui.green else if (frac > 0.3) theme.sun else theme.coral;

    rl.DrawRectangleRec(track, theme.fade(theme.lifted, a));
    rl.DrawRectangleRec(.{ .x = track.x, .y = track.y, .width = @round(track.width * frac), .height = track.height }, theme.fade(hue, a));
}
