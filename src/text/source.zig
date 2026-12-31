//! Retained tokenizer window. Appending invalidates borrowed line views.
const std = @import("std");
const Source = extern struct {
    bytes: ?[*]u8,
    base: usize,
    len: usize,
    cap: usize,
    lines: c_int,
};
extern fn PyMem_Realloc(?[*]u8, usize) ?[*]u8;
extern fn PyMem_Free(?[*]u8) void;
extern fn PyErr_NoMemory() ?*anyopaque;
extern fn PyErr_SetString(*anyopaque, [*:0]const u8) void;
extern var PyExc_SystemError: *anyopaque;
extern var PyExc_OverflowError: *anyopaque;
extern fn memchr([*]const u8, c_int, usize) ?[*]const u8;

export fn _PyTok_SourceInit(s: *Source) void {
    s.* = .{ .bytes = null, .base = 0, .len = 0, .cap = 0, .lines = 0 };
}
export fn _PyTok_SourceClear(s: *Source) void {
    PyMem_Free(s.bytes);
    _PyTok_SourceInit(s);
}
export fn _PyTok_SourceDiscard(s: *Source) void {
    s.base += s.len;
    s.len = 0;
    if (s.bytes) |ptr| ptr[0] = 0;
    s.lines = 0;
}

fn invalid() isize {
    PyErr_SetString(PyExc_SystemError, "invalid tokenizer source line");
    return -1;
}

fn noMemory() isize {
    _ = PyErr_NoMemory();
    return -1;
}

fn append(s: *Source, bytes: ?[*]const u8, length: isize, comptime newline: bool) isize {
    const src = bytes orelse return invalid();
    if (length < 0 or (!newline and length == 0)) return invalid();
    if (s.lines > 0 and (s.len == 0 or s.bytes.?[s.len - 1] != '\n')) return invalid();
    const n: usize = @intCast(length);
    const found = memchr(src, '\n', n);
    if (found) |p| {
        if (newline or p != src + (n - 1)) return invalid();
    }
    if (s.lines >= std.math.maxInt(c_int) - @as(c_int, @intFromBool(newline or found != null))) {
        PyErr_SetString(PyExc_OverflowError, "too many tokenizer source lines");
        return -1;
    }
    const max = std.math.maxInt(isize);
    const end = s.len + n + @intFromBool(newline);
    if (end >= max or s.base > max - end) return noMemory();
    if (end + 1 > s.cap) {
        var cap = @max(@as(usize, 8192), s.cap);
        while (cap < end + 1) {
            cap = if (cap > max / 2) end + 1 else cap * 2;
        }
        s.bytes = PyMem_Realloc(s.bytes, cap) orelse return noMemory();
        s.cap = cap;
    }
    const start = s.len;
    const dst = s.bytes.?;
    @memcpy(dst[start..][0..n], src[0..n]);
    if (newline) dst[end - 1] = '\n';
    dst[end] = 0;
    s.len = end;
    s.lines += 1;
    return @intCast(s.base + start);
}

export fn _PyTok_SourceAppendLine(s: *Source, bytes: ?[*]const u8, len: isize) isize {
    return append(s, bytes, len, false);
}
export fn _PyTok_SourceAppendLineWithNewline(s: *Source, bytes: ?[*]const u8, len: isize) isize {
    return append(s, bytes, len, true);
}
export fn _PyTok_SourceLineView(s: *const Source, lineno: isize, len: *isize) [*]const u8 {
    var line: [*]const u8 = if (s.bytes) |p| p else "";
    const end = line + s.len;
    var i = lineno;
    while (i > 1) : (i -= 1) {
        const br = memchr(line, '\n', end - line) orelse break;
        line = br + 1;
    }
    const stop = memchr(line, '\n', end - line) orelse end;
    len.* = @intCast(stop - line);
    return line;
}
