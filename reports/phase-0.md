# 🔎 Phase 0 performance analysis

**Recommendation.** First test a cheaper reduction for the single-byte count loop. It is the most concentrated, independently testable hotspot in these probes. The interpreter loop has wider reach. Measure representative applications before inferring which change would save the most time for Zython users. No Zig code was timed.

[Raw timings and sample counts](phase-0.json) · [Probe source](../tools/probe.py) · [Reproduction](../README.md) · [Change history](../WHAT_WE_CHANGED.md)

## 📊 What the measurements show

One call processes the input shown. Times are medians of nine batches in one process. Ranges are the minimum and maximum batch averages. Fractions count instruction samples inside the main executable, excluding shared libraries and extension modules. The workloads differ in size, so absolute times do not rank the components.

| Probe and input | Median (ms) | Range (ms) | Observed C work (samples) |
| --- | ---: | ---: | --- |
| Aggregate 8,192 log lines | 4.313 | 3.890–5.167 | Frame evaluation 43/283, integer parsing in two functions 20/283, two allocator helpers 22/283 |
| Add 20,000 integers in a Python loop | 1.072 | 0.779–1.382 | Frame evaluation 76/300, freelist pop 24/300, mortal decref 23/300 |
| 4,096 dictionary hits with equal, separately allocated string keys and integer accumulation | 0.480 | 0.417–0.559 | Frame evaluation 71/289, four lookup and equality functions 83/289 |
| Count newlines in 1 MiB of ASCII text | 0.610 | 0.493–1.167 | One-byte Unicode count loop 298/300 |
| Count newlines in 1 MiB of bytes | 0.422 | 0.353–0.468 | Byte count loop 298/299 |
| Decode JSON with 4,096 records | 2.744 | 2.344–3.737 | Hashing 18/222, new Unicode objects 17/222, dictionary lookup 14/222 |
| Compile 500 repeated Python assignments | 2.628 | 2.216–2.832 | Three PEG memoization and token helpers 55/267 |

The two count probes scan identical data with 52,428 matches. Their ranges and the single-process design do not establish a stable difference between string and byte performance. The mixed log workload uses split, conversion and aggregation. Its leading samples are distributed across several operations. Optimizing count alone has no demonstrated effect on that workload.

## 🎯 Which components matter

1. **Byte scan, first bounded experiment.** [fastsearch.h lines 757–795](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Objects/stringlib/fastsearch.h#L757-L795) increments a count for each equal character with no early limit. [unicode_count_impl](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Objects/unicodeobject.c#L11996-L12051) and [_Py_bytes_count](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Objects/bytes_methods.c#L564-L600) reach the same template via [stringlib_count](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Objects/stringlib/count.h#L7-L25). The compiler already vectorized these cases. Disassembling `unicode_count_impl` and `_Py_bytes_count` showed packed byte comparisons, widening operations and 64-bit additions. Test a vector mask and population count where supported. Check instruction cost, short-buffer overhead, tails and memory bandwidth. Compare equivalent compiler targets. The experiment can lose to the C baseline.
2. **Evaluation loop and object lifetime, widest observed reach.** [ceval.c](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Python/ceval.c#L1270), [bytecodes.c](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Python/bytecodes.c#L679-L713), [longobject.c](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Objects/longobject.c#L3978) and [obmalloc.c](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Objects/obmalloc.c#L2581) interact on small integer operations. Frame evaluation includes opcode work. Its share cannot be attributed solely to dispatch. Profile opcode mix, allocations and reference churn separately. Generated cases must stay consistent with their definitions. Preserve overflow fallback, tracing, ownership and error semantics.
3. **String-key dictionary lookups, next general-purpose investigation.** The four functions are [compare_unicode_unicode, _Py_dict_lookup and do_lookup](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Objects/dictobject.c#L1117-L1389) plus [unicode_eq](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Objects/stringlib/eq.h#L7). Together they account for 28.7% of dictionary-probe executable samples. Measure identical vs equal keys, misses, collisions and cache sizes first. Never bypass user equality, mutation handling or hash protections.
4. **Parsing and compilation.** [PEG helpers](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Parser/pegen.c#L485-L565) account for 20.6% of executable samples in the compile probe. Investigate memo allocation and token access with varied valid and invalid modules. Compiling repeated input says little about already loaded code. Preserve AST locations and diagnostics.
5. **Allocation, strings and JSON.** The decoder depends on Unicode creation, dictionaries and memory management. Profile shared objects including [the JSON accelerator](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Modules/_json.c) before assigning blame. There is insufficient evidence for an allocator rewrite, GC tuning or changing a hashing algorithm.

A high sample share estimates work in the sampled region. It cannot predict how much of that work is removable. For example, if a future application spends 5% of its time counting bytes, halving that operation saves only 2.5% of total time. The earlier string comparison pilot did not appear among the leading samples.

## 🧪 Measurement protocol

- Upstream [ee496ee](https://github.com/python/cpython/tree/ee496ee14194dd3a3f86047d8697ebd07f90e708), CPython 3.16.0a3+dev. Ubuntu 26.04.1 on WSL x86-64, Intel Core i5-10210U. GCC 15.2.0, `-O3 -g -DNDEBUG`, default GIL, no JIT, PGO or LTO. No Zig implementation. See [README](../README.md) for the exact build and commands.
- The process was pinned to logical CPU 2 with hash seed 0. Five result checks precede each timing. Batches double to at least 50 ms before nine timing rounds. Each round uses elapsed time per call. The profiler runs separately for three CPU seconds per workload using glibc profil, ELF mappings and addr2line. The source name can identify an inlined function.
- This is exploratory local evidence. Sampling misses shared objects, kernel time and waits. It does not measure memory use, startup, full applications, multithreaded performance or other machines. Scheduler noise is visible. No pyperformance or optimized production-build comparison has been made.
- Before accepting a speed change, repeat with fresh interleaved C and candidate processes on the same quiet machine. Compare baseline against itself to establish noise. Match CPU features and release optimizations, including PGO/LTO. Include small, large, offset, rare, dense and no-match inputs and representative text applications. Measure wall time, peak RSS and startup separately. Publish raw paired measurements and confidence intervals. Reject correctness differences, unexplained regressions and improvements within noise.

## Verification

- The reference and local copy matched across all 5,757 tracked paths, including four symlinks. All project unit tests passed (3/3). The timing and symbolization run completed for all seven probes.
- The focused CPython command succeeded for all six test files. The runner reported 1,152 tests run and 24 skipped. The full default suite returned SUCCESS after 7 min 50 sec. It reported 51,693 tests run and 3,208 skipped. Of 565 test files, 459 passed, 97 were skipped (78 expected, 19 additional) and 9 were denied resources. No file failed. [Runner summaries and skip lists](test-results.txt).
- The build checked 116 modules. It had 37 built-in, 69 shared, one inapplicable, one disabled (`_sqlite3`) and eight missing (`_bz2`, `_dbm`, `_decimal`, `_gdbm`, `_tkinter`, `_uuid`, `_zstd`, `readline`). No imports failed. Some test coverage also requires GDB, GUI support, special resources or a different runtime configuration. Resolve relevant gaps before a dependent port.
- This verifies the unmodified reference build and the Zython probe only. Candidate integration, differential testing and speedup remain pending.
