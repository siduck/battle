const settled: f32 = 0.995;
const patience: f32 = 0.25;
const give_up: f32 = 0.6;
const follow: f32 = 0.14;

pub const Gun = struct {
    equipped: bool = false,
    blocked: bool = false,
    key: u16 = 0,
    ads: f32 = 0,
    wait: f32 = 0,
};

pub const Pull = struct {
    aim: bool = false,
    fire: bool = false,
};

const Stage = enum { off, held, firing, after };

pub const Trigger = struct {
    stage: Stage = .off,
    finger: i32 = 0,
    key: u16 = 0,
    t: f32 = 0,

    pub fn press(s: *Trigger, gun: Gun, finger: i32) void {
        if (gun.blocked or s.stage == .held or s.stage == .firing) return;

        s.* = .{ .stage = .held, .finger = finger, .key = gun.key };
    }

    pub fn step(s: *Trigger, gun: Gun, holding: bool, dt: f32) Pull {
        if (s.stage == .off) return .{};

        if (!gun.equipped or gun.blocked or gun.key != s.key) return s.drop();

        if (s.stage == .held) {
            if (holding) return .{ .aim = true };

            if (gun.wait > patience) return s.drop();

            s.stage = .firing;
        }

        s.t += dt;

        if (s.stage == .firing) {
            if (s.t > give_up) return s.drop();

            if (gun.ads < settled or gun.wait > 0) return .{ .aim = true };

            s.stage = .after;
            s.t = 0;

            return .{ .aim = true, .fire = true };
        }

        if (s.t >= follow) return s.drop();

        return .{ .aim = true };
    }

    pub fn drop(s: *Trigger) Pull {
        s.* = .{};

        return .{};
    }
};
