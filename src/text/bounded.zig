//! Bounded counts for size-changing str.replace. Only the count is observable.
//! Each slice is valid up to n, so the final block may include extra matches.
extern fn zython_count_u8([*]const u8, usize, u8) usize;
extern fn zython_count_u16([*]const u16, usize, u16) usize;
extern fn zython_count_u32([*]const u32, usize, u32) usize;

fn scan(comptime T: type, comptime count: anytype, p: [*]const T, n: usize, ch: T, limit: usize) usize {
    var total: usize = 0;
    var i: usize = 0;
    while (i < n) {
        const step = @min(if (i == 0) @as(usize, 256) else 4096, n - i);
        total += count(p + i, step, ch);
        if (total >= limit) return limit;
        i += step;
    }
    return total;
}
fn one(p: [*]const u8, n: usize, ch: u8, limit: usize) callconv(.c) usize {
    return scan(u8, zython_count_u8, p, n, ch, limit);
}
fn two(p: [*]const u16, n: usize, ch: u16, limit: usize) callconv(.c) usize {
    return scan(u16, zython_count_u16, p, n, ch, limit);
}
fn four(p: [*]const u32, n: usize, ch: u32, limit: usize) callconv(.c) usize {
    return scan(u32, zython_count_u32, p, n, ch, limit);
}
comptime {
    @export(&one, .{ .name = "zython_bounded_u8", .visibility = .hidden });
    @export(&two, .{ .name = "zython_bounded_u16", .visibility = .hidden });
    @export(&four, .{ .name = "zython_bounded_u32", .visibility = .hidden });
}
