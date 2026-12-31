//! Lowercase hex for bytes, memoryview and binascii. The caller owns input.
//! Allocate the exact result and write only within that new buffer.
const std = @import("std");
const Obj = *anyopaque;
extern fn PyObject_Size(Obj) isize;
extern fn PyErr_NoMemory() ?Obj;
extern fn PyErr_SetString(Obj, [*:0]const u8) void;
extern var PyExc_ValueError: Obj;
extern var PyExc_TypeError: Obj;
extern fn PyBytesWriter_Create(usize) ?Obj;
extern fn PyBytesWriter_GetData(Obj) [*]u8;
extern fn PyBytesWriter_Finish(Obj) ?Obj;
extern fn PyUnicode_New(usize, u32) ?Obj;
extern fn zython_sep(Obj) c_int;
extern fn zython_unicode_data(Obj) [*]u8;

const Vec = @Vector(16, u8);
const pairs = blk: {
    const digits = "0123456789abcdef";
    var table: [256][2]u8 = undefined;
    for (0..256) |i| table[i] = .{ digits[i >> 4], digits[i & 15] };
    break :blk table;
};

fn ascii(n: Vec) Vec {
    return n + @select(u8, n > @as(Vec, @splat(9)), @as(Vec, @splat('a' - 10)), @as(Vec, @splat('0')));
}

fn encode(src: [*]const u8, dst: [*]u8, n: usize) void {
    var i: usize = 0;
    while (n - i >= 16) : (i += 16) {
        const bytes: Vec = src[i..][0..16].*;
        const hi = ascii(bytes >> @splat(4));
        const lo = ascii(bytes & @as(Vec, @splat(15)));
        dst[2 * i ..][0..16].* = @shuffle(u8, hi, lo, @Vector(16, i32){ 0, -1, 1, -2, 2, -3, 3, -4, 4, -5, 5, -6, 6, -7, 7, -8 });
        dst[2 * i + 16 ..][0..16].* = @shuffle(u8, hi, lo, @Vector(16, i32){ 8, -9, 9, -10, 10, -11, 11, -12, 12, -13, 13, -14, 14, -15, 15, -16 });
    }
    while (i < n) : (i += 1) dst[2 * i ..][0..2].* = pairs[src[i]];
}

fn fail(exc: Obj, msg: [*:0]const u8) ?Obj {
    PyErr_SetString(exc, msg);
    return null;
}

fn hex(input: ?[*]const u8, n: usize, sep: ?Obj, group: isize, comptime bytes: bool) ?Obj {
    var ch: u8 = 0;
    if (sep) |obj| {
        const len = PyObject_Size(obj);
        if (len < 0) return null;
        if (len != 1) return fail(PyExc_ValueError, "sep must be length 1.");
        const value = zython_sep(obj);
        if (value == -2) return fail(PyExc_TypeError, "sep must be str or bytes.");
        if (value < 0 or (!bytes and value > 127)) return fail(PyExc_ValueError, "sep must be ASCII.");
        ch = @intCast(value);
    }
    const width: usize = if (sep != null) @abs(group) else 0;
    const separators = if (width > 0 and width < n) (n - 1) / width else 0;
    const half = std.math.maxInt(isize) / 2;
    if (separators >= half or n >= half - separators) return PyErr_NoMemory();
    const size = 2 * n + separators;
    const output = (if (bytes) PyBytesWriter_Create(size) else PyUnicode_New(size, 127)) orelse return null;
    const dst = if (bytes) PyBytesWriter_GetData(output) else zython_unicode_data(output);
    if (n != 0) {
        const src = input.?;
        if (separators == 0) {
            encode(src, dst, n);
        } else {
            // Positive group sizes anchor on the right. Emit both directions forward.
            var start: usize = 0;
            var stop = if (group > 0) n - separators * width else width;
            for (0..separators) |k| {
                while (start < stop) : (start += 1) dst[2 * start + k ..][0..2].* = pairs[src[start]];
                dst[2 * start + k] = ch;
                stop += width;
            }
            encode(src + start, dst + 2 * start + separators, n - start);
        }
    }
    return if (bytes) PyBytesWriter_Finish(output) else output;
}

export fn _Py_strhex(p: ?[*]const u8, n: usize) ?Obj {
    return hex(p, n, null, 0, false);
}
fn asBytes(p: ?[*]const u8, n: usize) callconv(.c) ?Obj {
    return hex(p, n, null, 0, true);
}
fn withSep(p: ?[*]const u8, n: usize, sep: ?Obj, group: isize) callconv(.c) ?Obj {
    return hex(p, n, sep, group, false);
}
export fn _Py_strhex_bytes_with_sep(p: ?[*]const u8, n: usize, sep: ?Obj, group: isize) ?Obj {
    return hex(p, n, sep, group, true);
}
comptime {
    @export(&asBytes, .{ .name = "_Py_strhex_bytes", .visibility = .hidden });
    @export(&withSep, .{ .name = "_Py_strhex_with_sep", .visibility = .hidden });
}
