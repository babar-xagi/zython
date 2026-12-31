#!/usr/bin/env bash
# From the project root, after the default Zig build.
set -euo pipefail
dir=$(mktemp -d "$PWD/.work/check-text.XXXXXX")
zig fmt --check src/text/*.zig
for side in base candidate; do
    build=.work/$side
    gcc -DPy_BUILD_CORE -I"$build" -I.work/cpython/Include -I.work/cpython/Include/internal \
        -I.work/cpython/Parser tests/verify_text.c "$build/libpython3.16.a" \
        -ldl -lm -o "$build/check-text"
    "$build/check-text" > "$dir/$side.tokens"
done
cmp "$dir/base.tokens" "$dir/candidate.tokens"
.work/base/python tests/verify_text.py
python3 -B tools/token_data.py > "$dir/token_data.zig"
python3 -B tools/token_data.py | cmp "$dir/token_data.zig" -
# Compile a single test object so all ports share one safety runtime.
cp src/text/*.zig "$dir/"
for file in src/text/*.zig; do
    printf 'comptime { _ = @import("%s"); }\n' "$(basename "$file")"
done > "$dir/root.zig"
build=.work/candidate
for mode in ReleaseSafe ReleaseFast; do
    zig build-obj -mcpu baseline -fllvm -O "$mode" -fPIC -fcompiler-rt \
        --dep config -Mroot="$dir/root.zig" -Mconfig="$build/config.zig" \
        -femit-bin="$dir/$mode.o"
    nm -g --defined-only "$dir/$mode.o" > "$dir/$mode.symbols"
    for name in _PyToken_OneChar _PyArena_New _PyTok_SourceInit PyOS_snprintf \
        _Py_strhex _Py_CalculateSuggestions _PyParser_ASTFromString \
        _PyObjectStackChunk_New zython_bounded_u32; do
        grep -q " T $name$" "$dir/$mode.symbols"
    done
    gcc -Wl,-E "$build/Programs/python.o" "$dir/$mode.o" \
        "$build/libpython3.16.a" -ldl -lm -o "$build/text-$mode"
    "$build/text-$mode" -m unittest discover -s tests -p test_text.py -v
done

gcc -Wl,-E -Wl,--wrap=zython_bounded_u8 -Wl,--wrap=zython_bounded_u16 \
    -Wl,--wrap=zython_bounded_u32 .work/candidate/Programs/python.o \
    tests/trace_bounded.c .work/candidate/libpython3.16.a -ldl -lm \
    -o .work/candidate/check-bounded
.work/candidate/check-bounded - <<'PY' 2> "$dir/trace"
for ch in ("x", chr(0x4e2d), chr(0x1f40d)):
    for n in (255, 256, 257):
        assert (ch*n).replace(ch, "ab", 7) == "ab"*7 + ch*(n-7)
        assert (ch*n).count(ch) == n
        assert (ch*n).replace(ch*2, "abx", 7) == "abx"*7 + ch*(n-14)
PY
diff -u <(printf '%s\n' '8 256' '8 257' '16 256' '16 257' '32 256' '32 257') "$dir/trace"
