//! Private parser arena. Blocks and their payloads share one PyMem allocation.
const std = @import("std");
const Obj = *anyopaque;
extern fn PyMem_Malloc(usize) ?Obj;
extern fn PyErr_NoMemory() ?Obj;

pub const default_size = 8192;
pub const Block = struct {
    capacity: usize,
    used: usize,
    next: ?*Block,
    data: [*]u8,

    pub fn create(size: usize) ?*Block {
        const bytes = std.math.add(usize, size, @sizeOf(Block)) catch return null;
        const b: *Block = @ptrCast(@alignCast(PyMem_Malloc(bytes) orelse return null));
        b.* = .{ .capacity = size, .used = 0, .next = null, .data = @as([*]u8, @ptrCast(b)) + @sizeOf(Block) };
        return b;
    }
};
pub const Arena = struct { head: *Block, current: *Block, objects: Obj };

// Keep allocation calls out of the frequent bump-pointer path.
noinline fn grow(a: *Arena, size: usize) ?Obj {
    const child = Block.create(@max(default_size, size)) orelse return PyErr_NoMemory();
    a.current.next = child;
    a.current = child;
    child.used = size;
    return @ptrCast(child.data);
}

pub inline fn alloc(a: *Arena, n: usize) ?Obj {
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
