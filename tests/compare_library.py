"""Compare the compiled form of non-test Python modules without executing them."""
import hashlib
import marshal
from pathlib import Path
import sys

if sys.flags.hash_randomization:
    sys.exit("use PYTHONHASHSEED=0")
root = Path(".work/cpython/Lib")
for path in sorted(root.rglob("*.py")):
    name = path.relative_to(root)
    if {"test", "tests", "testdata"} & set(name.parts):
        continue
    src = path.read_bytes()
    for level in (0, 2):
        code = compile(src, str(name), "exec", dont_inherit=True, optimize=level)
        # Include nested code, immutable constants, line mappings and exception tables.
        print(name, level, hashlib.sha256(marshal.dumps(code)).hexdigest())
