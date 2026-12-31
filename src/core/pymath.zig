//! x86-64 Linux x87 control word. Do not change the SSE control register.
fn _Py_get_387controlword() callconv(.c) c_ushort {
    var value: c_ushort = undefined;
    asm volatile ("fnstcw (%[ptr])"
        :
        : [ptr] "r" (&value),
        : .{ .memory = true });
    return value;
}

fn _Py_set_387controlword(value: c_ushort) callconv(.c) void {
    asm volatile ("fldcw (%[ptr])"
        :
        : [ptr] "r" (&value),
        : .{ .memory = true });
}

comptime {
    @export(&_Py_get_387controlword, .{ .name = "_Py_get_387controlword", .visibility = .hidden });
    @export(&_Py_set_387controlword, .{ .name = "_Py_set_387controlword", .visibility = .hidden });
}
