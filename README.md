# ⚡ Zython

Zython moves individual CPython operations to Zig while keeping Python behavior and extension compatibility intact.

**Phases 2–4 in progress** · The hybrid build uses Zig for unrestricted single-character counts in strings of all three storage widths, bytes and bytearrays with at least 32 elements on Linux x86-64. Bounded single-character counts switch at 256 elements. The Linux build replaces 29 C objects, including lexer, tokenizer and string parser code. Three further C files use Zig for token results, PEG memo insertion and identifier caching, and compiler NOP removal. The new batch requires a non-debug GIL build. The remaining implementation uses CPython.

| 📚 Project guide | Contents |
| --- | --- |
| [Parser input](reports/input.md) | Identifier and memo profiles, four object replacements, benchmarks and test parity |
| [Front-end profile](reports/frontend.md) | Lexer, PEG, AST and compiler ports, real-file benchmarks and tests |
| [Text and parser batch](reports/text.md) | Bounded scans, eight object replacements and performance results |
| [Core helpers](reports/core.md) | Ten object replacements, C API benchmarks and tests |
| [Four-byte Unicode](reports/count-u32.md) | SIMD counts, boundary tests and rollback |
| [Unicode profiling and results](reports/unicode.md) | Two-byte and four-byte comparison, two-byte implementation |
| [Phase 1 results](reports/phase-1.md) | Timing comparisons, test parity and limitations |
| [Phase 0 profile](reports/phase-0.md) | Why we selected this loop |
| [Roadmap](MIGRATION.md) · [Tracker](migration.tsv) | Scope and implementation status |
| [Workflow](AGENTS.md) · [Changes](WHAT_WE_CHANGED.md) | Development rules and evidence |

## 🔒 Prepare the C baseline

Use Linux x86-64 with glibc, Python 3, Git, GCC, GNU make, binutils, taskset and CPython build dependencies including libffi. Run commands from the Zython root. Use fresh destinations and preserve existing directories.

<details>
<summary>Fresh checkout only · Provision the original once</summary>

Skip this block if `cpython/` already exists.

```sh
(
  set -eu
  test ! -e cpython
  git init -q cpython
  git -C cpython fetch --depth=1 https://github.com/python/cpython.git ee496ee14194dd3a3f86047d8697ebd07f90e708
  git -C cpython checkout --detach FETCH_HEAD
)
```
</details>

**Treat the original as read-only from here on.** Build exclusively from independent copies. Investigate mismatches without changing the reference.

```sh
(
  set -eu
  test "$(git -C cpython rev-parse HEAD)" = ee496ee14194dd3a3f86047d8697ebd07f90e708
  test -z "$(git --no-optional-locks -C cpython status --porcelain)"
  test -d cpython/.git
  test ! -e .work/cpython
  test ! -e .work/base
  mkdir -p .work
  cp -a cpython .work/cpython
  diff -qr --exclude=.git cpython .work/cpython
  mkdir .work/base
  cd .work/base
  ../cpython/configure --without-ensurepip
  make -j6
  ./python -VV
)
```

## 🛠️ Build the candidate

Add Zig 0.17.1 to PATH. First build the unchanged candidate to check the two C builds on your machine. Use an available CPU in place of 2 when necessary.

```sh
(
  set -eu
  test ! -e .work/candidate-src
  test ! -e .work/candidate
  cp -a cpython .work/candidate-src
  mkdir .work/candidate
  cd .work/candidate
  ../candidate-src/configure --without-ensurepip
  make -j6
)
taskset -c 2 .work/base/python tools/bench_count.py 5 > .work/control.json
bash tools/build_count.sh zig
.work/candidate/python -c 'print(("a" * 4096).count("a"))'
```

Use `bash tools/build_count.sh frontend` for the 25-object hybrid before the parser input changes. Use `bash tools/build_count.sh text` to restore the previous 18-object hybrid. Run `bash tools/build_count.sh core` for the ten original helpers and three counting kernels. Use `bash tools/build_count.sh counts` to keep just the unrestricted kernels. Modes `u16` and `u8` restore the earlier two-kernel and one-kernel builds. Use `bash tools/build_count.sh c` to reverse all six patches and rebuild the C path. Run the Zig command again to restore the hybrid build. Keep all candidate build commands in this script so bootstrap and final binaries link the same objects.

## 🧪 Verify and measure

Follow the [full test procedure](AGENTS.md#verification) before publishing. For exploratory timings on an idle machine run the following commands separately. The Phase 0 profiler needs glibc and executable debug information.

```sh
PYTHONHASHSEED=0 taskset -c 2 .work/base/python tools/probe.py --profile-seconds 3 > .work/repeat.json
taskset -c 2 .work/base/python tools/bench_count.py 11 > .work/paired.json
```

Keep local build trees and logs out of Git. [CPython](https://github.com/python/cpython/tree/ee496ee14194dd3a3f86047d8697ebd07f90e708) retains its own license and notices.
