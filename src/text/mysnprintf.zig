//! SysV x86-64 passes a va_list parameter by address.
const std = @import("std");
const Args = std.lang.VaList;
extern fn vsnprintf(?[*]u8, usize, [*:0]const u8, *Args) c_int;

export fn PyOS_snprintf(dst: ?[*]u8, n: usize, format: [*:0]const u8, ...) c_int {
    var args = @cVaStart();
    defer @cVaEnd(&args);
    return PyOS_vsnprintf(dst, n, format, &args);
}

export fn PyOS_vsnprintf(dst: ?[*]u8, n: usize, format: [*:0]const u8, args: *Args) c_int {
    const result = if (n >= std.math.maxInt(c_int)) -666 else vsnprintf(dst, n, format, args);
    if (n != 0) dst.?[n - 1] = 0;
    return result;
}
