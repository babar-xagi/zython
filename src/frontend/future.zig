//! Scan leading future imports and retain the source range of the last one.
const c = @import("c");
const h = @import("common.zig");
const Obj = h.Obj;
extern fn _Py_CalculateSuggestions(Obj, Obj) Obj;
extern fn _PyUnicode_EqualToASCIIString(Obj, h.Str) c_int;
const names = [_]h.Str{
    c.FUTURE_NESTED_SCOPES,  c.FUTURE_GENERATORS,     c.FUTURE_DIVISION,         c.FUTURE_ABSOLUTE_IMPORT,
    c.FUTURE_WITH_STATEMENT, c.FUTURE_PRINT_FUNCTION, c.FUTURE_UNICODE_LITERALS, c.FUTURE_BARRY_AS_BDFL,
    c.FUTURE_GENERATOR_STOP, c.FUTURE_ANNOTATIONS,
};
fn reject(file: Obj, name: c.alias_ty, s: h.Str) void {
    if (c.strcmp(s, "braces") == 0) {
        c.PyErr_SetString(c.PyExc_SyntaxError, "not a chance");
    } else {
        const choices = c.Py_BuildValue("[ssssssssss]", names[0], names[1], names[2], names[3], names[4], names[5], names[6], names[7], names[8], names[9]);
        const hint = if (choices != null) _Py_CalculateSuggestions(choices, name.*.name) else null;
        const msg = "future feature '%.100s' is not defined";
        if (hint != null) {
            _ = c.PyErr_Format(c.PyExc_SyntaxError, msg ++ ". Did you mean: %R?", s, hint);
            c.Py_DecRef(hint);
        } else _ = c.PyErr_Format(c.PyExc_SyntaxError, msg, s);
        c.Py_DecRef(choices);
    }
    c.PyErr_RangedSyntaxLocationObject(file, name.*.lineno, name.*.col_offset +% 1, name.*.end_lineno, name.*.end_col_offset +% 1);
}
fn parse(mod: c.mod_ty, file: Obj, ff: *c._PyFutureFeatures) callconv(.c) c_int {
    ff.* = .{ .ff_features = 0, .ff_location = .{ .lineno = -1, .end_lineno = -1, .col_offset = -1, .end_col_offset = -1 } };
    const body = switch (mod.*.kind) {
        c.Module_kind => mod.*.v.Module.body,
        c.Interactive_kind => mod.*.v.Interactive.body,
        else => return 1,
    };
    if (body == null or body.*.size == 0) return 1;
    const start: usize = @intFromBool(c._PyAST_GetDocString(body) != null);
    // ASDL's trailing arrays extend past their single declared slot.
    const stmts: [*]c.stmt_ty = @ptrCast(&body.*.typed_elements);
    for (stmts[start..@intCast(body.*.size)]) |stmt| {
        if (stmt.*.kind != c.ImportFrom_kind) break;
        const from = stmt.*.v.ImportFrom;
        if (from.level != 0 or from.module == null or _PyUnicode_EqualToASCIIString(from.module, "__future__") == 0) break;
        if (from.names != null) {
            const items: [*]c.alias_ty = @ptrCast(&from.names.*.typed_elements);
            for (items[0..@intCast(from.names.*.size)]) |item| {
                const s = c.PyUnicode_AsUTF8(item.*.name);
                if (s == null) return 0;
                for (names, 0..) |name, i| {
                    if (c.strcmp(s, name) == 0) {
                        ff.ff_features |= switch (i) {
                            7 => c.CO_FUTURE_BARRY_AS_BDFL,
                            9 => c.CO_FUTURE_ANNOTATIONS,
                            else => @as(c_int, 0),
                        };
                        break;
                    }
                } else {
                    reject(file, item, s);
                    return 0;
                }
            }
        }
        ff.ff_location = .{ .lineno = stmt.*.lineno, .end_lineno = stmt.*.end_lineno, .col_offset = stmt.*.col_offset, .end_col_offset = stmt.*.end_col_offset };
    }
    return 1;
}
comptime {
    h.expose(&parse, "_PyFuture_FromAST");
}
