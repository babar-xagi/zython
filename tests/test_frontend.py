"""Focused contracts for the tokenizer, future flags and line table optimizer."""
import __future__
import ast
import io
import tokenize
import unittest


class FrontendTests(unittest.TestCase):
    def test_locations(self):
        src = "\u03c0 = 0x_FF\r\nif True:\r\n\tprint(\u03c0)\r\n"
        tokens = list(tokenize.tokenize(io.BytesIO(src.encode()).readline))
        self.assertEqual(tokens[1].end, (1, 1))
        self.assertEqual(tokens[3].string, "0x_FF")
        self.assertEqual(tokens[4].string, "\r\n")
        self.assertEqual(ast.parse(src).body[0].targets[0].end_col_offset, 2)
        self.assertEqual(tokens[-1].start, (4, 0))

    def test_indentation(self):
        for text, error in [("if 1:\n\tx=1\n        y=1", TabError),
                            ("if 1:\n    x=1\n   y=1", IndentationError),
                            ("if 1:\n" + "".join(" "*i+"if 1:\n" for i in range(1, 101)),
                             IndentationError)]:
            with self.assertRaises(error):
                compile(text, "case", "exec")

    def test_numbers(self):
        for bad in ["0o8", "0b2", "0x__", "012", "1e+", "1._1", "1__0", "0_1"]:
            with self.assertRaises(SyntaxError):
                compile(bad, "case", "eval")
        self.assertEqual(eval("0x_ff + 0b_1 + 0o_7 + .5e+1 + 00_0j"), 268)

    def test_future(self):
        for name in __future__.all_feature_names:
            code = compile("'doc'\nfrom __future__ import "+name, "case", "exec")
            if name in ("annotations", "barry_as_FLUFL"):
                self.assertTrue(code.co_flags & getattr(__future__, name).compiler_flag)
        with self.assertRaisesRegex(SyntaxError, "not a chance") as cm:
            compile("from __future__ import braces", "case", "exec")
        self.assertEqual((cm.exception.offset, cm.exception.end_offset), (24, 30))

    def test_nested(self):
        expr = "42"
        for _ in range(12):
            expr = 'f"{' + expr + '}"'
        self.assertEqual(eval(expr), "42")
        self.assertEqual(ast.parse("x = 1 # type: int", type_comments=True).body[0].type_comment, "int")

    def test_line_table(self):
        code = compile("if 0:\n pass\ntry:\n pass\nfinally:\n x=1\n", "case", "exec")
        self.assertIn(6, [n for _, _, n in code.co_lines()])
        self.assertTrue(code.co_exceptiontable)
