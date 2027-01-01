# 🔬 Lexer, PEG and compiler profile

[Profile samples](frontend-profile.json) · [Raw measurements](frontend-data.json) · [Test record](frontend-tests.txt) · [Driver](../tools/bench_frontend.py)

## 🎯 Why these paths

The previous [text batch](text.md) showed a mixed compilation slowdown that did not repeat in isolation. To separate the causes, we measured four standard library files totaling 197,285 bytes. They cover JSON decoding, dataclasses, the asyncio event loop and the AST library. Each task uses the same four in-memory files.

| C baseline task | Executable samples | What stood out |
| --- | ---: | --- |
| Token iterator with extra tokens | 959 | Generic result building took 241 hits in `do_mkvalue` and `countformat` together (25.1%). Normal lexing and `tok_nextc` took another 102. |
| Parse into Python AST objects | 938 | PEG token expectations took 46 hits and memo lookups 36. Allocator and object conversion costs are included. |
| Compile prebuilt Python ASTs | 940 | Type cache and type lookup took 80 hits together. Redundant NOP removal took 20 (2.1%). Python AST validation and conversion are included. |
| Compile source to code | 930 | Allocation took 33 hits in `pymalloc_alloc`, memo lookup 32, normal scanning 24, memo insertion 23 and token expectations 23. |

The existing [glibc sampler](../tools/probe.py) ran for ten CPU seconds per task on the original executable. These counts exclude shared libraries and reflect sampled instruction locations, including inline functions. The sample proportions guide target selection and do not predict speedups.

The main hypothesis was that specializing the fixed tuple shape would save tokenization time. The selected lexer, PEG and compiler helpers share the same token, AST and source location contracts. Retain the batch only with a measurable tokenizer gain, identical results and no unexplained repeatable regression. Keep the allocator and type cache separate because they affect the whole runtime.

## 🗂️ Source map

Seven complete C objects span 1,469 lines at the pinned revision. The other two rows cover individual functions or call sites. This brings the verified total to **25 of 491 C files** on this configuration. The two partial C files count among the 466 remaining.

| Original in CPython | Zig | Contract and change |
| --- | --- | --- |
| [Parser/lexer/lexer.c](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Parser/lexer/lexer.c) | [lexer.zig](../src/frontend/lexer.zig) | Normal tokens and refill. Skip redundant peeks inside a valid window. Keep Unicode identifier diagnostics, prefix and delimiter checks, type comments and formatted-string dispatch. |
| [Parser/lexer/state.c](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Parser/lexer/state.c) | [state.zig](../src/frontend/state.zig) | Initialize token ranges, release metadata owners and grow the formatted string stack from inline storage. Keep the 150-level limit. |
| [Parser/lexer/layout.c](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Parser/lexer/layout.c) | [layout.zig](../src/frontend/layout.zig) | Physical lines, indent and alternate columns, continuations, blank lines, interactive input, dedents and newline tokens. |
| [Parser/lexer/number.c](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Parser/lexer/number.c) | [number.zig](../src/frontend/number.zig) | Decimal, exponent, imaginary and radix scanning. Preserve warning lookahead, precise syntax spans and the extra-token mode. |
| [Parser/tokenizer/api.c](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Parser/tokenizer/api.c) | [api.zig](../src/frontend/api.zig) | Expose borrowed views, snapshots and options to the parser and tokenize module. Take both context references before releasing the previous ones. |
| [Python/asdl.c](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Python/asdl.c) | [asdl.zig](../src/frontend/asdl.zig) | Three sequence constructors expanded from [pycore_asdl.h](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Include/internal/pycore_asdl.h#L51-L80). Check overflow, retain pointer-sized slots even for ints and zero the arena payload. |
| [Python/future.c](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Python/future.c) | [future.zig](../src/frontend/future.zig) | Check module and interactive imports after the docstring, propagate flags and ranged errors and release suggestion references. |
| [Python/Python-tokenize.c](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Python/Python-tokenize.c#L326) | [result.zig](../src/frontend/result.zig) | Partial. Construct the fixed five-item tokenizer result directly. Steal the text and take a reference to the line. Clean up partially filled tuples on failure. |
| [Python/flowgraph.c](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Python/flowgraph.c#L1062-L1119) | [nops.zig](../src/frontend/nops.zig) | Partial. Find the first NOP before reading locations. Retain successor line events and exception targets during compaction. Clear discarded entries. |

[Build driver](../tools/build_count.sh) · [Integration patch](../patches/frontend.patch) · [Header input](../tools/frontend.h) · [Shared helpers](../src/frontend/common.zig)

Zig translates the configured declarations and layouts from headers into the local build directory. The replacement logic is in the tracked Zig sources. Every full object is checked against its C symbols and visibility. The adapter checks private control-flow offsets with the C compiler. Existing generated grammar, string interior logic, AST generator, code generation and other optimizer passes remain in C. Header translation was repeated and compared. No changes to the original checkout or to the baseline sources.

## 🧭 Why PEG lookup stays in C

The first [21-round pilot](frontend-pilot.json) also replaced [memo lookup](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Parser/pegen.c#L485-L520) and [token expectations](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Parser/pegen.c#L552-L566). Tokenization improved 1.288× against the previous Zython, but parsing measured 0.943× and synthetic compilation 0.915×. That build was rejected.

Two [diagnostic comparisons](frontend-isolation.json) used eleven shuffled rounds of fresh processes on CPU 2. Each took the best process time of three batches (32 synthetic functions, one real-file parse or one real-file compile). The first used archive links with selected C objects restored. Median synthetic compile time was 0.487 ms with the archive alone, 0.499 ms with compiler helpers restored, 0.481 ms with the C lexer group and 0.464 ms with C PEG. The previous hybrid took 0.467 ms.

The second comparison kept the interpreter link order. Splitting the refill call into separate tail-called helpers reduced synthetic time from 0.499 to 0.489 ms. Original C PEG took 0.471 ms, close to 0.467 ms in the prior hybrid. Parsing also moved from 15.66 to 15.34 ms with C PEG. These are within-run comparisons. Absolute times changed between runs. The final executable's text segment matched the C PEG variant byte for byte. Neither experimental lookup implementation is linked or shipped.

## 📊 Performance

The tokenizer improved in both sets of 21 randomized triples. Paired speedups were **1.307× and 1.215× against C** and **1.342× and 1.261× against prior Zython**. Neither parsing nor compilation showed a reliable speedup. Startup varied and peak memory stayed close. No interpreter-wide claim is justified.

Each row gives individual medians in milliseconds except RSS. Ratios are medians of within-round time ratios, so dividing the displayed medians can give a different answer. Above 1 means faster for elapsed times. The spread spans sorted ratios 6 through 16 of 21. The driver shuffles fresh processes and uses the same workload order in each triple. It takes the best CPU time of three batches per process with garbage collection disabled during timing. Startup measures elapsed time of a separate empty process. Memory covers the whole worker. Normal host background activity and frequency variation remain possible sources of noise.

### First set

| Workload | CPython | Prior Zython | New Zython | C / new | Prior / new | Prior ratio spread |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Tokenizer | 10.1618 | 10.7486 | 7.7330 | 1.307x | 1.342x | 1.199 to 1.584 |
| Parse to AST | 20.4270 | 19.7609 | 19.4823 | 1.006x | 1.037x | 0.930 to 1.158 |
| AST to code | 24.5880 | 23.6577 | 23.3902 | 1.052x | 1.007x | 0.940 to 1.168 |
| Source to code | 28.3099 | 27.3835 | 27.3339 | 1.079x | 0.950x | 0.862 to 1.102 |
| 100-statement function | 0.5864 | 0.5855 | 0.5697 | 1.001x | 1.024x | 0.956 to 1.043 |
| Integer sum control | 0.4021 | 0.3808 | 0.3744 | 1.049x | 1.020x | 0.895 to 1.086 |
| Startup | 15.9947 | 16.3702 | 17.1101 | 0.996x | 0.962x | 0.789 to 1.103 |
| Peak RSS (KiB) | 23688 | 23776 | 23740 | 1.000x | 1.003x | 0.997 to 1.007 |

### [Repeat](frontend-repeat.json)

| Workload | CPython | Prior Zython | New Zython | C / new | Prior / new | Prior ratio spread |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Tokenizer | 10.4288 | 11.2613 | 8.6460 | 1.215x | 1.261x | 1.147 to 1.451 |
| Parse to AST | 19.0416 | 19.0771 | 20.4118 | 0.927x | 0.954x | 0.855 to 0.980 |
| AST to code | 24.0901 | 25.7657 | 24.5579 | 0.965x | 1.038x | 0.950 to 1.100 |
| Source to code | 27.0369 | 28.8600 | 28.8570 | 0.999x | 0.977x | 0.875 to 1.081 |
| 100-statement function | 0.5470 | 0.6121 | 0.6253 | 0.914x | 0.964x | 0.907 to 1.041 |
| Integer sum control | 0.3803 | 0.3939 | 0.3939 | 0.972x | 0.984x | 0.941 to 1.070 |
| Startup | 16.9150 | 16.7303 | 15.6568 | 1.041x | 1.024x | 0.919 to 1.145 |
| Peak RSS (KiB) | 23672 | 23796 | 23796 | 0.998x | 0.998x | 0.995 to 1.029 |

### 🧪 Parsing rechecks

The second parse-to-AST comparison measured **0.954×** against prior Zython. The integer control and startup also varied. In [25 compilation-only rounds](frontend-isolation.json), the ratios against prior Zython for synthetic compilation, parsing and full source compilation were 0.984×, 0.953× and 0.994×. All three middle ranges crossed 1. These used the diagnostic workload sizes above.

A further 31 parse-only triples used two parses of the full corpus per batch and the best of five batches. C, prior and new Zython medians were 16.15, 16.52 and 16.49 ms. The paired ratios were 0.990× against C (0.961–1.059) and 1.015× against prior Zython (0.954–1.089). Ranges span sorted ratios 8 through 24. The slowdown did not hold consistently in isolation. Monitor parsing on a quieter machine before extending these paths.

Both full default suites matched on 565 file outcomes (459 passed, 97 skipped, 9 resource denials) and 51,693 case outcomes including 3,208 skips. Each build passed 25 project tests. The focused run had 36 passing files and one denial, with 3,890 individual tests including 119 skips. Built-in lists and 86 module configuration entries matched. Rollback builds passed 25 project tests in each of `zig`, `text` and `c` modes.

## 🧪 Correctness and limits

The [native harness](../tests/verify_frontend.c) checks ASDL overflow, ownership, borrowed token spans, delimiter locations and PEG mask collisions with null memo entries. The [driver](../tests/verify_frontend.sh) checks both Zig optimization modes, symbols in the interpreter and bootstrap, and [link-time tracing](../tests/trace_frontend.c) for token construction and removed NOPs.

The [differential corpus](../tests/compare_frontend.py) covers tokens, location-bearing ASTs, syntax errors, warnings, disassembly, constants, exception tables and line mappings. It includes the four real files, malformed literals, nested strings, comments, indentation and 1,500 seeded inputs. A first comparison varied in frozenset display order with random hash seeds. With the same seed, 49,384 lines matched. The [standard library check](../tests/compare_library.py) compiled 763 files at optimization levels 0 and 2. All 1,526 serialized code hashes matched.

The CPU-enabled PEG suite initially failed 33 cases. Its extension compiles `Parser/pegen.c` independently and could not resolve `_PyPegen_expect_token`. Scoping the switch to the interpreter object fixed the extension build. After the performance comparison, the final version restored original PEG code everywhere. Both sides passed the separate 140-case CPU run. The default suite still lists its original CPU denial. It is counted separately.

The supported build is Linux x86-64 glibc, non-debug GIL with JIT disabled. Other platforms, debug and free-threaded builds, exhaustive allocator failures and arbitrary third-party extensions remain unverified. The next parser target is profiling memo insertion and identifier handling without the Python AST conversion overhead.

## 🔁 Reproduce

Use the [setup guide](../README.md) with the pinned CPython checkout and independently built C baseline and candidate. Measurements used WSL2, Intel Core i5-10210U, GCC 15.2.0 at -O3, Zig 0.17.1 with LLVM and baseline CPU features, no PGO or LTO and `--without-ensurepip`. Run from the Zython root with fresh output paths.

```bash
set -euo pipefail
mkdir -p .work/frontend
bash tools/build_count.sh text
cp .work/candidate/python .work/candidate/python-text
PYTHONHASHSEED=0 taskset -c 2 .work/base/python tools/bench_frontend.py profile > .work/frontend/profile.json
bash tools/build_count.sh zig
# Run the full verification procedure in AGENTS.md before measuring on an idle CPU.
PYTHONHASHSEED=0 taskset -c 2 .work/base/python tools/bench_frontend.py 21 > .work/frontend/timing.json
PYTHONHASHSEED=0 taskset -c 2 .work/base/python tools/bench_frontend.py 21 > .work/frontend/repeat.json
```

[Verification commands](../AGENTS.md#verification) · [Project tests](../tests/test_frontend.py) · [CPU-enabled PEG comparison](../tests/compare_peg.py)

Use `bash tools/build_count.sh text` for the prior 18-object build or `bash tools/build_count.sh c` to restore original C. Use `bash tools/build_count.sh zig` to reapply the batch. Verify rollback in a separate candidate copy so the active build stays available.
