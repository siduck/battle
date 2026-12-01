const std = @import("std");
const rl = @import("raylib");
const theme = @import("theme.zig");
const settings = @import("settings.zig");
const bench = @import("bench.zig");
const assets = @import("assets.zig");
const haptics = @import("haptics.zig");
const kit = @import("kit.zig");
const gyro = @import("gyro.zig");

const v2 = @import("ui.zig").v2;
const rgba = @import("ui.zig").rgba;

const Fmt = enum { percent, times, degrees, zone, curve };

const Slider = struct {
    ptr: *f32,
    min: f32,
    max: f32,
    step: f32,
    fmt: Fmt,
};

const Choice = struct {
    ptr: *u8,
    names: []const [:0]const u8,
    swatch: bool = false,
};

const Kind = union(enum) {
    slider: Slider,
    toggle: *bool,
    choice: Choice,
    preset,
    reset_touch,
    edit_touch,
    bench,
    hints,
};

const Item = struct {
    label: [:0]const u8,
    kind: Kind,
    note: ?[:0]const u8 = null,
    custom: bool = false,
    preview: bool = false,
};

const gameplay = [_]Item{
    .{ .label = "Mouse sensitivity", .kind = .{ .slider = .{ .ptr = &settings.mouse_sens, .min = 0.2, .max = 3, .step = 0.05, .fmt = .times } } },
    .{ .label = "Aim sensitivity", .kind = .{ .slider = .{ .ptr = &settings.ads_sens, .min = 0.3, .max = 1.5, .step = 0.05, .fmt = .times } }, .note = "While aiming down sights" },
    .{ .label = "Invert look", .kind = .{ .toggle = &settings.invert_y } },
    .{ .label = "Field of view", .kind = .{ .slider = .{ .ptr = &settings.fov, .min = 70, .max = 110, .step = 1, .fmt = .degrees } } },
    .{ .label = "Crosshair", .kind = .{ .choice = .{ .ptr = &settings.crosshair_style, .names = &settings.crosshair_styles } } },
    .{ .label = "Crosshair colour", .kind = .{ .choice = .{ .ptr = &settings.crosshair_color, .names = &settings.crosshair_names, .swatch = true } } },
    .{ .label = "Crosshair size", .kind = .{ .slider = .{ .ptr = &settings.crosshair_size, .min = 0.6, .max = 1.6, .step = 0.05, .fmt = .times } } },
    .{ .label = "Head bob", .kind = .{ .toggle = &settings.head_bob }, .note = "Camera sways while walking" },
    .{ .label = "Show FPS", .kind = .{ .toggle = &settings.show_fps } },
    .{ .label = "Minimap", .kind = .{ .toggle = &settings.minimap } },
    .{ .label = "Show hints again", .kind = .hints },
};

const controller = [_]Item{
    .{ .label = "Look sensitivity", .kind = .{ .slider = .{ .ptr = &settings.stick_sens, .min = 0.3, .max = 2.5, .step = 0.05, .fmt = .times } } },
    .{ .label = "Aim assist", .kind = .{ .slider = .{ .ptr = &settings.aim_assist, .min = 0, .max = 1, .step = 0.05, .fmt = .percent } } },
    .{ .label = "Progressive aim", .kind = .{ .toggle = &settings.progressive_aim }, .note = "Half a trigger pull, half the zoom" },
    .{ .label = "Vibration", .kind = .{ .toggle = &settings.vibration } },
    .{ .label = "Vibration strength", .kind = .{ .slider = .{ .ptr = &settings.vibration_strength, .min = 0, .max = 1, .step = 0.05, .fmt = .percent } }, .preview = true },
};

fn zoneRow(label: [:0]const u8, ptr: *f32, max: f32) Item {
    return .{ .label = label, .kind = .{ .slider = .{ .ptr = ptr, .min = -0.01, .max = max, .step = 0.01, .fmt = .zone } } };
}

fn curveRow(label: [:0]const u8, ptr: *f32) Item {
    return .{ .label = label, .kind = .{ .slider = .{ .ptr = ptr, .min = 1, .max = 3, .step = 0.1, .fmt = .curve } } };
}

const sticks = [_]Item{
    zoneRow("Left stick deadzone", &settings.move_deadzone, 0.3),
    curveRow("Left stick curve", &settings.left_curve),
    zoneRow("Right stick deadzone", &settings.deadzone, 0.3),
    curveRow("Right stick curve", &settings.right_curve),
    zoneRow("LT deadzone", &settings.lt_deadzone, 0.3),
    curveRow("LT curve", &settings.lt_curve),
    zoneRow("RT deadzone", &settings.rt_deadzone, 0.3),
    curveRow("RT curve", &settings.rt_curve),
    zoneRow("Trigger fire point", &settings.fire_point, 0.9),
};

const graphics_desktop = [_]Item{
    .{ .label = "Quality", .kind = .preset },
    .{ .label = "Shadows", .kind = .{ .choice = .{ .ptr = &settings.shadows, .names = &settings.shadow_names } }, .note = "Medium / High apply after restart", .custom = true },
    .{ .label = "Render scale", .kind = .{ .slider = .{ .ptr = &settings.render_scale, .min = 0.5, .max = 1, .step = 0.05, .fmt = .percent } }, .custom = true },
    .{ .label = "View distance", .kind = .{ .slider = .{ .ptr = &settings.view_dist, .min = 0.4, .max = 1.5, .step = 0.05, .fmt = .percent } }, .custom = true },
    .{ .label = "Effects", .kind = .{ .choice = .{ .ptr = &settings.effects, .names = &settings.effects_names } }, .note = "Lighting, ambient occlusion, glow", .custom = true },
    .{ .label = "Anti-aliasing", .kind = .{ .toggle = &settings.msaa }, .note = "Applies after restart" },
    .{ .label = "VSync", .kind = .{ .toggle = &settings.vsync } },
    .{ .label = "Fullscreen", .kind = .{ .toggle = &settings.fullscreen } },
    .{ .label = "Benchmark", .kind = .bench, .note = "All 12 maps, about 8 minutes" },
};

const graphics_mobile = [_]Item{
    .{ .label = "Quality", .kind = .preset },
    .{ .label = "Shadows", .kind = .{ .choice = .{ .ptr = &settings.shadows, .names = &settings.shadow_names } }, .note = "Medium / High apply after restart", .custom = true },
    .{ .label = "Render scale", .kind = .{ .slider = .{ .ptr = &settings.render_scale, .min = 0.5, .max = 1, .step = 0.05, .fmt = .percent } }, .custom = true },
    .{ .label = "View distance", .kind = .{ .slider = .{ .ptr = &settings.view_dist, .min = 0.4, .max = 1.5, .step = 0.05, .fmt = .percent } }, .custom = true },
    .{ .label = "Benchmark", .kind = .bench, .note = "All 12 maps, about 8 minutes" },
};

const audio = [_]Item{
    .{ .label = "Master volume", .kind = .{ .slider = .{ .ptr = &settings.master, .min = 0, .max = 1, .step = 0.05, .fmt = .percent } } },
    .{ .label = "Effects", .kind = .{ .slider = .{ .ptr = &settings.sfx, .min = 0, .max = 1, .step = 0.05, .fmt = .percent } } },
    .{ .label = "Interface", .kind = .{ .slider = .{ .ptr = &settings.ui, .min = 0, .max = 1, .step = 0.05, .fmt = .percent } } },
};

const touch = [_]Item{
    .{ .label = "Button size", .kind = .{ .slider = .{ .ptr = &settings.touch_size, .min = 0.7, .max = 1.4, .step = 0.05, .fmt = .times } } },
    .{ .label = "Button opacity", .kind = .{ .slider = .{ .ptr = &settings.touch_opacity, .min = 0.3, .max = 1, .step = 0.05, .fmt = .percent } } },
    .{ .label = "Look sensitivity", .kind = .{ .slider = .{ .ptr = &settings.touch_look, .min = 0.3, .max = 2.5, .step = 0.05, .fmt = .times } } },
    .{ .label = "Aim sensitivity", .kind = .{ .slider = .{ .ptr = &settings.touch_ads, .min = 0.3, .max = 1.5, .step = 0.05, .fmt = .times } }, .note = "While aiming down sights" },
    .{ .label = "Aim assist", .kind = .{ .slider = .{ .ptr = &settings.touch_assist, .min = 0, .max = 1, .step = 0.05, .fmt = .percent } } },
    .{ .label = "Auto accelerate", .kind = .{ .toggle = &settings.touch_auto_gas }, .note = "Driving outside races; races always accelerate" },
    .{ .label = "Race steering stick", .kind = .{ .toggle = &settings.race_stick }, .note = "Off: steer with the corner pads" },
    .{ .label = "Edit touch layout", .kind = .edit_touch, .note = "Move, resize and fade each control" },
    .{ .label = "Reset touch layout", .kind = .reset_touch },
};

const touch_gyro = touch ++ [_]Item{
    .{ .label = "Gyro aim", .kind = .{ .choice = .{ .ptr = &settings.gyro_mode, .names = &gyro.modes } } },
    .{ .label = "Gyro sensitivity", .kind = .{ .slider = .{ .ptr = &settings.gyro_sens, .min = 0.3, .max = 3, .step = 0.05, .fmt = .times } } },
    .{ .label = "Invert gyro", .kind = .{ .toggle = &settings.gyro_invert }, .note = "Up and down" },
};

const Tab = struct {
    name: [:0]const u8,
    items: []const Item,
};

const max_rows = 10;
const max_tabs = 6;

pub var showing = false;

pub const Menu = struct {
    open: bool = false,
    t: f32 = 0,
    tab: usize = 0,
    sel: usize = 0,
    glow: [max_rows]f32 = @splat(0),
    knob: [max_rows]f32 = @splat(0),
    drag: ?usize = null,
    hold: f32 = 0,
    hold_dir: i32 = 0,
    vhold: f32 = 0,
    vhold_dir: i32 = 0,
    mouse_last: rl.Vector2 = .{},
    using_mouse: bool = true,
    pressed_footer: ?u8 = null,
    flash: f32 = 0,
    touch_enabled: bool = false,
    stick_ready: bool = false,

    pub fn show(m: *Menu) void {
        m.open = true;
        m.stick_ready = false;
        m.sel = 0;
        m.drag = null;

        for (tabsFor(m.touch_enabled)[m.tab].items, 0..) |it, i| {
            if (i < max_rows) m.knob[i] = if (it.kind == .toggle and it.kind.toggle.*) 1 else 0;
        }
    }

    pub fn close(m: *Menu) void {
        m.open = false;
        m.drag = null;
        settings.save();
    }

    pub fn wantsOpen(m: *Menu, pad: ?c_int) bool {
        _ = m;

        if (rl.IsKeyPressed(rl.KEY_TAB) or rl.IsKeyPressed(rl.KEY_O)) return true;

        if (pad) |id| {
            if (rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_RIGHT_FACE_UP) or rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_MIDDLE_LEFT)) return true;
        }

        if (rl.IsMouseButtonPressed(rl.MOUSE_BUTTON_LEFT)) {
            const b = gearRect();

            return rl.CheckCollisionPointRec(rl.GetMousePosition(), b);
        }

        return false;
    }

    pub fn update(m: *Menu, dt: f32, pad: ?c_int) void {
        defer showing = m.open;

        m.t = std.math.clamp(m.t + (if (m.open) dt else -dt) * 6, 0, 1);
        m.flash = @max(0, m.flash - dt * 2.5);

        const tabs = tabsFor(m.touch_enabled);

        m.tab = @min(m.tab, tabs.len - 1);

        const items = tabs[m.tab].items;
        const rows = @min(items.len, max_rows);

        for (0..max_rows) |i| {
            const want: f32 = if (i < rows and i == m.sel) 1 else 0;
            const on: f32 = if (i < rows and items[i].kind == .toggle and items[i].kind.toggle.*) 1 else 0;

            m.glow[i] += (want - m.glow[i]) * @min(1, dt * 16);
            m.knob[i] += (on - m.knob[i]) * @min(1, dt * 18);
        }

        if (!m.open) return;

        const back = rl.IsKeyPressed(rl.KEY_ESCAPE) or rl.IsKeyPressed(rl.KEY_BACK) or rl.IsKeyPressed(rl.KEY_BACKSPACE) or (if (pad) |id| rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_RIGHT_FACE_RIGHT) or rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_MIDDLE_RIGHT) else false);

        if (back) {
            m.close();

            return;
        }

        var tab_dir: i32 = 0;

        if (rl.IsKeyPressed(rl.KEY_E) or rl.IsKeyPressed(rl.KEY_PAGE_DOWN)) tab_dir = 1;
        if (rl.IsKeyPressed(rl.KEY_Q) or rl.IsKeyPressed(rl.KEY_PAGE_UP)) tab_dir = -1;

        if (pad) |id| {
            if (rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_RIGHT_TRIGGER_1)) tab_dir = 1;
            if (rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_LEFT_TRIGGER_1)) tab_dir = -1;
        }

        if (tab_dir != 0) m.setTab(@intCast(@mod(@as(i32, @intCast(m.tab)) + tab_dir, @as(i32, @intCast(tabs.len)))));

        var vert: i32 = 0;
        var horiz: i32 = 0;
        var activate = rl.IsKeyPressed(rl.KEY_ENTER) or rl.IsKeyPressed(rl.KEY_SPACE);

        if (rl.IsKeyDown(rl.KEY_DOWN) or rl.IsKeyDown(rl.KEY_S)) vert = 1;
        if (rl.IsKeyDown(rl.KEY_UP) or rl.IsKeyDown(rl.KEY_W)) vert = -1;
        if (rl.IsKeyDown(rl.KEY_RIGHT) or rl.IsKeyDown(rl.KEY_D)) horiz = 1;
        if (rl.IsKeyDown(rl.KEY_LEFT) or rl.IsKeyDown(rl.KEY_A)) horiz = -1;

        if (pad) |id| {
            const sx = rl.GetGamepadAxisMovement(id, rl.GAMEPAD_AXIS_LEFT_X);
            const sy = rl.GetGamepadAxisMovement(id, rl.GAMEPAD_AXIS_LEFT_Y);

            if (@abs(sx) < 0.3 and @abs(sy) < 0.3) m.stick_ready = true;

            const live = m.stick_ready;

            if (rl.IsGamepadButtonDown(id, rl.GAMEPAD_BUTTON_LEFT_FACE_DOWN) or (live and sy > 0.55)) vert = 1;
            if (rl.IsGamepadButtonDown(id, rl.GAMEPAD_BUTTON_LEFT_FACE_UP) or (live and sy < -0.55)) vert = -1;
            if (rl.IsGamepadButtonDown(id, rl.GAMEPAD_BUTTON_LEFT_FACE_RIGHT) or (live and sx > 0.55)) horiz = 1;
            if (rl.IsGamepadButtonDown(id, rl.GAMEPAD_BUTTON_LEFT_FACE_LEFT) or (live and sx < -0.55)) horiz = -1;

            if (rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_RIGHT_FACE_DOWN)) activate = true;

            if (rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_RIGHT_FACE_LEFT)) {
                settings.reset();
                m.flash = 1;
            }
        }

        if (vert != 0 or horiz != 0) m.using_mouse = false;

        if (repeat(&m.vhold, &m.vhold_dir, vert, dt)) m.sel = @intCast(@mod(@as(i32, @intCast(m.sel)) + vert, @as(i32, @intCast(rows))));

        if (repeat(&m.hold, &m.hold_dir, horiz, dt) and items[m.sel].kind != .bench) adjust(items[m.sel], horiz);

        if (activate) adjust(items[m.sel], 1);

        m.mouse(items[0..rows]);
    }

    fn setTab(m: *Menu, tab: usize) void {
        m.tab = tab;
        m.sel = 0;
        m.drag = null;

        const items = tabsFor(m.touch_enabled)[tab].items;

        for (0..max_rows) |i| {
            m.knob[i] = if (i < items.len and items[i].kind == .toggle and items[i].kind.toggle.*) 1 else 0;
        }
    }

    fn mouse(m: *Menu, items: []const Item) void {
        const mp = rl.GetMousePosition();
        const moved = mp.x != m.mouse_last.x or mp.y != m.mouse_last.y;
        const click = rl.IsMouseButtonPressed(rl.MOUSE_BUTTON_LEFT);
        const down = rl.IsMouseButtonDown(rl.MOUSE_BUTTON_LEFT);
        const tabs = tabsFor(m.touch_enabled);
        const l = layout(tabs, m.tab);

        m.mouse_last = mp;

        if (moved or click) m.using_mouse = true;

        if (!down) m.drag = null;

        if (click) {
            for (0..tabs.len) |i| {
                if (rl.CheckCollisionPointRec(mp, kit.tabRect(l.tabs, i, tabs.len, .across))) {
                    m.setTab(i);

                    return;
                }
            }

            if (rl.CheckCollisionPointRec(mp, kit.hit(l.reset))) {
                settings.reset();
                m.flash = 1;

                return;
            }

            if (rl.CheckCollisionPointRec(mp, kit.hit(l.back))) {
                m.close();

                return;
            }
        }

        for (items, 0..) |it, i| {
            const row = rowSlot(l, i);

            if (moved and m.drag == null and rl.CheckCollisionPointRec(mp, row)) m.sel = i;

            if (click and rl.CheckCollisionPointRec(mp, row)) {
                m.sel = i;

                switch (it.kind) {
                    .slider => m.drag = i,
                    .toggle, .reset_touch, .edit_touch, .bench, .hints => adjust(it, 1),
                    .choice, .preset => {
                        const c = controlRect(l, i);

                        adjust(it, if (mp.x < c.x + c.width / 2) -1 else 1);
                    },
                }
            }
        }

        if (m.drag) |i| {
            const it = items[i];
            const s = it.kind.slider;
            const track = sliderTrack(l, i);
            const f = std.math.clamp((mp.x - track.x) / track.width, 0, 1);
            const raw = s.min + (s.max - s.min) * f;

            const next = std.math.clamp(@round(raw / s.step) * s.step, s.min, s.max);

            if (it.preview and next != s.ptr.*) haptics.play(.preview, 1);

            s.ptr.* = next;

            if (it.custom) settings.preset = .custom;
        }
    }

    pub fn drawGear(m: *const Menu, pad: bool) void {
        if (m.t > 0.99) return;

        pauseButton(1, gearRect(), .gear, "Settings", if (pad) "Y" else "TAB", m.t);
    }

    pub fn draw(m: *const Menu, pad: bool) void {
        if (m.t <= 0.001) return;

        const v = theme.view();
        const tabs = tabsFor(m.touch_enabled);
        const items = tabs[m.tab].items;
        const l = layout(tabs, m.tab);
        const e = ease(m.t);
        const lift = (1 - e) * 24 * v.u;
        const title = shift(l.title, lift);
        const art = kit.titleIcon(v, kit.size(v, .section));
        const mark = theme.iconInk(.gear, art).width;
        const mid = title.y + title.height / 2;
        var names: [max_tabs][:0]const u8 = undefined;

        for (tabs, 0..) |tab, i| names[i] = tab.name;

        kit.fill(.{ .x = 0, .y = 0, .width = v.w, .height = v.h }, shade, 0.66 * e);
        kit.dialog(shift(l.card, lift), e);
        theme.icon(.gear, title.x + mark / 2, mid, art, theme.fade(kit.cream, e));
        kit.write(.section, "Settings", title.x + mark + kit.gap(v), mid, title.width, kit.cream, e);
        drawTabs(l, names[0..tabs.len], m.tab, lift, e);

        for (items[0..@min(items.len, max_rows)], 0..) |it, i| m.drawRow(l, it, i, lift, e);

        if (theme.pad_live and hasPreview(tabs[m.tab])) layoutPreview(l, @min(items.len, l.per), lift, e);

        footer(m, l, lift, e, pad);
    }

    fn drawRow(m: *const Menu, l: Layout, it: Item, i: usize, dy: f32, e: f32) void {
        const v = theme.view();
        const row = shift(rowRect(l, i), dy);
        const cy = row.y + row.height / 2;
        const c = shift(controlRect(l, i), dy);
        const room = c.x - row.x - kit.rowPad(v) - kit.group(v);

        kit.settingRow(row, it.label, it.note, room, m.glow[i], e);

        switch (it.kind) {
            .slider => |s| {
                const track = shift(sliderTrack(l, i), dy);
                const f = std.math.clamp((s.ptr.* - s.min) / (s.max - s.min), 0, 1);
                var buf: [24]u8 = undefined;
                const label = switch (s.fmt) {
                    .percent => std.fmt.bufPrintSentinel(&buf, "{d}%", .{@as(i32, @intFromFloat(@round(s.ptr.* * 100)))}, 0),
                    .times => std.fmt.bufPrintSentinel(&buf, "{d:.2}x", .{s.ptr.*}, 0),
                    .zone => if (s.ptr.* < -0.005) std.fmt.bufPrintSentinel(&buf, "Auto", .{}, 0) else std.fmt.bufPrintSentinel(&buf, "{d}%", .{@as(i32, @intFromFloat(@round(@max(0, s.ptr.*) * 100)))}, 0),
                    .curve => if (s.ptr.* < 1.05) std.fmt.bufPrintSentinel(&buf, "Linear", .{}, 0) else std.fmt.bufPrintSentinel(&buf, "{d:.1}", .{s.ptr.*}, 0),
                    .degrees => std.fmt.bufPrintSentinel(&buf, "{d}", .{@as(i32, @intFromFloat(@round(s.ptr.*)))}, 0),
                } catch "";
                const vs = kit.size(v, .label);
                const deg: f32 = if (s.fmt == .degrees) v.sp(12) else 0;
                const lx = c.x + c.width - theme.inkWidth(theme.heavy, label, vs) - deg;

                kit.slider(track, f, m.drag != null and m.drag.? == i, e);
                theme.writeInk(theme.heavy, label, lx, cy, vs, theme.fade(kit.cream, e));

                if (deg > 0) rl.DrawRing(v2(lx + theme.inkWidth(theme.heavy, label, vs) + v.sp(8) - v.u, @round(cy - theme.capHeight(theme.heavy, vs) / 2 + 3 * v.u)), 2.2 * v.u, 4.4 * v.u, 0, 360, 20, theme.fade(kit.cream, e));
            },
            .toggle => kit.toggle(c.x + c.width, cy, m.knob[i], e),
            .choice => |ch| kit.stepper(c, cy, ch.names[@min(ch.ptr.*, ch.names.len - 1)], if (ch.swatch) settings.crosshairColor() else null, ch.ptr.*, ch.names.len, true, e),
            .preset => kit.stepper(c, cy, settings.preset_names[@backingInt(settings.preset)], null, @backingInt(settings.preset), 3, false, e),
            .reset_touch, .edit_touch, .bench, .hints => {
                const word: [:0]const u8 = switch (it.kind) {
                    .bench => "Run",
                    .edit_touch => "Open",
                    .hints => if (settings.hints_seen == 0) "Ready" else "Show",
                    else => "Reset",
                };
                const bw = @round(kit.width(.label, word) + kit.group(v) * 2);
                const bh = @min(kit.control(v, .sm), row.height - kit.rowPad(v));
                const r: rl.Rectangle = .{ .x = c.x + c.width - bw, .y = @round(cy - bh / 2), .width = bw, .height = bh };

                kit.bordered(r, soft(v), kit.raised, e);
                kit.writeCenter(.label, word, r.x + bw / 2, cy, bw, kit.cream, e);
            },
        }
    }
};

fn drawTabs(l: Layout, names: []const [:0]const u8, active: usize, dy: f32, e: f32) void {
    const v = theme.view();
    const strip = shift(l.tabs, dy);

    kit.rounded(strip, kit.radius(v), kit.slab, e);

    for (names, 0..) |name, i| {
        const slot = kit.tabRect(strip, i, names.len, .across);
        const on = i == active;
        const hover = kit.hovering(slot);
        const face = theme.grow(slot, -kit.hair(v));

        if (on) kit.rounded(face, kit.radius(v) - kit.hair(v), kit.raised, e);

        kit.writeCenter(.label, name, slot.x + slot.width / 2, slot.y + slot.height / 2, slot.width - kit.group(v), if (on or hover) kit.cream else kit.muted, e);
    }
}

fn hasPreview(tab: Tab) bool {
    return std.mem.eql(u8, tab.name, "Controller");
}

const lines = [_][2][:0]const u8{
    .{ "Left stick", "Move" },
    .{ "Right stick", "Look" },
    .{ "RT / LT", "Shoot / Aim" },
    .{ "A", "Jump" },
    .{ "X", "Reload, hold to pick up" },
    .{ "RB", "Grenade" },
    .{ "D-pad", "Switch weapon" },
    .{ "Start", "Pause" },
};

fn previewCols(width: f32) usize {
    const v = theme.view();

    return if (width > 900 * v.u) 4 else if (width > 640 * v.u) 3 else 2;
}

fn previewHeight(width: f32) f32 {
    const v = theme.view();
    const cols = previewCols(width);
    const per_col: f32 = @floatFromInt((lines.len + cols - 1) / cols);

    return kit.pad(v) * 2 + kit.cap(v, .caption) + kit.group(v) + per_col * (kit.hintBarHeight(v) - kit.tight(v) * 2 + kit.gap(v)) - kit.gap(v);
}

fn layoutPreview(l: Layout, rows: usize, dy: f32, e: f32) void {
    const v = theme.view();
    const top = rowRect(l, rows - 1).y + l.row_h + dy;
    const x = l.rows.x;
    const wdt = l.rows.width;
    const cols = previewCols(wdt);
    const per_col = (lines.len + cols - 1) / cols;
    const inset = kit.pad(v);
    const key_h = kit.hintBarHeight(v) - kit.tight(v) * 2;
    const pitch = key_h + kit.gap(v);
    const cap = kit.cap(v, .caption);
    const head = cap + kit.group(v);
    const box_h = @min(l.rows.y + l.rows.height + dy - top, previewHeight(wdt));

    if (box_h < inset * 2 + head + key_h) return;

    kit.rounded(.{ .x = x, .y = top, .width = wdt, .height = box_h }, soft(v), kit.slab, e);
    kit.columnLabel("Button layout", x + inset, top + inset + cap / 2, e);

    const col_w = (wdt - inset * 2) / @as(f32, @floatFromInt(cols));
    const ks = kit.size(v, .caption);

    for (lines, 0..) |ln, i| {
        const cx = @round(x + inset + @as(f32, @floatFromInt(i / per_col)) * col_w);
        const ly = top + inset + head + @as(f32, @floatFromInt(i % per_col)) * pitch;

        if (ly + key_h > top + box_h) continue;

        const kw = @max(key_h, @round(theme.inkWidth(theme.heavy, ln[0], ks)) + v.sp(16));
        const mid = ly + key_h / 2;

        kit.rounded(.{ .x = cx, .y = ly, .width = kw, .height = key_h }, kit.radius(v) - kit.hair(v), kit.raised, e);
        theme.centerInk(theme.heavy, ln[0], cx + kw / 2, mid, ks, theme.fade(kit.cream, e));
        kit.write(.body, ln[1], cx + kw + kit.tight(v), mid, col_w - kw - kit.gap(v) * 2, kit.cream, e);
    }
}

const key_hints = [_]kit.Hint{
    .{ .key = "Arrows", .label = "Select" },
    .{ .key = "Left / Right", .label = "Adjust" },
    .{ .key = "Enter", .label = "Toggle" },
    .{ .key = "Q / E", .label = "Tabs" },
    .{ .key = "Esc", .label = "Back" },
};

const pad_hints = [_]kit.Hint{
    .{ .key = "D-pad", .label = "Select" },
    .{ .key = "Left / Right", .label = "Adjust" },
    .{ .key = "A", .label = "Toggle" },
    .{ .key = "LB / RB", .label = "Tabs" },
    .{ .key = "X", .label = "Reset" },
    .{ .key = "B", .label = "Back" },
};

fn footer(m: *const Menu, l: Layout, dy: f32, e: f32, pad: bool) void {
    const v = theme.view();
    const foot = shift(l.foot, dy);
    const reset = shift(l.reset, dy);

    if (v.keyed()) {
        const items: []const kit.Hint = if (pad) &pad_hints else &key_hints;
        const right = if (reset.y >= foot.y and reset.x > foot.x) reset.x - kit.gap(v) else foot.x + foot.width;

        kit.hintBar(.{ .x = foot.x, .y = foot.y, .width = @min(right - foot.x, kit.hintBarWidth(v, items)), .height = foot.height }, items, e);
    }

    _ = kit.button(theme.tag("reset", 0), reset, if (m.flash > 0) "Done" else "Reset all", .{ .ghost = true }, e);
    _ = kit.button(theme.tag("done", 0), shift(l.back, dy), "", .{ .ghost = true, .icon = .close }, e);
}

fn repeat(timer: *f32, last: *i32, dir: i32, dt: f32) bool {
    if (dir == 0) {
        timer.* = 0;
        last.* = 0;

        return false;
    }

    if (dir != last.*) {
        last.* = dir;
        timer.* = -0.32;

        return true;
    }

    timer.* += dt;

    if (timer.* >= 0.07) {
        timer.* = 0;

        return true;
    }

    return false;
}

fn adjust(it: Item, dir: i32) void {
    switch (it.kind) {
        .slider => |s| {
            s.ptr.* = std.math.clamp(@round((s.ptr.* + s.step * @as(f32, @floatFromInt(dir))) / s.step) * s.step, s.min, s.max);
        },
        .toggle => |b| {
            b.* = !b.*;

            if (b == &settings.vibration and b.*) haptics.play(.preview, 1);
        },
        .choice => |c| {
            const n: i32 = @intCast(c.names.len);

            c.ptr.* = @intCast(@mod(@as(i32, c.ptr.*) + dir, n));
        },
        .preset => {
            const cur: i32 = @backingInt(settings.preset);
            const next: i32 = if (settings.preset == .custom) (if (dir > 0) 2 else 1) else @mod(cur + dir, 3);

            settings.applyPreset(@fromBackingInt(@intCast(next)));
        },
        .bench => {
            settings.save();
            bench.request();
        },
        .hints => settings.hints_seen = 0,
        .edit_touch => @import("touchedit.zig").run(),
        .reset_touch => {
            settings.touch_size = 1;
            settings.touch_opacity = 1;
            settings.touch_look = 1;
            settings.touch_ads = 0.95;
            settings.touch_assist = 0.5;
        },
    }

    if (it.preview) haptics.play(.preview, 1);

    if (it.custom) settings.preset = .custom;
}

fn tabsFor(touch_enabled: bool) []const Tab {
    const all = struct {
        const desktop = [_]Tab{
            .{ .name = "Gameplay", .items = &gameplay },
            .{ .name = "Controller", .items = &controller },
            .{ .name = "Sticks", .items = &sticks },
            .{ .name = "Graphics", .items = &graphics_desktop },
            .{ .name = "Audio", .items = &audio },
        };
        const mobile = [_]Tab{
            .{ .name = "Gameplay", .items = &gameplay },
            .{ .name = "Controller", .items = &controller },
            .{ .name = "Sticks", .items = &sticks },
            .{ .name = "Graphics", .items = &graphics_mobile },
            .{ .name = "Audio", .items = &audio },
            .{ .name = "Touch", .items = &touch },
        };
        const tilt = mobile[0..5].* ++ [_]Tab{.{ .name = "Touch", .items = &touch_gyro }};
    };

    if (touch_enabled) return if (gyro.present()) &all.tilt else &all.mobile;

    return if (assets.mobile) all.mobile[0..5] else &all.desktop;
}

fn ease(t: f32) f32 {
    const k = 1 - t;

    return 1 - k * k * k;
}

fn shift(r: rl.Rectangle, dy: f32) rl.Rectangle {
    return .{ .x = r.x, .y = r.y + dy, .width = r.width, .height = r.height };
}

const shade = rgba(10, 12, 16, 255);

fn soft(v: theme.View) f32 {
    return kit.radius(v);
}

const Layout = struct {
    card: rl.Rectangle,
    title: rl.Rectangle,
    tabs: rl.Rectangle,
    rows: rl.Rectangle,
    foot: rl.Rectangle,
    reset: rl.Rectangle,
    back: rl.Rectangle,
    cols: usize,
    per: usize,
    row_h: f32,
    row_vis: f32,
};

fn layout(tabs: []const Tab, at: usize) Layout {
    const v = theme.view();
    const pad = kit.pad(v);
    const gap = kit.gap(v);
    const head = kit.control(v, .sm);
    const tab_h = kit.control(v, .md);
    const foot_h: f32 = if (v.keyed()) kit.hintBarHeight(v) else 0;
    const reset_w = @round(kit.width(.label, "Reset all") + kit.group(v) * 2);
    const reset_h = kit.control(v, .sm);
    const reset_in_tabs = !v.keyed();
    const reach = v.sp(8);
    const vis = kit.settingHeight(v, true);
    const width = @min(v.width() + reach * 2, @round(1160 * v.u));
    const card_x = @round(v.cx() - width / 2);
    const above = pad + head + pad + tab_h + pad;
    const below = (if (v.keyed()) pad + foot_h else 0) + pad;
    const room = v.height() + reach * 2 - above - below;
    const inner_x = card_x + pad;
    const inner_r = card_x + width - pad;
    const rows_w = inner_r - inner_x;
    const count = @min(tabs[at].items.len, max_rows);
    const step = kit.pitch(v, vis, gap);
    var deepest: usize = 1;
    var cols: usize = 1;

    for (tabs) |tab| {
        const n = @min(tab.items.len, max_rows);

        deepest = @max(deepest, if (@as(f32, @floatFromInt(n)) * step > room) (n + 1) / 2 else n);
    }

    if (@as(f32, @floatFromInt(count)) * step > room) cols = 2;

    const per = (count + cols - 1) / cols;
    const row_h = @floor(@min(step, room / @as(f32, @floatFromInt(deepest))));
    var body = @as(f32, @floatFromInt(deepest)) * row_h;

    for (tabs) |tab| {
        if (theme.pad_live and hasPreview(tab)) body = @max(body, @as(f32, @floatFromInt(deepest)) * row_h + gap + previewHeight(rows_w));
    }

    body = @min(body, room);

    const height = above + body + below;
    const top = @round((v.top + v.bottom - height) / 2);
    const body_y = top + above;
    const close: rl.Rectangle = .{ .x = inner_r - head, .y = top + pad, .width = head, .height = head };
    const foot: rl.Rectangle = .{ .x = inner_x, .y = body_y + body + pad, .width = rows_w, .height = foot_h };
    const tabs_w = if (reset_in_tabs) rows_w - reset_w - gap else rows_w;
    const strip: rl.Rectangle = .{ .x = inner_x, .y = top + pad + head + pad, .width = tabs_w, .height = tab_h };
    const reset: rl.Rectangle = if (reset_in_tabs)
        .{ .x = inner_r - reset_w, .y = @round(strip.y + (tab_h - reset_h) / 2), .width = reset_w, .height = reset_h }
    else
        .{ .x = inner_r - reset_w, .y = @round(foot.y + (foot_h - reset_h) / 2), .width = reset_w, .height = reset_h };

    return .{
        .card = .{ .x = card_x, .y = top, .width = width, .height = height },
        .title = .{ .x = inner_x, .y = top + pad, .width = close.x - inner_x - gap, .height = head },
        .tabs = strip,
        .rows = .{ .x = inner_x, .y = body_y, .width = rows_w, .height = body },
        .foot = foot,
        .reset = reset,
        .back = close,
        .cols = cols,
        .per = per,
        .row_h = row_h,
        .row_vis = vis,
    };
}

fn rowSlot(l: Layout, i: usize) rl.Rectangle {
    const v = theme.view();
    const gutter = kit.gap(v);
    const cols: f32 = @floatFromInt(l.cols);
    const cw = @floor((l.rows.width - gutter * (cols - 1)) / cols);
    const col: f32 = @floatFromInt(i / l.per);
    const w = if (l.cols > 1 and i / l.per == l.cols - 1) l.rows.width - (cw + gutter) * (cols - 1) else cw;

    return .{ .x = l.rows.x + (cw + gutter) * col, .y = l.rows.y + l.row_h * @as(f32, @floatFromInt(i % l.per)), .width = w, .height = l.row_h };
}

fn rowRect(l: Layout, i: usize) rl.Rectangle {
    const slot = rowSlot(l, i);
    const shown = @min(l.row_vis, l.row_h - kit.gap(theme.view()));

    return .{ .x = slot.x, .y = @round(slot.y + (slot.height - shown) / 2), .width = slot.width, .height = shown };
}

fn controlRect(l: Layout, i: usize) rl.Rectangle {
    const v = theme.view();
    const row = rowRect(l, i);
    const least = kit.control(v, .sm) * 2 + kit.width(.label, "Medium") + kit.tight(v) * 4;
    const cw = @round(@min(row.width * 0.55, @max(least, @min(400 * v.u, row.width * 0.42))));

    return .{ .x = row.x + row.width - cw - kit.rowPad(v), .y = row.y, .width = cw, .height = row.height };
}

fn sliderTrack(l: Layout, i: usize) rl.Rectangle {
    const v = theme.view();
    const c = controlRect(l, i);
    const h = kit.sliderTrackHeight(v);
    const knob = v.sp(14);

    return .{ .x = c.x + knob, .y = @round(c.y + (c.height - h) / 2), .width = c.width - knob - v.sp(112), .height = h };
}

pub const PauseLayout = struct {
    panel: rl.Rectangle,
    edge: f32,
    title: f32,
    title_size: f32,
    how: f32,
    how_size: f32,
    play: rl.Rectangle,
    slots: [4]rl.Rectangle,
};

pub fn pauseLayout() PauseLayout {
    const v = theme.view();
    const gap = kit.gap(v);
    const inset = kit.pad(v);
    const title_size = kit.size(v, .title);
    const how_size = kit.size(v, .body);
    const title_cap = kit.cap(v, .title);
    const between = kit.pairGap(v, .title);
    const how_cap = kit.cap(v, .body);
    const head = inset + title_cap + between + how_cap + inset;
    const after_play = gap;
    const fixed = head + after_play + gap * 3 + inset;
    const row = @min(kit.pitch(v, kit.control(v, .md), gap) - gap, v.down((v.height() - fixed) / 5));
    const first = @min(@max(kit.control(v, .lg), row), v.down(v.height() - fixed - row * 4));
    const width = v.down(@min(v.sp(420), v.width()));
    const height = fixed + first + row * 4;
    const panel: rl.Rectangle = .{ .x = v.left, .y = @round(v.top + (v.height() - height) / 2), .width = width, .height = height };
    const top = panel.y;
    const x = v.left + inset;
    const wide = width - inset * 2;
    const play: rl.Rectangle = .{ .x = x, .y = top + head, .width = wide, .height = first };
    var slots: [4]rl.Rectangle = undefined;

    for (&slots, 0..) |*slot, i| {
        slot.* = .{ .x = x, .y = play.y + first + after_play + (row + gap) * @as(f32, @floatFromInt(i)), .width = wide, .height = row };
    }

    return .{
        .panel = panel,
        .edge = 0,
        .title = top + inset + title_cap / 2,
        .title_size = title_size,
        .how = top + inset + title_cap + between + how_cap / 2,
        .how_size = how_size,
        .play = play,
        .slots = slots,
    };
}

pub fn pauseSurface(a: f32) void {
    kit.dialog(pauseLayout().panel, a);
}

pub fn pauseSlot(i: usize) rl.Rectangle {
    return pauseLayout().slots[i];
}

pub fn raceExtraRect(i: usize) rl.Rectangle {
    const l = pauseLayout();
    const s = l.slots[i];

    return .{ .x = l.panel.x + l.panel.width + kit.gap(theme.view()), .y = s.y, .width = @round(s.height * 3.2), .height = s.height };
}

pub fn onPauseList(p: rl.Vector2) bool {
    if (rl.CheckCollisionPointRec(p, raceExtraRect(0)) or rl.CheckCollisionPointRec(p, raceExtraRect(1))) return true;

    const slots = pauseLayout().slots;
    const list: rl.Rectangle = .{ .x = slots[0].x, .y = slots[0].y, .width = slots[0].width, .height = slots[3].y + slots[3].height - slots[0].y };

    return rl.CheckCollisionPointRec(p, list);
}

pub fn homeRect() rl.Rectangle {
    return pauseSlot(2);
}

pub fn quitRect() rl.Rectangle {
    return pauseSlot(3);
}

pub fn wantsHome(pad: ?c_int) bool {
    if (rl.IsKeyPressed(rl.KEY_M)) return true;

    if (pad) |id| {
        if (rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_RIGHT_TRIGGER_1)) return true;
    }

    return rl.IsMouseButtonPressed(rl.MOUSE_BUTTON_LEFT) and rl.CheckCollisionPointRec(rl.GetMousePosition(), homeRect());
}

pub fn wantsQuit(pad: ?c_int) bool {
    if (rl.IsKeyPressed(rl.KEY_F10)) return true;

    if (pad) |id| {
        if (rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_RIGHT_FACE_LEFT)) return true;
    }

    return rl.IsMouseButtonPressed(rl.MOUSE_BUTTON_LEFT) and rl.CheckCollisionPointRec(rl.GetMousePosition(), quitRect());
}

pub fn drawQuit(pad: bool, fade: f32) void {
    pauseButton(2, homeRect(), .home, "Main menu", if (pad) "RB" else "M", fade);
    pauseButton(3, quitRect(), .exit, "Exit game", if (pad) "X" else "F10", fade);
}

pub fn drawResume() void {
    pauseFace(theme.tag("resume", 0), pauseLayout().play, .play, "Resume", "", .section, true, 1);
}

pub fn pauseButton(slot: usize, r: rl.Rectangle, icon: theme.Icon, label: [:0]const u8, hint: [:0]const u8, fade: f32) void {
    pauseFace(theme.tag("pause", slot), r, icon, label, hint, .label, false, std.math.clamp(1 - fade, 0, 1));
}

fn pauseFace(key: u32, r: rl.Rectangle, icon: theme.Icon, label: [:0]const u8, hint: [:0]const u8, text: kit.Type, primary: bool, a: f32) void {
    const v = theme.view();

    _ = kit.button(key, r, "", .{ .primary = primary }, a);

    const mid = r.y + r.height / 2;
    const inset = kit.rowPad(v);
    const column = kit.iconSize(v);
    const keyed = v.keyed() and hint.len > 0;
    const side = if (keyed) kit.keycapWidth(v, hint) + kit.group(v) else 0;
    const x = r.x + inset + column + kit.gap(v);
    const room = r.x + r.width - inset - side - x;

    theme.icon(icon, r.x + inset + column / 2, mid, @round(@min(column, r.height * 0.6)), theme.fade(kit.cream, a));
    kit.write(text, label, x, mid, room, kit.cream, a);

    if (keyed) _ = kit.keycap(r.x + r.width - inset - kit.keycapWidth(v, hint), mid, hint, a);
}

pub fn gearRect() rl.Rectangle {
    return pauseSlot(1);
}

pub const Leaving = enum { quit, home };

pub const Answer = enum { none, stay, leave };

pub const Confirm = struct {
    what: ?Leaving = null,
    yes: bool = false,
    t: f32 = 0,
    stick_ready: bool = false,

    pub fn ask(c: *Confirm, what: Leaving) void {
        c.* = .{ .what = what };
    }

    pub fn update(c: *Confirm, dt: f32, pad: ?c_int) Answer {
        if (c.what == null) return .none;

        c.t = @min(1, c.t + dt * 7);

        var back = rl.IsKeyPressed(rl.KEY_ESCAPE) or rl.IsKeyPressed(rl.KEY_BACK) or rl.IsKeyPressed(rl.KEY_BACKSPACE);
        var go = rl.IsKeyPressed(rl.KEY_ENTER) or rl.IsKeyPressed(rl.KEY_KP_ENTER) or rl.IsKeyPressed(rl.KEY_SPACE);

        if (rl.IsKeyPressed(rl.KEY_LEFT) or rl.IsKeyPressed(rl.KEY_A)) c.yes = false;
        if (rl.IsKeyPressed(rl.KEY_RIGHT) or rl.IsKeyPressed(rl.KEY_D)) c.yes = true;

        if (pad) |id| {
            const sx = rl.GetGamepadAxisMovement(id, rl.GAMEPAD_AXIS_LEFT_X);

            if (@abs(sx) < 0.3) c.stick_ready = true;

            if (rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_LEFT_FACE_LEFT) or (c.stick_ready and sx < -0.55)) c.yes = false;
            if (rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_LEFT_FACE_RIGHT) or (c.stick_ready and sx > 0.55)) c.yes = true;
            if (rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_RIGHT_FACE_DOWN)) go = true;
            if (rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_RIGHT_FACE_RIGHT) or rl.IsGamepadButtonPressed(id, rl.GAMEPAD_BUTTON_MIDDLE_RIGHT)) back = true;
        }

        const l = confirmLayout();

        if (theme.pointer.moved and theme.pointer.over(l.stay)) c.yes = false;
        if (theme.pointer.moved and theme.pointer.over(l.leave)) c.yes = true;

        if (theme.press(theme.tag("confirm", 0), l.stay)) back = true;

        if (theme.press(theme.tag("confirm", 1), l.leave)) {
            c.yes = true;
            go = true;
        }

        if (back or (go and !c.yes)) {
            c.what = null;

            return .stay;
        }

        return if (go) .leave else .none;
    }

    pub fn draw(c: Confirm, pad: bool) void {
        const what = c.what orelse return;
        const v = theme.view();
        const l = confirmLayout();
        const e = ease(c.t);
        const lift = (1 - e) * 24 * v.u;
        const title: [:0]const u8 = if (what == .quit) "Quit game?" else "Leave match?";
        const accept: [:0]const u8 = if (what == .quit) "Quit" else "Leave";
        const p = shift(l.panel, lift);
        const x = l.stay.x;
        const room = l.leave.x + l.leave.width - x;

        kit.shade(e);
        kit.dialog(p, e);
        kit.write(.section, title, x, l.title + lift, room, kit.cream, e);

        _ = kit.button(theme.tag("confirm", 0), shift(l.stay, lift), "Cancel", .{ .state = if (c.yes) .normal else .selected }, e);
        _ = kit.button(theme.tag("confirm", 1), shift(l.leave, lift), accept, .{ .state = if (c.yes) .selected else .normal, .primary = true }, e);

        if (!v.keyed()) return;

        const keys = [_]kit.Hint{ .{ .key = "Arrows", .label = "Choose" }, .{ .key = "Enter", .label = "Select" }, .{ .key = "Esc", .label = "Cancel" } };
        const buttons = [_]kit.Hint{ .{ .key = "D-pad", .label = "Choose" }, .{ .key = "A", .label = "Select" }, .{ .key = "B", .label = "Cancel" } };
        const items: []const kit.Hint = if (pad) &buttons else &keys;

        kit.hintBar(shift(l.hints, lift), items, e);
    }
};

const ConfirmLayout = struct {
    panel: rl.Rectangle,
    edge: f32,
    title: f32,
    stay: rl.Rectangle,
    leave: rl.Rectangle,
    hints: rl.Rectangle,
};

fn confirmLayout() ConfirmLayout {
    const v = theme.view();
    const inset = kit.pad(v);
    const gap = kit.gap(v);
    const cap = kit.cap(v, .section);
    const bh = kit.control(v, .md);
    const bar_h = kit.hintBarHeight(v);
    const keys_h = if (v.keyed()) bar_h + kit.group(v) else 0;
    const bw = @floor((v.down(@min(v.sp(480), v.width())) - inset * 2 - gap) / 2);
    const wide = bw * 2 + gap;
    const pw = wide + inset * 2;
    const ph = inset * 3 + cap + bh + keys_h;
    const px = @round(v.cx() - pw / 2);
    const py = @round(v.top + (v.height() - ph) / 2);
    const x = px + inset;
    const row = py + inset * 2 + cap;

    return .{
        .panel = .{ .x = px, .y = py, .width = pw, .height = ph },
        .edge = 0,
        .title = py + inset + cap / 2,
        .stay = .{ .x = x, .y = row, .width = bw, .height = bh },
        .leave = .{ .x = x + wide - bw, .y = row, .width = bw, .height = bh },
        .hints = .{ .x = x, .y = row + bh + kit.group(v), .width = wide, .height = bar_h },
    };
}
