//! Maintain both the expanded indentation and the one-column tab check.
const c = @import("c");
const h = @import("common.zig");
const Tok = h.Tok;
const Token = h.Token;

fn fail(t: *Tok, code: c_int) c_int {
    t.done = code;
    t.cur = t.inp;
    return -1;
}
fn continuation(t: *Tok) callconv(.c) c_int {
    var ch = h.next(t);
    if (ch == '\r') ch = h.next(t);
    if (ch != '\n') {
        t.done = c.E_LINECONT;
        return -1;
    }
    ch = h.next(t);
    if (t.implicit_newline == c._PyTokenizer_APPEND_NEWLINE) t.needs_newline |= c._PyTokenizer_NEWLINE_CONTINUATION;
    if (ch == -1) return fail(t, c.E_EOF);
    c._PyLexer_backup(t, ch);
    return ch;
}
fn update(t: *Tok, col: c_int, alt: c_int) c_int {
    const l = &t.layout;
    var i: usize = @intCast(l.depth);
    if (col > l.stack[i].column) {
        if (i + 1 >= c.MAXINDENT) return fail(t, c.E_TOODEEP);
        if (alt > l.stack[i].alternate_column) {
            l.pending += 1;
            l.depth += 1;
            l.stack[i + 1] = .{ .column = col, .alternate_column = alt };
            return 0;
        }
    } else {
        while (i > 0 and col < l.stack[i].column) : (i -= 1) {
            l.pending -= 1;
            l.depth -= 1;
        }
        if (col != l.stack[i].column) return fail(t, c.E_DEDENT);
        if (alt == l.stack[i].alternate_column) return 0;
    }
    _ = c._PyTokenizer_indenterror(t);
    return -1;
}
fn begin(t: *Tok) callconv(.c) c_int {
    t.layout.at_bol = 0;
    var col: c_int = 0;
    var alt: c_int = 0;
    var first: c_int = 0;
    const ch = while (true) {
        const b = h.next(t);
        switch (b) {
            ' ' => {
                col += 1;
                alt += 1;
            },
            '\t' => {
                col = (col & ~@as(c_int, 7)) +% 8;
                alt += 1;
            },
            12 => {
                col = 0;
                alt = 0;
            },
            '\\' => {
                // Keep the first nonzero indentation across a continued line.
                if (first == 0) first = col;
                if (continuation(t) < 0) return -1;
            },
            -1 => {
                if (c.PyErr_Occurred() != null) return -1;
                break b;
            },
            else => break b,
        }
    };
    c._PyLexer_backup(t, ch);
    if (ch == '\n' and t.implicit_newline == c._PyTokenizer_IMPLY_NEWLINE and t.level == 0 and (first != 0 or col != 0))
        t.needs_newline |= c._PyTokenizer_NEWLINE_INDENT;
    if (ch == '#' or ch == '\n' or ch == '\r') {
        if (c._PyTok_ReaderIsInteractive(t) == 0) return 1;
        if (col != 0 or ch != '\n') {
            if (t.lineno != 1) return 1;
            col = 0;
            alt = 0;
        }
    }
    if (t.level != 0) return 0;
    return if (first != 0) update(t, first, first) else update(t, col, alt);
}
fn indentation(t: *Tok, token: *Token) callconv(.c) c_int {
    const pop = t.layout.pending < 0;
    t.layout.pending += if (pop) @as(c_int, 1) else -1;
    const kind = if (pop) c.DEDENT else c.INDENT;
    if (t.tok_extra_tokens == 0) return h.empty(t, token, kind);
    return c._PyLexer_token_setup(t, token, kind, if (pop) t.cur else t.buf_offset, t.cur);
}
fn newline(t: *Tok, token: *Token, blank: c_int) callconv(.c) c_int {
    if (blank == 0 and t.implicit_newline == c._PyTokenizer_IMPLY_NEWLINE)
        t.needs_newline |= c._PyTokenizer_NEWLINE_STATEMENT;
    t.layout.at_bol = 1;
    if (blank != 0 or t.level > 0) {
        if (t.tok_extra_tokens == 0) return 0;
    } else if (t.layout.comment_newline == 0 or t.tok_extra_tokens == 0) {
        return c._PyLexer_token_setup(t, token, c.NEWLINE, t.start, t.cur - 1);
    }
    t.layout.comment_newline = 0;
    return h.emit(t, token, c.NL);
}
fn imply(t: *Tok) callconv(.c) void {
    if (t.layout.depth != 0) {
        t.layout.pending = -t.layout.depth;
        t.layout.depth = 0;
    }
}
comptime {
    h.expose(&continuation, "_PyLexer_ContinueLine");
    h.expose(&begin, "_PyLexer_BeginLine");
    h.expose(&indentation, "_PyLexer_IndentationToken");
    h.expose(&newline, "_PyLexer_Newline");
    h.expose(&imply, "_PyLexer_ImplyDedents");
}
