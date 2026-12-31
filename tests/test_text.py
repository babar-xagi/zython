"""Public behavior of the text helpers on the reference and hybrid."""
import ast
import binascii
import ctypes
import random
import unittest
import _suggestions


class TextTests(unittest.TestCase):
    def test_bounded_replace(self):
        for ch in ("x", "\u4e2d", "\U0001f40d"):
            other = chr(ord(ch) + 1)
            for n in (0, 1, 255, 256, 257, 4095, 4096, 4351, 4352, 4353, 65537):
                for text in (ch * n, other * n, other * n + ch, ch + other * n,
                             (other * 7 + ch) * (n // 8)):
                    for limit in (0, 1, 2, 255, 256, 257, 4097, n + 1):
                        parts = text.split(ch, limit)
                        self.assertEqual(text.replace(ch, "AB", limit), "AB".join(parts))
                        self.assertEqual(text.replace(ch, "", limit), "".join(parts))

    def test_hex(self):
        rng = random.Random(814)
        for n in (*range(68), 255, 256, 257, 4097):
            data = rng.randbytes(n)
            plain = "".join(f"{b:02x}" for b in data)
            self.assertEqual(data.hex(), plain)
            self.assertEqual(binascii.hexlify(data), plain.encode())
            for size in (-2**31, -32, -4, -1, 0, 1, 2, 3, 16, 93, 2**31-1):
                groups = []
                for i in range(n):
                    if i and size and (i if size < 0 else n-i) % size == 0:
                        groups.append(":")
                    groups.append(plain[2*i:2*i+2])
                expected = "".join(groups)
                self.assertEqual(memoryview(data).hex(":", size), expected)
                self.assertEqual(binascii.hexlify(data, b":", size), expected.encode())
        self.assertEqual(binascii.hexlify(b"ab", b"\xff"), b"61\xff62")
        for bad in ("", "xx", "\u0100", b"\xff"):
            with self.assertRaises(ValueError):
                b"abc".hex(bad)

    def test_suggestions(self):
        choose = _suggestions._generate_suggestions
        self.assertEqual(choose(["foo", "foobar", "FOO"], "Foo"), "foo")
        self.assertEqual(choose(["abcdef", "abcdeg"], "abcdeh"), "abcdef")
        self.assertIsNone(choose(["foo"] * 750, "foo1"))
        self.assertIsNone(choose(["foo"], "foo"))
        with self.assertRaises(UnicodeEncodeError):
            choose(["foo"], "\ud800")

    def test_arena_and_tokens(self):
        for lines in (1, 500):
            code = "def f(x):\n" + "    x += 1\n" * lines + "    return x\n"
            ns = {}
            exec(compile(ast.parse(code), "test", "exec"), ns)
            self.assertEqual(ns["f"](0), lines)
        self.assertEqual(eval("2 ** 3"), 8)
        with self.assertRaises(SyntaxError):
            compile("a <> b", "test", "exec")

    def test_snprintf(self):
        fmt = ctypes.pythonapi.PyOS_snprintf
        fmt.argtypes = ctypes.c_void_p, ctypes.c_size_t, ctypes.c_char_p
        fmt.restype = ctypes.c_int
        for size in range(1, 32):
            buf = ctypes.create_string_buffer(b"X" * 40)
            written = fmt(buf, size, b"%s:%d:%.1f", b"abc", -17, ctypes.c_double(1.5))
            self.assertEqual(written, 11)
            self.assertEqual(buf.value, b"abc:-17:1.5"[:size-1])
            self.assertEqual(buf.raw[size-1:size+1], b"\0X")
