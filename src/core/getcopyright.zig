//! Keep the pinned CPython notices byte-for-byte, including line breaks.
const copyright =
    "Copyright (c) 2001 Python Software Foundation.\nAll Rights Reserved.\n\n" ++
    "Copyright (c) 2000 BeOpen.com.\nAll Rights Reserved.\n\n" ++
    "Copyright (c) 1995-2001 Corporation for National Research Initiatives.\nAll Rights Reserved.\n\n" ++
    "Copyright (c) 1991-1995 Stichting Mathematisch Centrum, Amsterdam.\nAll Rights Reserved.";

export fn Py_GetCopyright() [*:0]const u8 {
    return copyright;
}
