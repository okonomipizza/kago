const std = @import("std");
const testing = std.testing;
const DecodeError = @import("decode.zig").DecodeError;
const Instructions = @import("instructions.zig").Instructions;

/// Local variable declaration in function code
pub const LocalDecl = struct {
    /// Number of locals of this type
    count: u32,
    /// Type of the locals
    type: ValueTypes,
};

/// Function code body
pub const FunctionCode = struct {
    /// Local variable declarations
    locals: std.ArrayList(LocalDecl),
    /// Instruction sequence
    instructions: std.ArrayList(Instructions),

    pub fn deinit(self: *FunctionCode, allocator: std.mem.Allocator) void {
        self.locals.deinit(allocator);
        self.instructions.deinit(allocator);
    }
};

/// WebAssembly module representation
pub const Module = struct {
    // Magic
    magic: [4]u8,
    // Version
    version: [4]u8,
    /// Function type signatures from Type section
    types: std.ArrayList(FuncTypes),
    /// Function type indices from Function section
    functions: std.ArrayList(u32),
    /// Function code bodies from Code section
    codes: std.ArrayList(FunctionCode),
    /// Exports
    exports: std.ArrayList(Export),

    /// Initialize an empty module with default magic and version
    pub fn init() Module {
        return .{
            .magic = [4]u8{ 0x00, 0x61, 0x73, 0x6D },
            .version = [4]u8{ 0x01, 0x00, 0x00, 0x00 },
            .types = .{},
            .functions = .{},
            .codes = .{},
            .exports = .{},
        };
    }

    /// Release all allocated memory
    pub fn deinit(self: *Module, allocator: std.mem.Allocator) void {
        for (self.types.items) |*item| {
            item.deinit(allocator);
        }
        self.types.deinit(allocator);
        self.functions.deinit(allocator);
        for (self.codes.items) |*code| {
            code.deinit(allocator);
        }
        self.codes.deinit(allocator);
        for (self.exports.items) |*item| {
            item.deinit(allocator);
        }
        self.exports.deinit(allocator);
    }

    /// Decode a WebAssembly binary into this module
    pub fn decode(self: *Module, allocator: std.mem.Allocator, bytes: []const u8) DecodeError!void {
        var reader = std.Io.Reader.fixed(bytes);

        const magic = try reader.takeArray(4);
        if (!std.mem.eql(u8, magic, &self.magic)) {
            return DecodeError.InvalidMagicNumber;
        }

        const version = try reader.takeArray(4);
        if (!std.mem.eql(u8, version, &self.version)) {
            return DecodeError.InvalidVersion;
        }

        while (reader.peekByte()) |_| {
            const section_header = try parseSectionHeader(&reader);
            const section_content = try reader.take(@as(usize, section_header.size));

            switch (section_header.code) {
                .type => {
                    try self.parseTypes(allocator, section_content);
                },
                .function => {
                    try self.parseFunction(allocator, section_content);
                },
                .@"export" => {
                    try self.parseExport(allocator, section_content);
                },
                .code => {
                    try self.parseCode(allocator, section_content);
                },
                else => {
                    // TODO: Handle other sections
                    continue;
                },
            }
        } else |err| switch (err) {
            std.Io.Reader.Error.EndOfStream => {},
            else => return err,
        }
    }

    // Decode a section header from the byte stream.
    // Returns the parsed header and the remaining bytes after the header.
    fn parseSectionHeader(reader: *std.Io.Reader) DecodeError!SectionHeader {
        const code = try SectionCode.from(try reader.takeByte());
        const size = try reader.takeLeb128(u32);

        return .{ .code = code, .size = size };
    }

    // Parse all function type signatures from the Type section
    // and push them to module.types.
    fn parseTypes(self: *Module, allocator: std.mem.Allocator, bytes: []const u8) DecodeError!void {
        var reader = std.Io.Reader.fixed(bytes);

        // Number of function types contained in the Type section
        const num_types = try reader.takeLeb128(u32);

        for (0..num_types) |_| {
            const func_code = try reader.takeByte();
            if (func_code != 0x60) return DecodeError.InvalidTypes;

            const func_type = try FuncTypes.fromBytes(allocator, &reader);
            try self.types.append(allocator, func_type);
        }
    }

    // Parse Function section
    fn parseFunction(self: *Module, allocator: std.mem.Allocator, bytes: []const u8) DecodeError!void {
        var reader = std.Io.Reader.fixed(bytes);

        const num_funcs = try reader.takeLeb128(u32);

        for (0..num_funcs) |_| {
            const idx = try reader.takeLeb128(u32);
            try self.functions.append(allocator, idx);
        }
    }

    // Parse Export section
    fn parseExport(self: *Module, allocator: std.mem.Allocator, bytes: []const u8) DecodeError!void {
        var reader = std.Io.Reader.fixed(bytes);

        const num_exports = try reader.takeLeb128(u32);

        for (0..num_exports) |_| {
            const name_len = try reader.takeLeb128(u32);
            const name = try allocator.alloc(u8, name_len);
            errdefer allocator.free(name);
            try reader.readSliceAll(name);

            const kind = try reader.takeByte();
            const index = try reader.takeLeb128(u32);
            const desc: ExportsDesc = try ExportsDesc.fromByte(kind, index);

            try self.exports.append(allocator, .{
                .name = name,
                .desc = desc,
            });
        }
    }

    // Parse Code section
    // Sets of instrunctions for each function
    fn parseCode(self: *Module, allocator: std.mem.Allocator, bytes: []const u8) DecodeError!void {
        var reader = std.Io.Reader.fixed(bytes);

        const num_funcs = try reader.takeLeb128(u32);

        for (0..num_funcs) |_| {
            // TODO thread ?
            const body_size = try reader.takeLeb128(u32);
            _ = body_size;

            const local_decl_count = try reader.takeLeb128(u32);

            var func_code = FunctionCode{
                .locals = std.ArrayList(LocalDecl){},
                .instructions = std.ArrayList(Instructions){},
            };
            errdefer func_code.deinit(allocator);

            for (0..local_decl_count) |_| {
                const count = try reader.takeLeb128(u32);
                const type_code = try reader.takeByte();
                const val_type = try ValueTypes.from(type_code);
                try func_code.locals.append(allocator, .{
                    .count = count,
                    .type = val_type,
                });
            }

            while (true) {
                const inst = try Instructions.decode(&reader);
                const is_end = (inst == .end);
                try func_code.instructions.append(allocator, inst);
                if (is_end) break;
            }

            try self.codes.append(allocator, func_code);
        }
    }
};

/// Function type signature (params -> results)
pub const FuncTypes = struct {
    /// Parameter types
    params: std.ArrayList(ValueTypes),
    /// Result types
    results: std.ArrayList(ValueTypes),

    fn fromBytes(allocator: std.mem.Allocator, reader: *std.Io.Reader) DecodeError!FuncTypes {
        var func_types = FuncTypes{
            .params = std.ArrayList(ValueTypes){},
            .results = std.ArrayList(ValueTypes){},
        };
        errdefer {
            func_types.params.deinit(allocator);
            func_types.results.deinit(allocator);
        }

        const num_params = try reader.takeLeb128(u32);
        for (0..num_params) |_| {
            const val_type_code = try reader.takeByte();
            const val_type = try ValueTypes.from(val_type_code);
            try func_types.params.append(allocator, val_type);
        }

        const num_results = try reader.takeLeb128(u32);
        for (0..num_results) |_| {
            const res_type_code = try reader.takeByte();
            const result_type = try ValueTypes.from(res_type_code);
            try func_types.results.append(allocator, result_type);
        }

        return func_types;
    }

    pub fn deinit(self: *FuncTypes, allocator: std.mem.Allocator) void {
        self.params.deinit(allocator);
        self.results.deinit(allocator);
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

pub const ValueTypes = enum(u8) {
    i32 = 0x7f,
    i64 = 0x7e,
    f32 = 0x7d,
    f64 = 0x7c,

    fn from(code: u8) DecodeError!ValueTypes {
        return std.enums.fromInt(ValueTypes, code) orelse DecodeError.InvalidValueTypes;
    }
};

pub const SectionHeader = struct {
    code: SectionCode,
    size: u32,
};

// pub const Exports = struct {
//     names =
//
// };

pub const Export = struct {
    name: []const u8,
    desc: ExportsDesc,

    pub fn deinit(self: *Export, allocator: std.mem.Allocator) void {
        allocator.free(self.name);
    }
};

pub const ExportsDesc = union(enum) {
    /// funcidx
    func: u32,
    /// tableidx
    table: u32,
    /// memidx
    mem: u32,
    /// globalidx
    global: u32,

    pub fn fromByte(byte: u8, index: u32) DecodeError!ExportsDesc {
        return switch (byte) {
            0x00 => .{ .func = index },
            0x01 => .{ .table = index },
            0x02 => .{ .mem = index },
            0x03 => .{ .global = index },
            else => DecodeError.InvalidExportKind,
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

test "parse add" {
    const allocator = testing.allocator;
    const wasm_bytes = @embedFile("./test_fixtures/add.wasm");

    var module = Module.init();
    defer module.deinit(allocator);
    try module.decode(allocator, wasm_bytes);

    // Type section
    try testing.expectEqual(1, module.types.items.len);
    try testing.expectEqual(2, module.types.items[0].params.items.len);
    try testing.expectEqual(ValueTypes.i32, module.types.items[0].params.items[0]);
    try testing.expectEqual(ValueTypes.i32, module.types.items[0].params.items[1]);
    try testing.expectEqual(1, module.types.items[0].results.items.len);
    try testing.expectEqual(ValueTypes.i32, module.types.items[0].results.items[0]);

    // Function section
    try testing.expectEqual(1, module.functions.items.len);
    try testing.expectEqual(0, module.functions.items[0]);

    // Export section
    try testing.expectEqual(1, module.exports.items.len);
    try testing.expectEqualStrings("add", module.exports.items[0].name);
    try testing.expectEqual(ExportsDesc.fromByte(0x00, 0), module.exports.items[0].desc);

    // Code section
    try testing.expectEqual(1, module.codes.items.len);

    // First function: local.get 0, local.get 1, i32.add, end
    try testing.expectEqual(0, module.codes.items[0].locals.items.len);
    try testing.expectEqual(1, module.codes.items.len);
    try testing.expectEqual(4, module.codes.items[0].instructions.items.len);
    try testing.expectEqual(Instructions{ .local_get = 0 }, module.codes.items[0].instructions.items[0]);
    try testing.expectEqual(Instructions{ .local_get = 1 }, module.codes.items[0].instructions.items[1]);
    try testing.expectEqual(Instructions.i32_add, module.codes.items[0].instructions.items[2]);
    try testing.expectEqual(Instructions.end, module.codes.items[0].instructions.items[3]);
}
