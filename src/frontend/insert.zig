//! Memo insertion, update and NAME nodes. General lookup stays in CPython.
const c = @import("c");
const h = @import("common.zig");
const peg = @import("parser.zig");
const arena = @import("arena");
const Parser = peg.Parser;
const Memo = peg.Memo;
extern fn _PyPegen_new_identifier(*Parser, h.Str) h.Obj;

inline fn prepend(p: *Parser, idx: c_int, kind: c_int, node: ?*anyopaque) ?*Memo {
    // Reuse the arena's bump pointer. The failure path never publishes a node.
    const raw = arena.alloc(@ptrCast(@alignCast(p.arena)), @sizeOf(Memo)) orelse return null;
    const m: *Memo = @ptrCast(@alignCast(raw));
    const token = p.tokens[@intCast(idx)];
    m.* = .{ .kind = kind, .mark = p.mark, .node = node, .next = token.head };
    token.head = m;
    const bit: u6 = @truncate(@as(u32, @bitCast(kind)));
    token.mask |= @as(u64, 1) << bit;
    return m;
}
fn insert(p: *Parser, idx: c_int, kind: c_int, node: ?*anyopaque) callconv(.c) c_int {
    return if (prepend(p, idx, kind, node) == null) -1 else 0;
}
fn direct(p: *Parser, idx: c_int, kind: c_int) callconv(.c) ?*Memo {
    return prepend(p, idx, kind, null);
}
fn update(p: *Parser, idx: c_int, kind: c_int, node: ?*anyopaque) callconv(.c) c_int {
    var item = p.tokens[@intCast(idx)].head;
    while (item) |m| : (item = m.next) {
        if (m.kind == kind) {
            m.node = node;
            m.mark = p.mark;
            return 0;
        }
    }
    return insert(p, idx, kind, node);
}

fn failed(p: *Parser) h.Obj {
    p.err = 1;
    return null;
}
// Hot identifier lengths fit in two overlapping unaligned loads. Hash
// equality is only a filter. Always compare every byte within the token.
inline fn equal(a: h.Str, b: h.Str, len: usize) bool {
    if (len >= 4 and len <= 8) {
        const Word = *align(1) const u32;
        const front = @as(Word, @ptrCast(a)).* ^ @as(Word, @ptrCast(b)).*;
        const off = len - 4;
        const back = @as(Word, @ptrCast(a + off)).* ^ @as(Word, @ptrCast(b + off)).*;
        return (front | back) == 0;
    }
    return c.memcmp(a, b, len) == 0;
}

inline fn cached(p: *Parser, bytes: h.Obj) h.Obj {
    var key: [*c]u8 = undefined;
    var n: isize = undefined;
    // Exact bytes are the normal token representation. Read the same fields as
    // PyBytes_AS_STRING and PyBytes_GET_SIZE from the translated, pinned headers.
    // Keep type errors and subclass hashing in CPython.
    if (bytes.*.ob_type == &c.PyBytes_Type) {
        const token: *c.PyBytesObject = @ptrCast(@alignCast(bytes));
        key = &token.ob_sval;
        n = token.ob_base.ob_size;
    } else if (c.PyBytes_AsStringAndSize(bytes, &key, &n) < 0) return failed(p);
    const hash = c.PyObject_Hash(bytes);
    if (hash == -1) return failed(p);
    const slots = 2048;
    if (p.cache == null) {
        const raw = c.PyMem_Calloc(slots, @sizeOf(peg.Entry)) orelse {
            _ = c.PyErr_NoMemory();
            return failed(p);
        };
        p.cache = @ptrCast(@alignCast(raw));
    }
    // Keys and normalized values live in the parse arena, including the error pass.
    const pos: usize = @bitCast(hash);
    var free: ?*peg.Entry = null;
    for (0..8) |i| {
        const entry = &p.cache.?[(pos +% i) & (slots - 1)];
        if (entry.key == null) {
            free = entry;
            break;
        }
        if (entry.hash == hash and entry.len == n and equal(entry.key, key, @intCast(n)))
            return entry.value;
    }
    const value = _PyPegen_new_identifier(p, key);
    if (value == null) return failed(p);
    if (free) |e| e.* = .{ .key = key, .len = n, .hash = hash, .value = value };
    return value;
}
extern fn _PyPegen_is_memoized(*Parser, c_int, *c.expr_ty) c_int;

// Both callers have just consumed a NAME. Its token is already filled, so a
// clear mask bit proves a miss without rewinding the parser. A set bit can
// collide with another rule. Let CPython restore the mark on a real hit.
fn nameFromToken(p: *Parser, maybe: ?*peg.Token) callconv(.c) c.expr_ty {
    const t = maybe orelse return null;
    const mark = p.mark - 1;
    if (t.mask & (@as(u64, 1) << c.NAME) != 0) {
        p.mark = mark;
        var node: c.expr_ty = null;
        if (_PyPegen_is_memoized(p, c.NAME, &node) != 0) return node;
        p.mark = mark + 1;
    }
    const id = cached(p, t.bytes);
    if (id == null) return null;
    const node = c._PyAST_Name(id, c.Load, t.line, t.col, t.end_line, t.end_col, @ptrCast(p.arena));
    if (node != null and prepend(p, mark, c.NAME, @ptrCast(node)) == null) {
        p.err = 1;
        return null;
    }
    return node;
}
comptime {
    h.expose(&insert, "_PyPegen_insert_memo");
    h.expose(&direct, "_PyPegen_insert_memo_direct");
    h.expose(&update, "_PyPegen_update_memo");
    h.expose(&nameFromToken, "zython_name_from_token");
}
