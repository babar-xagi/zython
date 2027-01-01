"""Contract tests for parser input, names, string literals and diagnostics."""
import ast
import io
import tokenize
import unittest
import warnings


class InputTests(unittest.TestCase):
    def test_identifier_lifetime(self):
        names = [f"name_{i}" for i in range(3600)]
        code = compile("".join(f"{n} = {n} + {n}\n" for n in names), "cache", "exec")
        self.assertEqual(code.co_names, tuple(names))
        self.assertEqual(compile("\u212a = K + \uff2b", "nfkc", "exec").co_names, ("K",))
        for name in ("True", "None", "False"):
            with self.assertRaises(ValueError):
                ast.parse(chr(ord(name[0]) + 0xfee0) + name[1:])

    def test_identifier_sizes(self):
        for width in range(1, 18):
            name = "x" * width
            other = name[:-1] + "y"
            code = compile(f"{name} = {other} + {name} + {other}", "sizes", "exec")
            self.assertEqual(code.co_names, (other, name))

    def test_encoding(self):
        for eol in (b"\n", b"\r", b"\r\n"):
            src = eol.join((b"#!/usr/bin/python", b"# coding: latin_1", b"x='\xe9'"))
            self.assertEqual(ast.parse(src).body[0].value.value, "\xe9")
        with self.assertRaisesRegex(SyntaxError, "encoding problem"):
            compile(b"\xef\xbb\xbf# coding: latin-1\n", "cookie", "exec")

    def test_repeated_backtracking(self):
        for _ in range(10):
            with self.assertRaises(SyntaxError) as caught:
                compile("result = (a + b) * (a + b) if flag else\n", "bad", "exec")
            self.assertEqual(caught.exception.lineno, 1)

    def test_metadata(self):
        expr = "1" + "".join(f" + 1 # comment {i}\n" for i in range(12))
        self.assertEqual(eval('t"""{' + expr + '}"""').interpolations[0].value, 13)
        debug = eval('f"""{' + expr + '=}"""')
        self.assertTrue(debug.endswith("=13"))
        self.assertNotIn("comment", debug)

    def test_invalid_escape(self):
        with warnings.catch_warnings():
            warnings.simplefilter("error")
            for literal in (r"'\q'", r"b'\777'", r"f'\{x}'"):
                with self.assertRaises(SyntaxError):
                    compile(literal, "esc", "exec")

    def test_decoded_lines(self):
        for n in (15, 16, 17, 63, 64, 65, 8191, 8192, 8193):
            line = b"#" * n + b"\r\n"
            tokens = list(tokenize.tokenize(io.BytesIO(line + b"x = 1").readline))
            self.assertEqual(tokens[1].string, "#" * n)
            self.assertEqual(tokens[3].start, (2, 0))
            self.assertEqual(ast.parse(line + b"x = 1").body[0].lineno, 2)
