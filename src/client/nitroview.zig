const std = @import("std");
const nitro = @import("nitro.zig");
const rl = @import("raylib");
const rlgl = @import("rlgl");
const shared = @import("shared");
const theme = @import("theme.zig");
const kit = @import("kit.zig");
const game_mod = @import("game.zig");

const Game = game_mod.Game;
const rush = shared.rush;
const race = shared.race;
const Tier = rush.Tier;

pub const Call = enum { knockdown, wrecked, near, air, roll, spin };

const Note = struct { kind: Call = .near, value: f32 = 0, age: f32 = 9 };

const note_cap = 4;
const note_life: f32 = 1.9;

var notes: [note_cap]Note = @splat(.{});
var flash_age: f32 = 9;
pub var gauge_bottom: f32 = 0;
var flash_tier: Tier = .off;
var fill_age: f32 = 9;
var knock_age: f32 = 9;
var clock: f32 = 0;

pub fn reset() void {
    notes = @splat(.{});
    racing = false;
    smear_level = 0;
    speed_level = 0;
    flash_age = 9;
    fill_age = 9;
    knock_age = 9;
}

pub fn activated(t: Tier) void {
    flash_age = 0;
    flash_tier = t;
}

pub fn filled() void {
    fill_age = 0;
}

pub fn callout(kind: Call, value: f32) void {
    if (kind == .knockdown) knock_age = 0;

    for (&notes) |*n| {
        if (n.kind == kind and n.age < note_life) {
            n.value = if (kind == .knockdown) n.value + 1 else value;
            n.age = @min(n.age, 0.12);

            return;
        }
    }

    var oldest: usize = 0;

    for (notes, 0..) |n, i| {
        if (n.age > notes[oldest].age) oldest = i;
    }

    notes[oldest] = .{ .kind = kind, .value = if (kind == .knockdown) 1 else value, .age = 0 };
}

pub fn update(dt: f32) void {
    clock += dt;
    flash_age += dt;
    fill_age += dt;
    tap_age += dt;
    denied_age += dt;
    knock_age += dt;

    for (&notes) |*n| n.age += dt;
}

fn rgb(r: u8, g: u8, b: u8, a: f32) rl.Color {
    return .{ .r = r, .g = g, .b = b, .a = @intFromFloat(std.math.clamp(a, 0, 1) * 255) };
}

fn hue(t: Tier, a: f32) rl.Color {
    return switch (t) {
        .off, .yellow => rgb(255, 196, 36, a),
        .blue => rgb(40, 196, 255, a),
        .orange => rgb(255, 112, 22, a),
        .shock => rgb(232, 44, 240, a),
    };
}

fn pale(t: Tier, a: f32) rl.Color {
    return switch (t) {
        .off, .yellow => rgb(255, 238, 150, a),
        .blue => rgb(190, 244, 255, a),
        .orange => rgb(255, 206, 110, a),
        .shock => rgb(255, 176, 255, a),
    };
}

fn point(x: f32, y: f32) rl.Vector2 {
    return .{ .x = x, .y = y };
}

fn streaks(g: Game, v: theme.View) void {
    const car = g.vehicles[race.player_slot];
    const s = car.rush;

    if (s.wrecked() or (s.tier == .off and speed_level < 0.1)) return;

    const count: usize = switch (s.tier) {
        .off => 14,
        .yellow => 10,
        .blue => 14,
        .orange => 16,
        .shock => 44,
    };
    const strength: f32 = switch (s.tier) {
        .off => 0.16 * speed_level,
        .yellow => 0.2,
        .blue => 0.26,
        .orange => 0.28,
        .shock => 0.6 * smear_level,
    };
    const surge: f32 = if (s.tier == .off) 1 else (1 + 0.8 * @exp(-s.since * 4)) * std.math.clamp(s.since / 0.12, 0, 1);
    const cx = focus_x * v.w;
    const cy = focus_y * v.h;
    const total: f32 = @floatFromInt(count);

    for (0..count) |i| {
        const fi: f32 = @floatFromInt(i);
        const seed = @sin(fi * 12.9898) * 43758.5453;
        const r0 = seed - @floor(seed);
        const seed1 = @sin(fi * 78.233) * 24634.6345;
        const r1 = seed1 - @floor(seed1);
        const ang = (fi + r0) / total * std.math.tau;
        const dx = @cos(ang);
        const dy = @sin(ang);

        if (dy < -0.45) continue;

        const tx = if (dx > 0.001) (v.w - cx) / dx else if (dx < -0.001) -cx / dx else 1e9;
        const ty = if (dy > 0.001) (v.h - cy) / dy else if (dy < -0.001) -cy / dy else 1e9;
        const edge = @min(tx, ty);
        const phase = @mod(clock * (1.6 + r0 * 1.6) + r1 * 7, 1);
        const start = edge * (0.6 + phase * 0.36);
        const len = edge * (0.07 + 0.08 * r1) * @min(surge, 1.4);
        const wide = v.sp(0.8 + r0 * 1.2);
        const a = @min(1, (1 - phase) * phase * 3.4) * strength * @min(surge, 1.3);
        const color = if (s.tier == .off) rgb(255, 250, 244, a) else if (s.tier == .shock) (if (r1 > 0.55) rgb(255, 214, 246, a) else rgb(255, 92, 196, a)) else if (r1 > 0.62) pale(s.tier, a) else hue(s.tier, a);
        const tip = point(cx + dx * start, cy + dy * start);
        const end = cx + dx * (start + len);
        const end_y = cy + dy * (start + len);

        rl.DrawTriangle(tip, point(end - dy * wide, end_y + dx * wide), point(end + dy * wide, end_y - dx * wide), color);
        rl.DrawTriangle(tip, point(end + dy * wide, end_y - dx * wide), point(end - dy * wide, end_y + dx * wide), color);
    }
}

var smear_level: f32 = 0;
var smear_since: f32 = 9;
var speed_level: f32 = 0;
var focus_x: f32 = 0.5;
var focus_y: f32 = 0.42;

const Pass = struct { shader: rl.Shader, aim: c_int, fringe: c_int };
const Flare = struct { shader: rl.Shader, sun: c_int };

const Kind = enum { plain, smear, shock };

var passes: [3][2]?Pass = @splat(@splat(null));
var flare_state: ?Flare = null;

const flare_vs =
    \\#version 330
    \\in vec3 vertexPosition;
    \\in vec2 vertexTexCoord;
    \\in vec4 vertexColor;
    \\uniform mat4 mvp;
    \\out vec2 sp;
    \\out vec4 tint;
    \\void main() {
    \\    sp = vertexTexCoord;
    \\    tint = vertexColor;
    \\    gl_Position = mvp * vec4(vertexPosition, 1.0);
    \\}
;

const pass_vs =
    \\#version 330
    \\in vec3 vertexPosition;
    \\in vec2 vertexTexCoord;
    \\in vec4 vertexColor;
    \\uniform mat4 mvp;
    \\uniform vec2 aim;
    \\out vec2 t0;
    \\out vec2 t1;
    \\out vec3 gain;
    \\out vec3 lift;
    \\out vec4 haze;
    \\void main() {
    \\    vec2 pull = (aim - vertexTexCoord) * vertexPosition.z;
    \\    t0 = vertexTexCoord + pull;
    \\    t1 = vertexTexCoord + pull * 1.16;
    \\    gain = 1.0 + vec3(0.42, 0.27, 0.1) * vertexColor.r;
    \\    lift = vec3(0.145, 0.04, 0.18) * vertexColor.g;
    \\    haze = vec4(vec3(1.0, 0.97, 0.92) * vertexColor.a, 1.0 - vertexColor.a);
    \\    gl_Position = mvp * vec4(vertexPosition.xy, 0.0, 1.0);
    \\}
;

fn passSource(comptime kind: Kind, comptime graded: bool) [:0]const u8 {
    const head =
        \\#version 330
        \\in highp vec2 t0;
        \\in highp vec2 t1;
        \\in vec3 gain;
        \\in vec3 lift;
        \\in vec4 haze;
        \\out vec4 finalColor;
        \\uniform sampler2D texture0;
        \\uniform float fringe;
        \\void main() {
        \\    vec4 a = texture(texture0, t0);
        \\
    ;
    const read = if (kind == .plain)
        \\    vec3 c = a.rgb * a.a;
        \\
    else
        \\    vec3 b = texture(texture0, t1).rgb;
        \\    vec3 c = mix(a.rgb, b, 0.45) * a.a;
        \\
    ;
    const split = if (kind == .shock)
        \\    c.r = mix(c.r, b.r, fringe);
        \\    c.b = mix(c.b, a.b, fringe);
        \\    c = c * gain + lift;
        \\
    else
        "";
    const tone = if (graded)
        \\    c = (c * 1.508 - dot(c, vec3(0.074, 0.2489, 0.0251))) * vec3(1.035, 1.0, 0.9475);
        \\    c = c * (0.7 + c * (0.9 - 0.6 * c));
        \\
    else
        "";
    const tail = if (kind == .shock)
        \\    finalColor = vec4(clamp(c, 0.0, 1.0) * haze.a + haze.rgb, 1.0);
        \\}
    else
        \\    finalColor = vec4(c, 1.0);
        \\}
    ;

    return head ++ read ++ split ++ tone ++ tail;
}

fn passer(kind: Kind, graded: bool) Pass {
    const slot = &passes[@intFromEnum(kind)][@intFromBool(graded)];

    if (slot.*) |p| return p;

    const sh = switch (kind) {
        inline else => |k| switch (graded) {
            inline else => |g| @import("gfx.zig").mediumShader(pass_vs, comptime passSource(k, g)),
        },
    };

    slot.* = .{ .shader = sh, .aim = rl.GetShaderLocation(sh, "aim"), .fringe = rl.GetShaderLocation(sh, "fringe") };

    return slot.*.?;
}

const flare_fs =
    \\#version 330
    \\in vec2 sp;
    \\in vec4 tint;
    \\out vec4 finalColor;
    \\uniform sampler2D texture0;
    \\uniform vec4 sun;
    \\void main() {
    \\    vec2 at = vec2(sun.x, 1.0 - sun.y);
    \\    vec2 o = vec2(sun.z, 0.0);
    \\    vec2 q = vec2(0.0, sun.z);
    \\    vec3 s = texture(texture0, at).rgb + texture(texture0, at + o).rgb + texture(texture0, at - o).rgb + texture(texture0, at + q).rgb;
    \\    float seen = smoothstep(2.6, 3.6, dot(s, vec3(0.3333)));
    \\    vec2 u = sp * 2.0 - 1.0;
    \\    float r = length(u);
    \\    float a = exp(-r * r * 4.0) * (1.0 - smoothstep(0.85, 1.0, r)) + sun.w * exp(-(r - 0.82) * (r - 0.82) * 300.0);
    \\    finalColor = vec4(tint.rgb * a * tint.a * seen, 1.0);
    \\}
;

fn flarer() Flare {
    if (flare_state) |s| return s;

    const sh = @import("gfx.zig").shader(flare_vs, flare_fs);

    flare_state = .{ .shader = sh, .sun = rl.GetShaderLocation(sh, "sun") };

    return flare_state.?;
}

pub fn feed(t: Tier, since: f32, fill: f32, speed: f32, racing_now: bool, dt: f32) void {
    const want: f32 = if (t == .shock) @import("nitrofx.zig").ebbing(fill) * smoothstep(0, 0.25, since) else 0;
    const rate: f32 = if (want > smear_level) 12 else 5;
    const fast: f32 = if (racing_now and nitro.skip & 16384 == 0) smoothstep(90, 200, speed * race_dial) else 0;

    racing = racing_now;
    smear_level += (want - smear_level) * @min(1, dt * rate);
    speed_level += (fast - speed_level) * @min(1, dt * 4);
    smear_since = if (t == .shock) since else smear_since + dt;

    if (smear_level < 0.004) smear_level = 0;
    if (speed_level < 0.004) speed_level = 0;
}

const race_dial: f32 = 3.6 * 1.6;

pub var racing = false;

fn smearing() bool {
    return smear_level > 0 or speed_level > 0;
}

const tall: f32 = 0.8;

fn carBox(g: *const Game, cam: rl.Camera3D, w: f32, h: f32) [4]f32 {
    const car = g.vehicles[race.player_slot];

    if (car.rush.wrecked()) return .{ -2, -2, -2, -2 };

    const s = car.spec();
    const alpha = g.accumulator / shared.movement.dt;
    const pos = car.prev.lerp(car.pos, alpha);
    const fwd = car.forward().scale(s.length * 0.5 + 0.35);
    const side = car.right().scale(s.width * 0.5 + 0.2);
    var lo = [2]f32{ 1, 1 };
    var hi = [2]f32{ 0, 0 };

    for ([_]f32{ -1, 1 }) |a| {
        for ([_]f32{ -1, 1 }) |b| {
            for ([_]f32{ -0.2, s.height + 0.3 }) |up| {
                const p = pos.add(fwd.scale(a)).add(side.scale(b)).add(.{ .y = up });
                const at = rl.GetWorldToScreen(.{ .x = p.x, .y = p.y, .z = p.z }, cam);

                lo = .{ @min(lo[0], at.x / w), @min(lo[1], at.y / h) };
                hi = .{ @max(hi[0], at.x / w), @max(hi[1], at.y / h) };
            }
        }
    }

    return .{ lo[0], lo[1], hi[0], hi[1] };
}

fn quad(x: f32, y: f32, half: f32, w: f32, h: f32, col: [4]u8) void {
    rlgl.rlColor4ub(col[0], col[1], col[2], col[3]);
    rlgl.rlTexCoord2f(0, 0);
    rlgl.rlVertex2f((x - half) * w, y * h - half * w);
    rlgl.rlTexCoord2f(0, 1);
    rlgl.rlVertex2f((x - half) * w, y * h + half * w);
    rlgl.rlTexCoord2f(1, 1);
    rlgl.rlVertex2f((x + half) * w, y * h + half * w);
    rlgl.rlTexCoord2f(1, 0);
    rlgl.rlVertex2f((x + half) * w, y * h - half * w);
}

fn flare(scene: rl.Texture2D, cam: rl.Camera3D, sun: shared.math.Vec3, w: f32, h: f32) void {
    const look = shared.math.Vec3{ .x = cam.target.x - cam.position.x, .y = cam.target.y - cam.position.y, .z = cam.target.z - cam.position.z };

    if (look.normalize().dot(sun) < 0.3 or nitro.skip & 32768 != 0) return;

    const far = rl.Vector3{ .x = cam.position.x + sun.x * 500, .y = cam.position.y + sun.y * 500, .z = cam.position.z + sun.z * 500 };
    const at = rl.GetWorldToScreen(far, cam);
    const x = at.x / w;
    const y = at.y / h;

    if (x < -0.1 or x > 1.1 or y < -0.1 or y > 1.1) return;

    const edge = std.math.clamp(@min(@min(x, 1 - x), @min(y, 1 - y)) * 6 + 0.4, 0, 1);
    const fl = flarer();
    const values = [4]f32{ std.math.clamp(x, 0.01, 0.99), std.math.clamp(y, 0.01, 0.99), 0.006, 0 };
    const ghosts = [_]struct { t: f32, size: f32, col: [4]u8 }{
        .{ .t = 0, .size = 0.2, .col = .{ 255, 236, 200, 110 } },
        .{ .t = 0.45, .size = 0.025, .col = .{ 255, 170, 90, 60 } },
        .{ .t = 0.8, .size = 0.05, .col = .{ 150, 255, 170, 40 } },
        .{ .t = 1.25, .size = 0.035, .col = .{ 120, 170, 255, 50 } },
        .{ .t = 1.6, .size = 0.09, .col = .{ 210, 140, 255, 30 } },
    };

    rl.SetShaderValue(fl.shader, fl.sun, &values, rl.SHADER_UNIFORM_VEC4);
    rl.BeginShaderMode(fl.shader);
    rl.BeginBlendMode(rl.BLEND_ADDITIVE);
    rlgl.rlSetTexture(scene.id);
    rlgl.rlBegin(rlgl.RL_QUADS);

    for (ghosts) |gh| {
        const a: u8 = @intFromFloat(@as(f32, @floatFromInt(gh.col[3])) * edge);

        quad(x + (0.5 - x) * 2 * gh.t, y + (0.5 - y) * 2 * gh.t, gh.size, w, h, .{ gh.col[0], gh.col[1], gh.col[2], a });
    }

    rlgl.rlEnd();
    rlgl.rlSetTexture(0);
    rl.EndBlendMode();
    rl.EndShaderMode();
}

const grid_x = 32;
const grid_y = 18;
const smear_inner: f32 = 0.08;
const smear_outer: f32 = 0.55;
const smear_pull: f32 = 0.21;

const Node = struct { x: f32, y: f32, spread: f32, reach: f32, side: f32, rim: f32, haze: f32 };

const Field = struct { focus: [2]f32, box: [4]f32, level: f32, shock: f32, haze: f32, fringe: f32 };

fn node(f: Field, x: f32, y: f32) Node {
    const d = std.math.hypot(x - f.focus[0], (y - f.focus[1]) * tall);
    const mid = [2]f32{ (f.box[0] + f.box[2]) * 0.5, (f.box[1] + f.box[3]) * 0.5 };
    const half = [2]f32{ @max((f.box[2] - f.box[0]) * 0.62, 0.01), @max((f.box[3] - f.box[1]) * 0.62, 0.01) };
    const keep = smoothstep(1.0, 1.8, std.math.hypot((x - mid[0]) / half[0], (y - mid[1]) / half[1]));
    const u = @max(0, (d - smear_inner) / (smear_outer - smear_inner));
    const reach = f.level * @min(if (u < 1) u * u else 2 * u - 1, 1.25) * keep * smear_pull;
    const spread = reach / @max(d, 0.05);
    const side = smoothstep(0.16, 0.5, @abs(x - 0.5)) * keep * f.shock;

    return .{
        .x = x,
        .y = y,
        .spread = spread,
        .reach = reach,
        .side = side,
        .rim = smoothstep(0.42, 0.75, d) * f.shock,
        .haze = std.math.clamp(f.haze * (0.35 + 0.65 * smoothstep(0, 0.5, d)), 0, 0.8),
    };
}

fn kindOf(nodes: [4]Node, hazy: bool) Kind {
    var tinted = hazy;
    var moved = false;

    for (nodes) |n| {
        if (n.rim > 0.01 or n.side > 0.025) tinted = true;
        if (n.reach > 0.002) moved = true;
    }

    return if (tinted) .shock else if (moved) .smear else .plain;
}

fn corner(n: Node, w: f32, h: f32) void {
    rlgl.rlColor4ub(@intFromFloat(@min(n.side, 1) * 255), @intFromFloat(@min(n.rim, 1) * 255), 0, @intFromFloat(n.haze * 255));
    rlgl.rlTexCoord2f(n.x, 1 - n.y);
    rlgl.rlVertex3f(n.x * w, n.y * h, n.spread);
}

fn flat(x: f32, y: f32) Node {
    return .{ .x = x, .y = y, .spread = 0, .reach = 0, .side = 0, .rim = 0, .haze = 0 };
}

fn screen(scene: rl.Texture2D, f: Field, graded: bool, w: f32, h: f32) void {
    var nodes: [grid_y + 1][grid_x + 1]Node = undefined;
    var kinds: [grid_y][grid_x]Kind = @splat(@splat(.plain));
    const moving = f.level > 0 or f.shock > 0 or f.haze > 0;

    if (moving) {
        for (&nodes, 0..) |*row, j| {
            for (row, 0..) |*n, i| n.* = node(f, @as(f32, @floatFromInt(i)) / grid_x, @as(f32, @floatFromInt(j)) / grid_y);
        }

        for (&kinds, 0..) |*row, j| {
            for (row, 0..) |*k, i| k.* = kindOf(.{ nodes[j][i], nodes[j + 1][i], nodes[j + 1][i + 1], nodes[j][i + 1] }, f.haze > 0.003);
        }
    }

    rlgl.rlDrawRenderBatchActive();
    rlgl.rlDisableColorBlend();

    for ([_]Kind{ .plain, .smear, .shock }) |kind| {
        const p = passer(kind, graded);

        const aim = [2]f32{ f.focus[0], 1 - f.focus[1] };

        rl.SetShaderValue(p.shader, p.aim, &aim, rl.SHADER_UNIFORM_VEC2);

        if (kind == .shock) rl.SetShaderValue(p.shader, p.fringe, &f.fringe, rl.SHADER_UNIFORM_FLOAT);

        rl.BeginShaderMode(p.shader);
        rlgl.rlSetTexture(scene.id);
        rlgl.rlBegin(rlgl.RL_QUADS);

        for (0..grid_y) |j| {
            var i: usize = 0;

            while (i < grid_x) : (i += 1) {
                if (kinds[j][i] != kind) continue;

                _ = rlgl.rlCheckRenderBatchLimit(4);

                if (kind != .plain) {
                    for ([_]Node{ nodes[j][i], nodes[j + 1][i], nodes[j + 1][i + 1], nodes[j][i + 1] }) |n| corner(n, w, h);

                    continue;
                }

                const first = i;

                while (i + 1 < grid_x and kinds[j][i + 1] == .plain) i += 1;

                const left = @as(f32, @floatFromInt(first)) / grid_x;
                const right = @as(f32, @floatFromInt(i + 1)) / grid_x;
                const top = @as(f32, @floatFromInt(j)) / grid_y;
                const low = @as(f32, @floatFromInt(j + 1)) / grid_y;

                for ([_]Node{ flat(left, top), flat(left, low), flat(right, low), flat(right, top) }) |n| corner(n, w, h);
            }
        }

        rlgl.rlEnd();
        rlgl.rlSetTexture(0);
        rl.EndShaderMode();
    }

    rlgl.rlDrawRenderBatchActive();
    rlgl.rlEnableColorBlend();
}

pub fn blit(scene: rl.Texture2D, cam: rl.Camera3D, g: *const Game, sun: shared.math.Vec3) bool {
    if (!g.racing) {
        racing = false;

        return false;
    }

    const w: f32 = @floatFromInt(rl.GetScreenWidth());
    const h: f32 = @floatFromInt(rl.GetScreenHeight());
    const active = nitro.skip & 8192 == 0;

    if (active) {
        const ahead = rl.Vector3{ .x = cam.position.x + (cam.target.x - cam.position.x) * 400, .y = cam.position.y + (cam.target.y - cam.position.y) * 400, .z = cam.position.z + (cam.target.z - cam.position.z) * 400 };
        const vp = rl.GetWorldToScreen(ahead, cam);

        focus_x = std.math.clamp(vp.x / w, 0.3, 0.7);
        focus_y = std.math.clamp(vp.y / h, 0.25, 0.6);

        const punch = nitro.shockPulse();
        const since = smear_since;
        const level = if (nitro.skip & 16384 != 0) 0 else @max(smear_level * (0.72 + 0.28 * punch), speed_level * 0.85);
        const shock = if (nitro.skip & 16384 != 0) 0 else smear_level * (0.15 + 0.85 * punch);
        const fringe = if (since < 0.45 and shock > 0) smoothstep(0, 0.15, since) * (1 - since / 0.45) else 0;
        const field = Field{
            .focus = .{ focus_x, focus_y },
            .box = if (level > 0) carBox(g, cam, w, h) else .{ -2, -2, -2, -2 },
            .level = level,
            .shock = shock,
            .haze = if (nitro.skip & 16384 != 0) 0 else smoothstep(0, 0.2, since) * (1 - smoothstep(0.3, 0.9, since)) * 0.2 * smear_level,
            .fringe = fringe,
        };

        screen(scene, field, shared.terrain.current == .t6 and nitro.skip & 65536 == 0, w, h);
    } else {
        const src = rl.Rectangle{ .x = 0, .y = 0, .width = @floatFromInt(scene.width), .height = @floatFromInt(-scene.height) };

        rl.DrawTexturePro(scene, src, .{ .x = 0, .y = 0, .width = w, .height = h }, .{}, 0, rl.WHITE);
    }

    flare(scene, cam, sun, w, h);

    return true;
}

fn smoothstep(a: f32, b: f32, x: f32) f32 {
    const t = std.math.clamp((x - a) / (b - a), 0, 1);

    return t * t * (3 - 2 * t);
}

var sheet: ?rl.Texture2D = null;
var seen_taps: u8 = 0;
var seen_denied: u8 = 0;
var tap_age: f32 = 9;
var denied_age: f32 = 9;

const sheet_w = 160;
const sheet_h = 32;

fn texture() rl.Texture2D {
    if (sheet) |t| return t;

    var pixels: [sheet_w * sheet_h]rl.Color = undefined;

    for (0..sheet_h) |y| {
        for (0..sheet_w) |x| {
            const v = (@as(f32, @floatFromInt(y)) + 0.5) / sheet_h * 2 - 1;
            const a: f32 = if (x < 128) glow: {
                const u = (@as(f32, @floatFromInt(x)) + 0.5) / 128;
                const ends = std.math.clamp(@min(u, 1 - u) / 0.09, 0, 1);

                break :glow @exp(-v * v * 5.5) * ends * ends * (1 - v * v);
            } else blob: {
                const u = (@as(f32, @floatFromInt(x - 128)) + 0.5) / 32 * 2 - 1;

                break :blob std.math.clamp(1 - u * u, 0, 1) * std.math.clamp(1 - u * u, 0, 1) * (1 - v * v * 0.5);
            };

            pixels[y * sheet_w + x] = .{ .r = 255, .g = 255, .b = 255, .a = @intFromFloat(std.math.clamp(a, 0, 1) * 255) };
        }
    }

    const image: rl.Image = .{ .data = &pixels, .width = sheet_w, .height = sheet_h, .mipmaps = 1, .format = rl.PIXELFORMAT_UNCOMPRESSED_R8G8B8A8 };
    const t = rl.LoadTextureFromImage(image);

    rl.SetTextureFilter(t, rl.TEXTURE_FILTER_BILINEAR);
    rl.SetTextureWrap(t, rl.TEXTURE_WRAP_CLAMP);
    sheet = t;

    return t;
}

fn halo(x: f32, y: f32, w: f32, h: f32, color: rl.Color) void {
    rl.DrawTexturePro(texture(), .{ .x = 0, .y = 0, .width = 128, .height = sheet_h }, .{ .x = x, .y = y, .width = w, .height = h }, .{}, 0, color);
}

fn sweep(x0: f32, x1: f32, at: f32, wide: f32, y: f32, h: f32, color: rl.Color) void {
    const left = @max(x0, at - wide / 2);
    const right = @min(x1, at + wide / 2);

    if (right - left < 0.5) return;

    const k = 32 / wide;

    rl.DrawTexturePro(texture(), .{ .x = 128 + (left - (at - wide / 2)) * k, .y = 0, .width = (right - left) * k, .height = sheet_h }, .{ .x = left, .y = y, .width = right - left, .height = h }, .{}, 0, color);
}

fn bar(x: f32, y: f32, w: f32, h: f32, color: rl.Color) void {
    if (w <= 0) return;

    rl.DrawRectangleRec(.{ .x = x, .y = y, .width = w, .height = h }, color);
}

fn flicker(x0: f32, x1: f32, y: f32, amp: f32, thick: f32, color: rl.Color) void {
    if (x1 - x0 < 4) return;

    const step = @floor(clock * 22);
    const parts: usize = 22;
    var last = point(x0, y);

    for (1..parts + 1) |i| {
        const k = @as(f32, @floatFromInt(i)) / parts;
        const n = @sin((step * 13.1 + @as(f32, @floatFromInt(i))) * 91.7) * 4375.5;
        const jag = (n - @floor(n) - 0.5) * 2 * amp * @sin(k * std.math.pi);
        const next = point(x0 + (x1 - x0) * k, y + jag);

        rl.DrawLineEx(last, next, thick, color);
        last = next;
    }
}

pub fn gauge(g: Game, left: rl.Rectangle, right: rl.Rectangle) void {
    if (nitro.skip & 64 != 0) return;

    const v = theme.view();
    const car = g.vehicles[race.player_slot];
    const s = car.rush;
    const fill = std.math.clamp(car.nitro, 0, 1);
    const full = fill >= rush.shock_need and s.tier == .off;
    const lit = s.perfectReady(car.nitro);
    const active = s.tier != .off;
    const pulse = 0.5 + 0.5 * @sin(clock * 9);

    if (s.taps != seen_taps) tap_age = 0;
    if (s.denied != seen_denied) denied_age = 0;

    seen_taps = s.taps;
    seen_denied = s.denied;

    const lo = left.x + left.width + v.sp(14);
    const hi = right.x - v.sp(14);
    const fits = hi - lo >= v.sp(290);
    const w = @round(if (fits) @min(v.sp(430), hi - lo) else v.sp(430));
    const h = left.height;
    const x = @round(if (fits) std.math.clamp(v.cx() - w / 2, lo, hi - w) else v.cx() - w / 2);
    const y = @round(if (fits) left.y else @max(left.y + left.height, right.y + right.height) + v.sp(10));

    gauge_bottom = y + h;
    const tone: Tier = if (active) s.tier else if (full) .shock else .yellow;
    const pad = v.sp(16);
    const tx = x + pad;
    const tw = w - pad * 2;
    const th = @max(4, @round(v.sp(8)));
    const ty = @round(y + h * 0.65 - th / 2);
    const end = tx + tw * fill;
    const px = @max(1, @round(v.sp(1.2)));

    theme.round(.{ .x = x, .y = y, .width = w, .height = h }, v.sp(12), theme.fade(kit.navy, 0.66));

    if (active or full) {
        const strength: f32 = if (s.tier == .shock or full) 0.5 + 0.28 * pulse else 0.46;

        halo(tx - th, ty - th * 1.5, @max(th * 3, end - tx + th * 2), th * 4, hue(tone, strength));
    }

    bar(tx, ty, tw, th, theme.fade(kit.dusk, 0.72));
    bar(tx, ty + th, tw, px, rgb(255, 255, 255, 0.1));

    const charging = s.tier == .yellow and s.tap_full and s.since < rush.tap_window;
    const body = if (charging) theme.mix(pale(.shock, 1), hue(.shock, 1), s.since / rush.tap_window) else if (lit) rgb(46, 176, 245, 1) else if (active or full) hue(tone, 1) else rgb(214, 166, 74, 1);

    if (fill > 0.002) {
        rl.DrawRectangleGradientH(@intFromFloat(tx), @intFromFloat(ty), @intFromFloat(@round(end - tx)), @intFromFloat(th), theme.mix(body, kit.navy, 0.42), body);
        bar(tx, ty, end - tx, px, theme.fade(pale(if (lit) .blue else tone, 1), 0.6));
    }

    if (fill > 0.03 and (active or full or s.idle < 0.2)) {
        const speed: f32 = switch (s.tier) {
            .off => 0.55,
            .yellow => 0.9,
            .blue => 1.25,
            .orange => 1.6,
            .shock => 2.1,
        };

        for (0..2) |k| {
            const at = tx + @mod(clock * speed + @as(f32, @floatFromInt(k)) * 0.5, 1) * (end - tx);

            sweep(tx, end, at, v.sp(58), ty, th, theme.fade(pale(tone, 1), if (active) 0.75 else 0.4));
        }
    }

    var tick: usize = 1;

    while (tick < 20) : (tick += 1) {
        const at = @round(tx + tw * @as(f32, @floatFromInt(tick)) / 20);

        bar(at, ty, px, th, theme.fade(kit.navy, 0.78));
    }

    for (0..5) |k| {
        const at = @round(tx + (tw - px) * @as(f32, @floatFromInt(k)) / 4);

        bar(at, ty + th + v.sp(3), px, v.sp(3), theme.fade(kit.muted, 0.55));
    }

    if (s.tier == .yellow and s.zone_hi > 0) {
        const a = @round(tx + tw * @max(0, s.zone_lo));
        const b = @round(tx + tw * s.zone_hi);
        const blue = rgb(90, 214, 255, if (lit) 0.75 + 0.25 * pulse else 0.95);

        bar(a, ty, b - a, th, rgb(60, 190, 255, if (lit) 0.18 else 0.34));

        for ([_]f32{ a, b }) |at| bar(at - px / 2, ty - v.sp(5), px * 1.5, th + v.sp(10), blue);

        bar(a, ty - v.sp(5), b - a, px, blue);

        if (lit) halo(a - th, ty - th, b - a + th * 2, th * 3, rgb(70, 200, 255, 0.35 + 0.3 * pulse));
    }

    if (active and fill > 0.01) bar(end - px, ty - v.sp(3), px * 2, th + v.sp(6), rgb(255, 255, 255, 0.95));

    bar(tx + tw, ty - v.sp(4), px * 1.5, th + v.sp(8), if (full or s.tier == .shock) pale(.shock, 1) else theme.fade(kit.muted, 0.8));

    if (full or s.tier == .shock) {
        flicker(tx, @max(end, tx + v.sp(30)), ty + th / 2, th * 0.85, px, pale(.shock, 0.8));
    } else if (active and s.tier != .yellow) {
        flicker(@max(tx, end - v.sp(70)), end, ty + th / 2, th * 0.6, px, pale(tone, 0.7));
    }

    if (fill_age < 0.4) bar(tx, ty, end - tx, th, rgb(170, 232, 255, 0.8 * (1 - fill_age / 0.4)));
    if (tap_age < 0.16) bar(x + v.sp(12), y + h - px * 2, w - v.sp(24), px * 2, theme.fade(pale(tone, 1), 1 - tap_age / 0.16));
    if (denied_age < 0.35) {
        const red = theme.fade(kit.red, 1 - denied_age / 0.35);

        bar(tx, ty - px * 2, tw, px, red);
        bar(tx, ty + th + px, tw, px, red);
        bar(tx - px * 2, ty - px * 2, px, th + px * 4, red);
        bar(tx + tw + px, ty - px * 2, px, th + px * 4, red);
    }

    var buf: [16]u8 = undefined;
    const text: [:0]const u8 = switch (s.tier) {
        .off => if (full) "DOUBLE TAP" else std.fmt.bufPrintSentinel(&buf, "{d}%", .{@as(u32, @intFromFloat(fill * 100))}, 0) catch "",
        .yellow => if (lit) "TAP NOW" else "BOOST",
        .blue => "PERFECT",
        .orange => "SUPER",
        .shock => "SHOCKWAVE",
    };
    const label: [:0]const u8 = if (full) "SHOCKWAVE" else "NITRO";
    const ink = if (lit) rgb(150, 232, 255, 0.7 + 0.3 * pulse) else if (full) pale(.shock, 0.72 + 0.28 * pulse) else if (active) pale(s.tier, 1) else kit.cream;
    const mid = y + h * 0.31;
    const beat: f32 = if (active and s.since < 0.2) 1 + (1 - s.since / 0.2) * 0.22 else 1;

    theme.write(theme.body, label, tx, mid, v.fs(17), theme.fade(kit.muted, 0.95));
    theme.writeRight(theme.heavy, text, tx + tw, mid, v.fs(20) * beat, ink);
}

fn calls(v: theme.View) void {
    var row: f32 = 0;
    var buf: [48]u8 = undefined;

    for (notes) |n| {
        if (n.age >= note_life) continue;

        const text: [:0]const u8 = switch (n.kind) {
            .knockdown => if (n.value > 1) (std.fmt.bufPrintSentinel(&buf, "KNOCKDOWN  x{d}", .{@as(u32, @intFromFloat(n.value))}, 0) catch "KNOCKDOWN") else "KNOCKDOWN",
            .wrecked => "WRECKED",
            .near => "NEAR MISS",
            .air => std.fmt.bufPrintSentinel(&buf, "AIR TIME  {d:.1} s", .{n.value}, 0) catch "AIR TIME",
            .roll => if (n.value > 1) (std.fmt.bufPrintSentinel(&buf, "BARREL ROLL  x{d}", .{@as(u32, @intFromFloat(n.value))}, 0) catch "BARREL ROLL") else "BARREL ROLL",
            .spin => "360 SPIN",
        };
        const accent = switch (n.kind) {
            .knockdown => hue(.shock, 1),
            .wrecked => kit.red,
            .near => kit.yellow,
            .air => hue(.blue, 1),
            .roll => hue(.orange, 1),
            .spin => kit.yellow,
        };
        const in = std.math.clamp(n.age / 0.14, 0, 1);
        const out = std.math.clamp((note_life - n.age) / 0.3, 0, 1);
        const size = v.fs(22);
        const wide = theme.measure(theme.heavy, text, size) + v.sp(36);
        const height = v.sp(38);
        const x = v.right - wide + (1 - in * (2 - in)) * v.sp(90);
        const y = @round(v.h * 0.3 + row * (height + v.sp(8)));

        theme.round(.{ .x = x, .y = y, .width = wide, .height = height }, v.sp(10), theme.fade(kit.navy, 0.66 * out * in));
        bar(x + wide - v.sp(7), y + v.sp(8), v.sp(3), height - v.sp(16), theme.fade(accent, out * in));
        theme.writeRight(theme.heavy, text, x + wide - v.sp(18), y + height / 2, size, theme.fade(kit.cream, out * in));

        if (n.age < 0.25) halo(x - v.sp(6), y - v.sp(6), wide + v.sp(12), height + v.sp(12), theme.fade(accent, 0.55 * (1 - n.age / 0.25)));

        row += 1;
    }

    if (knock_age < 1.1) {
        const grow = 1 + 0.7 * @exp(-knock_age * 14);
        const a = std.math.clamp((1.1 - knock_age) / 0.3, 0, 1);
        const y = v.h * 0.27;
        const half = v.sp(230) * std.math.clamp(knock_age / 0.12, 0, 1);

        halo(v.cx() - half, y - v.sp(6), half * 2, v.sp(12), hue(.shock, a));
        bar(v.cx() - half * 0.7, y, half * 1.4, v.sp(2), theme.fade(pale(.shock, 1), a));
        halo(v.cx() - half, y + v.sp(44), half * 2, v.sp(12), hue(.shock, a));
        bar(v.cx() - half * 0.7, y + v.sp(50), half * 1.4, v.sp(2), theme.fade(pale(.shock, 1), a));
        theme.center(theme.heavy, "KNOCKDOWN", v.cx() + v.sp(3), y + v.sp(26), v.fs(46) * grow, theme.fade(hue(.shock, 1), a));
        theme.center(theme.heavy, "KNOCKDOWN", v.cx(), y + v.sp(23), v.fs(46) * grow, theme.fade(kit.cream, a));
    }
}

pub fn under(g: Game) void {
    const v = theme.view();

    if (g.race.phase == .results or nitro.skip & 64 != 0) return;

    streaks(g, v);
    calls(v);
}
