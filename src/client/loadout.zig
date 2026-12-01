const std = @import("std");
const rl = @import("raylib");
const shared = @import("shared");
const ui = @import("ui.zig");
const theme = @import("theme.zig");
const menu = @import("menu.zig");
const audio = @import("audio.zig");
const icons_mod = @import("icons.zig");
const kit = @import("kit.zig");
const game_mod = @import("game.zig");

const weapons = shared.weapons;
const Class = weapons.Class;
const Game = game_mod.Game;
const Held = game_mod.Held;
const v2 = ui.v2;

const Group = struct {
    name: [:0]const u8,
    classes: []const Class,
};

const groups = [_]Group{
    .{ .name = "ALL", .classes = &.{ .pistol, .smg, .rifle, .dmr, .sniper, .shotgun, .lmg, .launcher, .special } },
    .{ .name = "PISTOLS", .classes = &.{.pistol} },
    .{ .name = "SMGS", .classes = &.{.smg} },
    .{ .name = "RIFLES", .classes = &.{.rifle} },
    .{ .name = "MARKSMAN", .classes = &.{.dmr} },
    .{ .name = "SNIPERS", .classes = &.{.sniper} },
    .{ .name = "SHOTGUNS", .classes = &.{.shotgun} },
    .{ .name = "MGS", .classes = &.{.lmg} },
    .{ .name = "HEAVY", .classes = &.{ .launcher, .special } },
    .{ .name = "KNIVES", .classes = &.{.melee} },
};

pub var embedded = false;

const max_cards = 64;
const slot_count = game_mod.knife_slot + 1;
const stage_face = theme.mix(kit.slab, kit.line, 0.72);
const side_face = theme.mix(kit.navy, stage_face, 0.6);

const Backing = struct {
    texture: rl.Texture2D = std.mem.zeroes(rl.Texture2D),
    width: usize = 0,
    height: usize = 0,
};

var centre_backing: Backing = .{};
var side_backing: Backing = .{};

const List = struct {
    items: [max_cards]u8 = undefined,
    len: usize = 0,
};

fn listFor(tab: usize) List {
    var out: List = .{};

    for (weapons.specs, 0..) |s, i| {
        if (out.len == max_cards) break;

        for (groups[tab].classes) |c| {
            if (s.class == c) {
                out.items[out.len] = @intCast(i);
                out.len += 1;

                break;
            }
        }
    }

    return out;
}

fn isMelee(w: u8) bool {
    return weapons.specs[w].class == .melee;
}

pub const Loadout = struct {
    open: bool = false,
    t: f32 = 0,
    tab: usize = 2,
    sel: usize = 0,
    slot: u8 = 0,
    slide: f32 = 2,
    glow: [max_cards]f32 = @splat(0),
    slot_glow: [slot_count]f32 = @splat(0),
    flash: f32 = 0,
    flash_slot: u8 = 0,
    from_game: bool = false,
    hold: f32 = 0,
    hold_x: i32 = 0,
    hold_y: i32 = 0,
    mouse_last: rl.Vector2 = .{},
    stick_ready: bool = false,
    hot_last: ?usize = null,
    spin: f32 = 0,

    pub fn show(l: *Loadout, g: *const Game, from_game: bool) void {
        l.open = true;
        l.from_game = from_game;
        l.stick_ready = false;
        l.slot = g.arsenal.active;
        l.focusHeld(g);
        audio.ui(.click);
    }

    pub fn close(l: *Loadout) void {
        l.open = false;
        audio.ui(.back);
    }

    fn focusHeld(l: *Loadout, g: *const Game) void {
        const held = heldIn(g, l.slot) orelse return;

        for (groups, 0..) |_, tab| {
            const list = listFor(tab);

            for (list.items[0..list.len], 0..) |w, i| {
                if (w != held.weapon) continue;

                l.tab = tab;
                l.sel = i;

                return;
            }
        }
    }

    pub fn wantsOpen(l: *const Loadout, paused: bool, pad: ?c_int) bool {
        _ = l;

        if (rl.IsKeyPressed(rl.KEY_L)) return true;

        if (pad) |id| {
            if (paused and rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_LEFT_TRIGGER_1)) return true;
        }

        if (paused and rl.IsMouseButtonPressed(rl.MOUSE_BUTTON_LEFT)) return rl.CheckCollisionPointRec(rl.GetMousePosition(), buttonRect());

        return false;
    }

    pub fn update(l: *Loadout, dt: f32, pad: ?c_int, g: *Game) void {
        l.t = std.math.clamp(l.t + (if (l.open) dt else -dt) * 6, 0, 1);
        l.slide += (@as(f32, @floatFromInt(l.tab)) - l.slide) * @min(1, dt * 14);
        l.flash = @max(0, l.flash - dt * 1.6);
        l.spin *= @exp(-dt * 10);

        const list = listFor(l.tab);

        l.sel = @min(l.sel, if (list.len == 0) 0 else list.len - 1);

        for (0..max_cards) |i| {
            const want: f32 = if (i < list.len and i == l.sel) 1 else 0;

            l.glow[i] += (want - l.glow[i]) * @min(1, dt * 16);
        }

        for (0..slot_count) |i| {
            const want: f32 = if (i == l.slot) 1 else 0;

            l.slot_glow[i] += (want - l.slot_glow[i]) * @min(1, dt * 16);
        }

        if (!l.open) return;

        const back = rl.IsKeyPressed(rl.KEY_ESCAPE) or rl.IsKeyPressed(rl.KEY_BACKSPACE) or rl.IsKeyPressed(rl.KEY_L) or rl.IsKeyPressed(rl.KEY_BACK) or (if (pad) |id| rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_RIGHT_FACE_RIGHT) or rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_MIDDLE_LEFT) or rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_MIDDLE_RIGHT) else false);

        if (back) {
            l.close();

            return;
        }

        var tab_dir: i32 = 0;
        var slot_dir: i32 = 0;
        var x: i32 = 0;
        var y: i32 = 0;
        var equip_now = rl.IsKeyPressed(rl.KEY_ENTER) or rl.IsKeyPressed(rl.KEY_SPACE);

        if (rl.IsKeyPressed(rl.KEY_E) or rl.IsKeyPressed(rl.KEY_PAGE_DOWN)) tab_dir = 1;
        if (rl.IsKeyPressed(rl.KEY_Q) or rl.IsKeyPressed(rl.KEY_PAGE_UP)) tab_dir = -1;
        if (rl.IsKeyDown(rl.KEY_RIGHT) or rl.IsKeyDown(rl.KEY_D)) x = 1;
        if (rl.IsKeyDown(rl.KEY_LEFT) or rl.IsKeyDown(rl.KEY_A)) x = -1;
        if (rl.IsKeyDown(rl.KEY_DOWN) or rl.IsKeyDown(rl.KEY_S)) y = 1;
        if (rl.IsKeyDown(rl.KEY_UP) or rl.IsKeyDown(rl.KEY_W)) y = -1;

        for (0..slot_count) |k| {
            if (rl.IsKeyPressed(rl.KEY_ONE + @as(c_int, @intCast(k)))) l.pickSlot(g, @intCast(k));
        }

        if (pad) |id| {
            const sx = rl.GetGamepadAxisMovement(id, rl.GAMEPAD_AXIS_LEFT_X);
            const sy = rl.GetGamepadAxisMovement(id, rl.GAMEPAD_AXIS_LEFT_Y);

            if (@abs(sx) < 0.3 and @abs(sy) < 0.3) l.stick_ready = true;

            const live = l.stick_ready;

            if (rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_RIGHT_TRIGGER_1)) tab_dir = 1;
            if (rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_LEFT_TRIGGER_1)) tab_dir = -1;
            if (rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_RIGHT_TRIGGER_2)) slot_dir = 1;
            if (rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_LEFT_TRIGGER_2)) slot_dir = -1;
            if (rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_RIGHT_FACE_DOWN)) equip_now = true;
            if (rl.IsGamepadButtonDown(id, rl.GAMEPAD_BUTTON_LEFT_FACE_RIGHT) or (live and sx > 0.55)) x = 1;
            if (rl.IsGamepadButtonDown(id, rl.GAMEPAD_BUTTON_LEFT_FACE_LEFT) or (live and sx < -0.55)) x = -1;
            if (rl.IsGamepadButtonDown(id, rl.GAMEPAD_BUTTON_LEFT_FACE_DOWN) or (live and sy > 0.55)) y = 1;
            if (rl.IsGamepadButtonDown(id, rl.GAMEPAD_BUTTON_LEFT_FACE_UP) or (live and sy < -0.55)) y = -1;
        }

        if (tab_dir != 0) l.setTab(@intCast(@mod(@as(i32, @intCast(l.tab)) + tab_dir, @as(i32, groups.len))));

        if (slot_dir != 0) l.pickSlot(g, @intCast(@mod(@as(i32, l.slot) + slot_dir, @as(i32, slot_count))));

        if (l.repeat(x, y, dt)) {
            if (y != 0) {
                l.setTab(@intCast(@mod(@as(i32, @intCast(l.tab)) + y, @as(i32, groups.len))));
            } else if (list.len > 0) {
                l.step(x, list.len);
            }
        }

        if (equip_now and list.len > 0) l.equip(g, list.items[l.sel]);

        l.mouse(g, list);
    }

    fn repeat(l: *Loadout, x: i32, y: i32, dt: f32) bool {
        if (x == 0 and y == 0) {
            l.hold_x = 0;
            l.hold_y = 0;
            l.hold = 0;

            return false;
        }

        if (x != l.hold_x or y != l.hold_y) {
            l.hold_x = x;
            l.hold_y = y;
            l.hold = 0.32;

            return true;
        }

        l.hold -= dt;

        if (l.hold > 0) return false;

        l.hold = 0.1;

        return true;
    }

    fn step(l: *Loadout, dir: i32, n: usize) void {
        const len: i32 = @intCast(n);

        l.sel = @intCast(@mod(@as(i32, @intCast(l.sel)) + dir, len));
        l.spin = @as(f32, @floatFromInt(dir));
        audio.ui(.hover);
    }

    fn setTab(l: *Loadout, tab: usize) void {
        l.tab = tab;
        l.sel = 0;
        audio.ui(.hover);
    }

    fn pickSlot(l: *Loadout, g: *const Game, slot: u8) void {
        if (slot == l.slot) return;

        l.slot = slot;
        l.focusHeld(g);
        audio.ui(.hover);
    }

    fn mouse(l: *Loadout, g: *Game, list: List) void {
        const mp = rl.GetMousePosition();
        const moved = mp.x != l.mouse_last.x or mp.y != l.mouse_last.y;
        const click = rl.IsMouseButtonPressed(rl.MOUSE_BUTTON_LEFT);
        const lay = layout();

        l.mouse_last = mp;

        const wheel = rl.GetMouseWheelMove();

        if (wheel != 0 and list.len > 0) l.step(if (wheel > 0) -1 else 1, list.len);

        var hot: ?usize = null;
        const car = carousel(lay);

        if (list.len > 0 and click) {
            if (rl.CheckCollisionPointRec(mp, car.left) or rl.CheckCollisionPointRec(mp, car.arrow_l)) {
                l.step(-1, list.len);

                return;
            }

            if (rl.CheckCollisionPointRec(mp, car.right) or rl.CheckCollisionPointRec(mp, car.arrow_r)) {
                l.step(1, list.len);

                return;
            }

            if (rl.CheckCollisionPointRec(mp, car.equip) or rl.CheckCollisionPointRec(mp, car.center)) {
                l.equip(g, list.items[l.sel]);

                return;
            }
        }

        if (rl.CheckCollisionPointRec(mp, car.equip)) hot = l.sel;

        if (hot != null and hot != l.hot_last and moved) audio.ui(.hover);

        l.hot_last = hot;

        if (!click) return;

        for (groups, 0..) |_, i| {
            if (rl.CheckCollisionPointRec(mp, tabRect(lay, i))) {
                l.setTab(i);

                return;
            }
        }

        for (0..slot_count) |i| {
            if (rl.CheckCollisionPointRec(mp, slotRect(lay, i))) {
                l.pickSlot(g, @intCast(i));

                return;
            }
        }

        if (!embedded and rl.CheckCollisionPointRec(mp, lay.back)) l.close();
    }

    fn equip(l: *Loadout, g: *Game, w: u8) void {
        const a = &g.arsenal;
        const held = Held.fresh(w, .common);
        var slot = l.slot;

        if (isMelee(w)) {
            slot = game_mod.knife_slot;
        } else if (slot == game_mod.knife_slot) {
            slot = if (a.active < game_mod.knife_slot) a.active else blk: {
                for (a.slots, 0..) |s, k| {
                    if (s == null) break :blk @intCast(k);
                }

                break :blk 0;
            };
        }

        if (slot == game_mod.knife_slot) a.blade = held else a.slots[slot] = held;

        if (a.active != slot) a.previous = a.active;

        a.active = slot;
        a.reloading = 0;
        a.cooldown = 0;
        a.swing = 0;
        a.spin = 0;
        a.burst_left = 0;
        a.switching = 0.32;
        a.shown = 2.5;
        l.slot = slot;
        l.flash = 1;
        l.flash_slot = slot;
        audio.ui(.click);
    }

    pub fn drawButton(l: *const Loadout, pad: bool, hidden: f32) void {
        if (l.t > 0.99 or hidden > 0.99) return;

        menu.pauseButton(0, buttonRect(), .blaster, "LOADOUT", if (pad) "LB" else "L", 1 - (1 - l.t) * (1 - hidden));
    }

    pub fn draw(l: *const Loadout, icons: *const icons_mod.Icons, g: *const Game, pad: bool) void {
        if (l.t <= 0.001) return;

        const v = theme.view();
        const e = ease(l.t);
        const lay = layout();
        const dy = (1 - e) * v.sp(28);
        const list = listFor(l.tab);

        if (!embedded) {
            kit.fill(.{ .x = 0, .y = 0, .width = @floatFromInt(rl.GetScreenWidth()), .height = @floatFromInt(rl.GetScreenHeight()) }, kit.navy, e);
            header(shift(lay.title, dy), e);
        }

        drawTabs(l.tab, lay, dy, e);

        l.drawCarousel(icons, lay, list, dy, e, heldIn(g, l.slot));

        l.drawSlots(icons, g, lay, dy, e);

        if (list.len > 0) drawCount(lay, l.sel, list.len, dy, e);

        if (!embedded) footer(lay, dy, e, pad);
    }

    fn drawCarousel(l: *const Loadout, icons: *const icons_mod.Icons, lay: Layout, list: List, dy: f32, e: f32, equipped: ?Held) void {
        const v = theme.view();
        const car = carouselShift(carousel(lay), dy);

        if (list.len == 0) return;

        const n = list.len;
        const wpn = list.items[l.sel];
        const s = weapons.specs[wpn];
        const col = ui.rarity[0];
        const cx = car.center.x + car.center.width / 2;
        const cy = car.left.y + car.left.height / 2;
        const iw = @min(car.center.width * 1.15, car.left.height * 2);
        const ih = iw / 2;

        backing(&centre_backing, cx, cy, car.center.width / 2 + lay.gap, @min(car.left.height / 2, car.center.width * 0.4), stage_face, e);

        if (n > 1) {
            const lw = list.items[(l.sel + n - 1) % n];
            const rw = list.items[(l.sel + 1) % n];

            neighbour(icons, car.left, lw, e);
            neighbour(icons, car.right, rw, e);
            arrow(car.arrow_l, -1, e);
            arrow(car.arrow_r, 1, e);
        }

        const t: f32 = @floatCast(rl.GetTime());
        const yaw = 0.42 + @sin(t * 0.7) * 0.32 + l.spin * 0.6;
        const rim = [3]f32{ @as(f32, @floatFromInt(col.r)) / 255, @as(f32, @floatFromInt(col.g)) / 255, @as(f32, @floatFromInt(col.b)) / 255 };

        icons.renderLive(wpn, yaw, rim);

        const tex = icons.live.texture;
        const src = rl.Rectangle{ .x = 0, .y = 0, .width = @floatFromInt(tex.width), .height = -@as(f32, @floatFromInt(tex.height)) };
        const bob = @sin(t * 1.6) * v.sp(4);
        const dst = rl.Rectangle{ .x = cx - iw / 2, .y = cy - ih / 2 + bob, .width = iw, .height = ih };

        rl.DrawTexturePro(tex, src, dst, v2(0, 0), 0, ui.fade(ui.white, e));

        var name_buf: [64:0]u8 = @splat(0);
        const name = upper(&name_buf, s.name);
        const band = nameBand(lay);
        const rule = kit.stroke(v) * 2;
        const size = theme.fit(theme.heavy, name, @round(@min(v.fs(60), band * 0.6)), car.center.width);
        const cap = theme.capHeight(theme.heavy, size);
        const top = @round(car.center.y + (band - cap - kit.gap(v) - rule) * 0.75);
        const line_w = @round(theme.measure(theme.heavy, name, size) * 0.6);

        theme.centerInk(theme.heavy, name, cx, top + cap / 2, size, theme.fade(kit.cream, e));
        kit.rounded(.{ .x = @round(cx - line_w / 2), .y = top + cap + kit.gap(v), .width = line_w, .height = rule }, rule / 2, kit.red, e);

        drawStats(lay, s, dy, e);

        const on = equipped != null and equipped.?.weapon == wpn;
        const look: kit.Button = .{ .primary = !on, .icon = if (on) .check else null, .size = @round(@min(v.fs(40), car.equip.height * 0.45)) };

        _ = kit.button(theme.tag("equip", 0), car.equip, if (on) "ACTIVE" else "EQUIP", look, e);
    }

    fn drawSlots(l: *const Loadout, icons: *const icons_mod.Icons, g: *const Game, lay: Layout, dy: f32, e: f32) void {
        const v = theme.view();
        const label_size = v.fs(20);

        theme.writeInk(theme.heavy, "SLOTS", lay.slots.x, lay.slots_label_y + dy, label_size, theme.fade(kit.muted, e));

        for (0..slot_count) |i| {
            const r = shift(slotRect(lay, i), dy);
            const gl = l.slot_glow[i];
            const held = heldIn(g, @intCast(i));
            var buf: [8]u8 = undefined;
            const key = std.fmt.bufPrintSentinel(&buf, "{d}", .{i + 1}, 0) catch "";
            const pop = if (l.flash > 0 and l.flash_slot == i) l.flash else 0;
            const box = theme.grow(r, pop * v.sp(6));
            const inset = kit.gap(v);
            const corner_size = @round(@min(v.fs(24), box.height * 0.26));
            const corner_y = box.y + inset + theme.capHeight(theme.heavy, corner_size) / 2;

            kit.row(box, .normal, e);

            if (gl > 0.01) kit.row(box, .selected, gl * e);
            if (pop > 0) kit.card(box, kit.cream, pop * 0.3 * e);

            if (v.keyed() and !theme.pad_live) theme.writeInk(theme.heavy, key, box.x + inset, corner_y, corner_size, theme.fade(kit.cream, (0.55 + gl * 0.45) * e));

            if (i == game_mod.knife_slot) {
                const mt: [:0]const u8 = "MELEE";
                const mt_size = @round(@min(v.fs(18), box.height * 0.22));

                theme.writeInkRight(theme.body, mt, box.x + box.width - inset, corner_y, mt_size, theme.fade(kit.muted, e));
            }

            const hd = held orelse {
                theme.centerInk(theme.body, "Empty", box.x + box.width / 2, box.y + box.height / 2, v.fs(24), theme.fade(kit.faint, e));

                continue;
            };
            const tex = icons.tex[hd.weapon].texture;
            const name_size = @round(@min(v.fs(22), box.height * 0.26));
            const name_y = box.y + box.height - inset - theme.capHeight(theme.body, name_size) / 2;
            const room = name_y - theme.capHeight(theme.body, name_size) / 2 - v.sp(4) - (box.y + v.sp(4));
            const iw = @min(box.width - inset * 2, room * 2.3);
            const dst = rl.Rectangle{ .x = box.x + box.width / 2 - iw / 2, .y = box.y + v.sp(4) + (room - iw / 2) / 2, .width = iw, .height = iw / 2 };
            const src = rl.Rectangle{ .x = 0, .y = 0, .width = @floatFromInt(tex.width), .height = -@as(f32, @floatFromInt(tex.height)) };

            rl.DrawTexturePro(tex, src, dst, v2(0, 0), 0, ui.fade(ui.white, (0.7 + gl * 0.3) * e));

            var name_z: [48]u8 = undefined;
            const text = std.fmt.bufPrintSentinel(&name_z, "{s}", .{weapons.specs[hd.weapon].name}, 0) catch "";

            theme.centerInk(theme.body, text, box.x + box.width / 2, name_y, theme.fitInk(theme.body, text, name_size, box.width - inset * 2), theme.fade(theme.mix(kit.muted, kit.cream, gl), e));
        }
    }
};

fn heldIn(g: *const Game, slot: u8) ?Held {
    if (slot == game_mod.knife_slot) return g.arsenal.blade;

    return g.arsenal.slots[slot];
}

const Stat = struct {
    label: [:0]const u8,
    value: f32,
};

const Stats = struct {
    items: [4]Stat = undefined,
    len: usize = 0,
};

fn statsFor(s: weapons.Spec, rarity: u8) Stats {
    var out: Stats = .{};
    const dmg = s.damage * @as(f32, @floatFromInt(@max(s.pellets, 1))) * weapons.rarity_damage[rarity];
    const rate = 1 / @max(s.interval, 0.01);

    if (s.class == .melee) {
        out.items[0] = .{ .label = "DMG", .value = std.math.clamp(dmg / 120, 0.04, 1) };
        out.items[1] = .{ .label = "SPEED", .value = std.math.clamp(rate / 3, 0.04, 1) };
        out.items[2] = .{ .label = "REACH", .value = std.math.clamp(s.range / 4, 0.04, 1) };
        out.len = 3;

        return out;
    }

    out.items[0] = .{ .label = "DMG", .value = std.math.clamp(@sqrt(dmg / 160), 0.06, 1) };
    out.items[1] = .{ .label = "RATE", .value = std.math.clamp(@sqrt(rate / 20), 0.06, 1) };
    out.items[2] = .{ .label = "ACC", .value = std.math.clamp(1 - s.spread / 0.11, 0.06, 1) };
    out.items[3] = .{ .label = "MAG", .value = std.math.clamp(@sqrt(@as(f32, @floatFromInt(s.mag)) / 120), 0.06, 1) };
    out.len = 4;

    return out;
}

fn header(r: rl.Rectangle, e: f32) void {
    const v = theme.view();
    const art = kit.titleIcon(v, theme.titleSize(v));
    const mark = theme.iconInk(.blaster, art).width;
    const mid = r.y + r.height / 2;
    const x = r.x + mark + kit.gap(v);
    const size = theme.fitInk(theme.heavy, "LOADOUT", theme.titleSize(v), r.x + r.width - x);

    theme.icon(.blaster, r.x + mark / 2, mid, art, theme.fade(kit.cream, e));
    theme.writeInk(theme.heavy, "LOADOUT", x, mid, size, theme.fade(kit.cream, e));
}

fn drawTabs(active: usize, lay: Layout, dy: f32, e: f32) void {
    kit.panel(shift(lay.tabs, dy), e);
    kit.divider(shift(lay.tabs, dy), .across, e);

    for (groups, 0..) |gr, i| {
        const r = shift(tabRect(lay, i), dy);

        _ = kit.tabs(theme.tag("loadout-tab", i), r, &.{gr.name}, if (i == active) 0 else 1, .across, e);
    }
}

fn drawCount(lay: Layout, sel: usize, n: usize, dy: f32, e: f32) void {
    const v = theme.view();
    var buf: [24:0]u8 = @splat(0);
    const text = std.fmt.bufPrintSentinel(&buf, "{d} / {d}", .{ sel + 1, n }, 0) catch "";
    const right = lay.stats.x + lay.stats.width;

    if (embedded or lay.touch) {
        theme.writeInkRight(theme.heavy, text, right, lay.label_y + dy, v.fs(20), theme.fade(kit.muted, e));
    } else {
        theme.writeInkRight(theme.heavy, text, right, lay.title.y + lay.title.height / 2 + dy, v.fs(32), theme.fade(kit.cream, e));
    }
}

fn drawStats(lay: Layout, s: weapons.Spec, dy: f32, e: f32) void {
    const melee = s.class == .melee;
    const dmg = s.damage * @as(f32, @floatFromInt(@max(s.pellets, 1))) * weapons.rarity_damage[0];
    const acc: u32 = @intFromFloat(std.math.clamp((1 - s.spread / 0.11) * 100, 5, 100));
    const rate: u32 = @intFromFloat(@round(60 / @max(s.interval, 0.01)));
    var b0: [16:0]u8 = @splat(0);
    var b1: [16:0]u8 = @splat(0);
    var b2: [16:0]u8 = @splat(0);
    var b3: [16:0]u8 = @splat(0);
    const power = std.fmt.bufPrintSentinel(&b0, "{d}", .{icons_mod.power(s, 0)}, 0) catch "";
    const first = std.fmt.bufPrintSentinel(&b1, "{d}", .{if (melee) @as(u32, @intFromFloat(dmg)) else acc}, 0) catch "";
    const second = std.fmt.bufPrintSentinel(&b2, "{d}", .{if (melee) rate else @as(u32, @intFromFloat(s.range))}, 0) catch "";
    const third = std.fmt.bufPrintSentinel(&b3, "{d}", .{if (melee) @as(u32, @intFromFloat(s.range * 10)) else @as(u32, @intCast(s.mag))}, 0) catch "";
    const labels = if (melee) [4][:0]const u8{ "POWER", "DAMAGE", "SPEED", "REACH" } else [4][:0]const u8{ "POWER", "ACCURACY", "RANGE", "MAGAZINE" };
    const values = [4][:0]const u8{ power, first, second, third };

    const rows: usize = if (embedded and lay.touch) labels.len else slot_count;

    for (labels, values, 0..) |label, value, i| kit.stat(shift(rowRect(lay.stats, i, rows, lay.gap), dy), .{ .label = label, .value = value }, e);
}

fn footer(lay: Layout, dy: f32, e: f32, pad: bool) void {
    const v = theme.view();
    const b = shift(lay.back, dy);

    _ = kit.button(theme.tag("loadout-done", 0), b, "DONE", .{ .primary = true, .size = @round(@min(v.fs(36), b.height * 0.45)) }, e);

    if (!v.keyed()) return;

    const keys = [_]kit.Hint{ .{ .key = "Q / E", .label = "class" }, .{ .key = "1-5", .label = "slot" }, .{ .key = "ENTER", .label = "or click equip" }, .{ .key = "ESC", .label = "back" } };
    const buttons = [_]kit.Hint{ .{ .key = "LB / RB", .label = "class" }, .{ .key = "LT / RT", .label = "slot" }, .{ .key = "A", .label = "equip" }, .{ .key = "B", .label = "back" } };
    const items: []const kit.Hint = if (pad) &buttons else &keys;
    const f = shift(lay.foot, dy);
    const h = kit.hintBarHeight(v);

    kit.hintBar(.{ .x = f.x, .y = f.y + f.height - h, .width = @min(f.width, kit.hintBarWidth(v, items)), .height = h }, items, e);
}

const Layout = struct {
    gap: f32,
    title: rl.Rectangle,
    tabs: rl.Rectangle,
    label_y: f32,
    slots_label_y: f32,
    slots: rl.Rectangle,
    stats: rl.Rectangle,
    stage: rl.Rectangle,
    foot: rl.Rectangle,
    back: rl.Rectangle,
    touch: bool,
};

fn ease(t: f32) f32 {
    const k = 1 - t;

    return 1 - k * k * k;
}

fn shift(r: rl.Rectangle, dy: f32) rl.Rectangle {
    return .{ .x = r.x, .y = r.y + dy, .width = r.width, .height = r.height };
}

fn layout() Layout {
    const v = theme.view();
    const gap = kit.gap(v);
    const px = v.left;
    const py = v.top;
    const pw = v.width();
    const ph = v.height();
    const side = v.down(@min(v.sp(224), pw * 0.18));
    const beside = v.touch;
    const tab_h = v.up(v.tap(56));
    const head = if (embedded) theme.headerHeight(v) + kit.pad(v) else if (beside) 0 else v.sp(64) + gap;
    const tabs: rl.Rectangle = .{ .x = if (beside) px + side + gap else px, .y = py + head, .width = if (beside) pw - side - gap else pw, .height = tab_h };
    const title: rl.Rectangle = .{ .x = px, .y = py, .width = if (beside) side else pw, .height = if (beside) tab_h else v.sp(64) };
    const keyed = v.keyed() and !embedded;
    const foot_h: f32 = if (!keyed) 0 else if (v.touch) kit.hintBarHeight(v) else tab_h;
    const bottom = py + ph - (if (keyed) foot_h + gap else 0);
    const label_h = v.up(theme.capHeight(theme.heavy, v.fs(20)));
    const body_y = tabs.y + tab_h + gap;
    const rows_y = body_y + label_h + gap;
    const left_y = if (beside and embedded) tabs.y else body_y;
    const slots: rl.Rectangle = .{ .x = px, .y = left_y + label_h + gap, .width = side, .height = bottom - left_y - label_h - gap };
    const stats: rl.Rectangle = .{ .x = px + pw - side, .y = rows_y, .width = side, .height = bottom - rows_y };
    const foot_y = py + ph - foot_h;

    return .{
        .gap = gap,
        .title = title,
        .tabs = tabs,
        .label_y = body_y + label_h / 2,
        .slots_label_y = left_y + label_h / 2,
        .slots = slots,
        .stats = stats,
        .stage = .{ .x = px + side + gap, .y = body_y, .width = pw - (side + gap) * 2, .height = bottom - body_y },
        .foot = .{ .x = px, .y = foot_y, .width = if (v.touch) pw else pw - side - gap, .height = foot_h },
        .back = if (v.touch) rowRect(stats, slot_count - 1, slot_count, gap) else .{ .x = stats.x, .y = foot_y, .width = side, .height = foot_h },
        .touch = v.touch,
    };
}

fn tabRect(lay: Layout, i: usize) rl.Rectangle {
    const v = theme.view();
    const inner = kit.pad(v) * 2;
    const base = @round(@min(v.fs(24), lay.tabs.height * 0.4));
    var text: f32 = 0;

    for (groups) |gr| text += theme.measure(theme.heavy, gr.name, base);

    const n: f32 = @floatFromInt(groups.len);
    const size = base * @min(1, (lay.tabs.width - inner * n) / text);
    const spare = @max(0, lay.tabs.width - inner * n - text) / n;
    var x = lay.tabs.x;

    for (groups[0..i]) |gr| x += theme.measure(theme.heavy, gr.name, size) + inner + spare;

    const x0 = @round(x);
    const x1 = @round(x + theme.measure(theme.heavy, groups[i].name, size) + inner + spare);

    return .{ .x = x0, .y = lay.tabs.y, .width = x1 - x0, .height = lay.tabs.height };
}

const Carousel = struct {
    center: rl.Rectangle,
    left: rl.Rectangle,
    right: rl.Rectangle,
    arrow_l: rl.Rectangle,
    arrow_r: rl.Rectangle,
    equip: rl.Rectangle,
};

fn nameBand(lay: Layout) f32 {
    const v = theme.view();

    return @max(v.sp(96), v.down(lay.stage.height * 0.24));
}

fn carousel(lay: Layout) Carousel {
    const v = theme.view();
    const s = lay.stage;
    const gap = lay.gap;
    const arrow_s = @max(v.sp(72), if (lay.touch) v.up(9.2 * v.mm) else 0);
    const eq_h = v.up(v.tap(72));
    const eq_w = v.down(@min(v.sp(320), s.width));
    const top = s.y + nameBand(lay);
    const h = s.height - nameBand(lay) - eq_h - gap;
    const side_w = v.down(s.width * 0.17);
    const mid_y = @round(top + h / 2);
    const left: rl.Rectangle = .{ .x = s.x + arrow_s + gap, .y = top, .width = side_w, .height = h };
    const right: rl.Rectangle = .{ .x = s.x + s.width - arrow_s - gap - side_w, .y = top, .width = side_w, .height = h };
    const center_x = left.x + side_w + gap;

    return .{
        .center = .{ .x = center_x, .y = s.y, .width = right.x - gap - center_x, .height = s.height - eq_h - gap },
        .left = left,
        .right = right,
        .arrow_l = .{ .x = s.x, .y = mid_y - arrow_s / 2, .width = arrow_s, .height = arrow_s },
        .arrow_r = .{ .x = s.x + s.width - arrow_s, .y = mid_y - arrow_s / 2, .width = arrow_s, .height = arrow_s },
        .equip = .{ .x = @round(s.x + (s.width - eq_w) / 2), .y = s.y + s.height - eq_h, .width = eq_w, .height = eq_h },
    };
}

fn carouselShift(c: Carousel, dy: f32) Carousel {
    return .{ .center = shift(c.center, dy), .left = shift(c.left, dy), .right = shift(c.right, dy), .arrow_l = shift(c.arrow_l, dy), .arrow_r = shift(c.arrow_r, dy), .equip = shift(c.equip, dy) };
}

fn upper(buf: *[64:0]u8, name: []const u8) [:0]const u8 {
    const n = std.ascii.upperString(buf[0..@min(name.len, 63)], name[0..@min(name.len, 63)]).len;

    buf[n] = 0;

    return buf[0..n :0];
}

fn neighbour(icons: *const icons_mod.Icons, r: rl.Rectangle, w: u8, e: f32) void {
    const v = theme.view();
    const tex = icons.tex[w].texture;
    const src = rl.Rectangle{ .x = 0, .y = 0, .width = @floatFromInt(tex.width), .height = -@as(f32, @floatFromInt(tex.height)) };
    const hot = rl.CheckCollisionPointRec(rl.GetMousePosition(), r);
    const s = weapons.specs[w];
    var name_buf: [64:0]u8 = @splat(0);
    const name = upper(&name_buf, s.name);
    var pbuf: [32:0]u8 = @splat(0);
    const ptxt = std.fmt.bufPrintSentinel(&pbuf, "POWER {d}", .{icons_mod.power(s, 0)}, 0) catch "";
    const name_base = @round(@min(v.fs(30), r.height * 0.16));
    const power_base = @round(@min(v.fs(24), r.height * 0.14));
    const name_size = theme.fit(theme.heavy, name, name_base, r.width);
    const power_size = theme.fit(theme.body, ptxt, power_base, r.width);
    const name_cap = theme.capHeight(theme.heavy, name_base);
    const power_cap = theme.capHeight(theme.body, power_base);
    const between = v.sp(16);
    const iw = @max(0, @min(r.width, (r.height - name_cap - power_cap - between * 2) * 2));
    const top = @round(r.y + (r.height - name_cap - power_cap - between * 2 - iw / 2) / 2);
    const art_y = top + name_cap + between;
    const cx = r.x + r.width / 2;

    backing(&side_backing, cx, art_y + iw / 4, r.width / 2 - v.sp(8), iw / 4 + between / 2, side_face, e);
    theme.centerInk(theme.heavy, name, cx, top + name_cap / 2, name_size, theme.fade(kit.cream, 0.85 * e));
    rl.DrawTexturePro(tex, src, .{ .x = cx - iw / 2, .y = art_y, .width = iw, .height = iw / 2 }, v2(0, 0), 0, ui.fade(ui.white, (if (hot) @as(f32, 1) else 0.92) * e));
    theme.centerInk(theme.body, ptxt, cx, art_y + iw / 2 + between + power_cap / 2, power_size, theme.fade(kit.muted, e));
}

fn backing(cache: *Backing, cx: f32, cy: f32, rx: f32, ry: f32, face: rl.Color, e: f32) void {
    if (rx < 8 or ry < 8) return;

    const width: usize = @intFromFloat(@round(rx * 2));
    const height: usize = @intFromFloat(@round(ry * 2));

    if (cache.width != width or cache.height != height) {
        if (cache.texture.id != 0) rl.UnloadTexture(cache.texture);

        cache.* = .{ .texture = bake(width, height, @max(8, theme.view().sp(16)), face), .width = width, .height = height };
    }

    const at = v2(@round(cx - @as(f32, @floatFromInt(width)) / 2), @round(cy - @as(f32, @floatFromInt(height)) / 2));

    rl.DrawTextureV(cache.texture, at, ui.fade(ui.white, e));
}

fn bake(width: usize, height: usize, step: f32, face: rl.Color) rl.Texture2D {
    const gpa = std.heap.page_allocator;
    const pixels = gpa.alloc(rl.Color, width * height) catch return std.mem.zeroes(rl.Texture2D);

    defer gpa.free(pixels);

    const rx = @as(f32, @floatFromInt(width)) / 2;
    const ry = @as(f32, @floatFromInt(height)) / 2;
    const dot = step * 0.14;

    for (0..height) |y| {
        for (0..width) |x| {
            const px = @as(f32, @floatFromInt(x)) + 0.5 - rx;
            const py = @as(f32, @floatFromInt(y)) + 0.5 - ry;
            const out = std.math.hypot(px / rx, py / ry);
            const cover = std.math.clamp((1 - out) * @min(rx, ry) + 0.5, 0, 1);
            const gx = px - @round(px / step) * step;
            const gy = py - @round(py / step) * step;
            const strength = 1 - std.math.clamp((out - 0.35) / 0.6, 0, 1);
            const mark = std.math.clamp(dot - std.math.hypot(gx, gy) + 0.5, 0, 1);
            const floor = std.math.clamp((1 - std.math.hypot(px / (rx * 0.66), (py - ry * 0.68) / (ry * 0.14))) * 1.8, 0, 1);
            var color = theme.mix(theme.mix(face, kit.navy, mark * strength * 0.6), kit.navy, floor * floor * (3 - 2 * floor) * 0.6);

            color.a = @intFromFloat(cover * 255);
            pixels[y * width + x] = color;
        }
    }

    const image: rl.Image = .{ .data = pixels.ptr, .width = @intCast(width), .height = @intCast(height), .mipmaps = 1, .format = rl.PIXELFORMAT_UNCOMPRESSED_R8G8B8A8 };
    const texture = rl.LoadTextureFromImage(image);

    rl.SetTextureFilter(texture, rl.TEXTURE_FILTER_BILINEAR);
    rl.SetTextureWrap(texture, rl.TEXTURE_WRAP_CLAMP);

    return texture;
}

fn arrow(r: rl.Rectangle, dir: f32, e: f32) void {
    _ = kit.button(theme.tag("arrow", if (dir < 0) 0 else 1), r, "", .{ .icon = if (dir < 0) .back else .chevron }, e);
}

fn rowRect(column: rl.Rectangle, i: usize, count: usize, gap: f32) rl.Rectangle {
    const n: f32 = @floatFromInt(count);
    const y0 = @round(column.y + (column.height + gap) * @as(f32, @floatFromInt(i)) / n);
    const y1 = @round(column.y + (column.height + gap) * @as(f32, @floatFromInt(i + 1)) / n) - gap;

    return .{ .x = column.x, .y = y0, .width = column.width, .height = y1 - y0 };
}

fn slotRect(lay: Layout, i: usize) rl.Rectangle {
    return rowRect(lay.slots, i, slot_count, lay.gap);
}

pub fn buttonRect() rl.Rectangle {
    return menu.pauseSlot(0);
}
