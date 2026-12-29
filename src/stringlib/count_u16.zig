//! Count CPython two-byte code points, including lone surrogates, as raw u16s.
//! Borrowed, naturally aligned input. No vector alignment or padding required.
const std = @import("std");
const Vec = @Vector(8, u16);

export fn zython_count_u16(ptr: [*]const u16, len: usize, needle: u16) usize {
    const data = ptr[0..len];
    const target: Vec = @splat(needle);
    var total: usize = 0;
    var i: usize = 0;
    while (len - i >= 8) {
        // Even for dense matches, 8191 * 8 = 65528 fits in the u16 reduction.
        const blocks = @min((len - i) / 8, 8191);
        var lanes: Vec = @splat(0);
        for (0..blocks) |_| {
            const words: Vec = data[i..][0..8].*;
            lanes += @intFromBool(words == target);
            i += 8;
        }
        total += @reduce(.Add, lanes);
    }
    for (data[i..]) |word| total += @intFromBool(word == needle);
    return total;
}

test "all matches and same low byte across reduction boundaries" {
    const data: [131073]u16 = @splat(0xffff);
    for ([_]usize{ 0, 1, 7, 8, 9, 31, 32, 33, 65527, 65528, 65529, 65536, 131073 }) |n| {
        try std.testing.expectEqual(n, zython_count_u16(&data, n, 0xffff));
        try std.testing.expectEqual(0, zython_count_u16(&data, n, 0xff));
    }
}

test "unaligned vector loads and tails match a scalar scan" {
    var data: [2056]u16 = undefined;
    for (&data, 0..) |*p, i| p.* = @intCast((i % 31) * 2071);
    for (0..8) |offset| {
        for (0..32) |k| {
            const key: u16 = @intCast(k * 2071);
            const slice = data[offset..][0 .. 2040 + k % 8];
            var expected: usize = 0;
            for (slice) |word| expected += @intFromBool(word == key);
            try std.testing.expectEqual(expected, zython_count_u16(slice.ptr, slice.len, key));
        }
    }
}
