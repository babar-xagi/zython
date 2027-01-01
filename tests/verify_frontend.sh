#!/usr/bin/env bash
# From the root, after the full Zig build. Compare the same corpus in every mode.
set -euo pipefail
export PYTHONHASHSEED=0
dir=$(mktemp -d "$PWD/.work/check-frontend.XXXXXX")
zig fmt --check src/frontend/*.zig
for side in base candidate; do
    build=.work/$side
    "$build/python" tests/compare_frontend.py > "$dir/$side.out"
    gcc -DPy_BUILD_CORE -I"$build" -I.work/cpython/Include -I.work/cpython/Include/internal \
        -I.work/cpython/Parser tests/verify_frontend.c "$build/libpython3.16.a" \
        -ldl -lm -o "$build/check-frontend"
    "$build/check-frontend"
done
cmp "$dir/base.out" "$dir/candidate.out"
cp src/frontend/*.zig "$dir/"
for file in src/frontend/*.zig; do
    printf 'comptime { _ = @import("%s"); }\n' "$(basename "$file")"
done > "$dir/root.zig"
zig translate-c -lc -DPy_BUILD_CORE -DNDEBUG -I"$build" -I.work/candidate-src/Include \
    -I.work/candidate-src/Include/internal -I.work/candidate-src/Parser tools/frontend.h \
    | cmp - "$build/frontend.zig"
for mode in ReleaseSafe ReleaseFast; do
    zig build-obj -mcpu baseline -fllvm -O "$mode" -fPIC -fcompiler-rt \
        --dep c --dep arena -Mroot="$dir/root.zig" -Mc="$build/frontend.zig" -Marena=src/text/arena_alloc.zig -femit-bin="$dir/$mode.o"
    gcc -Wl,-E "$build/Programs/python.o" "$dir/$mode.o" \
        "$build/libpython3.16.a" -ldl -lm -o "$build/frontend-$mode"
    "$build/frontend-$mode" -m unittest discover -s tests -p test_frontend.py
    "$build/frontend-$mode" tests/compare_frontend.py | cmp - "$dir/base.out"
done
for bin in python _bootstrap_python; do
    nm "$build/$bin" > "$dir/$bin.symbols"
    for name in _PyLexer_get_normal _PyLexer_BeginLine _PyLexer_scan_number _PyToken_Init \
        _PyTokenizer_GetInfo _Py_asdl_int_seq_new _PyFuture_FromAST zython_token_result \
        zython_compact_nops _PyPegen_is_memoized _PyPegen_expect_token; do
        [[ $(grep -c " [Tt] $name$" "$dir/$bin.symbols") == 1 ]]
    done
done
echo "Native checks and all transcript comparisons passed."
gcc -DPy_BUILD_CORE -I"$build" -I.work/cpython/Include -I.work/cpython/Include/internal \
    -I.work/cpython/Parser -Wl,-E -Wl,--wrap=zython_token_result \
    -Wl,--wrap=zython_compact_nops \
    "$build/Programs/python.o" tests/trace_frontend.c "$build/libpython3.16.a" \
    -ldl -lm -o "$build/trace-frontend"
"$build/trace-frontend" - <<'PY' | sort > "$dir/hits"
import io, tokenize
s = b"if 1:\n    x = 1 + 2\n"
list(tokenize.tokenize(io.BytesIO(s).readline))
compile(s, "case", "exec")
PY
diff -u <(printf '%s\n' nops result) "$dir/hits"
