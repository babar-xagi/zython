#!/usr/bin/env bash
# Run from the Zython root after building the unmodified C candidate.
set -euo pipefail
src=.work/candidate-src
build=.work/candidate
pin=ee496ee14194dd3a3f86047d8697ebd07f90e708
[[ $(realpath "$src") == "$PWD/$src" && $(realpath "$build") == "$PWD/$build" ]]
[[ $(git -C "$src" rev-parse HEAD) == "$pin" ]]
grep -Eq '^srcdir=[[:space:]]+\.\./candidate-src$' "$build/Makefile"

mode=${1:-zig}
case "$mode" in
    zig|core|counts|u16|u8) [[ $(uname -sm) == "Linux x86_64" && $(zig version) == 0.17.1 ]] ;;
    c) ;;
    *) echo 'Usage: bash tools/build_count.sh [zig|core|counts|u16|u8|c]' >&2; exit 2 ;;
esac

# Each named width restores the hybrid through that migration step.
enabled() {
    [[ $mode == zig || $mode == core || $mode == counts || $mode == "$1" || ($mode == u16 && $1 == u8) ]]
}

objects=()
for width in u8 u16 u32; do
    patch=$PWD/patches/count_$width.patch
    object=zython_count.o
    if [[ $width != u8 ]]; then object=zython_count_$width.o; fi
    if enabled "$width"; then
        zig build-obj "src/stringlib/count_$width.zig" -mcpu baseline -fllvm \
            -O ReleaseFast -fPIC -femit-bin="$build/$object"
        objects+=("$object")
        if ! git -C "$src" apply --reverse --check "$patch" 2>/dev/null; then
            git -C "$src" apply "$patch"
        fi
    elif git -C "$src" apply --reverse --check "$patch" 2>/dev/null; then
        git -C "$src" apply --reverse "$patch"
    else
        git -C "$src" apply --check "$patch"
    fi
done

# Generate compile-time inputs with the same compiler and flags as CPython.
# Each port replaces its C object in the core or parser lists, including bootstrap.
build_core() {
    local name obj unit folder
    make -C "$build" -f Makefile -f ../../tools/core.mk zython-config
    if [[ $mode == zig ]]; then
        python3 -B tools/token_data.py >> "$build/config.zig"
        make -C "$build" -f Makefile -f ../../tools/core.mk zython_bridge.o
        zig build-obj src/text/bounded.zig -mcpu baseline -fllvm -O ReleaseFast \
            -fPIC -femit-bin="$build/zython_bounded.o"
    fi
    for unit in "${core[@]}"; do
        name=${unit##*/}
        folder=core
        if [[ $unit == */* ]]; then
            folder=text
        else
            unit=Python/$name
        fi
        obj=zython_$name.o
        zig build-obj -mcpu baseline -fllvm -O ReleaseFast -fPIC \
            --dep config -Mroot="src/$folder/$name.zig" -Mconfig="$build/config.zig" \
            -femit-bin="$build/$obj"
        # Refuse missing exports or extra ABI symbols for this configuration.
        exports "$build/$unit.o" > "$build/$name.c-abi"
        exports "$build/$obj" > "$build/$name.zig-abi"
        diff -u "$build/$name.c-abi" "$build/$name.zig-abi"
        sed -i -E "s|^([[:space:]]+)$unit\\.o([[:space:]]*.*)$|\\1$obj\\2|" "$build/Makefile.zython"
        grep -qF "$obj" "$build/Makefile.zython"
    done
}

exports() {
    readelf -sW "$1" | awk '$5=="GLOBAL" && $7!="UND" {
        print $8, $4, $6, ($4=="OBJECT" ? $3 : "-")
    }' | sort
}

core=(pyctype pystrcmp mystrtoul getopt getcompiler getcopyright getplatform getversion pymath pyfpe)

patch=$PWD/patches/bounded.patch
if [[ $mode == zig ]]; then
    core+=(Python/mysnprintf Python/pystrhex Python/suggestions Python/pyarena
           Python/object_stack Parser/peg_api Parser/token Parser/tokenizer/source)
    objects+=(zython_bounded.o zython_bridge.o)
    if ! git -C "$src" apply --reverse --check "$patch" 2>/dev/null; then
        git -C "$src" apply "$patch"
    fi
elif git -C "$src" apply --reverse --check "$patch" 2>/dev/null; then
    git -C "$src" apply --reverse "$patch"
else
    git -C "$src" apply --check "$patch"
fi

# The bootstrap executables and libpython share OBJECT_OBJS.
if [[ $mode == c ]]; then
    make -C "$build" -j6
else
    sed "s/^OBJECT_OBJS=/OBJECT_OBJS= ${objects[*]} /" \
        "$build/Makefile" > "$build/Makefile.zython"
    grep -q "^OBJECT_OBJS= ${objects[*]} " "$build/Makefile.zython"
    if [[ $mode == zig || $mode == core ]]; then build_core; fi
    make -C "$build" -f Makefile.zython -j6
fi
symbols=$(nm "$build/python")
for width in u8 u16 u32; do
    actual=$(grep -c " T zython_count_$width$" <<< "$symbols" || true)
    expected=0
    if enabled "$width"; then expected=1; fi
    [[ $actual == "$expected" ]] || { echo "Unexpected $width symbol count: $actual" >&2; exit 1; }
done
