const std = @import("std");
const testing = std.testing;

pub const module = @import("module.zig");

test {
    testing.refAllDecls(@This());
}
