//! PyOS_strtoul and PyOS_strtol consume CPython's ASCII syntax, including
//! its special end positions for incomplete prefixes and base-zero inputs.
const std = @import("std");
extern const _Py_ctype_table: [256]c_uint;
extern const _PyLong_DigitValue: [256]u8;
extern fn __errno_location() *c_int;

const End = ?*[*]const u8;
const max = std.math.maxInt(c_ulong);
const signed_max = std.math.maxInt(c_long);

fn skipSpace(s: [*]const u8) [*]const u8 {
    var p = s;
    while (_Py_ctype_table[p[0]] & 8 != 0) p += 1;
    return p;
}

fn finish(end: End, p: [*]const u8, value: c_ulong) c_ulong {
    if (end) |out| out.* = p;
    return value;
}

fn rangeError() void {
    __errno_location().* = @backingInt(std.posix.E.RANGE);
}

// All d-digit inputs fit if base ** d <= 2 ** 64.
const safe_digits = blk: {
    @setEvalBranchQuota(5000);
    var limits: [37]usize = @splat(0);
    for (2..37) |base| {
        var power: u128 = 1;
        while (power * base <= max + 1) : (power *= base) limits[base] += 1;
    }
    break :blk limits;
};

export fn PyOS_strtoul(s: [*]const u8, end: End, radix: c_int) c_ulong {
    var p = skipSpace(s);
    if (radix != 0 and (radix < 2 or radix > 36)) return finish(end, p, 0);
    var base: c_ulong = if (radix == 0) 10 else @intCast(radix);
    if (p[0] == '0') {
        p += 1;
        const prefix: c_ulong = switch (p[0]) {
            'x', 'X' => 16,
            'o', 'O' => 8,
            'b', 'B' => 2,
            else => 0,
        };
        if (prefix != 0 and (radix == 0 or prefix == base)) {
            if (_PyLong_DigitValue[p[1]] >= prefix) return finish(end, p, 0);
            base = prefix;
            p += 1;
        } else if (radix == 0) {
            while (p[0] == '0') p += 1;
            return finish(end, skipSpace(p), 0);
        }
        while (p[0] == '0') p += 1;
    }

    var result: c_ulong = 0;
    for (0..safe_digits[base]) |_| {
        const d = _PyLong_DigitValue[p[0]];
        if (d >= base) return finish(end, p, result);
        result = result * base + d;
        p += 1;
    }
    // At most one additional significant digit can fit.
    const digit = _PyLong_DigitValue[p[0]];
    if (digit >= base) return finish(end, p, result);
    const product = @mulWithOverflow(result, base);
    const sum = @addWithOverflow(product[0], @as(c_ulong, digit));
    p += 1;
    if (product[1] == 0 and sum[1] == 0 and _PyLong_DigitValue[p[0]] >= base)
        return finish(end, p, sum[0]);
    if (end != null) {
        while (_PyLong_DigitValue[p[0]] < base) p += 1;
    }
    rangeError();
    return finish(end, p, max);
}

export fn PyOS_strtol(s: [*]const u8, end: End, radix: c_int) c_long {
    const p = skipSpace(s);
    const negative = p[0] == '-';
    const magnitude = PyOS_strtoul(p + @as(usize, @intFromBool(negative or p[0] == '+')), end, radix);
    if (magnitude <= signed_max) {
        const value: c_long = @intCast(magnitude);
        return if (negative) -value else value;
    }
    if (negative and magnitude == signed_max + 1) return std.math.minInt(c_long);
    // CPython also returns LONG_MAX for negative overflow.
    rangeError();
    return signed_max;
}
