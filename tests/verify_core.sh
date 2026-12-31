#!/usr/bin/env bash
# Run from the Zython root after building the full candidate.
set -euo pipefail
zig fmt --check src/core/*.zig
for mode in ReleaseSafe ReleaseFast; do
    dir=$(mktemp -d "$PWD/.work/core-$mode.XXXXXX")
    for file in src/core/*.zig; do
        flags=()
        # The GCC test link needs one copy of Zig's safety runtime.
        if [[ $mode == ReleaseSafe && $file == src/core/pyfpe.zig ]]; then
            flags+=(-fcompiler-rt)
        fi
        zig build-obj -mcpu baseline -fllvm -O "$mode" -fPIC "${flags[@]}" \
            --dep config -Mroot="$file" -Mconfig=.work/candidate/config.zig \
            -femit-bin="$dir/$(basename "$file").o"
    done
    gcc -DPy_BUILD_CORE -I.work/candidate -I.work/candidate-src/Include \
        -I.work/candidate-src/Include/internal tests/verify_core.c "$dir"/*.o \
        .work/candidate/libpython3.16.a -ldl -lm -o "$dir/check"
    "$dir/check"
    echo "$mode passed"
done
