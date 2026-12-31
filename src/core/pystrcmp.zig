//! Compare borrowed char buffers as unsigned bytes. Preserve the exact difference.
extern const _Py_ctype_tolower: [256]u8;

fn compare(a: [*]const u8, b: [*]const u8, limit: ?usize) c_int {
    var i: usize = 0;
    while (true) : (i += 1) {
        const x: c_int = _Py_ctype_tolower[a[i]];
        const y: c_int = _Py_ctype_tolower[b[i]];
        if (x != y or x == 0 or (limit != null and i + 1 == limit.?)) return x - y;
    }
}

export fn PyOS_mystrnicmp(a: ?[*]const u8, b: ?[*]const u8, size: isize) c_int {
    if (size == 0) return 0;
    // The C loop compares the first byte even for negative sizes.
    return compare(a.?, b.?, @intCast(@max(1, size)));
}

export fn PyOS_mystricmp(a: [*]const u8, b: [*]const u8) c_int {
    return compare(a, b, null);
}
