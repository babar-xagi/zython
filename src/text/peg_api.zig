//! Preserve compile audit events before handing borrowed inputs to the PEG parser.
const Ptr = ?*anyopaque;
const Str = ?[*:0]const u8;
extern var _Py_NoneStruct: u8;
extern fn PySys_Audit([*:0]const u8, [*:0]const u8, ...) c_int;
extern fn _PyPegen_run_parser_from_string(Str, c_int, Ptr, Ptr, Ptr, Ptr, Ptr) Ptr;
extern fn _PyPegen_run_parser_from_file_pointer(Ptr, c_int, Ptr, Str, Str, Str, Ptr, Ptr, Ptr, Ptr) Ptr;

fn fromString(src: Str, file: Ptr, mode: c_int, flags: Ptr, arena: Ptr, module: Ptr, incomplete: Ptr) callconv(.c) Ptr {
    if (PySys_Audit("compile", "yO", src, file) < 0) return null;
    return _PyPegen_run_parser_from_string(src, mode, file, flags, arena, module, incomplete);
}

fn fromFile(fp: Ptr, file: Ptr, enc: Str, mode: c_int, ps1: Str, ps2: Str, flags: Ptr, err: Ptr, arena: Ptr) callconv(.c) Ptr {
    return interactive(fp, file, enc, mode, ps1, ps2, flags, err, null, arena);
}

fn interactive(fp: Ptr, file: Ptr, enc: Str, mode: c_int, ps1: Str, ps2: Str, flags: Ptr, err: Ptr, source: Ptr, arena: Ptr) callconv(.c) Ptr {
    if (PySys_Audit("compile", "OO", &_Py_NoneStruct, file) < 0) return null;
    return _PyPegen_run_parser_from_file_pointer(fp, mode, file, enc, ps1, ps2, flags, err, source, arena);
}

comptime {
    @export(&fromString, .{ .name = "_PyParser_ASTFromString", .visibility = .hidden });
    @export(&fromFile, .{ .name = "_PyParser_ASTFromFile", .visibility = .hidden });
    @export(&interactive, .{ .name = "_PyParser_InteractiveASTFromFile", .visibility = .hidden });
}
