const terrain = @import("../terrain.zig");
const props = @import("../props.zig");
pub const api = @import("api.zig");

pub const Def = api.Def;
pub const Mode = api.Mode;
pub const default_cars = api.default_cars;
pub const PlaneSlot = api.PlaneSlot;
pub const Palette = api.Palette;
pub const Scatter = api.Scatter;
pub const Sea = api.Sea;

const all = struct {
    pub const desert = @import("desert.zig");
    pub const islands = @import("islands.zig");
    pub const alpine = @import("alpine.zig");
    pub const coast = @import("coast.zig");
    pub const construction = @import("construction.zig");
    pub const japan = @import("japan.zig");
    pub const forest = @import("forest.zig");
    pub const racing = @import("racing.zig");
    pub const lab = @import("lab.zig");
    pub const scifi = @import("scifi.zig");
    pub const t6 = @import("t6.zig");
    pub const speedway = @import("speedway.zig");
    pub const frostline = @import("frostline.zig");
    pub const mesa = @import("mesa.zig");
    pub const canopy = @import("canopy.zig");
};

pub fn get(m: terrain.Map) ?*const Def {
    switch (m) {
        inline else => |t| {
            const name = @tagName(t);

            if (@hasDecl(all, name)) return &@field(all, name).def;

            return null;
        },
    }
}

pub var stage: ?*const Def = null;

pub fn current() ?*const Def {
    return stage orelse get(terrain.current);
}

pub fn activate() void {
    const d = current() orelse {
        props.local = &.{};

        return;
    };

    props.local = d.props;
}
