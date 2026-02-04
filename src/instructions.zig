const std = @import("std");
const DecodeError = @import("decode.zig").DecodeError;

// TODO Add rest instructions
pub const Instructions = union(enum) {
    /// Control Instructions
    @"unreachable",
    nop, // no operation
    block,
    loop,
    @"if",
    @"else",
    end,
    br,
    br_if,
    br_table,
    @"return",
    // call: u32,
    // call_indirect: u32,
    /// Parametric Instructions
    drop,
    select,
    /// Variable Instructions
    local_get: u32,
    local_set: u32,
    local_tee: u32,
    global_get: u32,
    global_set: u32,

    /// Numeric Instructions
    i32_const: i32,
    i64_const: i64,
    f32_const: f32,
    f64_const: f64,
    i32_add,
    i32_sub,

    pub fn decode(reader: *std.Io.Reader) DecodeError!Instructions {
        const opcode = try reader.takeByte();

        return switch (opcode) {
            0x00 => .@"unreachable",
            0x01 => .nop,
            0x02 => .block,
            0x03 => .loop,
            0x04 => .@"if",
            0x05 => .@"else",
            0x0b => .end,
            0x0c => .br,
            0x0d => .br_if,
            0x0e => .br_table,
            0x0f => .@"return",
            // 0x10 => .call,
            // 0x11 => .call_indirect,

            0x1a => .drop,
            0x1b => .select,

            0x20 => .{ .local_get = try reader.takeLeb128(u32) },
            0x21 => .{ .local_set = try reader.takeLeb128(u32) },
            0x22 => .{ .local_tee = try reader.takeLeb128(u32) },
            0x23 => .{ .global_get = try reader.takeLeb128(u32) },
            0x24 => .{ .global_set = try reader.takeLeb128(u32) },

            0x41 => .{ .i32_const = try reader.takeLeb128(i32) },
            0x42 => .{ .i64_const = try reader.takeLeb128(i64) },
            0x43 => .{ .f32_const = @bitCast(try reader.takeInt(u32, .little)) },
            0x44 => .{ .f64_const = @bitCast(try reader.takeInt(u64, .little)) },

            0x6a => .i32_add,
            0x6b => .i32_sub,

            else => return DecodeError.InvalidInstructions,
        };
    }
};
