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
    zig|frontend|text|core|counts|u16|u8) [[ $(uname -sm) == "Linux x86_64" && $(zig version) == 0.17.1 ]] ;;
    c) ;;
    *) echo 'Usage: bash tools/build_count.sh [zig|frontend|text|core|counts|u16|u8|c]' >&2; exit 2 ;;
esac

# Each named width restores the hybrid through that migration step.
enabled() {
    [[ $mode == zig || $mode == frontend || $mode == text || $mode == core || $mode == counts || $mode == "$1" || ($mode == u16 && $1 == u8) ]]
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
    local name obj unit folder dep module
    make -C "$build" -f Makefile -f ../../tools/core.mk zython-config
    if [[ $mode == zig || $mode == frontend || $mode == text ]]; then
        python3 -B tools/token_data.py >> "$build/config.zig"
        make -C "$build" -f Makefile -f ../../tools/core.mk zython_bridge.o
        zig build-obj src/text/bounded.zig -mcpu baseline -fllvm -O ReleaseFast \
            -fPIC -femit-bin="$build/zython_bounded.o"
    fi
    for unit in "${core[@]}"; do
        name=${unit##*/}
        dep=config
        module="$build/config.zig"
        folder=core
        if [[ $unit == frontend:* ]]; then
            unit=${unit#frontend:}
            folder=frontend
            dep=c
            module="$build/frontend.zig"
        elif [[ $unit == */* ]]; then
            folder=text
        else
            unit=Python/$name
        fi
        obj=zython_$name.o
        zig build-obj -mcpu baseline -fllvm -O ReleaseFast -fPIC \
            --dep "$dep" -Mroot="src/$folder/$name.zig" "-M$dep=$module" \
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
if [[ $mode == zig || $mode == frontend || $mode == text ]]; then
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

patch=$PWD/patches/frontend.patch
if [[ $mode == zig || $mode == frontend ]]; then
    if ! git -C "$src" apply --reverse --check "$patch" 2>/dev/null; then
        git -C "$src" apply "$patch"
    fi
    # Only declarations and layouts come from the configured C headers.
    zig translate-c -lc -DPy_BUILD_CORE -DNDEBUG -I"$build" -I"$src/Include" \
        -I"$src/Include/internal" -I"$src/Parser" tools/frontend.h > "$build/frontend.zig"
    core+=(frontend:Parser/lexer/lexer frontend:Parser/lexer/layout frontend:Parser/lexer/state
           frontend:Parser/lexer/number frontend:Parser/tokenizer/api frontend:Python/asdl
           frontend:Python/future)
    for name in result nops; do
        obj=zython_$name.o
        zig build-obj -mcpu baseline -fllvm -O ReleaseFast -fPIC --dep c \
            -Mroot="src/frontend/$name.zig" -Mc="$build/frontend.zig" -femit-bin="$build/$obj"
        objects+=("$obj")
    done
elif git -C "$src" apply --reverse --check "$patch" 2>/dev/null; then
    git -C "$src" apply --reverse "$patch"
else
    git -C "$src" apply --check "$patch"
fi

patch=$PWD/patches/input.patch
if [[ $mode == zig ]]; then
    if ! git -C "$src" apply --reverse --check "$patch" 2>/dev/null; then
        git -C "$src" apply "$patch"
    fi
    core+=(frontend:Parser/lexer/string frontend:Parser/string_parser
           frontend:Parser/tokenizer/helpers frontend:Parser/tokenizer/decoder)
    make -C "$build" -f Makefile -f ../../tools/core.mk zython_input_bridge.o
    zig build-obj -mcpu baseline -fllvm -O ReleaseFast -fPIC --dep c --dep arena \
        -Mroot=src/frontend/insert.zig -Mc="$build/frontend.zig" \
        -Marena=src/text/arena_alloc.zig -femit-bin="$build/zython_insert.o"
    objects+=(zython_input_bridge.o zython_insert.o)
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
    if [[ $mode == zig || $mode == frontend || $mode == text || $mode == core ]]; then build_core; fi
    if [[ $mode == zig ]]; then
        # Standalone parser extensions still need the original C functions.
        echo 'Parser/pegen.o: private PY_CORE_CFLAGS += -DZYTHON_INPUT' >> "$build/Makefile.zython"
    fi
    make -C "$build" -f Makefile.zython -j6
fi
symbols=$(nm "$build/python")
for width in u8 u16 u32; do
    actual=$(grep -c " T zython_count_$width$" <<< "$symbols" || true)
    expected=0
    if enabled "$width"; then expected=1; fi
    [[ $actual == "$expected" ]] || { echo "Unexpected $width symbol count: $actual" >&2; exit 1; }
done
