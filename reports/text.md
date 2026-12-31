# 🧩 Text and parser batch

[Raw timings](text-data.json) · [Test report](text-tests.txt) · [Driver](../tools/bench_text.py) · [Build](../tools/build_count.sh)

## 🎯 Scope

Eight C objects, 1,286 source lines at the pinned revision, have Zig replacements on the tested Linux build. This brings the total to 18 of 491 tracked C files. File count does not measure runtime coverage. The bounded counting change is an additional partial header port.

The hypothesis was that reusing vector counts for bounded replacement scans would cut full-scan time without materially slowing early exits. Keep the scalar path on short buffers. Reject broken contracts, gains within noise on the target workload or unexplained repeatable regressions.

| Pinned source | Zig implementation | Caller and behavior |
| --- | --- | --- |
| [Python/mysnprintf.c](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Python/mysnprintf.c) | [mysnprintf.zig](../src/text/mysnprintf.zig) | `PyOS_snprintf` and `PyOS_vsnprintf` forward the SysV argument list to libc, retain the oversized-buffer sentinel and terminate the last writable byte. |
| [Python/pystrhex.c](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Python/pystrhex.c) | [pystrhex.zig](../src/text/pystrhex.zig) | Bytes, memoryview and binascii use 16-byte vectors, scalar hex pairs and forward writes for either grouping direction. Preserve separator validation, result ownership and writer errors. |
| [Python/suggestions.c](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Python/suggestions.c) | [suggestions.zig](../src/text/suggestions.zig) | The suggestion engine trims common UTF-8 affixes, uses one 40-cell row and skips impossible lengths. Equal items are excluded. Encoding errors still propagate after a near match. |
| [Python/pyarena.c](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Python/pyarena.c) | [pyarena.zig](../src/text/pyarena.zig) | The compiler arena aligns allocations to 8 bytes, moves growth off the fast path and releases blocks and retained objects. Only successful appends consume the incoming reference. |
| [Python/object_stack.c](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Python/object_stack.c) | [object_stack.zig](../src/text/object_stack.zig) | GC stacks keep the raw allocator and CPython freelists. Chunk merge moves ownership and clear releases each chunk without touching borrowed entries. |
| [Parser/peg_api.c](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Parser/peg_api.c) | [peg_api.zig](../src/text/peg_api.zig) | String, file and interactive parser entry points audit compilation before forwarding the original arguments to PEG. |
| [Parser/token.c](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Parser/token.c) | [token.zig](../src/text/token.zig) | Token names and operator lookup come from the pinned grammar. Keep the Barry flag for `<>`, including its ordinary fallback. |
| [Parser/tokenizer/source.c](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Parser/tokenizer/source.c) | [source.zig](../src/text/source.zig) | Tokenizer storage grows by doubling. Validate newline placement and limits, retain logical offsets across discard, and return borrowed line views. |

The [C bridge](../src/text/bridge.c) retains configured CPython macros for list and Unicode storage, separator access and freelists. It checks the stack and tokenizer layouts. The build compares each replacement's exported symbol names, visibility, kinds and data sizes to its C object. This check cannot establish semantic equivalence by itself.

The [token input generator](../tools/token_data.py) calls the pinned loader from `Tools/build/generate_token.py` on `Grammar/Tokens`. Two independent runs produced identical inputs. The generated C file stays unchanged. The native harness compares token name bytes and operator results for every leading byte from -1 to 255, both Barry modes and ASCII third bytes.

## 🔬 Bounded counts

[CPython's replace caller](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Objects/unicodeobject.c#L11187-L11205) counts matches when the replacement changes length. The [scalar loop](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Objects/stringlib/fastsearch.h#L739-L753) returns immediately at the requested limit. The [adapter](../patches/bounded.patch) selects [Zig](../src/text/bounded.zig) for positive bounded counts of at least 256 elements. The first block scans 256 elements. Subsequent blocks scan up to 4,096. The result is capped at the requested count. A block can read beyond the final match but stays within the borrowed slice. The C fallback handles shorter scans. Unrestricted counts retain the earlier kernels.

Seven initial CPython rounds used one MiB per width and a limit of one. Median first-match times were 33.24, 34.32 and 33.52 µs. Absent matches took 266.23, 143.82 and 70.85 µs. The full-scan opportunity justified testing all widths.

## 📊 Benchmark results

Against the previous Zython build, absent-match cases improved **10.74×, 10.55× and 2.74×** for one-, two- and four-byte strings. Ratios versus original CPython differ, especially for two-byte text. The early and dense ranges include parity. Grouping four bytes at a time improved 1.58×. Suggestions improved 2.09×. No overall interpreter speedup is inferred.

| Case | Unit | CPython | Prior hybrid | New hybrid | C ratio | Prior ratio | Prior range |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| ast | us | 541.625 | 549.950 | 561.400 | 0.966x | 0.997x | 0.939 to 1.083 |
| compile | us | 506.538 | 489.100 | 520.175 | 0.981x | 0.953x | 0.907 to 0.997 |
| compile_short | us | 13.512 | 13.439 | 14.181 | 0.962x | 0.993x | 0.912 to 1.011 |
| count | ns | 1092.529 | 157.770 | 132.324 | 8.112x | 1.195x | 1.110 to 1.243 |
| hex1048576 | us | 132.975 | 132.100 | 141.394 | 0.971x | 0.966x | 0.899 to 1.020 |
| hex16 | ns | 48.080 | 48.930 | 48.166 | 0.978x | 1.039x | 1.007 to 1.074 |
| hex4096 | ns | 556.226 | 565.039 | 575.562 | 0.935x | 0.964x | 0.896 to 1.004 |
| hex64 | ns | 53.032 | 52.750 | 52.707 | 1.014x | 0.993x | 0.960 to 1.043 |
| hex_groups | us | 5.104 | 5.161 | 3.336 | 1.542x | 1.576x | 1.495 to 1.670 |
| hex_pairs | us | 8.564 | 8.492 | 8.174 | 1.050x | 1.040x | 0.972 to 1.106 |
| replace1_dense | us | 34.609 | 35.139 | 35.081 | 0.986x | 1.010x | 0.919 to 1.050 |
| replace1_early | us | 35.023 | 35.959 | 35.916 | 0.994x | 0.967x | 0.910 to 1.068 |
| replace1_late | us | 349.125 | 342.538 | 83.056 | 4.200x | 4.161x | 3.908 to 4.455 |
| replace1_miss | us | 287.025 | 280.262 | 26.952 | 10.756x | 10.737x | 10.342 to 10.944 |
| replace2_dense | us | 34.603 | 35.470 | 36.300 | 0.969x | 1.006x | 0.966 to 1.033 |
| replace2_early | us | 34.208 | 33.733 | 34.358 | 1.009x | 0.986x | 0.935 to 1.011 |
| replace2_late | us | 200.125 | 337.087 | 84.263 | 2.306x | 4.011x | 3.496 to 4.365 |
| replace2_miss | us | 143.281 | 284.450 | 27.722 | 5.285x | 10.551x | 9.476 to 11.095 |
| replace4_dense | us | 34.250 | 35.664 | 35.292 | 0.973x | 1.020x | 0.932 to 1.076 |
| replace4_early | us | 35.975 | 34.633 | 36.058 | 0.996x | 0.946x | 0.882 to 1.004 |
| replace4_late | us | 126.656 | 128.444 | 80.794 | 1.578x | 1.567x | 1.443 to 1.707 |
| replace4_miss | us | 73.791 | 73.403 | 27.141 | 2.702x | 2.740x | 2.612 to 2.899 |
| rss_kib | KiB | 31336.000 | 31300.000 | 31308.000 | 0.999x | 0.999x | 0.996 to 1.002 |
| startup | ms | 13.959 | 13.376 | 15.253 | 0.914x | 0.954x | 0.773 to 1.036 |
| suggest | us | 2.678 | 2.729 | 1.337 | 2.042x | 2.091x | 1.951 to 2.143 |

The driver randomizes process and workload order using the same workload seed within each of 21 triples. Each task uses the best CPU time from three calibrated batches. Startup measures elapsed time including process creation. RSS covers the benchmark worker. Times in the JSON are nanoseconds except RSS in KiB and the separate isolated compilation checks in µs. Ratios use paired times for the named control divided by the new hybrid. The range shows the 6th and 16th sorted prior-hybrid ratios. `replaceN` is storage width in bytes. The two grouped hex cases use 4,096 bytes, with separators every four bytes or every byte. The count control uses 4,096 bytes and the existing one-byte kernel.

### 🔎 Follow-up

The first suggestions pilot was slower (0.794×). Prefix trimming, cheap length rejection and a fast path for ASCII storage reduced the final 100-name case from 2.73 to 1.34 µs. The second pilot and final measurements are both retained.

Compilation of a 100-statement function in the mixed run measured 0.953× against the previous hybrid. A 15-round isolated recheck measured 0.994× with a 0.968–1.050 range (4th and 12th ratios). Substituting the C parser objects, C arena, or both gave ratios spanning parity as well. A second 15-round check measured 0.996× (0.969–1.043). The mixed-workload result remains a risk to monitor. Startup, peak memory, plain hex and short compile showed no consistent gains.

## 🧪 Validation

All 565 file outcomes matched (459 passed, 97 skipped, 9 resource-denied). The 51,693 JUnit outcomes matched, including 3,208 skips. Both builds passed 19 project tests and 22 focused CPython files (2,880 tests run, 108 skipped). Module states and dynamic symbols matched their controls. Both ReleaseSafe and ReleaseFast passed the text and core checks. Separate rollback builds passed 19 project tests each in core, C and full Zig modes.

[Project cases](../tests/test_text.py) exercise truncation, separator placement, suggestions, compile and replace boundaries. The [differential transcript](../tests/verify_text.py) compares 7,000 lines covering edit costs, suggestions, replacements and hex. [Native tests](../tests/verify_text.c) check C varargs, source storage, arena reference ownership, stack merges and token results. The [dispatch trace](../tests/trace_bounded.c) recorded calls at 256 and 257 elements for all three widths, with no hits at 255.

## 🔁 Reproduce and roll back

Use [setup](../README.md) and a fresh log directory. This run used WSL2 Linux x86-64 glibc, an Intel Core i5-10210U, GCC 15.2.0 at -O3 and Zig 0.17.1 ReleaseFast with LLVM and baseline CPU features. Default GIL, no PGO, LTO or JIT. Debug CPython, free threading, other targets and broad application suites remain unverified.

```bash
set -eu
mkdir -p .work/text
bash tools/build_count.sh core
cp .work/candidate/python .work/candidate/python-core
export PYTHONHASHSEED=0
taskset -c 2 .work/base/python tools/bench_text.py profile > .work/text/profile.json
bash tools/build_count.sh zig
taskset -c 2 .work/base/python tools/bench_text.py 21 > .work/text/bench.json
taskset -c 2 .work/base/python tools/bench_compile.py > .work/text/recheck.json
unset PYTHONHASHSEED
bash tests/verify_text.sh
```

The [isolated compile driver](../tools/bench_compile.py) compares the regular builds with four extra executables linked against the candidate archive. `plain` uses the archive alone. `parser`, `arena` and `both` put the corresponding original C objects ahead of the archive. Each worker reports the best of five batches of 35 compilations.

Follow the [verification workflow](../AGENTS.md#verification) for project tests, focused suites and full XML comparison. Use `core` to roll back this batch, `counts` to keep only unrestricted counts, `c` for the C candidate and `zig` for the current hybrid.
