# ⚡ Phase 1 · Counting one-byte characters

[Implementation](../src/stringlib/count_u8.zig) · [CPython adapter](../patches/count_u8.patch) · [Paired data](count-pairs.json) · [C-only control](count-control.json) · [Test summaries](count-tests.txt)

**Result** · In this local 1 MiB newline scan, the median paired speedup was **9.57× for str** and **9.88× for bytes**. The chunked scan improved **7.83×**. These results apply to counting a single byte, not to general Python execution.

## 🎯 Scope

The original [count_char_no_maxcount](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Objects/stringlib/fastsearch.h#L756-L769) compares one character at a time in source. GCC already vectorizes this loop. We tested whether accumulating equal bytes in narrow lanes before reducing their sum could avoid repeated widening.

- **Zig path** · Single-byte elements, one-character needle, at least 32 elements after slicing, no early stop. This includes Latin-1 strings, bytes and bytearrays.
- **C path** · Shorter inputs, two- and four-byte Unicode, bounded counts, longer needles and unrelated operations.
- **Safety** · The kernel only reads complete 16-byte blocks and counts the remainder byte by byte. After at most 255 increments per lane it widens to 16 bits. The largest batch sum is 4,080. The final count cannot exceed the input length. No allocation, pointer retention or reference ownership change.
- **Threshold** · The 128-byte pilot introduced a short-input regression. For 64 bytes, 41 alternating checks showed 73.24 ns in C and 77.20 ns in the pilot. Disassembly showed GCC unrolled the C fallback. Moving the threshold to 32 bytes reduced the fallback range and routed 64 bytes to Zig. [Pilot timings](count-pilot.json) and the final short-input check below document the decision. The best threshold may differ across machines.

## 📊 Measured performance

| Workload | Unit | C median | Hybrid median | Paired C / hybrid | Interval | C / C control |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| 1 MiB str | µs | 360.58 | 38.60 | 9.57x | 7.92 to 11.22 | 1.02x |
| 1 MiB bytes | µs | 347.33 | 36.80 | 9.88x | 6.70 to 12.55 | 1.17x |
| All bytes match | µs | 329.18 | 44.30 | 9.01x | 6.71 to 11.51 | 1.08x |
| No matches | µs | 326.59 | 43.60 | 8.65x | 7.58 to 9.95 | 0.97x |
| Offset slice | µs | 326.40 | 40.45 | 9.81x | 8.12 to 10.10 | 1.44x |
| 8 KiB chunks | µs | 337.45 | 43.12 | 7.83x | 7.20 to 8.24 | 1.39x |
| 4-byte needle | µs | 459.36 | 458.07 | 1.02x | 0.93 to 1.15 | 1.54x |
| Wide Unicode | µs | 375.90 | 327.53 | 1.18x | 0.93 to 1.30 | 1.26x |
| Integer loop | µs | 934.41 | 755.35 | 1.13x | 1.00 to 1.48 | 1.07x |
| 16 bytes | ns | 101.32 | 96.41 | 0.99x | 0.94 to 1.09 | 0.97x |
| 32 bytes | ns | 98.40 | 101.72 | 1.05x | 0.79 to 1.11 | 0.98x |
| 64 bytes | ns | 108.87 | 93.45 | 1.08x | 0.84 to 1.22 | 0.81x |
| 128 bytes | ns | 122.11 | 119.09 | 1.11x | 0.88 to 1.44 | 0.99x |
| 256 bytes | ns | 179.31 | 106.65 | 1.67x | 1.18 to 2.12 | 0.86x |
| 512 bytes | ns | 284.61 | 120.82 | 2.31x | 1.55 to 3.46 | 0.89x |
| 4096 bytes | ns | 1425.50 | 301.94 | 6.81x | 3.77 to 7.83 | 0.89x |
| Peak RSS | KiB | 20956.00 | 20936.00 | 1.00x | 1.00 to 1.01 | 1.00x |
| Startup | ms | 22.61 | 18.49 | 1.04x | 0.86 to 1.37 | 0.93x |

### 🔎 Short-input follow-up

[Raw pairs](count-short.json) · [Driver](../tools/bench_short.py)

To reduce drift between measurements, two warm interpreters alternate adjacent batches on CPU 2. Each batch times 50,000 calls with process CPU time. Sizes are shuffled with seed 42. Each row uses 41 pairs. Entries in each raw pair are C then hybrid, in nanoseconds per call. The paired ratio interval spans the 14th to 28th ordered values. This follow-up uses a direct method expression. The broader probe above includes a Python callable.

```sh
PYTHONHASHSEED=0 taskset -c 2 .work/base/python tools/bench_short.py > .work/short.json
```

| Bytes | C (ns) | Hybrid (ns) | Paired C / hybrid | Interval |
| ---: | ---: | ---: | ---: | ---: |
| 15 | 63.17 | 63.08 | 1.00x | 0.99 to 1.02 |
| 16 | 58.06 | 57.80 | 1.01x | 0.98 to 1.01 |
| 31 | 71.81 | 69.92 | 1.04x | 1.03 to 1.05 |
| 32 | 61.08 | 56.90 | 1.09x | 1.08 to 1.11 |
| 33 | 63.04 | 58.95 | 1.06x | 1.05 to 1.08 |
| 47 | 73.98 | 64.93 | 1.15x | 1.14 to 1.17 |
| 63 | 79.03 | 66.22 | 1.19x | 1.17 to 1.20 |
| 64 | 69.73 | 56.83 | 1.22x | 1.21 to 1.24 |
| 65 | 71.44 | 60.53 | 1.19x | 1.17 to 1.20 |
| 96 | 78.98 | 58.90 | 1.34x | 1.33 to 1.37 |
| 127 | 95.83 | 68.07 | 1.42x | 1.40 to 1.44 |
| 128 | 89.60 | 58.94 | 1.51x | 1.49 to 1.53 |
| 129 | 89.50 | 60.54 | 1.49x | 1.47 to 1.51 |
| 256 | 129.30 | 61.76 | 2.10x | 2.06 to 2.15 |
| 512 | 211.36 | 68.55 | 3.05x | 3.00 to 3.10 |

The revised cutoff eliminated the observed 64-byte slowdown. The final short-input run measured 69.73 ns in C and 56.83 ns in the hybrid. The broad run has substantial variation even between unchanged C binaries, so use the dedicated short-input run for small buffers. There is no reliable evidence here for a startup, memory or unrelated workload improvement.

## 🔬 Method and limits

- Pinned CPython 3.16.0a3+dev, Linux x86-64 under WSL, Intel Core i5-10210U. GCC 15.2.0 with `-O3 -g -DNDEBUG`, Zig 0.17.1 ReleaseFast, LLVM and baseline x86-64. Both interpreters use the default GIL build without PGO, LTO or JIT. No CPU-specific feature upgrade for Zig.
- [Benchmark driver](../tools/bench_count.py) pinned to CPU 2 with Python hash seed 0. Five pairs of unchanged C builds establish a control. The comparison alternates launch order across 21 fresh process pairs. Each process reports the best of three calibrated batches per workload, with at least 5 ms targeted during calibration. Separate process launches measure startup. Peak RSS covers the entire workload mix.
- Reported times are medians across processes. Ratios are medians of the 21 paired C times divided by hybrid times, so they can differ from dividing the two medians. The range uses the 6th and 16th ordered ratios, a distribution-free interval with about 97% coverage for independent pairs. On one laptop thermal and scheduling effects can correlate measurements.
- The 1 MiB input repeats 20-byte lines. The chunked case sums counts in 128 prebuilt 8 KiB chunks. It excludes disk reads. Dense, absent, offset and size probes use bytes. The wide control counts U+0100. The multi-character control counts a four-byte word.
- This local experiment cannot predict whole-application gains. No general Python speedup, production PGO/LTO result, free-threaded coverage or other platform support is claimed.

## 🧪 Verification

- Both builds passed six project tests and the same seven focused CPython files (1,362 tests run, 43 skipped). Both Zig tests passed under ReleaseSafe and ReleaseFast. The C oracle matched all 16,385 lengths at a protected page boundary. Command-line checks compared stdout, stderr and exit codes for normal and exceptional calls.
- The initial 128-byte build had a 300-second timeout in test_compileall during the first full run. We stopped that run, preserved its log and ran the test alone on each build. Both succeeded with 153 tests and 7 skips. A fresh complete run succeeded at the original timeout. The final 32-byte build was checked again separately.
- **Final result** · Both default suites returned SUCCESS. All 565 file outcomes matched (459 passed, 97 skipped, 9 resource-denied). The runners reported 51,693 tests run and 3,208 skipped on both sides. All 51,693 JUnit records matched by case and outcome. No new failures or skips. A host sleep occurred during the final run. Test durations are excluded from speed comparisons.
- The [comparator](../tools/compare_suite.py) compares file names, outcomes, case identities, multiplicities and runner totals. Two skipped test_urlparse subtest names include process-specific wrapper addresses. Only the hexadecimal address in that wrapper representation is normalized. All parameters and outcomes remain part of the comparison.
- Both builds checked 116 modules with 37 built-in, 69 shared, one inapplicable, one disabled and eight missing. See the [baseline limitations](phase-0.md#verification). Tests unavailable on the original remain unavailable on the candidate. Both use the default resources. See [test commands](../AGENTS.md#verification) and [runner summaries](count-tests.txt).

<details>
<summary>Reproduce the guard-page and dispatch checks on Linux</summary>

From the repository root after building the candidate, run the following in Bash. The test-only linked executable must report exactly three hits each for lengths 32 and 33. The wrapper is absent from the benchmark executable.

```bash
set -eu
sed -n '756,769p' .work/cpython/Objects/stringlib/fastsearch.h > .work/oracle.h
gcc -O3 -I.work tests/verify_count.c .work/candidate/zython_count.o -o .work/guard
.work/guard
(
  cd .work/candidate
  gcc -DTRACE_COUNT -Wl,--wrap=zython_count_u8 -Wl,-E -o trace Programs/python.o \
      ../../tests/verify_count.c libpython3.16.a -ldl -lm
  ./trace - <<'PY' 2> ../trace.log
for n in (31, 32, 33):
    for buf in (bytes([253])*n, bytearray([253])*n, chr(253)*n):
        assert buf.count(chr(253) if isinstance(buf, str) else 253) == n
assert (chr(253)*300 + chr(300)).count(chr(253)) == 300
assert bytes([253]*300).count(bytes([253, 253])) == 150
assert (chr(253)*300).replace(chr(253), '!', 2).count('!') == 2
PY
)
diff -u <(printf 'hit %s\n' 32 32 32 33 33 33) .work/trace.log
```

</details>

## ↩️ Rollback

Run `bash tools/build_count.sh c` in the prepared workspace. It reverses the adapter in the candidate, rebuilds against the original Makefile and checks that the Zig symbol is gone. The independent rollback copy passed all six project tests.
