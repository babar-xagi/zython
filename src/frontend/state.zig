//! Token lifecycle. The first formatted string lives in the tokenizer itself.
const c = @import("c");
const h = @import("common.zig");
const Tok = h.Tok;
const FT = h.FT;

fn embedded(t: *Tok) bool {
    return t.ftstring_stack == &t.ftstring_stack_inline[0];
}
fn push(t: *Tok) callconv(.c) ?*FT {
    const depth: usize = @intCast(t.ftstring_depth);
    if (depth + 1 >= c.MAXFTSTRINGLEVEL) {
        _ = c._PyTokenizer_syntaxerror(t, "too many nested f-strings or t-strings");
        return null;
    }
    if (t.ftstring_depth == t.ftstring_capacity) {
        const cap = @min(@max(t.ftstring_capacity * 2, 4), c.MAXFTSTRINGLEVEL);
        const n = @as(usize, @intCast(cap)) * @sizeOf(FT);
        const local = embedded(t);
        const raw = if (local) c.PyMem_Malloc(n) else c.PyMem_Realloc(t.ftstring_stack, n);
        const data: [*]FT = @ptrCast(@alignCast(raw orelse {
            _ = c.PyErr_NoMemory();
            t.done = c.E_NOMEM;
            return null;
        }));
        if (local) @memcpy(data[0..depth], t.ftstring_stack[0..depth]);
        t.ftstring_stack = data;
        t.ftstring_capacity = cap;
    }
    t.ftstring_depth += 1;
    const item = &t.ftstring_stack[depth];
    item.* = .{};
    return item;
}
fn pop(t: *Tok) callconv(.c) void {
    c.PyMem_Free(t.ftstring_stack[@intCast(t.ftstring_depth - 1)].comments);
    t.ftstring_depth -= 1;
}
fn free(t: *Tok) callconv(.c) void {
    c.Py_DecRef(t.filename);
    c.Py_DecRef(t.module);
    c._PyTok_ReaderFree(t);
    c._PyTok_SourceClear(&t.source);
    for (0..@intCast(t.ftstring_depth)) |i| c.PyMem_Free(t.ftstring_stack[i].comments);
    if (!embedded(t)) c.PyMem_Free(t.ftstring_stack);
    c.PyMem_Free(t);
}
fn init(token: *h.Token) callconv(.c) void {
    token.* = .{ .type = -1, .span = h.span(-1, -1), .start_loc = h.loc(-1, -1), .end_loc = h.loc(-1, -1) };
}
fn setup(t: *Tok, token: *h.Token, kind: c_int, start: isize, end: isize) callconv(.c) c_int {
    token.level = t.level;
    token.is_raw = 0;
    token.is_incomplete = 0;
    token.span = h.span(start, end);
    token.start_loc = if (start >= 0) t.start_loc else h.loc(t.lineno, -1);
    token.end_loc = h.loc(t.lineno, if (start >= 0) h.col(t) else -1);
    return kind;
}
comptime {
    h.expose(&push, "_PyLexer_PushFTString");
    h.expose(&pop, "_PyLexer_PopFTString");
    h.expose(&free, "_PyTokenizer_Free");
    h.expose(&init, "_PyToken_Init");
    h.expose(&setup, "_PyLexer_token_setup");
}
