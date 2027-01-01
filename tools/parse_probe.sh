#!/usr/bin/env bash
# Link a standalone benchmark against each archive. Never modify the C baseline.
set -euo pipefail
dir=.work/input
mkdir -p "$dir"
src=.work/cpython
flags=(-O3 -g -DNDEBUG -DPy_BUILD_CORE -I.work/base -I"$src/Include" -I"$src/Parser"
       -I"$src/Include/internal" -I"$src/Include/internal/mimalloc" -fvisibility=hidden)
gcc "${flags[@]}" -c tools/parse_main.c -o "$dir/parse_main.o"
link() {
    local exe=$1
    shift
    gcc -Wl,-E "$dir/parse_main.o" "$@" -ldl -lm -o "$exe"
}
if [[ ${1:-} == baseline ]]; then
    link .work/base/parse-c .work/base/libpython3.16.a
    link .work/candidate/parse-previous "$dir/previous.a"
    # Count events only in a dedicated probe. Keep timing and sampling uninstrumented.
    python3 - <<'PY'
from pathlib import Path
s = Path(".work/cpython/Parser/pegen.c").read_text()
for i, marker in enumerate([
    "    // Insert in front",
    "    // Identifiers repeat constantly;",
    "    PyObject *id = PyUnicode_DecodeUTF8(n,",
    "            return entry->value;",
    "        if (!init_normalization(p))",
]):
    assert s.count(marker) == 1, marker
    s = s.replace(marker, "    zython_events[%d]++;\n" % i + marker)
Path(".work/input/counters.c").write_text("extern unsigned long zython_events[5];\n" + s)
PY
    gcc "${flags[@]}" -c "$dir/counters.c" -o "$dir/counters.o"
    link .work/base/parse-count "$dir/counters.o" .work/base/libpython3.16.a
else
    link .work/candidate/parse-new .work/candidate/libpython3.16.a
fi
