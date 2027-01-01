#!/usr/bin/env bash
# Run after verify_frontend.sh creates the two safety-mode interpreters.
set -euo pipefail
dir=$(mktemp -d "$PWD/.work/check-input.XXXXXX")
export PYTHONHASHSEED=0
for side in base candidate; do
    build=.work/$side
    gcc -DPy_BUILD_CORE -I"$build" -I.work/cpython/Include -I.work/cpython/Include/internal \
        -I.work/cpython/Parser tests/verify_input.c "$build/libpython3.16.a" \
        -ldl -lm -o "$build/check-input"
    "$build/check-input"
    "$build/python" tests/compare_input.py > "$dir/$side.out" 2>"$dir/$side.err"
    "$build/python" - <<'PY' > "$dir/$side.modules"
import sys, sysconfig
print(sorted(sys.builtin_module_names))
print(sorted((key, value) for key, value in sysconfig.get_config_vars().items()
             if key.startswith("MODULE_") and key.endswith("_STATE")))
PY
done
for mode in ReleaseSafe ReleaseFast; do
    "$build/frontend-$mode" -m unittest discover -s tests -p test_input.py
    "$build/frontend-$mode" tests/compare_input.py > "$dir/$mode.out" 2>"$dir/$mode.err"
done
for side in candidate ReleaseSafe ReleaseFast; do
    cmp "$dir/base.out" "$dir/$side.out"
    cmp "$dir/base.err" "$dir/$side.err"
done
cmp "$dir/base.modules" "$dir/candidate.modules"
for bin in python _bootstrap_python; do
    nm "$build/$bin" > "$dir/$bin.symbols"
    for name in _PyPegen_insert_memo _PyPegen_insert_memo_direct _PyPegen_update_memo \
        zython_name_from_token _PyTok_PrepareString _PyTokenizer_ensure_utf8 \
        _PyLexer_scan_string _PyPegen_decode_string; do
        [[ $(grep -c " [Tt] $name$" "$dir/$bin.symbols") == 1 ]]
    done
done
wc -l "$dir/base.out" "$dir/base.err"
echo "Native input checks, modules and transcripts match."

symbols=(_PyPegen_insert_memo _PyPegen_insert_memo_direct zython_name_from_token
         _PyLexer_scan_string _PyPegen_parse_string _PyTokenizer_ensure_utf8 _PyTok_PrepareString)
gcc -Wl,-E -DPy_BUILD_CORE -I"$build" -I.work/cpython/Include -I.work/cpython/Include/internal \
    -I.work/cpython/Parser "${symbols[@]/#/-Wl,--wrap=}" "$build/Programs/python.o" \
    tests/trace_input.c "$build/libpython3.16.a" -ldl -lm -o "$build/trace-input"
"$build/trace-input" -c 'compile(b"import a.b\nname = name + \"value\"\n", "case", "exec")' | sort > "$dir/trace"
diff -u <(printf '%s\n' "${symbols[@]}" | sort) "$dir/trace"
cat "$dir/trace"
