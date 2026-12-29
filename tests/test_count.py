"""Compare public count semantics, including cases that must stay on C."""
import random
import unittest


class CountTests(unittest.TestCase):
    def test_lanes_and_tails(self):
        rng = random.Random(42)
        for size in [*range(145), *range(4050, 4120), 8160, 16320, 65537]:
            data = rng.randbytes(size)
            for byte in (0, 10, 127, 128, 255):
                expected = sum(v == byte for v in data)
                self.assertEqual(data.count(byte), expected)
                self.assertEqual(bytearray(data).count(bytes([byte])), expected)
                self.assertEqual(data.decode("latin1").count(chr(byte)), expected)
            self.assertEqual((b"\0" * size).count(0), size)
            self.assertEqual(("a" * size).count("b"), 0)

    def test_all_bytes_and_offsets(self):
        data = bytes(range(256)) * 32
        for byte in range(256):
            needle = bytes([byte])
            for start in (0, 1, 15, 31, -399, -9000):
                view = data[start:-3]
                expected = sum(x == byte for x in view)
                self.assertEqual(data.count(memoryview(needle), start, -3), expected)
                self.assertEqual(bytearray(data).count(byte, start, -3), expected)
                self.assertEqual(data.decode("latin1").count(chr(byte), start, -3),
                                 expected)

    def test_other_modes(self):
        for char in ("a", "\xe9", "\u5b57", "\U0001f40d"):
            text = ("!" + char * 3) * 1024
            self.assertEqual(text.count(char), 3072)
            self.assertEqual(text.count(char * 2), 1024)
            self.assertEqual(text.count(""), len(text) + 1)
            self.assertEqual(text.count("", len(text) + 1), 0)
            self.assertEqual(text.replace(char, "?", 2).count(char), 3070)
            self.assertEqual(text.find(char), 1)
        for value in (b"a" * 500, bytearray(500)):
            with self.assertRaises(ValueError):
                value.count(256)
            with self.assertRaises(TypeError):
                value.count("a")

    def test_unicode_widths_and_slices(self):
        rng = random.Random(42)
        for marker in ("\u0100", "\ud800", "\uffff", "\U0001f40d", "\U0010ffff"):
            alphabet = "a\0\xff\u0100\u4e2d\udfff\uffff" + marker
            text = marker + "".join(rng.choices(alphabet, k=2048))
            for ch in alphabet + "\U0010ffff":
                for start in (*range(9), -57, -3000):
                    for end in (0, 31, 32, 33, 64, -1, 4096):
                        expected = sum(c == ch for c in text[start:end])
                        self.assertEqual(text.count(ch, start, end), expected)

    def test_u16_dense_and_no_matches(self):
        for n in [*range(48), *range(65520, 65540), 131057, 1048577]:
            data = "\uffff" * n
            self.assertEqual(data.count("\uffff"), n)
            self.assertEqual(data.count("\u01ff"), 0)
            self.assertEqual(data.count("\U0001ffff"), 0)
            self.assertEqual(data.replace("\uffff", "!", 3).count("!"), min(n, 3))
