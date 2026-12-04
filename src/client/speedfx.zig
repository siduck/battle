const std = @import("std");

pub const chase_narrow: f32 = 0.3125;

pub const fov_speed: f32 = 24;
pub const fov_exponent: f32 = 0.85;
pub const fov_calm: f32 = 8;
pub const fov_surge: f32 = 6;
pub const fov_dive: f32 = 2.5;
pub const fov_kick: f32 = 5;
pub const fov_in: f32 = 0.25;
pub const fov_out: f32 = 0.8;
pub const fov_wobble: f32 = 8;

pub const back_speed: f32 = 1.2;
pub const back_surge: f32 = 1.3;
pub const back_dive: f32 = 0.6;
pub const back_kick: f32 = 0.7;
pub const low_speed: f32 = 0.5;

pub const lines_from: f32 = 14;
pub const lines_full: f32 = 31;
pub const lines_min: f32 = 60;
pub const lines_max: f32 = 100;
pub const lines_nitro: f32 = 20;
pub const lines_cap = 120;
pub const lines_alpha: f32 = 0.85;
pub const lines_inner: f32 = 0.42;
pub const lines_centre: f32 = 0.36;
pub const lines_reach: f32 = 0.14;
pub const lines_reach_speed: f32 = 0.34;
pub const lines_reach_surge: f32 = 0.18;
pub const lines_width: f32 = 2.2;
pub const lines_side_share: f32 = 0.72;
pub const lines_corner: f32 = 0.38;

pub const wind_count = 40;
pub const wind_from: f32 = 14;
pub const wind_full: f32 = 31;
pub const wind_shutter: f32 = 0.05;
pub const wind_nitro_stretch: f32 = 1.4;
pub const wind_width: f32 = 0.11;
pub const wind_alpha: f32 = 0.75;
pub const wind_near: f32 = 5;
pub const wind_far: f32 = 34;
pub const wind_side_min: f32 = 1.7;
pub const wind_side_max: f32 = 7;
pub const wind_low: f32 = -0.1;
pub const wind_high: f32 = 3.5;
pub const wind_behind: f32 = 3;

pub const shake_base: f32 = 0.012;
pub const shake_speed: f32 = 0.055;
pub const shake_exponent: f32 = 1.5;
pub const shake_surge: f32 = 0.05;
pub const shake_nitro: f32 = 0.05;
pub const shake_kick: f32 = 0.2;
pub const shake_land: f32 = 0.5;
pub const shake_move: f32 = 0.35;
pub const shake_roll: f32 = 0.1;
pub const shake_roll_rate: f32 = 23;
pub const shake_fov_rate: f32 = 9;

pub const kick_fall: f32 = 0.35;
pub const kick_back_fall: f32 = 0.7;
pub const launch_below: f32 = 26;
pub const puff_life: f32 = 1.1;
pub const puff_every: f32 = 0.03;
pub const puff_cap = 28;
pub const puff_alpha: f32 = 0.6;
pub const puff_size: f32 = 1.25;

pub const flame_reach: f32 = 1.4;
pub const flame_root: f32 = 1.25;

pub const wind_audio_from: f32 = 8;
pub const wind_audio_full: f32 = 40;
pub const wind_audio_nitro: f32 = 0.25;
pub const wind_audio_pitch: f32 = 0.7;
pub const wind_audio_pitch_gain: f32 = 0.9;
pub const wind_audio_volume: f32 = 0.7;
pub const wind_audio_curve: f32 = 1.6;

pub fn smoothstep(a: f32, b: f32, x: f32) f32 {
    const t = std.math.clamp((x - a) / (b - a), 0, 1);

    return t * t * (3 - 2 * t);
}

pub fn windLevel(speed: f32, nitro: bool) f32 {
    return @min(1.2, smoothstep(wind_audio_from, wind_audio_full, @abs(speed)) + if (nitro) wind_audio_nitro else 0);
}
