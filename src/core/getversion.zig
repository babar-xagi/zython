//! Build once during interpreter initialization and return stable storage.
const config = @import("config");
extern fn Py_GetBuildInfo() [*:0]const u8;
extern fn Py_GetCompiler() [*:0]const u8;
extern fn PyOS_snprintf([*]u8, usize, [*:0]const u8, ...) c_int;

export const Py_Version: c_ulong = config.hex_version;
var initialized = false;
var version: [300]u8 = @splat(0);

fn _Py_InitVersion() callconv(.c) void {
    if (initialized) {
        @branchHint(.likely);
        return;
    }
    initialized = true;
    _ = PyOS_snprintf(&version, version.len, "%.80s (%.80s) %.80s", config.version, Py_GetBuildInfo(), Py_GetCompiler());
}

export fn Py_GetVersion() [*]const u8 {
    _Py_InitVersion();
    return &version;
}

comptime {
    @export(&_Py_InitVersion, .{ .name = "_Py_InitVersion", .visibility = .hidden });
}
