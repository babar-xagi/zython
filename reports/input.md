# 🧩 Parser input, identifier caching and PEG memo insertion

[Samples](input-profile.json) · [Event counts](input-events.json) · [Raw timings](input-data.json) · [Repeat timings](input-repeat.json) · [Test record](input-tests.txt)

## 🔬 Selection

The [previous batch](frontend.md) measured parsing through Python AST objects. This batch calls [the internal parser](../tools/parse_main.c) directly on bytes, then frees its arena. The timing includes tokenization, grammar work, AST allocation and cleanup. Python AST materialization and bytecode generation are measured separately.

The [driver](../tools/bench_parser.py) uses the same 197,285 bytes from `json/decoder.py`, `dataclasses.py`, `asyncio/base_events.py` and `ast.py` as the previous batch. It also generates repeated names, 3,000 distinct names, Unicode names and formatted strings. A separate, [instrumented copy](../tools/parse_probe.sh) counts events in C. Each row counts one workload after warming up.

| Workload | Memo inserts | Identifier requests | Hits | New identifiers | NFKC calls |
| --- | ---: | ---: | ---: | ---: | ---: |
| Four library files | 100,393 | 7,172 | 5,927 | 1,245 | 0 |
| Repeated names | 32,018 | 4,000 | 3,997 | 3 | 0 |
| Distinct names | 16,518 | 3,000 | 0 | 3,000 | 0 |
| Unicode names | 28,018 | 3,000 | 2,997 | 3 | 3 |
| Formatted strings | 31,518 | 2,100 | 2,097 | 3 | 0 |

The original executable was sampled separately for seven CPU seconds per workload using glibc `profil`. Of 625 library samples, 33 landed in memo insertion, 3 in its direct wrapper, 19 in raw line scanning and 4 in the identifier cache. With distinct names, 22 of 656 samples landed in the cache and 9 in identifier creation. Memo lookup (45) and token expectation (44) were hotter, but the previous Zig pilot slowed parsing. Both stay in C. Samples exclude shared libraries and are attributed to the instruction location, including inlined code. They do not measure inclusive time.

The main hypothesis was that inlining the existing arena allocation into the frequent memo insertion path would remove call overhead. The library workload served 82.6% of names from cache. Keep the hash, capacity, eight-probe bound and byte comparison. Retain C for normalization and interning. Reject semantic or coverage differences, a memo gain within noise or an unexplained repeatable real-workload regression.

## 🗂️ Implementation map

[Source revision](https://github.com/python/cpython/tree/ee496ee14194dd3a3f86047d8697ebd07f90e708) · [Build driver](../tools/build_count.sh) · [Adapter](../patches/input.patch)

| Pinned source | Replacement | Changes and constraints |
| --- | --- | --- |
| [Parser/pegen.c](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Parser/pegen.c#L92-L136) | [insert.zig](../src/frontend/insert.zig) | Partial. The generated parser calls insertion, direct insertion and update. Allocate before linking a memo. Keep null nodes, full rule IDs, mark updates and the low-six-bit mask. C still owns token expectations and memo lookup. |
| [Identifier cache and NAME nodes](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Parser/pegen.c#L711-L797) | [insert.zig](../src/frontend/insert.zig) | Partial. After consuming a NAME, skip the rewind when the token’s memo mask proves a miss. For possible hits call C to distinguish collisions and restore the mark. Create the AST node with `_PyAST_Name` and inline memo insertion. Read the data and size directly for exact bytes using the pinned headers. Compare 4–8 byte keys with two overlapping unaligned 32-bit loads, each within the token. Use memcmp otherwise. Preserve CPython hashing, lazy allocation and arena-borrowed references across the second error pass. On a miss, delegate to [the C constructor](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Parser/pegen.c#L642-L709) for decoding, NFKC, forbidden constants and interning. |
| [Parser/tokenizer/decoder.c](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Parser/tokenizer/decoder.c) | [decoder.zig](../src/frontend/decoder.zig) | Source preparation, cookies, byte order marks, newline normalization and incremental decoding. A bounded CR check allows LF-only source to use memchr. Keep chunk storage ownership and decoder error status. |
| [Parser/tokenizer/helpers.c](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Parser/tokenizer/helpers.c) | [helpers.zig](../src/frontend/helpers.zig) | Tokenizer diagnostics, warning promotion and UTF-8 validation. Locate the offending line on validation failure. Preserve byte-to-character conversion and variadic formatting on the tested ABI. Debug-only code remains outside the verified target. |
| [Parser/lexer/string.c](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Parser/lexer/string.c) | [string.zig](../src/frontend/string.zig) | Quoted literal scanning and formatted string transitions. Preserve comment spans for debug expressions and template metadata, raw flags, partial input and quote errors. |
| [Parser/string_parser.c](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Parser/string_parser.c) | [string_parser.zig](../src/frontend/string_parser.zig) | The grammar decodes ordinary and byte literals here. Expand non-ASCII scalars into fixed-width hex escapes, retain temporary storage through diagnostics and call existing Unicode and bytes codecs. |

The four object replacements cover 1,850 lines in the C source tree. [Parser/pegen.c](../migration.tsv) remains partial.

The [shared allocator](../src/text/arena_alloc.zig) is used by both [pyarena.zig](../src/text/pyarena.zig) and memo insertion. The [C bridge](../src/frontend/input_bridge.c) checks [private parser layouts](../src/frontend/parser.zig) and handles CPython macros for type checks, codec calls and exception attributes. The build defines `ZYTHON_INPUT` only for the interpreter's PEG object. Standalone generated extensions still compile the original C paths. No grammar generator changed.

## 📊 Timings


Medians in milliseconds, except peak RSS in KiB. Each of 21 rounds ran a fresh process per interpreter on CPU 2 in seeded random order. Each worker shuffled jobs using the same round seed, warmed each job, then took the best of three CPU-time batches. Ratios are medians of paired observations. Values above 1 favor the new build. The last column gives the middle 11 prior/new ratios. Startup is wall time for a separate empty invocation. Memory is peak RSS after all jobs. Both include the benchmark executable and its small built-in module.

C is the pinned interpreter, prior is the [previous hybrid](https://github.com/babar-xagi/zython/commit/e5624e3ba3995bde87becd4335f79feac28415e7) configuration and new is the current hybrid. The [memo test](../tools/parse_main.c) inserts 16 nodes on each of 512 tokens and frees the arena. Name tests run 3,000 prebuilt, hash-warmed byte strings through `_PyPegen_name_token` using ten repeated or 3,000 distinct spellings. They include token setup, memoization, cache creation, misses and cleanup. Direct source tests also pay for fresh token bytes and hashing. Timings measure the combined batch. They cannot isolate each object or predict whole-interpreter speed.

The [first implementation](input-pilot.json) used `PyBytes_AsStringAndSize` on every identifier and memcmp on every hash and length match. It achieved 1.160× on memo insertion against prior, but only 0.919× on repeated names. A follow-up isolated the repeated-name workload. We removed the extra call for exact bytes and specialized short comparisons. The [second pilot](input-cache.json) still measured only 0.976× against prior in 30 balanced rounds on repeated names. Disassembly of `_PyPegen_name_from_token` showed that GCC had inlined cache and memo operations. Moving only the cache across the language boundary lost that benefit. The final version keeps cache lookup, AST construction and memo insertion in the same Zig function. It still uses CPython hashing and validates other objects through the C API.

| Workload | C | Prior Zython | New Zython | C / new | Prior / new | Prior ratio range |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 8,192 memo inserts | 0.0493 | 0.0504 | 0.0419 | 1.130x | 1.153x | 1.108 to 1.261 |
| 3,000 repeated names | 0.0832 | 0.0847 | 0.0706 | 1.126x | 1.181x | 1.125 to 1.266 |
| 3,000 distinct names | 0.5560 | 0.5383 | 0.5298 | 1.015x | 1.018x | 0.995 to 1.086 |
| Library parser | 10.6507 | 10.6489 | 10.1216 | 1.024x | 1.053x | 0.999 to 1.144 |
| Repeated source | 2.3851 | 2.3867 | 2.2847 | 1.033x | 1.024x | 0.998 to 1.080 |
| Distinct source | 2.0869 | 2.0519 | 1.9796 | 1.036x | 1.037x | 1.007 to 1.064 |
| Unicode source | 2.2051 | 2.1647 | 2.1222 | 1.035x | 1.032x | 0.986 to 1.051 |
| String source | 3.0303 | 3.1139 | 2.8954 | 1.002x | 1.001x | 0.950 to 1.094 |
| Library to Python AST | 17.0158 | 17.2881 | 16.5963 | 1.061x | 1.042x | 0.972 to 1.096 |
| Library to code | 23.9974 | 23.6739 | 23.2413 | 1.041x | 1.015x | 0.986 to 1.065 |
| Token iterator | 9.7136 | 7.5323 | 7.3619 | 1.320x | 1.007x | 0.948 to 1.035 |
| Synthetic function | 0.5351 | 0.5355 | 0.5220 | 1.006x | 0.998x | 0.932 to 1.049 |
| Integer control | 0.3558 | 0.3491 | 0.3434 | 1.015x | 1.000x | 0.954 to 1.029 |
| Startup | 13.7646 | 13.4655 | 13.0450 | 1.048x | 1.066x | 0.980 to 1.097 |
| RSS (KiB) | 23348 | 23368 | 23396 | 1.000x | 1.001x | 0.997 to 1.003 |

### 🔁 Independent repeat

The same binaries ran another 21 rounds to check whether small changes held up.

| Workload | C | Prior Zython | New Zython | C / new | Prior / new | Prior ratio range |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 8,192 memo inserts | 0.0470 | 0.0485 | 0.0429 | 1.093x | 1.140x | 1.122 to 1.158 |
| 3,000 repeated names | 0.0808 | 0.0819 | 0.0708 | 1.128x | 1.156x | 1.142 to 1.163 |
| 3,000 distinct names | 0.5307 | 0.5332 | 0.5264 | 0.997x | 1.006x | 0.983 to 1.030 |
| Library parser | 10.5814 | 10.3436 | 10.1550 | 1.036x | 1.020x | 0.993 to 1.060 |
| Repeated source | 2.3422 | 2.3269 | 2.2908 | 1.015x | 1.019x | 1.003 to 1.023 |
| Distinct source | 2.0305 | 2.0185 | 2.0184 | 1.002x | 1.003x | 0.986 to 1.019 |
| Unicode source | 2.2025 | 2.1463 | 2.1109 | 1.032x | 1.014x | 0.997 to 1.025 |
| String source | 2.9546 | 2.9935 | 2.9627 | 0.983x | 0.989x | 0.971 to 1.010 |
| Library to Python AST | 16.6495 | 16.5883 | 16.4543 | 1.017x | 1.013x | 1.007 to 1.043 |
| Library to code | 23.9818 | 24.2082 | 23.5453 | 1.017x | 1.021x | 1.000 to 1.032 |
| Token iterator | 9.7003 | 7.3350 | 7.3179 | 1.302x | 0.996x | 0.991 to 1.010 |
| Synthetic function | 0.5252 | 0.5170 | 0.5215 | 0.989x | 0.993x | 0.976 to 1.005 |
| Integer control | 0.3522 | 0.3489 | 0.3447 | 1.012x | 1.006x | 0.991 to 1.026 |
| Startup | 12.9873 | 13.1107 | 12.9424 | 0.996x | 1.006x | 0.974 to 1.028 |
| RSS (KiB) | 23392 | 23364 | 23392 | 1.000x | 0.999x | 0.998 to 1.001 |

### ⚖️ Balanced comparison

The [additional benchmark](../tools/bench_names.py) used [30 fresh triples](input-balanced.json), five of each process order. Every worker warmed all jobs, then took the median of five CPU-time batches. The control here sums 20,000 integers. Ratios are paired medians, with the middle 16 observations shown for prior/new. Wins count rounds where the candidate took less time.

| Workload | C / new | Prior / new | Prior ratio range | Wins vs C | Wins vs prior |
| --- | ---: | ---: | ---: | ---: | ---: |
| Memo insertion | 1.070x | 1.133x | 1.048 to 1.164 | 21/30 | 28/30 |
| Repeated names | 1.115x | 1.121x | 1.084 to 1.181 | 25/30 | 27/30 |
| Distinct names | 0.964x | 1.003x | 0.914 to 1.086 | 12/30 | 17/30 |
| Library parser | 1.019x | 1.022x | 0.954 to 1.091 | 18/30 | 18/30 |
| Unicode source | 1.018x | 1.024x | 0.962 to 1.057 | 16/30 | 16/30 |
| Integer control | 1.006x | 0.993x | 0.926 to 1.028 | 19/30 | 14/30 |

### 📌 Interpretation

Across the three comparisons, paired medians for memo insertion were 1.070–1.130× against C and 1.133–1.153× against prior. Repeated names reached 1.115–1.128× and 1.121–1.181× respectively. These are the clearest gains. The four-file parser measured 1.019–1.036× against C and 1.020–1.053× against prior. The modest library result overlaps run-to-run variation. Compiling the library sources measured 1.017–1.041× against C in the two broad runs.

Distinct names showed no reliable gain. The balanced run recorded 0.964× against C, while the other two runs measured 1.015× and 0.997×. The repeat also showed 0.983× against C on formatted string source and 0.989× on the synthetic function. Neither slowdown was consistent across the two broad runs. The larger tokenizer advantage over C already existed in prior. Startup and memory changes remain inconclusive. No general application speedup is claimed.

## 🧪 Compatibility and checks

[Recorded output](input-tests.txt) · [Verification commands](../AGENTS.md#verification) · [Native checks](../tests/verify_input.c) · [Python cases](../tests/test_input.py) · [Differential inputs](../tests/compare_input.py)

| Check | Original C | New Zython |
| --- | --- | --- |
| Project tests | 32 passed | 32 passed |
| Focused suite | 42 passed, 1 resource denial | 42 passed, 1 resource denial |
| Focused cases | 4,402 including 138 skips | Identical totals |
| CPU-enabled PEG generator | 140 passed | Identical cases |
| Official suite, seed 42 | 459 passed, 97 skipped, 9 resource denials | Identical 565 file outcomes |
| JUnit | 51,693 cases including 3,208 skips | Identical identities and outcomes |
| Library bytecode | 763 files at optimization levels 0 and 2 | All 1,526 hashes match |
| Built-in and extension configuration | 37 built-in, 69 shared, 8 missing, 1 disabled, 1 inapplicable | Identical module states |

The initial baseline run failed in `test_os.test_os.TimerfdTests.test_timerfd_select` with seven expirations instead of one. Three isolated runs passed. The unchanged baseline then passed a complete fresh run. That successful run is the comparison baseline. The cause of the first timing failure is unconfirmed. No test was removed, and the earlier candidate run was superseded after tuning the identifier cache.

[The input checks](../tests/verify_input.sh) compare stdout and stderr from valid, malformed, encoded and truncated input. The C build, normal hybrid and both ReleaseSafe and ReleaseFast front-end builds matched across 14,745 output lines and 9 diagnostic lines. The native harness verifies NAME node reuse, negative results, rule 65 collisions, 16,384 insertions, mask collisions, null nodes, update and buffer ownership. [Linker tracing](../tests/trace_input.c) observed all seven requested call sites. Symbol checks cover bootstrap and final binaries. The rollback check built Zig, the previous hybrid, pure C and Zig again in an independent workspace, running all 32 project tests at each step. The previous front-end, text, core and counting checks also passed.

Only the pinned non-debug Linux x86-64 glibc GIL configuration was verified. The build uses private layouts, the System V variadic ABI and existing C codecs. Free-threaded, debug, other architectures, sanitizer runs and pyperformance remain unverified. This does not establish parity for resources disabled on both builds.

## 🔁 Reproduce

Intel Core i5-10210U under WSL2, GCC 15.2.0, Zig 0.17.1 with baseline LLVM ReleaseFast, glibc 2.43 and CPython 3.16.0a3+dev. Both builds use release settings with JIT, PGO and LTO off. Start with the [two out-of-tree builds](../README.md) and a fresh probe directory. Run without competing tests.

```bash
set -euo pipefail
mkdir -p .work/input
bash tools/build_count.sh frontend
cp .work/candidate/libpython3.16.a .work/input/previous.a
bash tools/parse_probe.sh baseline
export PYTHONHASHSEED=0
taskset -c 2 .work/base/parse-count tools/bench_parser.py counts > .work/input/events.json
taskset -c 2 .work/base/parse-c tools/bench_parser.py sample > .work/input/profile.json
bash tools/build_count.sh zig
bash tools/parse_probe.sh
taskset -c 2 .work/base/python tools/bench_parser.py 21 > .work/input/timing.json
taskset -c 2 .work/base/python tools/bench_parser.py 21 > .work/input/repeat.json
taskset -c 2 .work/base/python tools/bench_names.py > .work/input/balanced.json
unset PYTHONHASHSEED
```

Use `bash tools/build_count.sh frontend` to restore the 25-object hybrid or `bash tools/build_count.sh c` for C. Rebuild with `bash tools/build_count.sh zig` to return to this batch. Next, measure file and readline input in `Parser/tokenizer/reader.c` separately from in-memory parsing.
