# Zython

Zython is an incremental port of CPython's C implementation to Zig. Phase 0 measures the original interpreter. There is no Zig runtime or speedup claim yet.

- [Performance findings and raw results](reports/phase-0.md)
- [Development workflow](AGENTS.md) and [change history](WHAT_WE_CHANGED.md)
- [Roadmap](MIGRATION.md) and [per-file status](migration.tsv)

## Reproduce the baseline

Run these commands from a fresh Zython checkout on Linux with Git, GCC, make, binutils, taskset and CPython build dependencies including libffi. Use an ordinary user account. The local reference and generated files are excluded from Git. The working copy has its own Git metadata. Always prepare a new empty destination. Never reuse or overwrite another developer's directory.

For a fresh clone **without** a reference, provision it once at the pinned upstream revision. If the directory already exists, skip this block entirely.

```sh
(
  set -eu
  test ! -e cpython
  git init -q cpython
  git -C cpython fetch --depth=1 https://github.com/python/cpython.git ee496ee14194dd3a3f86047d8697ebd07f90e708
  git -C cpython checkout --detach FETCH_HEAD
)
```

From this point the original is read-only by project policy. For an existing reference, start here. If the pin or clean-tree check fails, investigate without changing the original.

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

Run from the Zython root after the build succeeds. The profiler requires glibc, executable debug information and a permitted CPU index. Change the CPU index if needed and record that change.

```sh
.work/base/python -m unittest discover -s tests -v
PYTHONHASHSEED=0 taskset -c 2 .work/base/python tools/probe.py --profile-seconds 3 > .work/repeat.json
(cd .work/base && ./python -m test -j4 --randseed 42 test_str test_bytes test_dict test_int test_json test_compile)
(cd .work/base && ./python -m test -j6 --randseed 42 --timeout 300)
```

Keep raw local logs under `.work/`. Review and publish only relevant results. [CPython](https://github.com/python/cpython/tree/ee496ee14194dd3a3f86047d8697ebd07f90e708) is a separate upstream project with its own license and notices.
