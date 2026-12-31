"""Emit Zig inputs from the pinned grammar via CPython's own token loader."""
from pathlib import Path
import runpy

root = Path(".work/candidate-src")
loader = runpy.run_path(str(root / "Tools/build/generate_token.py"))
names, error, ops = loader["load_tokens"](root / "Grammar/Tokens")
print("pub const token_names = [_][*:0]const u8{")
for index, name in enumerate(names):
    print(f'    "{name if index < error else "<" + name + ">"}",')
print('    "<N_TOKENS>",\n};')
print("pub const op =", names.index("OP"), ";")
print("pub const neq =", ops["!="], ";")
print("pub const operators = .{")
for key, value in sorted(ops.items()):
    assert 1 <= len(key) <= 3 and key.isascii()
    print(f'    .{{ "{key}", {value} }},')
print("};")
