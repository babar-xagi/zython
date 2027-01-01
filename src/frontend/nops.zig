//! Compact a basic block without losing a line event or a jump target.
const h = @import("common.zig");
const c = @import("c");
const Inst = extern struct {
    op: c_int,
    arg: c_int,
    loc: c._Py_SourceLocation,
    target: ?*anyopaque,
    handler: ?*anyopaque,
};
const Block = extern struct {
    prefix: [24]u8,
    code: ?[*]Inst,
    next: ?*Block,
    used: c_int,
};
const nop = 25; // Guarded by the candidate's opcode and layout assertions.
fn nextLine(after: ?*Block) c_int {
    var block = after;
    while (block) |b| : (block = b.next) {
        if (b.used == 0) continue;
        for (b.code.?[0..@intCast(b.used)]) |*ins| {
            if (ins.op != nop or ins.loc.lineno >= 0) return ins.loc.lineno;
        }
        break;
    }
    return -1;
}
fn compact(b: *Block) callconv(.c) c_int {
    if (b.used == 0) return 0;
    const code = b.code.?[0..@intCast(b.used)];
    // Blocks with no NOP need no source location reads or writes.
    var src: usize = 0;
    while (src < code.len and code[src].op != nop) src += 1;
    if (src == code.len) return 0;
    var dest = src;
    var prev = if (src > 0) code[src - 1].loc.lineno else -1;
    while (src < code.len) : (src += 1) {
        const ins = &code[src];
        const line = ins.loc.lineno;
        if (ins.op == nop) {
            if (line < 0 or prev == line) continue;
            if (src + 1 < code.len) {
                const following = &code[src + 1];
                if (following.loc.lineno == line) continue;
                if (following.loc.lineno < 0) {
                    following.loc = ins.loc;
                    continue;
                }
            } else if (line == nextLine(b.next)) continue;
        }
        if (src != dest) code[dest] = ins.*;
        dest += 1;
        prev = line;
    }
    b.used = @intCast(dest);
    @memset(@import("std").mem.sliceAsBytes(code[dest..]), 0);
    return @intCast(code.len - dest);
}
comptime {
    h.expose(&compact, "zython_compact_nops");
}
