const std = @import("std");
const testing = std.testing;

pub const Module = struct {
    magic: [4]u8,
    version: [4]u8,
};

fn parseModule(bytes: []const u8) !Module {
    if (bytes.len < 8) {
        return error.InvalidWasmBinary;
    }

    const magic = bytes[0..4];
    const version = bytes[4..8];

    const expected_magic = [_]u8{ 0x00, 0x61, 0x73, 0x6D };
    if (!std.mem.eql(u8, magic, &expected_magic)) {
        return error.InvalidMagicNumber;
    }

    const expected_version = [_]u8{ 0x01, 0x00, 0x00, 0x00 };
    if (!std.mem.eql(u8, version, &expected_version)) {
        return error.UnsupportedVersion;
    }

    return Module{
        .magic = magic[0..4].*,
        .version = version[0..4].*,
    };
}

test "parse minimal wasm module" {
    const wasm_bytes = @embedFile("../tests/fixtures/module.wasm");

    const module = try parseModule(wasm_bytes);

    try testing.expectEqualSlices(u8, &[_]u8{ 0x00, 0x61, 0x73, 0x6D }, &module.magic);
    try testing.expectEqualSlices(u8, &[_]u8{ 0x01, 0x00, 0x00, 0x00 }, &module.version);
}
