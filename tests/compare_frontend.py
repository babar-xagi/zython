"""Emit deterministic token, AST, error, warning and recursive code comparisons."""
import ast
import dis
import io
from pathlib import Path
import random
import tokenize
import types
import warnings


def dump(code):
    print(code.co_name, code.co_flags, code.co_code, code.co_names, code.co_varnames,
          code.co_exceptiontable, list(code.co_lines()), list(code.co_positions()))
    print([(i.opname, i.arg, i.offset) for i in dis.get_instructions(code)])
    for v in code.co_consts:
        if isinstance(v, types.CodeType):
            dump(v)
        else:
            print(repr(v))


def check(src):
    print(repr(src))
    with warnings.catch_warnings(record=True) as caught:
        warnings.simplefilter("always")
        try:
            for t in tokenize.tokenize(io.BytesIO(src).readline):
                print(tuple(t))
        except Exception as exc:
            print(type(exc).__name__, exc.args)
        try:
            print(ast.dump(ast.parse(src, "case", type_comments=True), include_attributes=True))
            dump(compile(src, "case", "exec", dont_inherit=True))
        except Exception as exc:
            print(type(exc).__name__, exc.args)
        print([(w.category.__name__, str(w.message), w.lineno) for w in caught])


for name in ("json/decoder.py", "dataclasses.py", "asyncio/base_events.py", "ast.py"):
    check(Path(".work/cpython/Lib", name).read_bytes())
for literal in ("0x", "0x1f", "0o7", "0b_1", "0o_8", "1_2", "00", "009", ".1",
                "0_0", "0j", "012e3", "5e+", "1__0", "2.1j", "0b00_2", "1.e-2"):
    for suffix in ("", "_", "j", "else 3", "for", "and 2", "if 1 else 2", "in x", "not", "is", "or", "a", "\u03b1"):
        check((literal + suffix).encode())
for name in ("braces", "annotatons", "a", "annotations, division", "barry_as_FLUFL"):
    check(("'doc'\nfrom __future__ import " + name + "\nx: int = 1").encode())
for case in ("a\x00", "(\n]", "x = 1 #type: int", "# type: ignore [x]\na = 1", "t'{x=}'",
             "if 1:\n  \\\n    pass", "if 1:\r\n\f\tpass", "a\u200bxx", "a\U0001f4a5", "bf'x'",
             "f'{(]}'", "f'{x:>{n}}'", "1 #", "if 1:\n  pass\n # x", "try:\n pass\nfinally:\n pass"):
    check(case.encode())
rng = random.Random(342)
for _ in range(1500):
    check(bytes(rng.choices(b"x1e+._/0\\# 'fbrut{}():!\n\t", k=rng.randrange(1, 48))))
