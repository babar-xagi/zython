//! Tokenizer exception plumbing and validation of NUL-terminated UTF-8 source.
const std = @import("std");
const c = @import("c");
const h = @import("common.zig");
const Tok = h.Tok;
const Obj = h.Obj;
const Str = h.Str;
const Args = std.lang.VaList;
extern fn zython_set_filename(Obj, Obj) c_int;

fn charCol(line: Str, n: c_int) c_int {
    if (n <= 1) return n;
    var col: c_int = 1;
    for (line[0..@intCast(n - 1)]) |b| col += @intFromBool(b & 0xc0 != 0x80);
    return col;
}
fn report(t: *Tok, line: Str, cursor: isize, row: c_int, first: c_int, last: c_int, fmt: Str, args: *Args) c_int {
    if (t.done == c.E_ERROR) return c.ERRORTOKEN;
    defer t.done = c.E_ERROR;
    const msg = c.PyUnicode_FromFormatV(fmt, @ptrCast(args));
    if (msg == null) return c.ERRORTOKEN;
    defer c.Py_DecRef(msg);
    var text = c.PyUnicode_DecodeUTF8(line, cursor, "replace");
    if (text == null) return c.ERRORTOKEN;
    const start: c_int = if (first == -1) @intCast(c.PyUnicode_GetLength(text)) else charCol(line, first);
    const end = if (last == -1) start else charCol(line, last);
    const n: isize = @intCast(c.strcspn(line, "\n"));
    if (n != cursor) {
        c.Py_DecRef(text);
        text = c.PyUnicode_DecodeUTF8(line, n, "replace");
        if (text == null) return c.ERRORTOKEN;
    }
    // N transfers the text reference, even if building the tuple fails.
    const file: Obj = if (t.filename != null) t.filename else &c._Py_NoneStruct;
    const value = c.Py_BuildValue("(O(OiiNii))", msg, file, row, start, text, row, end);
    if (value != null) {
        c.PyErr_SetObject(c.PyExc_SyntaxError, value);
        c.Py_DecRef(value);
    }
    return c.ERRORTOKEN;
}
fn syntax(t: *Tok, fmt: Str, ...) callconv(.c) c_int {
    var va = @cVaStart();
    defer @cVaEnd(&va);
    return report(t, h.ptr(t, t.line_start), t.cur - t.line_start, t.lineno, -1, -1, fmt, &va);
}
fn range(t: *Tok, start: c_int, end: c_int, fmt: Str, ...) callconv(.c) c_int {
    var va = @cVaStart();
    defer @cVaEnd(&va);
    return report(t, h.ptr(t, t.line_start), t.cur - t.line_start, t.lineno, start, end, fmt, &va);
}
fn at(t: *Tok, line: Str, cursor: isize, row: c_int, start: c_int, end: c_int, fmt: Str, ...) callconv(.c) c_int {
    var va = @cVaStart();
    defer @cVaEnd(&va);
    return report(t, line, cursor, row, start, end, fmt, &va);
}
fn indent(t: *Tok) callconv(.c) c_int {
    t.done = c.E_TABSPACE;
    t.cur = t.inp;
    return c.ERRORTOKEN;
}
fn warnEscape(t: *Tok, ch: c_int) callconv(.c) c_int {
    const msg = c.PyUnicode_FromFormat("\"\\%c\" is an invalid escape sequence. Such sequences will not work in the future. Did you mean \"\\\\%c\"? A raw string is also an option.", ch, ch);
    if (msg == null) return -1;
    const result = c.PyErr_WarnExplicitObject(c.PyExc_SyntaxWarning, msg, t.filename, t.lineno, t.module, null);
    c.Py_DecRef(msg);
    if (result >= 0) return 0;
    if (c.PyErr_ExceptionMatches(c.PyExc_SyntaxWarning) == 0) return -1;
    c.PyErr_Clear();
    return syntax(t, "\"\\%c\" is an invalid escape sequence. Did you mean \"\\\\%c\"? A raw string is also an option.", ch, ch);
}
fn initError(file: Obj) callconv(.c) void {
    if (c.PyErr_ExceptionMatches(c.PyExc_LookupError) == 0 and c.PyErr_ExceptionMatches(c.PyExc_SyntaxError) == 0 and
        c.PyErr_ExceptionMatches(c.PyExc_ValueError) == 0 and c.PyErr_ExceptionMatches(c.PyExc_UnicodeDecodeError) == 0) return;
    var kind: Obj = null;
    var value: Obj = null;
    var tb: Obj = null;
    c.PyErr_Fetch(&kind, &value, &tb);
    if (c.PyErr_GivenExceptionMatches(value, c.PyExc_SyntaxError) != 0) {
        if (zython_set_filename(value, file) == 0) {
            c.PyErr_Restore(kind, value, tb);
            return;
        }
    } else {
        const msg = c.PyObject_Str(value);
        if (msg != null) {
            const place = c.Py_BuildValue("(OiiO)", file, @as(c_int, 0), @as(c_int, -1), &c._Py_NoneStruct);
            if (place != null) {
                const tuple = c.PyTuple_Pack(2, msg, place);
                c.Py_DecRef(place);
                if (tuple != null) {
                    c.PyErr_SetObject(c.PyExc_SyntaxError, tuple);
                    c.Py_DecRef(tuple);
                }
            }
            c.Py_DecRef(msg);
        }
    }
    c.Py_DecRef(kind);
    c.Py_DecRef(value);
    c.Py_DecRef(tb);
}
fn warn(t: *Tok, category: Obj, fmt: Str, ...) callconv(.c) c_int {
    var va = @cVaStart();
    defer @cVaEnd(&va);
    const msg = c.PyUnicode_FromFormatV(fmt, @ptrCast(&va));
    if (msg != null) {
        defer c.Py_DecRef(msg);
        if (c.PyErr_WarnExplicitObject(category, msg, t.filename, t.lineno, t.module, null) >= 0) return 0;
        if (c.PyErr_ExceptionMatches(category) != 0) {
            c.PyErr_Clear();
            _ = syntax(t, "%U", msg);
        }
    }
    t.done = c.E_ERROR;
    return -1;
}

// Validate without tracking rows on the success path. Locate the bad byte only on error.
fn ensure(line: Str, t: *Tok, first: c_int) callconv(.c) c_int {
    const data = line[0..c.strlen(line)];
    if (std.unicode.utf8ValidateSlice(data)) return 1;
    var start: usize = 0;
    var row = first;
    var i: usize = 0;
    while (i < data.len) {
        const width = std.unicode.utf8ByteSequenceLength(data[i]) catch break;
        if (data.len - i < width) break;
        _ = std.unicode.utf8Decode(data[i..][0..width]) catch break;
        if (data[i] == '\n') {
            row += 1;
            start = i + 1;
        }
        i += width;
    }
    const before: Str = if (t.filename == null) "" else " in file ";
    _ = at(t, line + start, @intCast(i - start + 1), row, -1, -1, "Non-UTF-8 code starting with '\\x%.2x'%s%V on line %i, but no encoding declared; see https://peps.python.org/pep-0263/ for details", @as(c_int, data[i]), before, t.filename, @as(Str, ""), row);
    return 0;
}
comptime {
    h.expose(&syntax, "_PyTokenizer_syntaxerror");
    h.expose(&range, "_PyTokenizer_syntaxerror_known_range");
    h.expose(&at, "_PyTokenizer_syntaxerror_at");
    h.expose(&indent, "_PyTokenizer_indenterror");
    h.expose(&warnEscape, "_PyTokenizer_warn_invalid_escape_sequence");
    h.expose(&initError, "_PyTokenizer_raise_init_error");
    h.expose(&warn, "_PyTokenizer_parser_warn");
    h.expose(&ensure, "_PyTokenizer_ensure_utf8");
}
