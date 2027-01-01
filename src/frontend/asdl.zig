//! The pinned macro reserves pointer-sized slots even for int sequences.
const c = @import("c");
const h = @import("common.zig");
const Seq = c.asdl_generic_seq;

fn make(n: isize, arena: ?*c.PyArena) callconv(.c) ?*Seq {
    const max = @import("std").math.maxInt(usize);
    const slot = @sizeOf(usize);
    if (n < 0 or n > (max - @sizeOf(Seq)) / slot + 1) {
        _ = c.PyErr_NoMemory();
        return null;
    }
    const extra = if (n > 0) n - 1 else 0;
    const bytes = @sizeOf(Seq) + @as(usize, @intCast(extra)) * slot;
    const ptr: [*]u8 = @ptrCast(c._PyArena_Malloc(arena, bytes) orelse {
        _ = c.PyErr_NoMemory();
        return null;
    });
    const seq: *Seq = @ptrCast(@alignCast(ptr));
    seq.size = n;
    seq.elements = &seq.typed_elements[0];
    @memset(ptr[@offsetOf(Seq, "typed_elements")..bytes], 0);
    return seq;
}
comptime {
    for (.{ c.asdl_identifier_seq, c.asdl_int_seq }) |T| {
        if (@sizeOf(T) != @sizeOf(Seq) or @offsetOf(T, "typed_elements") != @offsetOf(Seq, "typed_elements"))
            @compileError("ASDL layout mismatch");
    }
    for (.{ "generic", "identifier", "int" }) |name| h.expose(&make, "_Py_asdl_" ++ name ++ "_seq_new");
}
