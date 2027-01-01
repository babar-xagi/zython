//! Source cookies, line normalization and incremental decoding.
const c = @import("c");
const h = @import("common.zig");
const std = @import("std");
const Obj = h.Obj;
const Str = h.Str;
const Tok = h.Tok;
const Chunk = c._PyTok_Chunk;
const Buf = [*c]u8;
extern fn _PyCodec_LookupTextEncoding(Str, Str) Obj;
extern fn _PyCodecInfo_GetIncrementalDecoder(Obj, Str) Obj;
extern fn zython_decoder_call(Obj, Obj, c_int) Obj;
extern fn zython_decoder_state(Obj) Obj;
extern fn zython_input_matches(Obj, Buf) c_int;
extern fn zython_state_pending(Obj) c_int;
extern fn zython_non_unicode_type(Obj) Str;

fn alloc(n: isize) Buf {
    if (n >= 0 and n < std.math.maxInt(isize)) {
        if (c.PyMem_Malloc(@intCast(n + 1))) |ptr| return @ptrCast(ptr);
    }
    _ = c.PyErr_NoMemory();
    return null;
}
fn copy(data: Str, n: isize) callconv(.c) Buf {
    const out = alloc(n);
    if (out == null) return null;
    if (n > 0) @memcpy(out[0..@intCast(n)], data[0..@intCast(n)]);
    out[@intCast(n)] = 0;
    return out;
}
fn release(chunk: *Chunk) void {
    switch (chunk.ownership) {
        c._PYTOK_CHUNK_PYMEM => c.PyMem_Free(chunk.data),
        c._PYTOK_CHUNK_PYOBJECT => c.Py_DecRef(chunk.owner),
        else => {},
    }
}
fn clear(chunk: *Chunk) callconv(.c) void {
    release(chunk);
    chunk.* = .{};
}
fn failure(t: *Tok, file: bool) c_int {
    t.done = if (c.PyErr_ExceptionMatches(c.PyExc_MemoryError) != 0) c.E_NOMEM else c.E_DECODE;
    if (file and t.reader.*.kind == c._PYTOK_READER_FILE)
        c._PyTokenizer_raise_init_error(if (t.filename != null) t.filename else &c._Py_NoneStruct);
    return -1;
}
fn unicode(t: *Tok, chunk: *Chunk, obj: Obj, strip: bool) c_int {
    var n: isize = 0;
    const s = c.PyUnicode_AsUTF8AndSize(obj, &n);
    if (s == null) {
        c.Py_DecRef(obj);
        return failure(t, false);
    }
    const off: usize = if (strip and n >= 3 and std.mem.eql(u8, s[0..3], "\xef\xbb\xbf")) 3 else 0;
    // Keep the Unicode owner alive while the chunk borrows its UTF-8 storage.
    release(chunk);
    chunk.owner = obj;
    chunk.data = @constCast(s + off);
    chunk.len = n - @as(isize, @intCast(off));
    chunk.ownership = c._PYTOK_CHUNK_PYOBJECT;
    return 0;
}
fn normalize(data: Str, n: isize, out_len: *isize) callconv(.c) Buf {
    const out = alloc(n);
    if (out == null) return null;
    var i: usize = 0;
    var j: usize = 0;
    while (i < n) : (i += 1) {
        const ch = data[i];
        if (ch == '\r' and i + 1 < n and data[i + 1] == '\n') i += 1;
        out[j] = if (ch == '\r') '\n' else ch;
        j += 1;
    }
    out[j] = 0;
    out_len.* = @intCast(j);
    return out;
}
fn setEncoding(t: *Tok, enc: Str) callconv(.c) c_int {
    const value = copy(enc, @intCast(c.strlen(enc)));
    if (value == null) {
        t.done = c.E_NOMEM;
        return -1;
    }
    c.PyMem_Free(t.reader.*.encoding);
    t.reader.*.encoding = value;
    return 0;
}

fn canonical(name: []const u8) []const u8 {
    var prefix: [12]u8 = undefined;
    const s = prefix[0..@min(name.len, prefix.len)];
    for (s, 0..) |*b, i| b.* = if (name[i] == '_') '-' else std.ascii.toLower(name[i]);
    inline for (.{ "utf-8", "latin-1", "iso-8859-1", "iso-latin-1" }, 0..) |match, i| {
        if (std.mem.eql(u8, s, match) or std.mem.startsWith(u8, s, match ++ "-"))
            return if (i == 0) "utf-8" else "iso-8859-1";
    }
    return name;
}
fn cookie(s: []const u8, again: *bool) ?[]const u8 {
    again.* = true;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        switch (s[i]) {
            '#' => break,
            '\r', '\n' => return null,
            ' ', '\t', 12 => {},
            else => {
                again.* = false;
                return null;
            },
        }
    }
    while (i + 6 < s.len) : (i += 1) {
        if (s[i] != 'c' or !std.mem.eql(u8, s[i..][0..6], "coding")) continue;
        var j = i + 6;
        if (s[j] != ':' and s[j] != '=') continue;
        j += 1;
        while (j < s.len and (s[j] == ' ' or s[j] == '\t')) j += 1;
        const start = j;
        while (j < s.len) : (j += 1) {
            if (!std.ascii.isAlphanumeric(s[j]) and s[j] != '-' and s[j] != '_' and s[j] != '.') break;
        }
        if (j > start) return canonical(s[start..j]);
    }
    return null;
}
fn view(chunk: *const Chunk) []const u8 {
    return if (chunk.len == 0) "" else chunk.data[0..@intCast(chunk.len)];
}
fn detect(t: *Tok, first: *const Chunk, second: ?*const Chunk, final: c_int, bom_len: *isize) callconv(.c) c_int {
    const bom = std.mem.startsWith(u8, view(first), "\xef\xbb\xbf");
    bom_len.* = if (bom) 3 else 0;
    var line = view(first)[@intCast(bom_len.*)..];
    var row: c_int = 1;
    var again = false;
    var name = cookie(line, &again);
    if (name == null and again) {
        if (second) |other| {
            line = view(other);
            row = 2;
            name = cookie(line, &again);
        } else if (final == 0) return c._PYTOK_ENCODING_NEED_SECOND_LINE;
    }
    if (name) |s| {
        const enc = copy(s.ptr, @intCast(s.len));
        if (enc == null) return -1;
        if (bom and !std.mem.eql(u8, s, "utf-8")) {
            var end = @min(line.len, @as(usize, 0x7fffffff));
            if (end > 0 and (line[end - 1] == '\n' or line[end - 1] == '\r')) end -= 1;
            _ = c._PyTokenizer_syntaxerror_at(t, line.ptr, 0, row, 0, @intCast(end), "encoding problem: %s with BOM", enc);
            c.PyMem_Free(enc);
            return -1;
        }
        c.PyMem_Free(t.reader.*.encoding);
        t.reader.*.encoding = enc;
    } else if (bom) return setEncoding(t, "utf-8");
    return 0;
}
fn once(t: *Tok, chunk: *Chunk, enc: Str, errors: Str) callconv(.c) c_int {
    const obj = c.PyUnicode_Decode(chunk.data, chunk.len, enc, errors);
    if (obj == null) return failure(t, false);
    return unicode(t, chunk, obj, false);
}

fn lineLength(s: []const u8, lf_only: bool) usize {
    if (lf_only) {
        if (c.memchr(s.ptr, '\n', s.len)) |p| return @intFromPtr(p) - @intFromPtr(s.ptr) + 1;
    } else {
        for (s, 0..) |b, i| {
            if (b == '\n') return i + 1;
            if (b == '\r') return if (i + 1 < s.len and s[i + 1] == '\n') i + 2 else i + 1;
        }
    }
    return s.len;
}
// Most sources have no CR. Check once so each LF search can use bounded memchr.
fn store(t: *Tok, data: []const u8, preserve: bool, add: c_int) c_int {
    const lf_only = preserve or c.memchr(data.ptr, '\r', data.len) == null;
    var pos: usize = 0;
    while (pos < data.len) {
        const n = lineLength(data[pos..], lf_only);
        const line = data[pos..][0..n];
        pos += n;
        const cr = !lf_only and line[n - 1] == '\r';
        const crlf = !lf_only and n >= 2 and line[n - 2] == '\r';
        const extra = add != 0 and pos == data.len and !cr and line[n - 1] != '\n';
        const trimmed = if (cr) n - 1 else if (crlf) n - 2 else n;
        const start = if (extra or cr or crlf)
            c._PyTok_SourceAppendLineWithNewline(&t.source, line.ptr, @intCast(trimmed))
        else
            c._PyTok_SourceAppendLine(&t.source, line.ptr, @intCast(n));
        if (start < 0) {
            t.done = if (c.PyErr_ExceptionMatches(c.PyExc_MemoryError) != 0) c.E_NOMEM else c.E_ERROR;
            return -1;
        }
        t.reader.*.prepared_final_newline = @intFromBool(extra);
    }
    if (add == c._PyTokenizer_APPEND_NEWLINE and t.reader.*.prepared_final_newline == 0 and
        (data.len == 0 or data[data.len - 1] != '\r'))
    {
        if (c._PyTok_SourceAppendLine(&t.source, "\n", 1) < 0) return -1;
        t.reader.*.prepared_final_newline = c._PyTokenizer_APPEND_NEWLINE;
    }
    return 0;
}
fn prepare(t: *Tok, input: Str, utf8: c_int, exec: c_int, preserve: c_int) callconv(.c) c_int {
    const raw = input[0..c.strlen(input)];
    var skip: isize = 0;
    if (utf8 != 0) {
        if (setEncoding(t, "utf-8") < 0) return -1;
    } else {
        const n = lineLength(raw, false);
        const a = Chunk{ .data = @constCast(input), .len = @intCast(n) };
        const b = Chunk{ .data = @constCast(input + n), .len = @intCast(lineLength(raw[n..], false)) };
        if (detect(t, &a, if (n < raw.len) &b else null, 1, &skip) < 0) return -1;
    }
    const bytes = raw[@intCast(skip)..];
    var decoded = Chunk{ .data = @constCast(bytes.ptr), .len = @intCast(bytes.len) };
    const enc = t.reader.*.encoding;
    const plain = enc == null or c.strcmp(enc, "utf-8") == 0;
    if (!plain and once(t, &decoded, enc, null) < 0) return -1;
    const result = store(t, view(&decoded), preserve != 0, exec);
    clear(&decoded);
    if (result < 0) return -1;
    if (utf8 == 0 and plain and c._PyTokenizer_ensure_utf8(h.ptr(t, t.source.base_offset), t, 1) == 0) return -1;
    return 0;
}

fn startDecoder(t: *Tok, errors: Str) callconv(.c) c_int {
    const r = t.reader;
    if (r.*.encoding == null or r.*.decoder != null) return 0;
    if (r.*.kind == c._PYTOK_READER_FILE and c.strcmp(r.*.encoding, "utf-8") == 0) return 0;
    const codec = _PyCodec_LookupTextEncoding(r.*.encoding, null);
    if (codec != null) {
        r.*.decoder = _PyCodecInfo_GetIncrementalDecoder(codec, errors);
        c.Py_DecRef(codec);
    }
    if (r.*.decoder == null) return failure(t, true);
    return 0;
}
fn decode(t: *Tok, chunk: *Chunk, final: c_int) callconv(.c) c_int {
    const r = t.reader;
    if (r.*.decoder == null) return 0;
    const data = view(chunk);
    const strip = r.*.kind == c._PYTOK_READER_READLINE and
        (std.mem.startsWith(u8, data, "\xff\xfe") or std.mem.startsWith(u8, data, "\xfe\xff"));
    var input: Obj = undefined;
    if (chunk.ownership == c._PYTOK_CHUNK_PYOBJECT and zython_input_matches(chunk.owner, chunk.data) != 0) {
        input = chunk.owner;
        c.Py_IncRef(input);
    } else input = c.PyBytes_FromStringAndSize(chunk.data, chunk.len);
    if (input == null) {
        t.done = c.E_NOMEM;
        return -1;
    }
    const obj = zython_decoder_call(r.*.decoder, input, final);
    c.Py_DecRef(input);
    if (obj == null) return failure(t, true);
    const bad = zython_non_unicode_type(obj);
    if (bad != null) {
        _ = c.PyErr_Format(c.PyExc_TypeError, "decoder should return a string result, not '%.200s'", bad);
        c.Py_DecRef(obj);
        t.done = c.E_DECODE;
        return -1;
    }
    return unicode(t, chunk, obj, strip);
}
fn buffered(t: *Tok) callconv(.c) c_int {
    const decoder = t.reader.*.decoder;
    if (decoder == null) return 0;
    const state = zython_decoder_state(decoder);
    if (state == null) return failure(t, false);
    const pending = zython_state_pending(state);
    c.Py_DecRef(state);
    if (pending < 0) {
        c.PyErr_SetString(c.PyExc_TypeError, "incremental decoder getstate() must return (bytes, int)");
        t.done = c.E_DECODE;
    }
    return pending;
}
comptime {
    h.expose(&copy, "_PyTok_CopyBytes");
    h.expose(&clear, "_PyTok_ChunkClear");
    h.expose(&normalize, "_PyTok_NormalizeNewlines");
    h.expose(&setEncoding, "_PyTok_SetEncoding");
    h.expose(&detect, "_PyTok_DetectEncoding");
    h.expose(&once, "_PyTok_DecodeOnce");
    h.expose(&prepare, "_PyTok_PrepareString");
    h.expose(&startDecoder, "_PyTok_StartDecoder");
    h.expose(&decode, "_PyTok_DecodeChunk");
    h.expose(&buffered, "_PyTok_DecoderHasBufferedInput");
}
