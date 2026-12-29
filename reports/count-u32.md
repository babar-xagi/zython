# 🐍 Four-byte Unicode counting

[Zig kernel](../src/stringlib/count_u32.zig) · [Adapter](../patches/count_u32.patch) · [Raw pairs](count-u32-data.json) · [Test summaries](count-u32-tests.txt)

## 🎯 What changed

A single character above U+FFFF makes CPython store the whole string in four-byte elements. Counting an emoji or an ASCII character in that string compares full code points. There is no UTF-8 decoding, normalization or grapheme segmentation.

The [original loop](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Objects/stringlib/fastsearch.h#L756-L796) adds each match to a `Py_ssize_t`. The [caller](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Objects/unicodeobject.c#L12020-L12057) still prepares the slice and widens the needle when needed. The new path only handles unrestricted single-character counts of at least 32 four-byte elements. All other four-byte cases stay in C.

- **ABI** · `zython_count_u32` borrows a naturally aligned pointer, a length in elements and a 32-bit needle. It allocates nothing. CPython owns the buffer, reference counts and errors.
- **SIMD** · Each comparison covers four elements. Each batch reduces at most 16,384 vectors, so the sum fits in 32 bits even for 65,536 matches. The total fits in `usize` and cannot exceed the nonnegative input length. The last zero to three elements use scalar comparisons.
- **Integration** · Only the candidate's `Objects/stringlib/fastsearch.h` changes. The [one-byte patch](../patches/count_u8.patch) has shorter trailing context so the two patches can be checked and reversed independently. Its added C lines are unchanged. No generated files or public Python API changed.

## 📊 Performance

**1 MiB of four-byte text took 54.99 µs in C and 25.04 µs in the hybrid** (2.21× paired speedup). This counts one character across 262,144 elements. Splitting lines and summing the counts improved 1.09×. These measurements describe local workloads. Whole-interpreter speedup was not measured.

The [earlier profile](unicode.md) and five fresh control pairs used C for four-byte counts. The previous hybrid took 53.64 µs against CPython's 53.54 µs for 1 MiB. The acceptance criteria were a clear large-scan win, matching test outcomes and no unexplained fallback regression.

**Rejected pilot** · Dispatching in `Objects/stringlib/count.h` before the general search made the two-character workload slower, from 114.86 to 153.81 µs (0.76× paired ratio). The pilot changed the compiled layout of `unicode_count_impl` even for the C fallback. The final adapter sits inside `count_char_no_maxcount`. The final two-character ratio was 1.003× with a range spanning parity.

| Workload | Unit | C median | Hybrid median | Paired ratio | Range |
| --- | --- | ---: | ---: | ---: | ---: |
| 1 MiB, every eighth element | µs | 54.99 | 25.04 | 2.207× | 2.139–2.248 |
| Absent | µs | 55.13 | 25.32 | 2.195× | 2.121–2.285 |
| Every element matches | µs | 56.06 | 25.22 | 2.256× | 2.139–2.289 |
| Offset slice | µs | 55.67 | 23.80 | 2.250× | 2.217–2.355 |
| ASCII needle | µs | 54.24 | 24.30 | 2.239× | 2.151–2.296 |
| Two-character pattern, C | µs | 109.81 | 108.55 | 1.003× | 0.987–1.034 |
| Split lines and sum counts | µs | 588.45 | 528.57 | 1.090× | 1.060–1.135 |
| 4,096 elements | ns | 880.34 | 424.11 | 2.100× | 2.055–2.119 |
| 256 elements | ns | 124.00 | 94.69 | 1.300× | 1.244–1.349 |
| Two-byte control, 1 MiB | µs | 112.82 | 25.12 | 4.558× | 4.419–4.686 |
| Two-byte control, two-character pattern | µs | 311.62 | 308.14 | 0.989× | 0.968–1.070 |
| Startup | ms | 11.91 | 12.68 | 0.948× | 0.874–1.047 |
| Peak RSS | KiB | 23,068.00 | 23,048.00 | 0.999× | 0.996–1.002 |

### 🔎 Short scans

The warmed direct-call test isolates the threshold. Each row compares 41 adjacent pairs of 50,000 calls. The bytes and two-byte controls include the earlier Zig optimizations.

| Elements | C (ns) | Hybrid (ns) | Ratio | Range | Two-byte ratio | Bytes ratio |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 15 | 47.83 | 49.43 | 0.973× | 0.946–1.004 | 1.002× | 1.023× |
| 16 | 46.40 | 46.95 | 0.990× | 0.970–1.013 | 0.993× | 1.020× |
| 31 | 50.78 | 51.67 | 0.981× | 0.956–0.994 | 0.984× | 1.042× |
| 32 | 49.48 | 49.03 | 1.001× | 0.984–1.019 | 1.033× | 1.101× |
| 33 | 50.78 | 50.68 | 1.000× | 0.972–1.015 | 1.031× | 1.064× |
| 47 | 53.56 | 52.20 | 1.032× | 1.014–1.049 | 1.062× | 1.140× |
| 63 | 56.98 | 52.73 | 1.083× | 1.059–1.109 | 1.109× | 1.194× |
| 64 | 56.33 | 51.43 | 1.085× | 1.066–1.094 | 1.171× | 1.219× |
| 65 | 56.64 | 53.22 | 1.078× | 1.063–1.092 | 1.165× | 1.163× |
| 96 | 62.33 | 53.96 | 1.144× | 1.117–1.170 | 1.269× | 1.319× |
| 127 | 69.90 | 58.44 | 1.205× | 1.175–1.227 | 1.320× | 1.413× |
| 128 | 69.41 | 57.82 | 1.186× | 1.158–1.198 | 1.394× | 1.478× |
| 129 | 70.82 | 59.01 | 1.201× | 1.149–1.228 | 1.391× | 1.480× |
| 256 | 94.80 | 66.76 | 1.408× | 1.376–1.436 | 1.844× | 2.060× |
| 512 | 153.48 | 89.02 | 1.716× | 1.685–1.755 | 2.249× | 3.061× |

### 🕒 Short-input and startup recheck

The first 31-element comparison showed a 0.89 ns gap. A repeat with 105 triples gave medians of 50.73 ns (C), 49.12 ns (previous hybrid) and 50.86 ns (new hybrid). The 31-element path still runs C. Disassembly of `unicode_count_impl` shows an extra length check and seven unrolled four-element comparisons where GCC previously emitted a loop. **The new hybrid costs 1.74 ns more than the previous hybrid at 31 elements.** At 32 and 33, the Zig call roughly breaks even with original C. At 64 elements, median paired speedups were 1.063× against C and 1.043× against the previous hybrid.

A separate build with a 64-element cutoff increased unrolling to 15 comparisons. At 31 elements it took 51.29 ns against 48.91 ns for the previous hybrid. At 47 it took 54.75 ns against 51.30 ns. We kept 32 to avoid extending that slower C path. These small-input costs limit the benefit in workloads dominated by short strings.

Startup medians were 12.32 ms (C), 12.76 ms (previous hybrid) and 12.62 ms (new hybrid). The hybrid startup cost relative to C was present before this change. Peak RSS showed no clear change. Raw data includes `repeat` and `cutoff64`. The 64-element experiment used the same procedure with 63, 65 and 96 added and startup omitted.

<details>
<summary>Reproduce the three-way comparison</summary>

Use a separate candidate build under `.work/u32/fallback/` with the same layout as the project root and build it with `bash tools/build_count.sh u16`. From the actual project root run the following after all other tests have exited. The triples in `repeat` are original C, previous hybrid, then final hybrid. Each of five sets uses fresh workers and 21 shuffled rounds. Startup uses 105 randomized triples of fresh processes.

```bash
mkdir -p .work/u32/final
PYTHONHASHSEED=0 taskset -c 2 .work/base/python - > .work/u32/final/repeat.json <<'PY'
import json, random, subprocess, sys, time
from contextlib import ExitStack
from tools.bench_short import launch, measure

sides = ["base", "u32/fallback/.work/candidate", "candidate"]
sizes = [15, 16, 31, 32, 33, 47, 64]
rng = random.Random(43)
out = {str(k): [] for k in sizes}
out["startup_ns"] = []
sys.argv.append("--ucs4")
for epoch in range(5):
    with ExitStack() as stack:
        procs = [stack.enter_context(launch(side)) for side in sides]
        for i in range(21):
            rng.shuffle(sizes)
            for k in sizes:
                seq = [0, 1, 2]
                rng.shuffle(seq)
                times = [0] * 3
                for j in seq:
                    times[j] = measure(procs[j], k)
                out[str(k)].append(times)
for i in range(105):
    seq = [0, 1, 2]
    rng.shuffle(seq)
    times = [0] * 3
    for j in seq:
        start = time.perf_counter_ns()
        subprocess.run([f".work/{sides[j]}/python", "-c", "pass"], check=True)
        times[j] = time.perf_counter_ns() - start
    out["startup_ns"].append(times)
print(json.dumps(out))
PY
```

</details>

## 🧪 Verification

Both builds passed all 10 project tests and the same 10 focused CPython files (1,531 tests run, 52 skipped). The full default suites returned SUCCESS with 459 files passed, 97 skipped and 9 resource-denied. All 565 file outcomes and 51,693 JUnit outcomes matched, including 3,208 skipped cases. Zig formatting and all six tests passed in both ReleaseSafe and ReleaseFast. Both builds had identical module states. We verified all three rollback modes in a separate copy with 10 passing project tests each.

The [project tests](../tests/test_count.py) cover slices, NUL, surrogates, code points sharing low bits, U+10FFFF, dense data, empty patterns and bounded replacements. A separate 5,000-slice check compared output and exit codes, imported extensions and checked TypeError diagnostics. The [guard-page harness](../tests/verify_wide.h) compares all lengths through 4,096 four-byte or 8,192 two-byte elements with the pinned C loop. The wrapper records only the expected 32, 33 and 41 element calls.

## 🔁 Reproduce

Use [setup](../README.md) and the [test workflow](../AGENTS.md#verification). Local configuration was WSL2 Linux x86-64, Intel Core i5-10210U, GCC 15.2.0 at -O3, Zig 0.17.1 ReleaseFast with LLVM and baseline CPU features, default GIL, no JIT, PGO or LTO. No free-threaded, other-platform or pyperformance results were collected.

```bash
set -eu
mkdir -p .work/u32
export PYTHONHASHSEED=0
bash tools/build_count.sh u16
taskset -c 2 .work/base/python tools/bench_unicode.py pair 5 > .work/u32/control.json
bash tools/build_count.sh zig
taskset -c 2 .work/base/python tools/bench_unicode.py pair 21 > .work/u32/pairs.json
taskset -c 2 .work/base/python tools/bench_short.py --ucs4 > .work/u32/short.json
taskset -c 2 .work/base/python tools/bench_short.py --ucs2 > .work/u32/two.json
taskset -c 2 .work/base/python tools/bench_short.py > .work/u32/bytes.json
unset PYTHONHASHSEED
```

The [Unicode driver](../tools/bench_unicode.py) alternates fresh process order on CPU 2, shuffles cases equally and records the best of three calibrated batches. Ratios are medians of paired C time divided by hybrid time. The range uses the 6th and 16th sorted ratios of 21. The [short driver](../tools/bench_short.py) uses CPU time and the 14th and 28th of 41. These ranges describe spread on one machine. Raw times are nanoseconds except peak RSS in KiB. The short arrays store C first.

<details>
<summary>Guard pages and dispatch trace</summary>

```bash
set -eu
sed -n '756,769p' .work/cpython/Objects/stringlib/fastsearch.h > .work/u32/oracle.h
for width in 16 32; do
    gcc -Wall -Werror -O3 -I.work/u32 tests/verify_u$width.c .work/candidate/zython_count_u$width.o -o .work/u32/guard$width
    .work/u32/guard$width
done
(
cd .work/candidate
gcc -DTRACE_COUNT -Wl,--wrap=zython_count_u32 -Wl,-E -o trace32 Programs/python.o ../../tests/verify_u32.c libpython3.16.a -ldl -lm
./trace32 - <<'PY' 2> ../u32/trace.log
ch = chr(0x1f40d)
for n in (31, 32, 33):
    assert (ch*n).count(ch) == n
assert ("a"+ch*41).count(ch, 1) == 41
assert (ch*200).count(ch*2) == 100
assert (ch*200).replace(ch, "!", 2).count("!") == 2
assert (ch*200).find(ch) == 0
assert (ch*200).count("") == 201
assert (ch*200).count(ch, 500) == 0
PY
)
diff -u <(printf 'hit %s\n' 32 33 41) .work/u32/trace.log
```

</details>

**Rollback** · `bash tools/build_count.sh u16` restores the previous hybrid, `u8` selects one-byte counting alone and `c` restores all C paths. Run `bash tools/build_count.sh zig` to enable all three widths again.
