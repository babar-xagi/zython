//! Count raw Py_UCS4 elements. The caller owns the naturally aligned buffer.
//! Loads require neither vector alignment nor padding beyond the slice.
const std = @import("std");
const Vec = @Vector(4, u32);

export fn zython_count_u32(ptr: [*]const u32, len: usize, needle: u32) usize {
    const data = ptr[0..len];
    const target: Vec = @splat(needle);
    var total: usize = 0;
    var i: usize = 0;
    while (len - i >= 4) {
        // At most 65536 matches per reduction, even on very long dense inputs.
        const blocks = @min((len - i) / 4, 16384);
        var lanes: Vec = @splat(0);
        for (0..blocks) |_| {
            const words: Vec = data[i..][0..4].*;
            lanes += @intFromBool(words == target);
            i += 4;
        }
        total += @reduce(.Add, lanes);
    }
    for (data[i..]) |word| total += @intFromBool(word == needle);
    return total;
}

test "dense matches across batches preserve all code point bits" {
    const data: [131073]u32 = @splat(0x10ffff);
    for ([_]usize{ 0, 1, 3, 4, 5, 31, 32, 33, 65535, 65536, 65537, 131073 }) |n| {
        try std.testing.expectEqual(n, zython_count_u32(&data, n, 0x10ffff));
        try std.testing.expectEqual(0, zython_count_u32(&data, n, 0xffff));
    }
}

test "each alignment and tail matches a scalar scan" {
    const keys = [_]u32{ 0, 0xd800, 0xffff, 0x10000, 0x1ffff, 0x1f40d, 0x10ffff };
    var data: [2056]u32 = undefined;
    for (&data, 0..) |*p, i| p.* = keys[i % keys.len];
    for (0..4) |offset| {
        for (0..4) |tail| {
            const slice = data[offset..][0 .. 2048 + tail];
            for (keys) |key| {
                var expected: usize = 0;
                for (slice) |word| expected += @intFromBool(word == key);
                try std.testing.expectEqual(expected, zython_count_u32(slice.ptr, slice.len, key));
            }
        }
    }
}
