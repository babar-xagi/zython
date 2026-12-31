//! Report the compiler used by the CPython build and its extensions.
export fn Py_GetCompiler() [*:0]const u8 {
    return @import("config").compiler;
}
