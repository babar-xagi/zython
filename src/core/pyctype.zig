//! Locale-independent byte tables for Include/cpython/pyctype.h.
const Tables = struct {
    flags: [256]c_uint,
    lower: [256]u8,
    upper: [256]u8,
};

const tables = blk: {
    @setEvalBranchQuota(5000);
    var t: Tables = undefined;
    for (0..256) |i| {
        const byte: u8 = @intCast(i);
        t.flags[i] = switch (byte) {
            'a'...'f' => 1 | 16,
            'g'...'z' => 1,
            'A'...'F' => 2 | 16,
            'G'...'Z' => 2,
            '0'...'9' => 4 | 16,
            ' ', 9...13 => 8,
            else => 0,
        };
        t.lower[i] = if (t.flags[i] & 2 != 0) byte + 32 else byte;
        t.upper[i] = if (t.flags[i] & 1 != 0) byte - 32 else byte;
    }
    break :blk t;
};

export const _Py_ctype_table = tables.flags;
export const _Py_ctype_tolower = tables.lower;
export const _Py_ctype_toupper = tables.upper;
