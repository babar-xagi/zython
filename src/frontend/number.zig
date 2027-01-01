//! Numeric literals. Preserve lookahead and warning positions even for malformed input.
const c = @import("c");
const h = @import("common.zig");
const Tok = h.Tok;
const Token = h.Token;
const back = c._PyLexer_backup;

fn look(t: *Tok, s: []const u8) bool {
    var i: usize = 0;
    var ch = h.next(t);
    while (i < s.len and ch == s[i]) {
        i += 1;
        ch = h.next(t);
    }
    const ok = i == s.len and !h.ident(ch) and !h.digit(ch);
    back(t, ch);
    while (i > 0) {
        i -= 1;
        back(t, s[i]);
    }
    return ok;
}

fn finish(t: *Tok, token: *Token, ch: c_int, kind: h.Str) c_int {
    if (t.tok_extra_tokens == 0) {
        const warn = switch (ch) {
            'a' => look(t, "nd"),
            'e' => look(t, "lse"),
            'f' => look(t, "or"),
            'o' => look(t, "r"),
            'n' => look(t, "ot"),
            'i' => blk: {
                const second = h.next(t);
                back(t, second);
                break :blk second == 'f' or second == 'n' or second == 's';
            },
            else => false,
        };
        if (warn) {
            back(t, ch);
            if (c._PyTokenizer_parser_warn(t, c.PyExc_SyntaxWarning, "invalid %s literal", kind) != 0)
                return h.empty(t, token, c.ERRORTOKEN);
            _ = h.next(t);
        } else if (ch < 128 and (h.ident(ch) or h.digit(ch))) {
            back(t, ch);
            _ = c._PyTokenizer_syntaxerror(t, "invalid %s literal", kind);
            return h.empty(t, token, c.ERRORTOKEN);
        }
    }
    back(t, ch);
    return h.emit(t, token, c.NUMBER);
}

fn valid(ch: c_int, comptime base: c_int) bool {
    return (ch >= '0' and ch < @as(c_int, '0') + @min(base, 10)) or
        (base == 16 and ((ch >= 'a' and ch <= 'f') or (ch >= 'A' and ch <= 'F')));
}
fn radix(t: *Tok, token: *Token, comptime base: c_int, comptime name: []const u8) c_int {
    var ch = h.next(t);
    while (true) {
        if (ch == '_') ch = h.next(t);
        if (!valid(ch, base)) {
            if (h.digit(ch)) return h.empty(t, token, c._PyTokenizer_syntaxerror(t, "invalid digit '%c' in " ++ name ++ " literal", ch));
            back(t, ch);
            return h.empty(t, token, c._PyTokenizer_syntaxerror(t, "invalid " ++ name ++ " literal"));
        }
        while (valid(ch, base)) ch = h.next(t);
        if (ch != '_') break;
    }
    if (h.digit(ch)) return h.empty(t, token, c._PyTokenizer_syntaxerror(t, "invalid digit '%c' in " ++ name ++ " literal", ch));
    return finish(t, token, ch, name ++ "");
}
fn invalid(t: *Tok, token: *Token, ch: c_int) c_int {
    back(t, ch);
    return h.empty(t, token, c._PyTokenizer_syntaxerror(t, "invalid decimal literal"));
}
fn tail(t: *Tok) ?c_int {
    var ch = h.next(t);
    while (true) {
        while (h.digit(ch)) ch = h.next(t);
        if (ch != '_') return ch;
        ch = h.next(t);
        if (!h.digit(ch)) {
            back(t, ch);
            _ = c._PyTokenizer_syntaxerror(t, "invalid decimal literal");
            return null;
        }
    }
}

fn scan(t: *Tok, token: *Token, first: c_int, dot: c_int) callconv(.c) c_int {
    var ch = first;
    if (dot == 0) {
        if (ch == '0') {
            ch = h.next(t);
            switch (ch) {
                'x', 'X' => return radix(t, token, 16, "hexadecimal"),
                'o', 'O' => return radix(t, token, 8, "octal"),
                'b', 'B' => return radix(t, token, 2, "binary"),
                else => {},
            }
            while (true) {
                if (ch == '_') {
                    ch = h.next(t);
                    if (!h.digit(ch)) return invalid(t, token, ch);
                }
                if (ch != '0') break;
                ch = h.next(t);
            }
            const end = t.cur;
            if (h.digit(ch)) {
                ch = tail(t) orelse return h.empty(t, token, c.ERRORTOKEN);
                switch (ch) {
                    '.', 'e', 'E', 'j', 'J' => {},
                    else => if (t.tok_extra_tokens == 0) {
                        back(t, ch);
                        return h.empty(t, token, c._PyTokenizer_syntaxerror_known_range(t, @intCast(t.start + 1 - t.line_start), @intCast(end - t.line_start), "leading zeros in decimal integer literals are not permitted; use an 0o prefix for octal integers"));
                    },
                }
            }
        } else ch = tail(t) orelse return h.empty(t, token, c.ERRORTOKEN);
    }
    if (dot != 0 or ch == '.') {
        if (dot == 0) ch = h.next(t);
        if (h.digit(ch)) ch = tail(t) orelse return h.empty(t, token, c.ERRORTOKEN);
    }
    if (ch == 'e' or ch == 'E') {
        const e = ch;
        ch = h.next(t);
        if (ch == '+' or ch == '-') {
            ch = h.next(t);
            if (!h.digit(ch)) return invalid(t, token, ch);
        } else if (!h.digit(ch)) {
            back(t, ch);
            return finish(t, token, e, "decimal");
        }
        ch = tail(t) orelse return h.empty(t, token, c.ERRORTOKEN);
    }
    if (ch == 'j' or ch == 'J') return finish(t, token, h.next(t), "imaginary");
    return finish(t, token, ch, "decimal");
}
comptime {
    h.expose(&scan, "_PyLexer_scan_number");
}
