//! Stack entries are borrowed. GC traversal requires the raw allocator.
const Chunk = extern struct {
    prev: ?*Chunk,
    n: isize,
    objects: [254]?*anyopaque,
};
const Stack = extern struct { head: ?*Chunk };
extern fn zython_stack_pop() ?*Chunk;
extern fn zython_stack_release(*Chunk) void;
extern fn PyMem_RawMalloc(usize) ?*anyopaque;

fn new() callconv(.c) ?*Chunk {
    const buf = zython_stack_pop() orelse
        @as(*Chunk, @ptrCast(@alignCast(PyMem_RawMalloc(@sizeOf(Chunk)) orelse return null)));
    buf.prev = null;
    buf.n = 0;
    return buf;
}

fn free(buf: *Chunk) callconv(.c) void {
    zython_stack_release(buf);
}

fn clear(stack: *Stack) callconv(.c) void {
    while (stack.head) |buf| {
        stack.head = buf.prev;
        buf.n = 0;
        free(buf);
    }
}

fn merge(dst: *Stack, src: *Stack) callconv(.c) void {
    const head = src.head orelse return;
    if (dst.head != null) {
        var tail = head;
        while (tail.prev) |prev| tail = prev;
        tail.prev = dst.head;
    }
    dst.head = head;
    src.head = null;
}

comptime {
    @export(&new, .{ .name = "_PyObjectStackChunk_New", .visibility = .hidden });
    @export(&free, .{ .name = "_PyObjectStackChunk_Free", .visibility = .hidden });
    @export(&clear, .{ .name = "_PyObjectStack_Clear", .visibility = .hidden });
    @export(&merge, .{ .name = "_PyObjectStack_Merge", .visibility = .hidden });
}
