//! CPython's weighted edit cost operates on UTF-8 bytes, including embedded NUL.
const std = @import("std");
const Obj = *anyopaque;
const Row = [40]usize;
extern fn PyUnicode_AsUTF8AndSize(Obj, *usize) ?[*]const u8;
extern fn zython_item_utf8(Obj, *usize) ?[*]const u8;
extern fn PyList_Size(Obj) isize;
extern fn zython_list_storage(Obj) *const ?[*]const Obj;
extern fn Py_IncRef(Obj) void;
extern fn PyMem_Malloc(usize) ?*Row;
extern fn PyMem_Free(*Row) void;
extern fn PyErr_NoMemory() ?Obj;

fn utf8(obj: Obj) ?[]const u8 {
    var n: usize = undefined;
    const p = PyUnicode_AsUTF8AndSize(obj, &n) orelse return null;
    return p[0..n];
}

fn cost(x: []const u8, y: []const u8, limit: usize, row: *Row) usize {
    if (x.ptr == y.ptr) return 0;
    var a = x;
    var b = y;
    // Identifiers frequently have long shared prefixes. Never read padding.
    while (a.len >= 8 and b.len >= 8) {
        const left: u64 = @bitCast(a[0..8].*);
        const right: u64 = @bitCast(b[0..8].*);
        if (left != right) break;
        a = a[8..];
        b = b[8..];
    }
    while (a.len != 0 and b.len != 0 and a[0] == b[0]) {
        a = a[1..];
        b = b[1..];
    }
    while (a.len != 0 and b.len != 0 and a[a.len - 1] == b[b.len - 1]) {
        a = a[0 .. a.len - 1];
        b = b[0 .. b.len - 1];
    }
    if (a.len == 0 or b.len == 0) return 2 * (a.len + b.len);
    if (limit == 0) return 1;
    if (a.len == 1 and b.len == 1)
        return if (std.ascii.toLower(a[0]) == std.ascii.toLower(b[0])) 1 else 2;
    if (a.len > b.len) std.mem.swap([]const u8, &a, &b);
    if (b.len > row.len or (b.len - a.len) * 2 > limit) return limit + 1;
    for (0..a.len) |i| row[i] = (i + 1) * 2;
    var result: usize = 0;
    for (b, 0..) |right, j| {
        var diagonal = j * 2;
        result = diagonal;
        var least: usize = std.math.maxInt(usize);
        for (a, 0..) |left, i| {
            const change: usize = if (left == right) 0 else if (std.ascii.toLower(left) == std.ascii.toLower(right)) 1 else 2;
            const next = @min(diagonal + change, @min(result, row[i]) + 2);
            diagonal = row[i];
            row[i] = next;
            result = next;
            least = @min(least, next);
        }
        if (least > limit) return limit + 1;
    }
    return result;
}

export fn _Py_UTF8_Edit_Cost(a: Obj, b: Obj, max_cost: isize) isize {
    const x = utf8(a) orelse return -1;
    const y = utf8(b) orelse return -1;
    const row = PyMem_Malloc(@sizeOf(Row)) orelse {
        _ = PyErr_NoMemory();
        return -1;
    };
    defer PyMem_Free(row);
    const limit: usize = if (max_cost == -1) 2 * @max(x.len, y.len) else @bitCast(max_cost);
    return @bitCast(cost(x, y, limit, row));
}

export fn _Py_CalculateSuggestions(items: Obj, name: Obj) ?Obj {
    const n = PyList_Size(items);
    if (n < 0 or n >= 750) return null;
    const text = utf8(name) orelse return null;
    const row = PyMem_Malloc(@sizeOf(Row)) orelse return PyErr_NoMemory();
    defer PyMem_Free(row);
    var best: ?Obj = null;
    var distance: usize = std.math.maxInt(isize);
    const storage = zython_list_storage(items);
    for (0..@intCast(n)) |i| {
        const item = storage.*.?[i];
        var len: usize = undefined;
        const raw = zython_item_utf8(item, &len) orelse return null;
        const other = raw[0..len];
        const limit = @min((text.len + other.len + 3) / 3, distance - 1);
        // Still request UTF-8 for every item so encoding failures propagate.
        if (limit == 0 or @max(text.len, len) - @min(text.len, len) > limit / 2) continue;
        const d = cost(text, other, limit, row);
        // Equal Unicode strings have identical UTF-8 encodings and cost zero.
        if (d != 0 and d <= limit) {
            best = item;
            distance = d;
        }
    }
    if (best) |obj| Py_IncRef(obj);
    return best;
}
