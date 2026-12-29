#!/usr/bin/env bash
# Run from the Zython root after building the unmodified C candidate.
set -euo pipefail
src=.work/candidate-src
build=.work/candidate
patch=$PWD/patches/count_u8.patch
pin=ee496ee14194dd3a3f86047d8697ebd07f90e708
[[ $(realpath "$src") == "$PWD/$src" && $(realpath "$build") == "$PWD/$build" ]]
[[ $(git -C "$src" rev-parse HEAD) == "$pin" ]]
grep -Eq '^srcdir=[[:space:]]+\.\./candidate-src$' "$build/Makefile"

case ${1:-zig} in
    zig)
        [[ $(uname -sm) == "Linux x86_64" && $(zig version) == 0.17.1 ]]
        zig build-obj src/stringlib/count_u8.zig -mcpu baseline -fllvm \
            -O ReleaseFast -fPIC -femit-bin="$build/zython_count.o"
        if ! git -C "$src" apply --reverse --check "$patch" 2>/dev/null; then
            git -C "$src" apply "$patch"
        fi
        # Both the bootstrap executables and libpython use OBJECT_OBJS.
        sed 's/^OBJECT_OBJS=/OBJECT_OBJS= zython_count.o /' \
            "$build/Makefile" > "$build/Makefile.zython"
        grep -q '^OBJECT_OBJS= zython_count.o ' "$build/Makefile.zython"
        make -C "$build" -f Makefile.zython -j6
        nm "$build/python" | grep ' T zython_count_u8$'
        ;;
    c)
        git -C "$src" apply --reverse "$patch"
        make -C "$build" -j6
        if nm "$build/python" | grep ' T zython_count_u8$'; then exit 1; fi
        ;;
    *) echo 'Usage: bash tools/build_count.sh [zig|c]' >&2; exit 2 ;;
esac
