//! Derived at compile time from Grammar/Tokens by tools/token_data.py.
const grammar = @import("config");
export const _PyParser_TokenNames = grammar.token_names;

const single = blk: {
    var t: [128]u8 = @splat(grammar.op);
    for (grammar.operators) |pair| {
        if (pair[0].len == 1) t[pair[0][0]] = pair[1];
    }
    break :blk t;
};

export fn _PyToken_OneChar(a: c_int) c_int {
    return if (a >= 0 and a < 128) single[@intCast(a)] else grammar.op;
}

const double = blk: {
    var t: [128][128]u8 = @splat(@splat(grammar.op));
    for (grammar.operators) |pair| {
        if (pair[0].len == 2) t[pair[0][0]][pair[0][1]] = pair[1];
    }
    break :blk t;
};

export fn _PyToken_TwoChars(a: c_int, b: c_int, barry: c_int) c_int {
    if (a == '<' and b == '>' and barry != 0) return grammar.neq;
    if (a < 0 or b < 0 or a >= 128 or b >= 128) return grammar.op;
    return double[@intCast(a)][@intCast(b)];
}

export fn _PyToken_ThreeChars(a: c_int, b: c_int, c: c_int) c_int {
    inline for (grammar.operators) |pair| {
        if (pair[0].len == 3 and a == pair[0][0] and b == pair[0][1] and c == pair[0][2]) return pair[1];
    }
    return grammar.op;
}
