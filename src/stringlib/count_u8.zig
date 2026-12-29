//! Count matches in a borrowed, possibly unaligned byte slice.
//! The caller retains ownership and supplies exactly len readable bytes.
const std = @import("std");
const Vec = @Vector(16, u8);

export fn zython_count_u8(ptr: [*]const u8, len: usize, needle: u8) usize {
    const data = ptr[0..len];
    const target: Vec = @splat(needle);
    var total: usize = 0;
    var i: usize = 0;
    while (len - i >= 16) {
        // A lane receives at most 255 increments before widening. The sum
        // of a batch fits in u16 even if every byte is a match.
        const blocks = @min((len - i) / 16, 255);
        var lanes: Vec = @splat(0);
        for (0..blocks) |_| {
            const bytes: Vec = data[i..][0..16].*;
            lanes += @intFromBool(bytes == target);
            i += 16;
        }
        total += @reduce(.Add, @as(@Vector(16, u16), lanes));
    }
    for (data[i..]) |byte| total += @intFromBool(byte == needle);
    return total;
}

test "all matches at vector and accumulator boundaries" {
    const data: [32769]u8 = @splat(255);
    for ([_]usize{ 0, 1, 15, 16, 17, 127, 128, 4079, 4080, 4081, 4096, 8160, 32769 }) |n| {
        try std.testing.expectEqual(n, zython_count_u8(&data, n, 255));
        try std.testing.expectEqual(0, zython_count_u8(&data, n, 0));
    }
}

test "unaligned slices with nonuniform lanes and scalar tails" {
    var data: [8256]u8 = undefined;
    for (&data, 0..) |*p, i| p.* = @truncate(i * 37);
    for (0..32) |offset| {
        for (0..256) |key| {
            const bytes = data[offset..][0 .. 8192 + key % 16];
            var expected: usize = 0;
            for (bytes) |byte| expected += @intFromBool(byte == key);
            try std.testing.expectEqual(expected, zython_count_u8(bytes.ptr, bytes.len, @intCast(key)));
        }
    }
}
