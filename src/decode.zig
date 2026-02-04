const std = @import("std");

pub const DecodeError = error{
    InvalidMagicNumber,
    InvalidVersion,
    InvalidSectionCode,
    InvalidTypes,
    InvalidValueTypes,
    InvalidInstructions,
    UnexpectedEof,
} || std.Io.Reader.Error || std.Io.Reader.TakeLeb128Error || std.mem.Allocator.Error;
