//! Prefixes checked in input_bridge.c. No parser or token is allocated here.
const h = @import("common.zig");
pub const Memo = extern struct { kind: c_int, mark: c_int, node: ?*anyopaque, next: ?*Memo };
pub const Entry = extern struct { key: h.Str, len: isize, hash: isize, value: h.Obj };
pub const Token = extern struct {
    kind: c_int,
    bytes: h.Obj,
    level: c_int,
    raw: u8,
    incomplete: u8,
    line: c_int,
    col: c_int,
    end_line: c_int,
    end_col: c_int,
    head: ?*Memo,
    mask: u64,
};
pub const Parser = extern struct {
    tok: *h.Tok,
    tokens: [*]*Token,
    mark: c_int,
    fill: c_int,
    size: c_int,
    arena: *anyopaque,
    before_error: [56]u8,
    err: c_int,
    flags: c_int,
    version: c_int,
    comments: [28]u8,
    known: ?*Token,
    level: c_int,
    invalid: c_int,
    before_cache: [24]u8,
    cache: ?[*]Entry,
};
comptime {
    if (@offsetOf(Parser, "cache") != 176 or @offsetOf(Parser, "known") != 136 or
        @offsetOf(Parser, "err") != 96 or @offsetOf(Token, "head") != 40) @compileError("unexpected parser layout");
}
