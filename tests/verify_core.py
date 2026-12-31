"""Compare numeric C API transcripts and CLI behavior from the repo root."""
import ctypes as c
import os
import random
import subprocess
import sys


def transcript():
    lib = c.CDLL(None, use_errno=True)
    rng = random.Random(909)
    for name, kind in [("PyOS_strtol", c.c_long), ("PyOS_strtoul", c.c_ulong)]:
        fn = getattr(lib, name)
        fn.restype = kind
        fn.argtypes = c.c_char_p, c.POINTER(c.c_void_p), c.c_int
        for base in range(-1, 39):
            cases = [b"", b"\xff", b"0b", b"0o", b"0x", b"  000   42",
                     b"0x000F", b"0b01", b"0O17", b"-  0X7f", b"\t+z"]
            if 2 <= base <= 36:
                for boundary in [2**63, 2**64]:
                    for n in range(boundary - 2, boundary + 3):
                        digits = b""
                        while n:
                            n, d = divmod(n, base)
                            digits = bytes([b"0123456789abcdefghijklmnopqrstuvwxyz"[d]]) + digits
                        for prefix in [b"", b"-", b"\t+ 000"]:
                            cases.append(prefix + digits + b"!")
            for _ in range(200):
                alphabet = rng.choice([b"01", b"0123456789", b"123456789ABCDEFxyz", b" 0-+xo\x80"])
                cases.append(bytes(rng.choices(alphabet, k=rng.randrange(120))))
            for data in cases:
                buf = c.create_string_buffer(data)
                end = c.c_void_p()
                c.set_errno(7)
                result = fn(buf, c.byref(end), base)
                print(result, end.value - c.addressof(buf), c.get_errno())


def compare():
    commands = [["-V"], ["--version"], ["-c"], ["-W"], ["-X"], ["-Q"],
                ["--bad"], ["--check-hash-based-pycs"], ["-cprint(12)"],
                ["-BEs", "-c", "import sys; print(sys.flags)"],
                ["--check-hash-based-pycs", "always", "-c", "print(42)"],
                ["-c", "import ctypes, zlib, _testcapi; print(1/0)"],
                ["--help"], ["--help-all"], ["--help-env"], ["--help-xoptions"]]
    # Use the same argv[0] for help and error messages.
    for args in [[os.path.abspath(__file__), "transcript"], *commands]:
        def run(side):
            return subprocess.run(["./python", *args], cwd=f".work/{side}",
                                  capture_output=True, timeout=60)
        a, b = run("base"), run("candidate")
        if args[0] == os.path.abspath(__file__):
            assert a.returncode == 0 and a.stdout, a.stderr
            print(len(a.stdout.splitlines()), "numeric cases")
        if (a.returncode, a.stdout, a.stderr) != (b.returncode, b.stdout, b.stderr):
            raise ValueError(args, a.stderr[:300], b.stderr[:300])
    print(len(commands), "CLI cases matched")


if __name__ == "__main__":
    if sys.argv[1:] == ["transcript"]:
        transcript()
    else:
        compare()
