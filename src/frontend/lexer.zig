//! Normal-mode scanner. String interiors stay in Parser/lexer/string.c.
const c = @import("c");
const h = @import("common.zig");
const Tok = h.Tok;
const Token = h.Token;
const FT = h.FT;
const next = h.next;
const empty = h.empty;
const emit = h.emit;
const syntax = c._PyTokenizer_syntaxerror;
extern fn _PyUnicode_ScanIdentifier(h.Obj) isize;

fn refill(t: *Tok) callconv(.c) c_int {
    if (t.done != c.E_OK) return 0;
    if (c._PyTok_ReaderUnderflow(t) == 0) {
        t.cur = t.inp;
        return 0;
    }
    t.line_start = t.cur;
    if (c.memchr(h.ptr(t, t.cur), 0, @intCast(t.inp - t.cur)) != null) {
        _ = syntax(t, "source code cannot contain null bytes");
        t.cur = t.inp;
        return 0;
    }
    return 1;
}
fn back(t: *Tok, ch: c_int) callconv(.c) void {
    if (ch == -1) return;
    t.cur -= 1;
    if (t.cur < t.buf_offset) c._Py_FatalErrorFunc("_PyLexer_backup", "tokenizer beginning of buffer");
    if (h.ptr(t, t.cur)[0] != (ch & 255)) c._Py_FatalErrorFunc("_PyLexer_backup", "tok_backup: wrong character");
}
fn failed(t: *Tok) bool {
    return switch (t.done) {
        c.E_OK, c.E_EOF, c.E_INTERACT_STOP => false,
        else => true,
    };
}
fn verify(t: *Tok) bool {
    if (t.tok_extra_tokens != 0) return true;
    if (failed(t)) return false;
    const s = c.PyUnicode_DecodeUTF8(h.ptr(t, t.start), t.cur - t.start, null);
    if (s == null) {
        t.done = if (c.PyErr_ExceptionMatches(c.PyExc_UnicodeDecodeError) != 0) c.E_DECODE else c.E_ERROR;
        return false;
    }
    defer c.Py_DecRef(s);
    const bad = _PyUnicode_ScanIdentifier(s);
    const n = c.PyUnicode_GetLength(s);
    if (bad >= n) return true;
    const ch = c.PyUnicode_ReadChar(s, bad);
    var cursor = t.cur;
    if (bad + 1 < n) {
        const prefix = c.PyUnicode_Substring(s, 0, bad + 1);
        if (prefix == null) {
            t.done = c.E_ERROR;
            return false;
        }
        const bytes = c.PyUnicode_AsUTF8String(prefix);
        c.Py_DecRef(prefix);
        if (bytes == null) {
            t.done = c.E_ERROR;
            return false;
        }
        cursor = t.start + c.PyBytes_Size(bytes);
        c.Py_DecRef(bytes);
    }
    const line = h.ptr(t, t.line_start);
    if (c._PyUnicode_IsPrintable(ch) != 0) {
        _ = c._PyTokenizer_syntaxerror_at(t, line, cursor - t.line_start, t.lineno, -1, -1, "invalid character '%c' (U+%04X)", ch, ch);
    } else {
        _ = c._PyTokenizer_syntaxerror_at(t, line, cursor - t.line_start, t.lineno, -1, -1, "invalid non-printable character U+%04X", ch);
    }
    return false;
}

// Start with the possible string prefixes. Repeated prefix letters are names.
fn identifier(t: *Tok, token: *Token, first: c_int) c_int {
    var ch = first;
    var flags = [5]c_int{ 0, 0, 0, 0, 0 };
    while (true) {
        const i: usize = switch (ch) {
            'b', 'B' => 0,
            'r', 'R' => 1,
            'u', 'U' => 2,
            'f', 'F' => 3,
            't', 'T' => 4,
            else => break,
        };
        if (flags[i] != 0) break;
        flags[i] = 1;
        ch = next(t);
        if (ch == '"' or ch == '\'') {
            const b, const r, const u, const f, const template = flags;
            if (c._PyLexer_check_string_prefixes(t, b, r, u, f, template) < 0) return empty(t, token, c.ERRORTOKEN);
            if (f == 0 and template == 0) return c._PyLexer_scan_string(t, token, ch);
            const kind = if (template != 0) (if (r != 0) c.RAW_TSTRING else c.TSTRING) else (if (r != 0) c.RAW_FSTRING else c.FSTRING);
            return c._PyLexer_scan_fstring_start(t, token, ch, @intCast(kind));
        }
    }
    var nonascii = false;
    while (h.ident(ch) or h.digit(ch)) {
        nonascii = nonascii or ch >= 128;
        ch = next(t);
    }
    back(t, ch);
    if (nonascii and !verify(t)) return empty(t, token, c.ERRORTOKEN);
    return emit(t, token, c.NAME);
}

fn comment(t: *Tok, token: *Token, ft: ?*FT, blank: c_int, ch: *c_int) ?c_int {
    while (ch.* != -1 and ch.* != '\n' and ch.* != '\r') ch.* = next(t);
    if (ft) |current| {
        const end = t.cur - @as(isize, @intFromBool(ch.* == '\n' or ch.* == '\r'));
        if (c._PyLexer_record_ftstring_comment(t, current, t.start, end) < 0) {
            t.done = c.E_NOMEM;
            return empty(t, token, c.ERRORTOKEN);
        }
    }
    var pos = t.start;
    if (t.type_comments != 0) {
        const prefix = "# type: ";
        var i: usize = 0;
        while (i < prefix.len and pos < t.cur) : (i += 1) {
            if (prefix[i] == ' ') {
                while (pos < t.cur) : (pos += 1) {
                    const b = h.ptr(t, pos)[0];
                    if (b != ' ' and b != '\t') break;
                }
            } else if (prefix[i] == h.ptr(t, pos)[0]) pos += 1 else break;
        }
        if (i == prefix.len) {
            back(t, ch.*);
            const data = h.ptr(t, pos);
            var ignore = t.cur - pos >= 6 and @import("std").mem.eql(u8, data[0..6], "ignore");
            if (ignore and pos + 6 < t.cur) ignore = data[6] < 128 and (!h.ident(data[6]) or data[6] == '_') and !h.digit(data[6]);
            const kind = if (ignore) c.TYPE_IGNORE else c.TYPE_COMMENT;
            if (ignore) pos += 6;
            const end = t.cur;
            const column = t.start_loc.byte_col + @as(c_int, @intCast(pos - t.start));
            if (ignore and blank != 0) {
                _ = next(t);
                t.layout.at_bol = 1;
            }
            _ = c._PyLexer_token_setup(t, token, kind, pos, end);
            token.start_loc = h.loc(t.lineno, column);
            token.end_loc = h.loc(t.lineno, h.col(t));
            return kind;
        }
    }
    if (t.implicit_newline == c._PyTokenizer_IMPLY_NEWLINE and t.layout.depth > 0)
        t.needs_newline |= c._PyTokenizer_NEWLINE_STATEMENT;
    if (t.tok_extra_tokens != 0) {
        back(t, ch.*);
        t.layout.comment_newline = blank;
        return c._PyLexer_token_setup(t, token, c.COMMENT, pos, t.cur);
    }
    return null;
}
fn prefixChar(ft: *FT) c_int {
    return if (ft.kind == c.TSTRING or ft.kind == c.RAW_TSTRING) 't' else 'f';
}
fn close(t: *Tok, ft: ?*FT, ch: c_int) ?c_int {
    if (ft) |f| {
        if (t.level == f.paren_level) {
            if (ch == '}') return syntax(t, "%c-string: single '}' is not allowed", prefixChar(f));
            return syntax(t, "%c-string: unmatched '%c'", prefixChar(f), ch);
        }
    }
    if (t.tok_extra_tokens == 0 and t.level == 0) return syntax(t, "unmatched '%c'", ch);
    if (t.level > 0) {
        t.level -= 1;
        const i: usize = @intCast(t.level);
        const open: c_int = t.parenstack[i];
        if (!((open == '(' and ch == ')') or (open == '[' and ch == ']') or (open == '{' and ch == '}'))) {
            if (ft) |f| {
                if (open == '{' and t.level - f.paren_level == @as(c_int, f.replacement_depth) - 1)
                    return syntax(t, "%c-string: unmatched '%c'", prefixChar(f), ch);
            }
            if (t.tok_extra_tokens == 0) {
                const msg = "closing parenthesis '%c' does not match opening parenthesis '%c'";
                if (t.parenlinenostack[i] != t.lineno) return syntax(t, msg ++ " on line %d", ch, open, t.parenlinenostack[i]);
                return syntax(t, msg, ch, open);
            }
        }
    }
    if (ft != null and c._PyLexer_close_ftstring_expr(t, ft, ch) < 0) return c.ERRORTOKEN;
    return null;
}

fn punct(t: *Tok, ft: ?*FT, token: *Token, ch: c_int) c_int {
    if (ft != null and (ch == ':' or ch == '}' or ch == '!')) {
        const kind = c._PyLexer_ftstring_punctuation(t, ft, token, ch);
        if (kind < 0) return empty(t, token, c.ERRORTOKEN);
        if (kind != 0) return emit(t, token, kind);
    }
    const second = next(t);
    const two = c._PyToken_TwoChars(ch, second, t.barry_as_bdfl);
    if (two != c.OP) {
        const third = next(t);
        const three = c._PyToken_ThreeChars(ch, second, third);
        if (three != c.OP) return emit(t, token, three);
        back(t, third);
        return emit(t, token, two);
    }
    back(t, second);
    switch (ch) {
        '(', '[', '{' => {
            if (t.level >= c.MAXLEVEL) return empty(t, token, syntax(t, "too many nested parentheses"));
            const i: usize = @intCast(t.level);
            t.parenstack[i] = @intCast(ch);
            t.parenlinenostack[i] = t.lineno;
            t.parencolstack[i] = @intCast(t.start - t.line_start);
            t.level += 1;
        },
        ')', ']', '}' => if (close(t, ft, ch)) |err| return empty(t, token, err),
        else => {},
    }
    if (c._PyUnicode_IsPrintable(@bitCast(ch)) == 0)
        return empty(t, token, syntax(t, "invalid non-printable character U+%04X", ch));
    if (ch == '=' and ft != null) c._PyLexer_mark_ftstring_debug(t, ft);
    return emit(t, token, c._PyToken_OneChar(ch));
}
fn normal(t: *Tok, ft: ?*FT, token: *Token) callconv(.c) c_int {
    lines: while (true) {
        t.start = -1;
        t.start_loc = h.loc(t.lineno, -1);
        const blank = if (t.layout.at_bol != 0) c._PyLexer_BeginLine(t) else 0;
        if (blank < 0) return empty(t, token, c.ERRORTOKEN);
        t.start = t.cur;
        t.start_loc = h.loc(t.lineno, if (t.line_start >= 0) h.col(t) else -1);
        if (t.layout.pending != 0) return c._PyLexer_IndentationToken(t, token);
        // A refill may inspect t.start. Only peek when the window is empty.
        if (t.cur == t.inp or t.cur - t.line_start >= 0x7fffffff) back(t, next(t));
        while (true) {
            t.start = -1;
            var ch = next(t);
            while (ch == ' ' or ch == '\t' or ch == 12) ch = next(t);
            t.start = t.cur - 1;
            t.start_loc = h.loc(t.lineno, if (t.line_start >= 0) h.col(t) - 1 else -1);
            if (ch == '#') {
                if (comment(t, token, ft, blank, &ch)) |kind| return kind;
            }
            if (t.done == c.E_INTERACT_STOP) return empty(t, token, c.ENDMARKER);
            if (ch == -1) return empty(t, token, if (t.level == 0 and t.done == c.E_EOF) c.ENDMARKER else c.ERRORTOKEN);
            if (h.ident(ch)) return identifier(t, token, ch);
            if (ch == '\r') ch = next(t);
            switch (ch) {
                '\n' => {
                    const kind = c._PyLexer_Newline(t, token, blank);
                    if (kind == 0) continue :lines;
                    return kind;
                },
                '.' => {
                    const second = next(t);
                    if (h.digit(second)) return c._PyLexer_scan_number(t, token, second, 1);
                    if (second == '.') {
                        const third = next(t);
                        if (third == '.') return emit(t, token, c.ELLIPSIS);
                        back(t, third);
                    }
                    back(t, second);
                    return emit(t, token, c.DOT);
                },
                '0'...'9' => return c._PyLexer_scan_number(t, token, ch, 0),
                '\'', '"' => return c._PyLexer_scan_string(t, token, ch),
                '\\' => if (c._PyLexer_ContinueLine(t) == -1) return empty(t, token, c.ERRORTOKEN),
                else => return punct(t, ft, token, ch),
            }
        }
    }
}
fn get(t: *Tok, token: *Token) callconv(.c) void {
    const old = token.metadata;
    token.metadata = null;
    if (old != null) c.Py_DecRef(old);
    const ft: ?*FT = if (t.ftstring_depth == 0) null else &t.ftstring_stack[@intCast(t.ftstring_depth - 1)];
    const kind = if (ft == null or ft.?.mode == c.FTSTRING_MODE_EXPRESSION) normal(t, ft, token) else c._PyLexer_get_ftstring(t, ft, token);
    token.type = if (failed(t) and t.done != c.E_INCOMPLETE) c.ERRORTOKEN else kind;
}
comptime {
    h.expose(&refill, "_PyLexer_refill");
    h.expose(&back, "_PyLexer_backup");
    h.expose(&normal, "_PyLexer_get_normal");
    h.expose(&get, "_PyTokenizer_Get");
}
