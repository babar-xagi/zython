//! MACHDEP from the configured candidate Makefile.
export fn Py_GetPlatform() [*:0]const u8 {
    return @import("config").platform;
}
