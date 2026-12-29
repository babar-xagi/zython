# 🔬 Unicode counting · 2-byte vs 4-byte elements

[Zig implementation](../src/stringlib/count_u16.zig) · [Adapter](../patches/count_u16.patch) · [Raw data](unicode-data.json) · [Verification](unicode-tests.txt)

## 🎯 Why two-byte strings came first

These widths describe CPython's **internal representation**. A two-byte string can include Hindi, Urdu or Chinese characters. One code point above U+FFFF makes the whole string use four-byte elements. The kernel counts exact code points, including lone surrogates. There is no decoding or normalization.

The pinned [C caller](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Objects/unicodeobject.c#L11996-L12051) dispatches through [stringlib](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Objects/stringlib/fastsearch.h#L756-L795). Nine baseline rounds measured a match every eighth character.

| C baseline | Two-byte | Four-byte |
| --- | ---: | ---: |
| Same length, 262,144 characters | 56.49 µs | 56.30 µs |
| Same storage, 1 MiB | 113.48 µs | 57.62 µs |
| Samples in count loop | 194 of 198 | 194 of 199 |

The two paths cost about the same per character. At equal bytes the two-byte loop took 1.97 times as long. Both already use SIMD. In this GCC build, the two-byte loop unpacked 16-bit results to 32 and then 64 bits while the four-byte loop used one widening stage. A 128-bit vector fits eight two-byte elements but only four four-byte elements. These measurements favored testing deferred widening for the two-byte loop first. The four-byte path stays in C. Its potential Zig speedup remains unknown.

## ⚙️ Implementation

- The adapter dispatches only unrestricted single-character counts with at least 32 two-byte elements after slicing. CPython handles argument validation, needle conversion, other widths and bounded operations.
- The Zig function borrows a naturally aligned pointer and counts groups of eight without requiring vector alignment. Each batch has at most 8,191 groups, so all eight lanes sum to at most 65,528. The total uses `usize`. The scalar tail reads only remaining elements.
- The acceptance criteria were an improvement outside measurement noise for large two-byte scans, matching official results, and no unexplained slowdown in fallback paths. This is a local Linux x86-64 experiment, not a general Python speed claim.

## 📊 Performance

**1 MiB counts ran 4.51× faster** across 21 pairs. The median fell from 116.38 to 24.96 µs. Splitting text into lines and summing counts improved 1.13× because splitting, allocations and Python iteration still take time. The four-byte control measured 0.99× with an interval spanning 1. No clear startup or peak RSS change was observed.

The prior build ratio compares original CPython to the previous one-byte-only Zython build. The final ratio compares original CPython to the new hybrid. Ratios use individual pairs, so dividing the displayed medians can give a different number.

| Case | Unit | C median | Hybrid median | Paired ratio | Interval | Prior build ratio |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| rss_kib | KiB | 23052.00 | 23012.00 | 1.00x | 1.00 to 1.00 | 1.00x |
| startup_ns | ms | 12.76 | 13.01 | 1.00x | 0.96 to 1.02 | 1.01x |
| u16_15 | ns | 78.11 | 77.27 | 1.01x | 0.99 to 1.03 | 1.06x |
| u16_16 | ns | 76.09 | 75.40 | 1.00x | 0.99 to 1.03 | 0.99x |
| u16_1MiB | µs | 116.38 | 24.96 | 4.51x | 4.45 to 4.88 | 0.99x |
| u16_256 | ns | 126.02 | 83.83 | 1.52x | 1.47 to 1.57 | 1.01x |
| u16_31 | ns | 80.56 | 79.99 | 1.01x | 1.00 to 1.05 | 1.00x |
| u16_32 | ns | 79.53 | 76.45 | 1.05x | 1.02 to 1.09 | 1.00x |
| u16_33 | ns | 79.20 | 76.80 | 1.02x | 0.99 to 1.09 | 1.03x |
| u16_4096 | ns | 962.01 | 252.39 | 3.82x | 3.67 to 3.96 | 1.02x |
| u16_64 | ns | 84.75 | 76.53 | 1.12x | 1.09 to 1.17 | 1.02x |
| u16_absent | µs | 115.45 | 25.56 | 4.56x | 4.38 to 4.73 | 1.07x |
| u16_ascii | µs | 113.31 | 25.17 | 4.50x | 4.34 to 4.65 | 1.04x |
| u16_dense | µs | 112.84 | 24.91 | 4.58x | 4.29 to 4.74 | 1.00x |
| u16_lines | µs | 461.24 | 414.41 | 1.13x | 1.09 to 1.14 | 0.97x |
| u16_multi | µs | 312.49 | 304.01 | 1.02x | 1.00 to 1.05 | 1.01x |
| u16_offset | µs | 115.34 | 25.37 | 4.63x | 4.47 to 4.94 | 1.01x |
| u16_same_length | µs | 58.05 | 12.45 | 4.62x | 4.52 to 4.86 | 1.00x |
| u32_15 | ns | 78.78 | 77.92 | 1.02x | 0.99 to 1.08 | 1.02x |
| u32_16 | ns | 75.33 | 76.23 | 0.99x | 0.97 to 1.01 | 1.00x |
| u32_1MiB | µs | 55.78 | 56.74 | 0.99x | 0.96 to 1.03 | 1.03x |
| u32_256 | ns | 121.56 | 121.53 | 1.02x | 0.97 to 1.03 | 1.00x |
| u32_31 | ns | 80.32 | 80.08 | 1.01x | 0.98 to 1.03 | 1.05x |
| u32_32 | ns | 78.63 | 79.82 | 0.99x | 0.97 to 1.02 | 1.06x |
| u32_33 | ns | 82.02 | 79.93 | 1.00x | 0.98 to 1.07 | 1.00x |
| u32_4096 | ns | 875.44 | 874.14 | 1.00x | 0.98 to 1.03 | 0.97x |
| u32_64 | ns | 83.84 | 83.77 | 1.01x | 0.98 to 1.04 | 0.96x |
| u32_absent | µs | 55.53 | 56.18 | 0.99x | 0.97 to 1.01 | 0.98x |
| u32_ascii | µs | 56.09 | 56.69 | 0.99x | 0.97 to 1.03 | 1.01x |
| u32_dense | µs | 56.16 | 56.77 | 1.02x | 0.95 to 1.03 | 1.00x |
| u32_lines | µs | 583.25 | 590.21 | 1.02x | 0.93 to 1.07 | 1.06x |
| u32_multi | µs | 113.46 | 112.29 | 1.02x | 1.00 to 1.07 | 1.06x |
| u32_offset | µs | 55.66 | 55.54 | 1.00x | 0.98 to 1.05 | 0.99x |
| u32_same_length | µs | 56.18 | 55.60 | 1.00x | 0.99 to 1.05 | 1.05x |

### Short counts and the dispatch boundary

At 32 characters the dedicated short test measured 1.12×. At 31 characters the C fallback remained within noise. The byte column checks that the earlier byte path still works against original CPython.

| Length | C u16 (ns) | Hybrid u16 (ns) | Ratio | Interval | Bytes ratio |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 15 | 53.99 | 52.36 | 1.03x | 1.00 to 1.06 | 1.04x |
| 16 | 51.78 | 51.96 | 0.99x | 0.95 to 1.02 | 1.04x |
| 31 | 59.35 | 59.65 | 0.99x | 0.96 to 1.02 | 1.07x |
| 32 | 55.12 | 49.39 | 1.12x | 1.07 to 1.18 | 1.17x |
| 33 | 56.91 | 52.02 | 1.09x | 1.05 to 1.14 | 1.12x |
| 47 | 62.55 | 57.04 | 1.11x | 1.08 to 1.13 | 1.15x |
| 63 | 65.71 | 57.14 | 1.13x | 1.09 to 1.18 | 1.24x |
| 64 | 65.69 | 53.24 | 1.23x | 1.19 to 1.27 | 1.24x |
| 65 | 64.61 | 53.23 | 1.18x | 1.15 to 1.21 | 1.27x |
| 96 | 68.07 | 54.49 | 1.30x | 1.21 to 1.36 | 1.38x |
| 127 | 82.39 | 60.28 | 1.38x | 1.34 to 1.42 | 1.48x |
| 128 | 76.91 | 56.78 | 1.41x | 1.33 to 1.48 | 1.52x |
| 129 | 78.86 | 56.76 | 1.41x | 1.35 to 1.48 | 1.53x |
| 256 | 117.87 | 61.93 | 1.93x | 1.85 to 1.96 | 2.13x |
| 512 | 177.75 | 75.52 | 2.41x | 2.35 to 2.50 | 3.13x |

## 🧪 Reproduction

From the repository root, follow [setup](../README.md). Use the same CPython revision, GCC 15.2.0, Zig 0.17.1, default GIL and x86-64 baseline features. The builds used GCC -O3 and Zig ReleaseFast with LLVM, without PGO, LTO or JIT. The original five control pairs used the prior one-byte-only hybrid.

```bash
export PYTHONHASHSEED=0
taskset -c 2 .work/base/python tools/bench_unicode.py profile > .work/profile.json
bash tools/build_count.sh u8
taskset -c 2 .work/base/python tools/bench_unicode.py pair 5 > .work/control-wide.json
bash tools/build_count.sh zig
taskset -c 2 .work/base/python tools/bench_unicode.py pair 21 > .work/pairs.json
taskset -c 2 .work/base/python tools/bench_short.py --ucs2 > .work/short.json
taskset -c 2 .work/base/python tools/bench_short.py > .work/bytes.json
unset PYTHONHASHSEED
```

- [Driver](../tools/bench_unicode.py) · Each paired round alternates fresh process order and shuffles workloads identically on both sides. Results use the best of three calibrated batches of at least 3 ms during calibration. Ratios use the median of paired C time divided by hybrid time. The interval spans the 6th and 16th sorted ratios out of 21. Both measurements and control ratios can vary with system load.
- Inputs repeat one wide character and seven ASCII letters. `same_length` fixes the character count. `1MiB`, `absent`, `dense`, `offset`, `ascii` and `multi` use the same storage size. `lines` splits 512 lines and sums their counts. Numeric suffixes give character counts. The 4-byte `same_length` and `1MiB` cases repeat the same input. Startup includes process creation. RSS covers the full workload mix.
- [Short driver](../tools/bench_short.py) · Two warmed processes alternate batches of 50,000 direct calls, measuring CPU time with 41 pairs at each shuffled size. The interval spans the 14th and 28th ordered ratios. The broader driver includes a Python wrapper. Raw short pairs are C first, hybrid second. Intervals assume independent samples and should be read cautiously on a laptop.
- [Profiler](../tools/probe.py) · Two seconds of glibc sampling per width using the equal-length case. Fractions cover the main executable only. The baseline instruction sequences can be inspected with `objdump -d --disassemble=unicode_count_impl .work/base/python`.

## ✅ Correctness and rollback

Both default suites returned SUCCESS. All 565 file outcomes matched (459 passed, 97 skipped, 9 resource-denied). All 51,693 JUnit case outcomes matched, including 3,208 skips. The same ten focused files passed on both builds (1,531 tests run, 52 skipped).

- All eight project tests passed on the C and final builds, as well as the one-byte-only and C rollback builds. Both kernels passed both Zig tests in ReleaseSafe and ReleaseFast. The prior one-byte implementation remains available.
- A guard-page test compared 8,193 lengths with the C oracle. Five CLI comparisons covered 5,000 randomized slices, imports, success and exception paths. The dispatch trace included 32, 33 and 41 characters. It excluded 31 characters, bounded replacements, wider text, searches and multi-character needles.
- The [test procedure](../AGENTS.md#verification) includes the same seed, resource settings and timeout for both builds. Test summaries are linked above. CI, PGO/LTO, other architectures and free-threaded configurations are outside this measurement.

<details>
<summary>Guard page and link-time routing checks on Linux</summary>

Run from the repository root in Bash with an empty log directory at `.work/wide`. Only 32, 33 and 41 should reach the traced function for the selected character.

```bash
set -eu
sed -n '756,769p' .work/cpython/Objects/stringlib/fastsearch.h > .work/wide/oracle.h
gcc -O3 -I.work/wide tests/verify_u16.c .work/candidate/zython_count_u16.o -o .work/wide/guard
.work/wide/guard
(
  cd .work/candidate
  gcc -DTRACE_COUNT -Wl,--wrap=zython_count_u16 -Wl,-E -o trace16 Programs/python.o \
      ../../tests/verify_u16.c libpython3.16.a -ldl -lm
  ./trace16 - <<'PY' 2> ../wide/trace.log
ch = chr(0x4e2d)
for n in (31, 32, 33):
    assert (ch*n).count(ch) == n
assert ("a"+ch*41).count(ch, 1) == 41
assert (ch*200 + chr(0x10000)).count(ch) == 200
assert (ch*200).count(ch*2) == 100
assert (ch*200).replace(ch, "!", 2).count("!") == 2
assert (ch*200).find(ch) == 0
PY
)
diff -u <(printf 'hit %s\n' 32 33 41) .work/wide/trace.log
```

</details>

Use `bash tools/build_count.sh u8` to remove only the Unicode addition, or `bash tools/build_count.sh c` to restore both C implementations. Use `bash tools/build_count.sh zig` to restore both Zig kernels.
