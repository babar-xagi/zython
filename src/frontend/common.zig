const c = @import("c");
pub const Tok = c.struct_tok_state;
pub const Token = c.struct_token;
pub const FT = c.ftstring_state;
pub const Obj = [*c]c.PyObject;
pub const Str = [*c]const u8;

pub fn expose(comptime f: anytype, comptime name: []const u8) void {
    @export(f, .{ .name = name, .visibility = .hidden });
}

pub inline fn ptr(t: *const Tok, off: isize) Str {
    return if (t.source.bytes == null) "" else t.source.bytes + @as(usize, @intCast(off - t.source.base_offset));
}

pub inline fn col(t: *const Tok) c_int {
    return @intCast(t.cur - t.line_start);
}

pub inline fn loc(line: c_int, column: c_int) c._PyTok_Loc {
    return .{ .lineno = line, .byte_col = column };
}

pub inline fn span(start: isize, end: isize) c._PyTok_Span {
    return .{ .start = start, .end = end };
}

// Offsets survive a refill. A pointer into the retained window does not.
pub inline fn next(t: *Tok) c_int {
    while (t.cur == t.inp) {
        if (c._PyLexer_refill(t) == 0) return -1;
    }
    if (t.cur - t.line_start >= 0x7fffffff) {
        t.done = c.E_COLUMNOVERFLOW;
        return -1;
    }
    const ch = ptr(t, t.cur)[0];
    t.cur += 1;
    return ch;
}

pub inline fn ident(ch: c_int) bool {
    return switch (ch) {
        'a'...'z', 'A'...'Z', '_', 128...0x7fffffff => true,
        else => false,
    };
}
pub inline fn digit(ch: c_int) bool {
    return ch >= '0' and ch <= '9';
}
pub inline fn empty(t: *Tok, token: *Token, kind: c_int) c_int {
    return c._PyLexer_token_setup(t, token, kind, -1, -1);
}
pub inline fn emit(t: *Tok, token: *Token, kind: c_int) c_int {
    return c._PyLexer_token_setup(t, token, kind, t.start, t.cur);
}
