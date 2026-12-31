// /*---------------------------------------------------------------------------*
//  * <RCS keywords>
//  *
//  * C++ Library
//  *
//  * Copyright 1992-1994, David Gottner
//  *
//  *                    All Rights Reserved
//  *
//  * Permission to use, copy, modify, and distribute this software and its
//  * documentation for any purpose and without fee is hereby granted,
//  * provided that the above copyright notice, this permission notice and
//  * the following disclaimer notice appear unmodified in all copies.
//  *
//  * I DISCLAIM ALL WARRANTIES WITH REGARD TO THIS SOFTWARE, INCLUDING ALL
//  * IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS.  IN NO EVENT SHALL I
//  * BE LIABLE FOR ANY SPECIAL, INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY
//  * DAMAGES WHATSOEVER RESULTING FROM LOSS OF USE, DATA, OR PROFITS, WHETHER
//  * IN AN ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING OUT
//  * OF OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.
//  *---------------------------------------------------------------------------*/
//
// /* Modified to support --help and --version, as well as /? on Windows
//  * by Georg Brandl. */
//
//! Linux wchar_t and the field order in Include/internal/pycore_getopt.h.
//! argv owns every string. Options retain pointers into that storage.
const Wide = [*:0]const c_int;
const Options = extern struct {
    errors: c_int,
    index: isize,
    arg: ?Wide,
    ptr: Wide,
    argc: isize,
    argv: [*]const Wide,
};

extern var stderr: *anyopaque;
extern fn fprintf(*anyopaque, [*:0]const u8, ...) c_int;
const empty = [_:0]c_int{};

fn equal(p: Wide, ascii: []const u8) bool {
    for (ascii, 0..) |ch, i| if (p[i] != ch) return false;
    return p[ascii.len] == 0;
}

fn _PyOS_GetOpt_Init(opt: *Options, argc: isize, argv: [*]const Wide) callconv(.c) void {
    opt.* = .{ .errors = 1, .index = 1, .arg = null, .ptr = &empty, .argc = argc, .argv = argv };
}

fn take(opt: *Options) Wide {
    const value = opt.argv[@intCast(opt.index)];
    opt.index += 1;
    return value;
}

fn longOption(opt: *Options) c_int {
    const arg = opt.argv[@intCast(opt.index - 1)];
    if (opt.ptr[0] == 0) {
        if (opt.errors != 0) _ = fprintf(stderr, "Expected long option\n");
        return -1;
    }
    const names = [_][]const u8{ "check-hash-based-pycs", "help-all", "help-env", "help-xoptions" };
    for (names, 0..) |name, i| {
        if (!equal(opt.ptr, name)) continue;
        opt.ptr = &empty;
        if (i == 0) {
            if (opt.index >= opt.argc) {
                if (opt.errors != 0) _ = fprintf(stderr, "Argument expected for the %ls options\n", arg);
                return '_';
            }
            opt.arg = take(opt);
        }
        return @intCast(i + 1);
    }
    if (opt.errors != 0) _ = fprintf(stderr, "Invalid option '%ls'\n", arg);
    return '_';
}

fn _PyOS_GetOpt(opt: *Options) callconv(.c) c_int {
    if (opt.ptr[0] == 0) {
        if (opt.index >= opt.argc) return -1;
        const arg = opt.argv[@intCast(opt.index)];
        if (arg[0] != '-' or arg[1] == 0) return -1;
        opt.index += 1;
        if (equal(arg, "--")) return -1;
        if (equal(arg, "--help")) return 'h';
        if (equal(arg, "--version")) return 'V';
        opt.ptr = arg + 1;
    }

    const option = opt.ptr[0];
    opt.ptr += 1;
    if (option == '-') return longOption(opt);
    const short = "bBc:dEhiIm:OPqRsStuvVW:xX:?";
    for (short, 0..) |ch, i| {
        if (ch != option) continue;
        if (short[i + 1] == ':') {
            if (opt.ptr[0] != 0) {
                opt.arg = opt.ptr;
                opt.ptr = &empty;
            } else if (opt.index < opt.argc) {
                opt.arg = take(opt);
            } else {
                if (opt.errors != 0) _ = fprintf(stderr, "Argument expected for the -%lc option\n", option);
                return '_';
            }
        }
        return option;
    }
    if (opt.errors != 0) _ = fprintf(stderr, "Invalid option '-%lc'\n", option);
    return '_';
}

comptime {
    @export(&_PyOS_GetOpt, .{ .name = "_PyOS_GetOpt", .visibility = .hidden });
    @export(&_PyOS_GetOpt_Init, .{ .name = "_PyOS_GetOpt_Init", .visibility = .hidden });
}
