//! Quoted strings and formatted string state transitions.
const std = @import("std");
const c = @import("c");
const h = @import("common.zig");
const Tok = h.Tok;
const FT = h.FT;
const Token = h.Token;
const Span = c._PyTok_Span;
const Comments = c.tokenizer_comments;
const Loc = c._PyTok_Loc;
const next = h.next;
const back = c._PyLexer_backup;
const syntax = c._PyTokenizer_syntaxerror;
const at = c._PyTokenizer_syntaxerror_at;

fn template(kind: c.ftstring_kind) bool {
    return kind == c.TSTRING or kind == c.RAW_TSTRING;
}
fn prefix(f: *FT) c_int {
    return if (template(f.kind)) 't' else 'f';
}
fn middle(f: *FT) c_int {
    return if (template(f.kind)) c.TSTRING_MIDDLE else c.FSTRING_MIDDLE;
}
fn fail(t: *Tok, token: *Token) c_int {
    return h.empty(t, token, c.ERRORTOKEN);
}
fn failed(t: *Tok) bool {
    return t.done != c.E_OK and t.done != c.E_EOF and t.done != c.E_INTERACT_STOP;
}
fn diagnostic(t: *Tok, token: *Token, start: isize, loc: Loc) c_int {
    t.diagnostic = .{ .location = h.loc(loc.lineno, loc.byte_col + 1), .text_span = h.span(start - loc.byte_col, t.inp) };
    const kind = fail(t, token);
    token.start_loc = loc;
    token.end_loc = h.loc(loc.lineno, -1);
    return kind;
}
fn partial(t: *Tok, token: *Token, start: isize, loc: Loc) void {
    _ = diagnostic(t, token, start, loc);
    t.done = c.E_INCOMPLETE;
    token.is_incomplete = 1;
}
fn oom() c_int {
    _ = c.PyErr_NoMemory();
    return -1;
}
fn spans(list: *Comments) [*]Span {
    return @ptrCast(&list._spans);
}
fn record(_: *Tok, f: *FT, start: isize, end: isize) callconv(.c) c_int {
    if (f.expr_span.end >= 0) return 0;
    const old = f.comments;
    if (old == null or old.*.count == old.*.capacity) {
        const limit = (std.math.maxInt(isize) - @sizeOf(Comments)) / @sizeOf(Span);
        if (old != null and old.*.capacity > limit / 2) return oom();
        const cap: isize = if (old == null) 4 else old.*.capacity * 2;
        const n = @sizeOf(Comments) + @as(usize, @intCast(cap)) * @sizeOf(Span);
        const new: *Comments = @ptrCast(@alignCast(c.PyMem_Realloc(old, n) orelse return oom()));
        if (old == null) new.count = 0;
        new.capacity = cap;
        f.comments = new;
    }
    const list: *Comments = f.comments;
    spans(list)[@intCast(list.count)] = h.span(start, end);
    list.count += 1;
    return 0;
}

// Strip captured comment spans only for debug expressions or outer t-string fields.
fn finish(t: *Tok, f: *FT, token: *Token) bool {
    if (f.expr_span.end >= 0) return true;
    f.expr_span.end = t.start;
    if ((f.debug_expr == 0 and !(template(f.kind) and f.replacement_depth == 1)) or token.metadata != null) return true;
    const region = f.expr_span;
    var size = region.end - region.start;
    if (f.comments != null and f.comments.*.count > 0) {
        const all = spans(f.comments)[0..@intCast(f.comments.*.count)];
        var count: usize = 0;
        for (all) |s| {
            if (s.start >= region.end) break;
            size -= s.end - s.start;
            count += 1;
        }
        const buf: [*]u8 = @ptrCast(c.PyMem_Malloc(@intCast(size)) orelse {
            _ = oom();
            return false;
        });
        defer c.PyMem_Free(buf);
        var pos = region.start;
        var off: usize = 0;
        for (0..count + 1) |i| {
            const end = if (i < count) all[i].start else region.end;
            const n: usize = @intCast(end - pos);
            @memcpy(buf[off..][0..n], h.ptr(t, pos)[0..n]);
            off += n;
            if (i < count) pos = all[i].end;
        }
        token.metadata = c.PyUnicode_DecodeUTF8(buf, size, null);
    } else token.metadata = c.PyUnicode_DecodeUTF8(h.ptr(t, region.start), size, null);
    return token.metadata != null;
}
fn begin(t: *Tok, f: *FT, start: isize) bool {
    f.expr_span = h.span(start, -1);
    if (f.comments != null) f.comments.*.count = 0;
    if (f.replacement_depth >= c.MAX_EXPR_NESTING) {
        _ = syntax(t, "%c-string: expressions nested too deeply", prefix(f));
        return false;
    }
    f.replacement_depth += 1;
    f.mode = c.FTSTRING_MODE_EXPRESSION;
    f.debug_expr = 0;
    return true;
}
fn punctuation(t: *Tok, f: *FT, token: *Token, ch: c_int) callconv(.c) c_int {
    if (t.level - f.paren_level != f.replacement_depth) return 0;
    if (ch == '!') {
        const peek = next(t);
        back(t, peek);
        if (peek == '=') return 0;
    }
    if (!finish(t, f, token)) return -1;
    if (ch == ':') {
        f.mode = c.FTSTRING_MODE_FORMAT_SPEC;
        return c.COLON;
    }
    return 0;
}
fn close(t: *Tok, f: *FT, ch: c_int) callconv(.c) c_int {
    const depth = t.level - f.paren_level;
    if (depth < 0) {
        _ = syntax(t, "%c-string: unmatched '%c'", prefix(f), ch);
        return -1;
    }
    if (ch == '}' and depth == @as(c_int, f.replacement_depth) - 1) {
        f.replacement_depth -= 1;
        f.mode = c.FTSTRING_MODE_MIDDLE;
        f.debug_expr = 0;
    }
    return 0;
}
fn debug(t: *Tok, f: *FT) callconv(.c) void {
    if (t.level - f.paren_level == f.replacement_depth) f.debug_expr = 1;
}
fn check(t: *Tok, b: c_int, r: c_int, u: c_int, f: c_int, ts: c_int) callconv(.c) c_int {
    const flags = [_]c_int{ u, b, r, f, ts };
    const letters = "ubrft";
    inline for (.{ .{ 0, 1 }, .{ 0, 2 }, .{ 0, 3 }, .{ 0, 4 }, .{ 1, 3 }, .{ 1, 4 }, .{ 3, 4 } }) |pair| {
        if (flags[pair[0]] != 0 and flags[pair[1]] != 0) {
            _ = c._PyTokenizer_syntaxerror_known_range(t, @intCast(t.start + 1 - t.line_start), h.col(t), "'%c' and '%c' prefixes are incompatible", @as(c_int, letters[pair[0]]), @as(c_int, letters[pair[1]]));
            return -1;
        }
    }
    return 0;
}
fn startFT(t: *Tok, token: *Token, q: c_int, kind: c.ftstring_kind) callconv(.c) c_int {
    var size: u8 = 1;
    const ch = next(t);
    if (ch == q) {
        const after = next(t);
        if (after == q) size = 3 else {
            back(t, after);
            back(t, ch);
        }
    } else back(t, ch);
    const ptr = c._PyLexer_PushFTString(t);
    if (ptr == null) return h.emit(t, token, c.ERRORTOKEN);
    const f: *FT = ptr;
    f.mode = c.FTSTRING_MODE_MIDDLE;
    f.quote = @intCast(q);
    f.quote_size = size;
    f.paren_level = t.level;
    f.start = t.start;
    f.start_loc = t.start_loc;
    f.expr_span = h.span(-1, -1);
    f.kind = kind;
    return h.emit(t, token, if (template(kind)) c.TSTRING_START else c.FSTRING_START);
}

fn unterminated(t: *Tok, token: *Token, q: c_int, size: c_int, escaped: bool, ch: c_int) c_int {
    const loc = t.start_loc;
    const line = h.ptr(t, t.start - loc.byte_col);
    const offset = @as(isize, loc.byte_col) + 1;
    if (t.ftstring_depth != 0) {
        const f: *FT = @ptrCast(&t.ftstring_stack[@intCast(t.ftstring_depth - 1)]);
        if (f.quote == q and f.quote_size == size) {
            const row = t.parenlinenostack[@intCast(f.paren_level + f.replacement_depth - 1)];
            if (row != loc.lineno)
                _ = at(t, line, offset, loc.lineno, -1, -1, "%c-string: expecting '}' to close '{' on line %d", prefix(f), row)
            else
                _ = at(t, line, offset, loc.lineno, -1, -1, "%c-string: expecting '}'", prefix(f));
            return diagnostic(t, token, t.start, loc);
        }
    }
    const plain = "unterminated string literal (detected at line %d)";
    const msg: h.Str = if (size == 3) "unterminated triple-quoted string literal (detected at line %d)" else if (escaped) plain ++ "; perhaps you escaped the end quote?" else plain;
    _ = at(t, line, offset, loc.lineno, -1, -1, msg, t.lineno);
    if (ch != '\n') t.done = if (size == 3) c.E_EOFS else c.E_EOLS;
    return diagnostic(t, token, t.start, loc);
}
fn scan(t: *Tok, token: *Token, q: c_int) callconv(.c) c_int {
    var size: c_int = 1;
    var end: c_int = 0;
    var escaped = false;
    var ch = next(t);
    if (ch == q) {
        ch = next(t);
        if (ch == q) size = 3 else end = 1;
    }
    if (ch != q) back(t, ch);
    while (end != size) {
        ch = next(t);
        if (t.done == c.E_ERROR) return fail(t, token);
        if (t.done == c.E_DECODE) break;
        if (ch == -1 or (size == 1 and ch == '\n')) {
            if (failed(t)) return fail(t, token);
            if (ch == -1 and t.allow_incomplete_input != 0) {
                partial(t, token, t.start, t.start_loc);
                return c.STRING;
            }
            return unterminated(t, token, q, size, escaped, ch);
        }
        if (ch == q) {
            end += 1;
            continue;
        }
        end = 0;
        if (ch == '\\') {
            ch = next(t);
            if (ch == q) escaped = true;
            if (ch == '\r') _ = next(t);
        }
    }
    return h.emit(t, token, c.STRING);
}
fn incompleteFT(t: *Tok, f: *FT, token: *Token, ch: c_int, raw: bool, spec: bool) c_int {
    if (failed(t)) return fail(t, token);
    const loc = f.start_loc;
    if (ch == -1 and t.allow_incomplete_input != 0) {
        partial(t, token, f.start, loc);
        var end = t.cur;
        if (end > t.start and t.implicit_newline != 0) end -= 1;
        token.span = h.span(t.start, end);
        token.start_loc = t.start_loc;
        token.end_loc = h.loc(t.lineno, @intCast(end - t.line_start));
        token.is_raw = @intFromBool(raw);
        return middle(f);
    }
    if (spec and ch == '\n') return h.empty(t, token, syntax(t, "%c-string: newlines are not allowed in format specifiers for single quoted %c-strings", prefix(f), prefix(f)));
    const msg: h.Str = if (f.quote_size == 3) "unterminated triple-quoted %c-string literal (detected at line %d)" else "unterminated %c-string literal (detected at line %d)";
    _ = at(t, h.ptr(t, f.start - loc.byte_col), @as(isize, loc.byte_col) + 1, loc.lineno, -1, -1, msg, prefix(f), t.lineno);
    if (f.quote_size == 3 and ch != '\n') t.done = c.E_EOFS;
    return diagnostic(t, token, f.start, loc);
}
fn formatted(t: *Tok, f: *FT, token: *Token) callconv(.c) c_int {
    const spec = f.mode == c.FTSTRING_MODE_FORMAT_SPEC;
    const raw = f.kind == c.RAW_FSTRING or f.kind == c.RAW_TSTRING;
    const q = f.quote;
    const size = f.quote_size;
    var quotes: u8 = 0;
    var named = false;
    t.start = t.cur;
    t.start_loc = h.loc(t.lineno, h.col(t));
    const end = while (quotes != size) {
        const ch = next(t);
        if (t.done == c.E_ERROR or t.done == c.E_DECODE) return fail(t, token);
        if (ch == -1 or (size == 1 and ch == '\n')) return incompleteFT(t, f, token, ch, raw, spec);
        if (ch == q) {
            quotes += 1;
            continue;
        }
        quotes = 0;
        switch (ch) {
            '{' => {
                const peek = next(t);
                if (peek == '{' and !spec) break t.cur - 1;
                back(t, peek);
                const start = t.cur;
                back(t, ch);
                if (!begin(t, f, start)) return fail(t, token);
                if (t.start == t.cur) return c._PyLexer_get_normal(t, f, token);
                break t.cur;
            },
            '}' => {
                if (named) break t.cur;
                const peek = next(t);
                const outer = !spec and t.level == f.paren_level;
                if (peek == '}' and outer) break t.cur - 1;
                back(t, peek);
                if (outer and t.start == t.cur - 1)
                    return h.empty(t, token, syntax(t, "%c-string: single '}' is not allowed", prefix(f)));
                back(t, ch);
                if (!outer) f.mode = c.FTSTRING_MODE_EXPRESSION;
                break t.cur;
            },
            '\\' => {
                var peek = next(t);
                if (peek == '\r') peek = next(t);
                if (peek == '{' or peek == '}') {
                    if (!raw and c._PyTokenizer_warn_invalid_escape_sequence(t, peek) != 0) return fail(t, token);
                    back(t, peek);
                } else if (!raw and peek == 'N') {
                    peek = next(t);
                    if (peek == '{') named = true else back(t, peek);
                }
            },
            else => {},
        }
    } else blk: {
        if (t.cur - size == t.start) {
            const kind = if (template(f.kind)) c.TSTRING_END else c.FSTRING_END;
            c._PyLexer_PopFTString(t);
            return h.emit(t, token, kind);
        }
        for (0..size) |_| back(t, q);
        break :blk t.cur;
    };
    const kind = c._PyLexer_token_setup(t, token, middle(f), t.start, end);
    token.is_raw = @intFromBool(raw);
    return kind;
}
comptime {
    h.expose(&record, "_PyLexer_record_ftstring_comment");
    h.expose(&punctuation, "_PyLexer_ftstring_punctuation");
    h.expose(&close, "_PyLexer_close_ftstring_expr");
    h.expose(&debug, "_PyLexer_mark_ftstring_debug");
    h.expose(&check, "_PyLexer_check_string_prefixes");
    h.expose(&startFT, "_PyLexer_scan_fstring_start");
    h.expose(&scan, "_PyLexer_scan_string");
    h.expose(&formatted, "_PyLexer_get_ftstring");
}
