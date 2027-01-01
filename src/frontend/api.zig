//! Tokenizer snapshots and borrowed views remain valid until the next mutation.
const c = @import("c");
const h = @import("common.zig");
const Tok = h.Tok;
const Token = h.Token;
fn status(t: *const Tok) callconv(.c) c_int {
    return t.done;
}
fn requirements(t: *const Tok) callconv(.c) c_int {
    return t.needs_newline;
}
fn info(t: *const Tok) callconv(.c) c._PyTokenizer_Info {
    var out: c._PyTokenizer_Info = .{
        .status = t.done,
        .implicit_newline = @intCast(t.implicit_newline),
        .diagnostic = t.diagnostic,
        .location = h.loc(t.lineno, if (t.line_start < 0) -1 else h.col(t)),
        .cursor = t.cur,
        .input_span = h.span(t.buf_offset, t.inp),
        .line_span = h.span(t.line_start, t.inp),
        .level = t.level,
        .delimiter_loc = h.loc(-1, -1),
        .in_formatted_string = @intFromBool(t.ftstring_depth != 0),
        .is_interactive = c._PyTok_ReaderIsInteractive(t),
        .is_file = @intFromBool(t.reader.*.fp != null and t.reader.*.fp != c.stdin),
        .filename = t.filename,
        .module = t.module,
        .encoding = t.reader.*.encoding,
    };
    if (t.level > 0) {
        const i: usize = @intCast(t.level - 1);
        out.delimiter = t.parenstack[i];
        out.delimiter_loc = h.loc(t.parenlinenostack[i], t.parencolstack[i]);
    }
    return out;
}
fn text(t: *const Tok, token: *const Token, n: *isize) callconv(.c) h.Str {
    if (token.span.start < 0) {
        n.* = 0;
        return "";
    }
    return view(t, token.span, n);
}
fn view(t: *const Tok, s: c._PyTok_Span, n: *isize) callconv(.c) h.Str {
    n.* = s.end - s.start;
    return h.ptr(t, s.start);
}
fn get(t: *const Tok, token: *const Token, v: *c._PyToken_View) callconv(.c) void {
    v.text = text(t, token, &v.length);
    v.end_line_start = t.line_start;
    const start = switch (token.type) {
        c.STRING, c.FSTRING_MIDDLE, c.TSTRING_MIDDLE => token.span.start - token.start_loc.byte_col,
        else => t.line_start,
    };
    v.line_span = h.span(start, t.inp);
    v.implicit_newline = t.implicit_newline;
    v.at_eof = @intFromBool(t.done == c.E_EOF);
}
fn line(t: *const Tok, no: isize, n: *isize) callconv(.c) h.Str {
    return c._PyTok_SourceLineView(&t.source, no, n);
}
fn context(t: *Tok, file: h.Obj, mod: h.Obj) callconv(.c) void {
    // Both inputs can alias an old field. Take both references first.
    c.Py_IncRef(file);
    c.Py_IncRef(mod);
    const oldfile = t.filename;
    t.filename = file;
    c.Py_DecRef(oldfile);
    const oldmod = t.module;
    t.module = mod;
    c.Py_DecRef(oldmod);
}
fn options(t: *Tok, extra: c_int, comments: c_int) callconv(.c) void {
    t.tok_extra_tokens = extra;
    t.type_comments = comments;
}
fn imply(t: *Tok) callconv(.c) void {
    c._PyLexer_ImplyDedents(t);
}
fn allow(t: *Tok, flag: c_int) callconv(.c) void {
    t.allow_incomplete_input = @intFromBool(flag != 0);
}
fn trailing(t: *const Tok) callconv(.c) c_int {
    const end = t.source.base_offset + t.source.len;
    var comment = false;
    var i = t.cur;
    while (i < end) : (i += 1) {
        switch (h.ptr(t, i)[0]) {
            0 => return 0,
            '\n' => comment = false,
            ' ', '\t', 12 => {},
            '#' => comment = true,
            else => if (!comment) return 1,
        }
    }
    return 0;
}
fn interactive(t: *const Tok) callconv(.c) c_int {
    return c._PyTok_ReaderIsInteractive(t);
}
fn stop(t: *Tok) callconv(.c) void {
    c._PyTok_ReaderStopInteractive(t);
}
comptime {
    h.expose(&status, "_PyTokenizer_GetStatus");
    h.expose(&requirements, "_PyTokenizer_GetNewlineRequirements");
    h.expose(&info, "_PyTokenizer_GetInfo");
    h.expose(&text, "_PyToken_TextView");
    h.expose(&view, "_PyTokenizer_SpanView");
    h.expose(&get, "_PyToken_GetView");
    h.expose(&line, "_PyTokenizer_LineView");
    h.expose(&context, "_PyTokenizer_SetContext");
    h.expose(&options, "_PyTokenizer_SetOptions");
    h.expose(&imply, "_PyTokenizer_ImplyDedents");
    h.expose(&allow, "_PyTokenizer_AllowIncompleteInput");
    h.expose(&trailing, "_PyTokenizer_HasTrailingStatement");
    h.expose(&interactive, "_PyTokenizer_IsInteractive");
    h.expose(&stop, "_PyTokenizer_StopInteractive");
}
