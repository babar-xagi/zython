//! Private parser arena. Blocks and their payloads share one PyMem allocation.
const std = @import("std");
const Obj = *anyopaque;
extern fn PyMem_Malloc(usize) ?Obj;
extern fn PyMem_Free(?Obj) void;
extern fn PyErr_NoMemory() ?Obj;
extern fn PyList_New(isize) ?Obj;
extern fn PyList_Append(Obj, Obj) c_int;
extern fn Py_DecRef(Obj) void;

const default_size = 8192;
const Block = struct {
    capacity: usize,
    used: usize,
    next: ?*Block,
    data: [*]u8,

    fn create(size: usize) ?*Block {
        const bytes = std.math.add(usize, size, @sizeOf(Block)) catch return null;
        const b: *Block = @ptrCast(@alignCast(PyMem_Malloc(bytes) orelse return null));
        b.* = .{ .capacity = size, .used = 0, .next = null, .data = @as([*]u8, @ptrCast(b)) + @sizeOf(Block) };
        return b;
    }
};
const Arena = struct { head: *Block, current: *Block, objects: Obj };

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

// Keep allocation calls out of the frequent bump-pointer path.
noinline fn grow(a: *Arena, size: usize) ?Obj {
    const child = Block.create(@max(default_size, size)) orelse return PyErr_NoMemory();
    a.current.next = child;
    a.current = child;
    child.used = size;
    return @ptrCast(child.data);
}

export fn _PyArena_Malloc(a: *Arena, n: usize) ?Obj {
    const size = (std.math.add(usize, n, 7) catch return PyErr_NoMemory()) & ~@as(usize, 7);
    const block = a.current;
    if (size > block.capacity - block.used) {
        @branchHint(.unlikely);
        return grow(a, size);
    }
    const ptr = block.data + block.used;
    block.used += size;
    return @ptrCast(ptr);
}

export fn _PyArena_AddPyObject(a: *Arena, obj: Obj) c_int {
    // Only a successful append transfers the caller's reference.
    const result = PyList_Append(a.objects, obj);
    if (result >= 0) Py_DecRef(obj);
    return result;
}
