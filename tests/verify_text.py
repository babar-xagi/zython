"""Run from the repository root and compare transcripts byte for byte."""
import ctypes as c
import random
import subprocess
import sys


def transcript():
    import _suggestions
    rng = random.Random(137)
    alphabet = "aAbB12_\0\xe9\u4e2d\U0001f40d"
    edit = c.pythonapi._Py_UTF8_Edit_Cost
    edit.argtypes = c.py_object, c.py_object, c.c_ssize_t
    edit.restype = c.c_ssize_t
    for _ in range(2500):
        a, b = ("".join(rng.choices(alphabet, k=rng.randrange(48))) for _ in range(2))
        print(*(edit(a, b, limit) for limit in (-1, 0, 1, 2, 5, 80)))
        print(ascii(_suggestions._generate_suggestions([a, b, a.upper(), b[:-1]], b)))
    for ch in "x\u4e2d\U0001f40d":
        for _ in range(500):
            s = "".join(rng.choices(ch + "a" * 15, k=rng.randrange(240, 9000)))
            limit = rng.randrange(1, 501)
            got = s.replace(ch, "YY", limit)
            if got != "YY".join(s.split(ch, limit)):
                raise ValueError((ch, limit))
            print(len(got), got.count("YY"), got.count(ch))
    for _ in range(500):
        data = rng.randbytes(rng.randrange(8192))
        sep = rng.choice([-128, -17, -1, 0, 1, 4, 9, 17, 31, 256])
        print(data.hex("-", sep))


if __name__ == "__main__":
    if len(sys.argv) > 1:
        transcript()
    else:
        base, candidate = (subprocess.check_output(
            [f".work/{side}/python", __file__, "child"]) for side in ("base", "candidate"))
        if not base or base != candidate:
            raise SystemExit("Differential mismatch")
        print(len(base.splitlines()), "matching transcript lines")
