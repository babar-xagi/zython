//! Private parser arena. Blocks and their payloads share one PyMem allocation.
const std = @import("std");
const Obj = *anyopaque;
extern fn PyMem_Malloc(usize) ?Obj;
extern fn PyMem_Free(?Obj) void;
extern fn PyErr_NoMemory() ?Obj;
extern fn PyList_New(isize) ?Obj;
extern fn PyList_Append(Obj, Obj) c_int;
extern fn Py_DecRef(Obj) void;

const shared = @import("arena_alloc.zig");
const Arena = shared.Arena;
const Block = shared.Block;
const default_size = shared.default_size;

fn fail() ?*Arena {
    _ = PyErr_NoMemory();
    return null;
}

export fn _PyArena_New() ?*Arena {
    const a: *Arena = @ptrCast(@alignCast(PyMem_Malloc(@sizeOf(Arena)) orelse return fail()));
    const first = Block.create(default_size) orelse {
        PyMem_Free(a);
        return fail();
    };
    const objects = PyList_New(0) orelse {
        PyMem_Free(first);
        PyMem_Free(a);
        return fail();
    };
    a.* = .{ .head = first, .current = first, .objects = objects };
    return a;
}

export fn _PyArena_Free(a: *Arena) void {
    var cursor: ?*Block = a.head;
    while (cursor) |block| {
        cursor = block.next;
        PyMem_Free(block);
    }
    Py_DecRef(a.objects);
    PyMem_Free(a);
}

export fn _PyArena_Malloc(a: *Arena, n: usize) ?Obj {
    return shared.alloc(a, n);
}

export fn _PyArena_AddPyObject(a: *Arena, obj: Obj) c_int {
    // Only a successful append transfers the caller's reference.
    const result = PyList_Append(a.objects, obj);
    if (result >= 0) Py_DecRef(obj);
    return result;
}
