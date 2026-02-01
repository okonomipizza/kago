const std = @import("std");
const testing = std.testing;

pub const DecodeError = error{
    InvalidMagicNumber,
    InvalidVersion,
    InvalidSectionCode,
    InvalidTypes,
    UnexpectedEof,
} || std.mem.Allocator.Error;

/// Wasm module
pub const Module = struct {
    magic: [4]u8,
    version: [4]u8,
    /// Signature of functions
    types: std.ArrayList(FuncTypes),

    pub fn init() Module {
        return .{
            .magic = [4]u8{ 0x00, 0x61, 0x73, 0x6D },
            .version = [4]u8{ 0x01, 0x00, 0x00, 0x00 },
            .types = std.ArrayList(FuncTypes){},
        };
    }

    pub fn deinit(self: *Module, allocator: std.mem.Allocator) void {
        self.types.deinit(allocator);
    }

    pub fn decode(self: *Module, allocator: std.mem.Allocator, bytes: []const u8) DecodeError!void {
        if (bytes.len < 8) {
            return;
        }

        const magic = bytes[0..4];
        const version = bytes[4..8];

        if (!std.mem.eql(u8, magic, &self.magic)) {
            return DecodeError.InvalidMagicNumber;
        }
        if (!std.mem.eql(u8, version, &self.version)) {
            return DecodeError.InvalidVersion;
        }

        if (bytes.len == 8) return;

        var rest = bytes[8..];
        while (rest.len > 0) {
            const result = try parseSectionHeader(rest);
            const section_content = result.rest[0..result.header.size];

            // Update rest pointer to the next section
            // (only update rest here, not in section parsers)
            rest = result.rest[result.header.size..];

            switch (result.header.code) {
                .type => {
                    try self.parseTypes(allocator, section_content);
                },
                else => {
                    // TODO: Handle other sections
                    continue;
                },
            }
        }
    }

    /// Decode a section header from the byte stream.
    /// Returns the parsed header and the remaining bytes after the header.
    fn parseSectionHeader(bytes: []const u8) DecodeError!struct { header: SectionHeader, rest: []const u8 } {
        if (bytes.len < 2)
            return DecodeError.UnexpectedEof;

        const code = try SectionCode.from(bytes[0]);
        const size = bytes[1];

        return .{
            .header = .{ .code = code, .size = size },
            .rest = bytes[2..],
        };
    }

    /// Parse all function type signatures from the Type section
    /// and push them to module.types.
    fn parseTypes(self: *Module, allocator: std.mem.Allocator, bytes: []const u8) DecodeError!void {
        if (bytes.len < 1) return DecodeError.UnexpectedEof;

        // Number of function types contained in the Type section
        const num_types = bytes[0];

        // Section content following the count
        var rest = bytes[1..];

        var i: usize = 0;
        while (i < num_types) : (i += 1) {
            if (rest.len == 0) return DecodeError.UnexpectedEof;
            if (rest[0] != 0x60) return DecodeError.InvalidTypes;

            const result = try FuncTypes.fromBytes(rest[1..]);
            try self.types.append(allocator, result.func_type);
            rest = result.rest;
        }
    }
};

pub const SectionCode = enum(u8) {
    custom = 0x00,
    type = 0x01,
    import = 0x02,
    function = 0x03,
    table = 0x04,
    memory = 0x05,
    global = 0x06,
    @"export" = 0x07,
    start = 0x08,
    element = 0x09,
    code = 0x0a,
    data = 0x0b,

    fn from(code: u8) DecodeError!SectionCode {
        return std.enums.fromInt(SectionCode, code) orelse DecodeError.InvalidSectionCode;
    }
};

pub const SectionHeader = struct {
    code: SectionCode,
    size: u8,
};

/// Signature of functions
pub const FuncTypes = struct {
    /// Number of params
    params: u32,
    /// Number of results
    results: u32,

    fn fromBytes(bytes: []const u8) DecodeError!struct { func_type: FuncTypes, rest: []const u8 } {
        if (bytes.len < 2) {
            return DecodeError.UnexpectedEof;
        }
        const params = bytes[0];
        const results = bytes[1];

        return .{
            .func_type = .{ .params = params, .results = results },
            .rest = bytes[2..],
        };
    }
};

test "parse minimal wasm module" {
    const allocator = testing.allocator;
    const wasm_bytes = @embedFile("./test_fixtures/module.wasm");

    var module = Module.init();
    defer module.deinit(allocator);
    try module.decode(allocator, wasm_bytes);

    try testing.expectEqualSlices(u8, &[_]u8{ 0x00, 0x61, 0x73, 0x6D }, &module.magic);
    try testing.expectEqualSlices(u8, &[_]u8{ 0x01, 0x00, 0x00, 0x00 }, &module.version);
}

test "parse function" {
    const allocator = testing.allocator;
    const wasm_bytes = @embedFile("./test_fixtures/module_func.wasm");

    var module = Module.init();
    defer module.deinit(allocator);
    try module.decode(allocator, wasm_bytes);

    try testing.expectEqual(1, module.types.items.len);
    try testing.expectEqual(0, module.types.items[0].params);
    try testing.expectEqual(0, module.types.items[0].results);
}
