"""Exercise the runtime exports on both pinned CPython and the Zig build."""
import ctypes as c
import errno
import sys
import unittest

lib = c.CDLL(None, use_errno=True)


class RuntimeTests(unittest.TestCase):
    def test_tables(self):
        flags = (c.c_uint * 256).in_dll(lib, "_Py_ctype_table")
        for i in range(256):
            b = bytes([i])
            expected = (b.islower() + 2 * b.isupper() + 4 * b.isdigit()
                        + 8 * b.isspace() + 16 * (i in b"0123456789abcdefABCDEF"))
            self.assertEqual(flags[i], expected)
        for name in ("lower", "upper"):
            table = (c.c_ubyte * 256).in_dll(lib, "_Py_ctype_to" + name)
            self.assertEqual(bytes(table), getattr(bytes(range(256)), name)())

    def test_comparisons(self):
        cmp = lib.PyOS_mystricmp
        ncmp = lib.PyOS_mystrnicmp
        ncmp.argtypes = c.c_char_p, c.c_char_p, c.c_ssize_t
        self.assertEqual(ncmp(None, None, 0), 0)
        for i in range(256):
            for j in range(256):
                x, y = bytes([i]), bytes([j])
                diff = x.lower()[0] - y.lower()[0]
                self.assertEqual(cmp(b"A" + x, b"a" + y), diff)
                self.assertEqual(ncmp(x, y, 1), diff)
        self.assertEqual(ncmp(b"ab", b"AX", -1), 0)
        self.assertEqual(cmp(b"a\0x", b"A\0y"), 0)

    def test_parse(self):
        for fn, result in [(lib.PyOS_strtol, c.c_long), (lib.PyOS_strtoul, c.c_ulong)]:
            fn.argtypes = c.c_char_p, c.POINTER(c.c_void_p), c.c_int
            fn.restype = result
            for text, base, expected, used in [
                (b" 0x!", 0, 0, 2), (b"0b111z", 0, 7, 5),
                (b"000  7", 0, 0, 5), (b"0o77", 8, 63, 4),
                (b"z9!", 36, 1269, 2), (b"\t123", 37, 0, 1),
            ]:
                buf = c.create_string_buffer(text)
                end = c.c_void_p()
                c.set_errno(7)
                value = fn(buf, c.byref(end), base)
                self.assertEqual((value, end.value - c.addressof(buf), c.get_errno()),
                                 (expected, used, 7))
            c.set_errno(0)
            self.assertEqual(fn(b"9" * 90, None, 10), result(-1).value if result == c.c_ulong else 2**63 - 1)
            self.assertEqual(c.get_errno(), errno.ERANGE)
        self.assertEqual(lib.PyOS_strtol(b"-9223372036854775808", None, 10), -2**63)
        self.assertEqual(lib.PyOS_strtol(b"-9223372036854775809", None, 10), 2**63 - 1)

    def test_build_info(self):
        for name, expected in [("Platform", sys.platform), ("Copyright", sys.copyright),
                               ("Version", sys.version)]:
            getter = getattr(lib, "Py_Get" + name)
            getter.restype = c.c_char_p
            self.assertEqual(getter().decode(), expected)
        lib.Py_GetCompiler.restype = c.c_char_p
        self.assertTrue(sys.version.endswith(lib.Py_GetCompiler().decode()))
        self.assertEqual(c.c_ulong.in_dll(lib, "Py_Version").value, sys.hexversion)
