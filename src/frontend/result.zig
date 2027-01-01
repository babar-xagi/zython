//! Fixed (iN(nn)(nn)O) tokenizer result. PyTuple_SetItem steals the new reference.
const c = @import("c");
const h = @import("common.zig");
const Obj = h.Obj;

fn put(tuple: Obj, i: isize, value: Obj) bool {
    if (value != null and c.PyTuple_SetItem(tuple, i, value) == 0) return true;
    c.Py_DecRef(tuple);
    return false;
}
fn point(line: isize, col: isize) Obj {
    const pair = c.PyTuple_New(2);
    if (pair == null or !put(pair, 0, c.PyLong_FromSsize_t(line)) or !put(pair, 1, c.PyLong_FromSsize_t(col))) return null;
    return pair;
}
fn result(kind: c_int, text: Obj, row: isize, col: isize, endrow: isize, endcol: isize, line: Obj) callconv(.c) Obj {
    const out = c.PyTuple_New(5);
    if (out == null or !put(out, 0, c.PyLong_FromLong(kind))) {
        c.Py_DecRef(text);
        return null;
    }
    if (!put(out, 1, text) or !put(out, 2, point(row, col)) or !put(out, 3, point(endrow, endcol))) return null;
    c.Py_IncRef(line);
    if (!put(out, 4, line)) return null;
    return out;
}
comptime {
    h.expose(&result, "zython_token_result");
}
