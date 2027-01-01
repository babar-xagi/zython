"""Print deterministic C-oracle inputs and outcomes for the parser batch."""
import ast
import io
import marshal
import random
import tokenize
import warnings


def check(src):
    print(src)
    try:
        print(list(tokenize.tokenize(io.BytesIO(src).readline)))
    except Exception as exc:
        print(type(exc).__name__, exc.args)
    for action in ("always", "error"):
        with warnings.catch_warnings(record=True) as caught:
            warnings.simplefilter(action)
            try:
                print(ast.dump(ast.parse(src, "case"), include_attributes=True))
                print(marshal.dumps(compile(src, "case", "exec")))
            except Exception as exc:
                print(type(exc).__name__, exc.args)
            print([(type(w.message).__name__, w.lineno, str(w.message)) for w in caught])


for prefix in ("", "u", "b", "r", "rb", "rf", "f", "t", "tr", "ft", "bu"):
    for q in ("'", '"""'):
        for body in ("", "abc", "\\", r"\777", r"\x11", r"\z", r"\N{SNOWMAN}", "a\nb",
                     "x\u03b1\\n", "{x=}", "{x:{width}}", "{{}}", "{a!=b}", "{", "}",
                     "{1+#comment\n2=}", "a{v!r:>9}b", "\\{x}", "a\\\r\nb"):
            for suffix in ("", q):
                check((prefix + q + body + suffix).encode())
for b in range(128, 256):
    for off in (0, 15, 16, 31, 127):
        check(b"# " + b"a"*off + bytes([b]) + b"\x80\x80\nx=1")
for enc in ("iso-latin-1", "UTF_8", "utf-8-sig", "latin_1", "utf-16", "bad", "ascii", "cp1252"):
    for bom in (b"", b"\xef\xbb\xbf"):
        for end in (b"\r", b"\n", b"\r\n"):
            check(bom + b"#!" + end + b"# coding=" + enc.encode() + end + b"x='\xe9'")
rng = random.Random(83)
for _ in range(800):
    check(bytes(rng.choices(b"a1 {}:!=#\"'tf\\uN\n()+", k=rng.randrange(1, 60))))
