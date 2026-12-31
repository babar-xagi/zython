//! Compatibility symbols emitted by this pin's Python/pyfpe.o on Linux.
var PyFPE_counter: c_int = 0;

fn PyFPE_dummy(_: ?*anyopaque) callconv(.c) f64 {
    return 1.0;
}

comptime {
    @export(&PyFPE_dummy, .{ .name = "PyFPE_dummy", .visibility = .hidden });
    @export(&PyFPE_counter, .{ .name = "PyFPE_counter", .visibility = .hidden });
}
