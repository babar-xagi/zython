//! Literal decoding. Invalid-escape pointers borrow the buffer until diagnostics finish.
const c = @import("c");
const h = @import("common.zig");
const peg = @import("parser.zig");
const std = @import("std");
const Parser = peg.Parser;
const Token = peg.Token;
const Obj = h.Obj;
const Str = h.Str;
extern fn _PyUnicode_DecodeUnicodeEscapeInternal2(Str, isize, Str, ?*isize, *c_int, *Str) Obj;
extern fn _PyBytes_DecodeEscape2(Str, isize, Str, *c_int, *Str) Obj;
extern fn _PyPegen_raise_error_known_location(*Parser, Obj, isize, isize, isize, isize, Str, *std.lang.VaList) ?*anyopaque;

fn raise(p: *Parser, row: isize, col: isize, endrow: isize, endcol: isize, fmt: Str, ...) callconv(.c) void {
    var args = @cVaStart();
    defer @cVaEnd(&args);
    _ = _PyPegen_raise_error_known_location(p, c.PyExc_SyntaxError, row, if (col == -5) col else col + 1, endrow, if (endcol == -5) endcol else endcol + 1, fmt, &args);
}
const octal = "\"\\%.3s\" is an invalid octal escape sequence. ";
const ordinary = "\"\\%c\" is an invalid escape sequence. ";
const future = "Such sequences will not work in the future. ";
const octalHint = "Did you mean \"\\\\%.3s\"? A raw string is also an option.";
const hint = "Did you mean \"\\\\%c\"? A raw string is also an option.";
fn warn(p: *Parser, buf: Str, bad: Str, t: *Token) bool {
    if (p.invalid != 0) return true;
    const b: c_int = bad[0];
    switch (t.kind) {
        c.FSTRING_MIDDLE, c.FSTRING_END, c.TSTRING_MIDDLE, c.TSTRING_END => if (b == '{' or b == '}') return true,
        else => {},
    }
    const is_oct = b >= '4' and b <= '7';
    const msg = if (is_oct) c.PyUnicode_FromFormat(octal ++ future ++ octalHint, bad, bad) else c.PyUnicode_FromFormat(ordinary ++ future ++ hint, b, b);
    if (msg == null) return false;
    defer c.Py_DecRef(msg);
    const category = if (p.version >= 12) c.PyExc_SyntaxWarning else c.PyExc_DeprecationWarning;
    var row = t.line;
    var col = t.col;
    for (buf[0 .. @intFromPtr(bad) - @intFromPtr(buf)]) |ch| {
        if (ch == '\n') {
            row += 1;
            col = 0;
        } else col += 1;
    }
    if (row == t.line) {
        const s = c.PyBytes_AsString(t.bytes);
        for (s[0..@intCast(c.PyBytes_Size(t.bytes))]) |ch| {
            if (ch != '\'' and ch != '"') break;
            if (ch == s[0]) col += 1;
        }
    }
    const info = c._PyTokenizer_GetInfo(p.tok);
    if (c.PyErr_WarnExplicitObject(category, msg, info.filename, row, info.module, null) >= 0) return true;
    if (c.PyErr_ExceptionMatches(category) != 0) {
        c.PyErr_Clear();
        p.known = t;
        if (is_oct) raise(p, row, col - 1, row, col + 1, octal ++ octalHint, bad, bad) else raise(p, row, col - 1, row, col + 1, ordinary ++ hint, b, b);
    }
    return false;
}
fn decode(p: *Parser, raw: c_int, s: Str, len: usize, t: ?*Token) callconv(.c) Obj {
    if (raw != 0) return c.PyUnicode_DecodeUTF8Stateful(s, @intCast(len), null, null);
    if (len > std.math.maxInt(isize) / 6) return null;
    // A backslash can expand to six bytes. A multibyte scalar needs ten.
    const buf: [*]u8 = @ptrCast(c.PyMem_Malloc(len * 6) orelse return c.PyErr_NoMemory());
    defer c.PyMem_Free(buf);
    var i: usize = 0;
    var j: usize = 0;
    while (i < len) {
        if (s[i] == '\\') {
            buf[j] = '\\';
            j += 1;
            i += 1;
            if (i == len or s[i] >= 128) {
                @memcpy(buf[j..][0..5], "u005c");
                j += 5;
                if (i == len) break;
            }
        }
        if (s[i] < 128) {
            buf[j] = s[i];
            i += 1;
            j += 1;
        } else {
            const start = i;
            while (i < len and s[i] >= 128) i += 1;
            const text = c.PyUnicode_DecodeUTF8(s + start, @intCast(i - start), null);
            if (text == null) return null;
            defer c.Py_DecRef(text);
            const n = c.PyUnicode_GetLength(text);
            for (0..@intCast(n)) |idx| {
                const scalar = c.PyUnicode_ReadChar(text, @intCast(idx));
                buf[j] = '\\';
                buf[j + 1] = 'U';
                inline for (0..8) |k| buf[j + 2 + k] = "0123456789abcdef"[(scalar >> (28 - 4 * k)) & 15];
                j += 10;
            }
        }
    }
    var bad: Str = null;
    var ch: c_int = undefined;
    var consumed: isize = undefined;
    const partial = t != null and t.?.incomplete != 0;
    const obj = _PyUnicode_DecodeUnicodeEscapeInternal2(buf, @intCast(j), null, if (partial) &consumed else null, &ch, &bad);
    if (obj != null and bad != null and t != null and !partial and !warn(p, buf, bad, t.?)) {
        c.Py_DecRef(obj);
        return null;
    }
    return obj;
}
fn invalid() Obj {
    c.PyErr_BadInternalCall();
    return null;
}
fn parse(p: *Parser, t: *Token) callconv(.c) Obj {
    const start = c.PyBytes_AsString(t.bytes);
    if (start == null) return null;
    var s: Str = start;
    var bytes = false;
    var raw = false;
    while (!bytes or !raw) : (s += 1) {
        switch (s[0]) {
            'b', 'B' => bytes = true,
            'r', 'R' => raw = true,
            'u', 'U' => {},
            else => break,
        }
    }
    const q = s[0];
    if (q != '\'' and q != '"') return invalid();
    s += 1;
    var n = c.strlen(s);
    if (n > 0x7fffffff) {
        c.PyErr_SetString(c.PyExc_OverflowError, "string to parse is too long");
        return null;
    }
    if (n == 0 or s[n - 1] != q) return invalid();
    n -= 1;
    if (n >= 4 and s[0] == q and s[1] == q) {
        if (s[n - 1] != q or s[n - 2] != q) return invalid();
        s += 2;
        n -= 4;
    }
    raw = raw or c.memchr(s, '\\', n) == null;
    if (!bytes) return decode(p, @intFromBool(raw), s, n, t);
    for (s[0..n]) |ch| {
        if (ch >= 128) {
            raise(p, t.line, t.col, t.end_line, t.end_col, "bytes can only contain ASCII literal characters");
            return null;
        }
    }
    if (raw) return c.PyBytes_FromStringAndSize(s, @intCast(n));
    var bad: Str = null;
    var ch: c_int = undefined;
    const obj = _PyBytes_DecodeEscape2(s, @intCast(n), null, &ch, &bad);
    if (obj != null and bad != null and !warn(p, s, bad, t)) {
        c.Py_DecRef(obj);
        return null;
    }
    return obj;
}
comptime {
    h.expose(&parse, "_PyPegen_parse_string");
    h.expose(&decode, "_PyPegen_decode_string");
}
