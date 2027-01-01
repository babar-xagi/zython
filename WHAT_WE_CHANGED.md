# 📝 What we changed

Read this record with [AGENTS.md](AGENTS.md) before implementing a change. Newest entries come first. The [tracker](migration.tsv) records per-file status.

## 🧩 Phase 3 · 2027-01-01 · Parser input and PEG memo insertion

| Area | Evidence |
| --- | --- |
| Scope | [Pinned sources and implementation map](reports/input.md) · Four C objects replaced for string scanning, literal parsing, tokenizer diagnostics and decoding. `Parser/pegen.c` remains partial. |
| Profile | [Event counts](reports/input-events.json) · Four library files required 100,393 memo inserts and 7,172 identifier requests. The cache served 5,927 requests. |
| Implementation | [Zig insertion, update, identifier cache and NAME nodes](src/frontend/insert.zig) use [shared arena allocation](src/text/arena_alloc.zig) and bounded byte comparisons. [The adapter](patches/input.patch) leaves identifier construction, normalization, interning and standalone PEG builds in C. |
| Performance | Paired medians against C across three runs were 1.070–1.130× for memo insertion, 1.115–1.128× for repeated names and 1.019–1.036× for the four-file parser. Distinct names showed no reliable gain. [21 paired rounds](reports/input-data.json) · [21 more](reports/input-repeat.json) · [Initial cache regression](reports/input-pilot.json) |
| Tests | [Test record](reports/input-tests.txt) · 32 project tests, 140 CPU-enabled PEG cases, 1,526 library hashes and 51,693 official cases matched. Both suites had 459 files pass, 97 skipped and 9 resource denials. The initial C timer failure passed three isolated checks and a fresh full run. |
| Limits and rollback | Pinned Linux x86-64 glibc release GIL build. Use `bash tools/build_count.sh frontend` to restore 25 object replacements. Next, profile `Parser/tokenizer/reader.c` on file and readline sources. |

## 🔬 Phases 3–4 · 2026-12-31 to 2027-01-01 · Lexer and compiler batch

| Area | Evidence |
| --- | --- |
| Scope | [Source map and profile](reports/frontend.md) · Seven C objects replaced in [src/frontend](src/frontend). Two more files use Zig for tokenizer result construction and CFG NOP compaction. |
| Integration | [Header bindings](tools/frontend.h), [adapter](patches/frontend.patch) and [driver](tools/build_count.sh) preserve borrowed views, reference ownership, token spans, future flags and line events. |
| Decision | The initial PEG lookup pilot slowed compilation and broke standalone extension linking. Corrected the extension boundary and then restored C PEG after isolated measurements. |
| Performance | First tokenizer medians were 10.16 ms in C, 10.75 ms in prior Zython and 7.73 ms in this build. Paired gains were 1.31× and 1.34× respectively. A repeat gave 1.22× and 1.26×. Mixed AST timings need monitoring. No consistent compiler gain. |
| Verification | [Test evidence](reports/frontend-tests.txt) · All 565 file and 51,693 case outcomes matched. All 140 CPU-enabled PEG cases passed. All 1,526 library code hashes matched. |
| Limits | Linux x86-64 glibc, release GIL only. The original CPython checkout is unchanged. 25 of 491 C files verified on this build. |
| Rollback | Run `bash tools/build_count.sh text` for the previous hybrid or `c` for pure C. Use `zig` for the current batch. |
| Next | Profile identifier construction and PEG memo insertion separately from Python AST conversion. |

## 🧩 Phase 2 · 2026-12-31 · Text and parser batch

| Area | Evidence |
| --- | --- |
| Scope | The [source map](reports/text.md) covers eight pinned C files and their [Zig replacements](src/text). The batch adds text formatting, suggestions, arena allocation, GC stack handling, parser entry points, token lookup and source storage. The original reference is unchanged. |
| Bounded counts | The [adapter](patches/bounded.patch) dispatches positive limits on buffers of 256 or more elements to [blocked scans](src/text/bounded.zig). Reuse all three SIMD kernels and cap the result. Short scans stay in C. |
| Integration | [Build driver](tools/build_count.sh), [configured macro bridge](src/text/bridge.c) and [grammar inputs](tools/token_data.py). Compare each object ABI, module states, generated token data and native outcomes. |
| Performance | Absent one-byte replacement on 1 MiB fell from 287.03 µs in C and 280.26 µs in the prior hybrid to 26.95 µs. Paired speedup over the prior hybrid was 10.74×. Grouped hex improved 1.58× and suggestions 2.09×. Compilation measured 0.953× in the mixed run and 0.994× in isolation. [Measurements](reports/text-data.json) |
| Verification | All 565 file outcomes matched (459 passed, 97 skipped, 9 resource-denied). The 51,693 JUnit outcomes matched, including 3,208 skips. Both builds passed 19 project tests and 22 focused CPython files (2,880 tests run, 108 skipped). [Test report](reports/text-tests.txt) |
| Limits | Non-debug Linux x86-64 glibc, default GIL. No general interpreter speedup established. Keep monitoring compilation. |
| Rollback | `bash tools/build_count.sh core` restores the preceding ten helpers and unrestricted counts. `c` restores C. `zig` enables the full batch. |
| Next | Profile compiler and tokenizer costs with representative files before extending the parser migration. |

## ⚙️ Phase 2 · 2026-12-31 · First core batch

| Area | Evidence |
| --- | --- |
| Scope | Replaced ten `Python/*.c` objects in one linked build. The [source map](reports/core.md) lists the pinned originals, callers, contracts and [Zig replacements](src/core). The protected reference and baseline source remain clean. |
| Design | Compile ASCII tables and digit limits at build time. Preserve bounded and unbounded comparisons, integer end pointers, errno, wide CLI arguments, static metadata and x87 state. The [driver](tools/build_count.sh) checks symbol names, visibility, kind and data size before linking. |
| Performance | For 4 KiB case-insensitive comparisons, the previous hybrid took 4.404 µs unbounded and 6.748 µs bounded. The new build took 2.243 µs and 2.679 µs. Median paired gains were 2.00× and 2.59×. Decimal conversion improved 1.14×. Startup and Python integer summation showed no clear change. [Raw data](reports/core-data.json) |
| Verification | All 565 file outcomes matched (459 passed, 97 skipped, 9 resource-denied). All 51,693 JUnit outcomes matched, including 3,208 skips. Both builds passed 14 project tests and 14 focused CPython files (1,868 tests run, 77 skipped). [Results](reports/core-tests.txt) |
| Limits and rollback | Verified on Linux x86-64 glibc with the default GIL. `bash tools/build_count.sh counts` restores the earlier hybrid, `c` restores C, and `zig` restores this batch. Other platforms, free threading and general application speed remain unmeasured. |
| Next | Profile bounded single-character replace scans across widths and review the next group of string helpers. Keep unverified implementations in C. |

## 🐍 Phase 1 · 2026-12-29 · Four-byte Unicode counts

| Area | Evidence |
| --- | --- |
| Original | [CPython count_char_no_maxcount](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Objects/stringlib/fastsearch.h#L756-L796) compares each element and adds each match to a machine-sized total. The pinned reference is unchanged. |
| Replacement | [count_u32.zig](src/stringlib/count_u32.zig) compares four full code points per vector, reduces in bounded batches and checks the scalar tail. The [adapter](patches/count_u32.patch) selects unrestricted single-character counts of at least 32 four-byte elements. CPython still manages slicing, needle conversion and ownership. |
| Integration | The [build driver](tools/build_count.sh) links the third object. Shortening context in [count_u8.patch](patches/count_u8.patch) keeps patches independently reversible without changing its C code. A pilot in `count.h` slowed two-character counts and was discarded. |
| Timing | 1 MiB medians fell from 54.99 to 25.04 µs, a paired 2.21× speedup. Splitting lines and summing counts improved 1.09×. Two-character counts measured 1.003× after moving dispatch into the specialized helper. [Report](reports/count-u32.md) · [Raw data](reports/count-u32-data.json) |
| Verification | Both builds passed all 10 project tests and the same 10 focused CPython files (1,531 tests run, 52 skipped). The full default suites returned SUCCESS with 459 files passed, 97 skipped and 9 resource-denied. All 565 file outcomes and 51,693 JUnit outcomes matched, including 3,208 skipped cases. [Test summaries](reports/count-u32-tests.txt) |
| Limits | Linux x86-64 with the default GIL. Very short scans show little benefit. Bounded counts, empty or longer needles and other search modes remain in C. |
| Rollback | `bash tools/build_count.sh u16` restores the prior hybrid. Modes `u16`, `u8` and `c` each passed all 10 project tests. |
| Next | Profile bounded single-character counts in replace workloads, including early exits. Keep the header partially ported. |

## 🧪 Phase 1 · 2026-12-29 · Two-byte Unicode counts

| Area | Evidence |
| --- | --- |
| Selection | The [C profile](reports/unicode.md) found similar costs per character. At equal 1 MiB storage, two-byte scans took 113.48 µs and four-byte scans took 57.62 µs. Eight two-byte lanes fit in a baseline vector. |
| Original | [Objects/stringlib/fastsearch.h](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Objects/stringlib/fastsearch.h#L756-L795) counts equal elements in the unrestricted single-character branch. The pinned source remains unchanged. |
| Replacement | [count_u16.zig](src/stringlib/count_u16.zig) exports `zython_count_u16`. The [candidate adapter](patches/count_u16.patch) routes at least 32 two-byte elements through the bounded SIMD reduction. Short scans, four-byte text and bounded counts remain in C. |
| Results | 1 MiB medians fell from 116.38 to 24.96 µs. Paired speedup was 4.51× for counting alone and 1.13× for split-and-count. No general Python speedup is implied. [Raw pairs](reports/unicode-data.json) |
| Verification | Both default suites returned SUCCESS. All 565 file outcomes matched (459 passed, 97 skipped, 9 resource-denied). All 51,693 JUnit case outcomes matched, including 3,208 skips. The same ten focused files passed on both builds (1,531 tests run, 52 skipped). [Test summaries](reports/unicode-tests.txt) |
| Compatibility | Linux x86-64, default GIL. Same allocation and ownership rules. See [method and limits](reports/unicode.md). |
| Rollback | `bash tools/build_count.sh u8` restores the previous hybrid. `bash tools/build_count.sh c` restores C. Both passed all eight project tests. |
| Next | Four-byte Unicode counting is still in C. Require a separate measured win before porting it. |

## ⚡ Phase 1 · 2026-12-28 to 2026-12-29 · One-byte counts

**Scope** · One branch of `count_char_no_maxcount` in [Objects/stringlib/fastsearch.h](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Objects/stringlib/fastsearch.h#L756-L795). The original `cpython/` reference remains unchanged.

| Area | Evidence |
| --- | --- |
| Original | The C template compares each character and increments a machine-sized count. GCC already vectorizes the loop. |
| Change | [Zig kernel](src/stringlib/count_u8.zig) compares 16 bytes at a time, batches lane sums and handles the tail without reading past the buffer. The 128-byte pilot slowed 64-byte scans. The [adapter](patches/count_u8.patch) now only dispatches unrestricted single-byte scans of at least 32 bytes. |
| Integration | [Build script](tools/build_count.sh) links the same object into the bootstrap tools, library and interpreter in `.work/candidate/`. It requires Linux x86-64 and Zig 0.17.1. |
| Correctness | Safe and fast Zig unit tests, 16,385 guard-page lengths, public API edge cases, CLI checks and dispatch tracing. No Python API, ownership or exception semantics changed. |
| Official suites | Both runners returned SUCCESS. All 565 file outcomes and 51,693 JUnit entries matched, with 459 files passed, 97 skipped and 9 resource-denied on each build. |
| Before → after | 1 MiB newline count medians changed from 360.58 to 38.60 µs for str and 347.33 to 36.80 µs for bytes. Paired speed ratios were 9.57× and 9.88× respectively. |
| Limits | Local synthetic workload. Small inputs, wider Unicode, multiple-character patterns and bounded counts remain in C. See [results and short-input follow-up](reports/phase-1.md). |
| Rollback | `bash tools/build_count.sh c` restored C and passed all project tests in a separate copy. |
| Next | Keep the header partially ported. Profile shorter buffers and wider Unicode before extending the dispatch. |

[📊 Performance report](reports/phase-1.md) · [🧪 Test summaries](reports/count-tests.txt) · [📦 Raw measurements](reports/count-pairs.json)

## 🔎 Phase 0 · 2026-12-28 · Reference isolation and profiling

**Historical status** · Baseline only. No CPython source, API, ABI or executable behavior changed. All 1,159 inventory rows remain planned. There is no Zig runtime or C-versus-Zig comparison yet.

| Field | Record |
| --- | --- |
| Original | Local `cpython/`, upstream [ee496ee14194dd3a3f86047d8697ebd07f90e708](https://github.com/python/cpython/tree/ee496ee14194dd3a3f86047d8697ebd07f90e708), 3.16.0a3+dev |
| Original behavior | The template [count_char_no_maxcount](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Objects/stringlib/fastsearch.h#L757-L769) compares each element and adds one on equality. Both single-byte paths use this template. Other measured paths are linked in the [report](reports/phase-0.md). |
| Local setup | Preserved the reference. Created an independent copy at `.work/cpython/` and built it out of tree at `.work/base/`. Verified 5,757 tracked entries including four symlinks. Added root ignore rules for both trees and Python caches. |
| New code | [tools/probe.py](tools/probe.py) checks outputs, times seven workloads and optionally samples the Linux executable. [tests/test_probe.py](tests/test_probe.py) tests workload outputs, timing summary and invalid hash seed handling. |
| Planning | Added [README](README.md) setup, agent instructions, change log, roadmap, per-file tracker and reports. Replaced the proposed pystrcmp pilot with the one-byte count experiment. Kept both string comparison helpers pending. |
| Benefit | Isolated the original and established a repeatable local baseline. Identified one narrow experiment and broader follow-up areas. No runtime optimization has shipped. |
| Before | C baseline medians for 1 MiB were 0.610 ms for str.count and 0.422 ms for bytes.count. See [all seven probes](reports/phase-0.json). |
| After and delta | Not measured. There is no candidate. The difference between str and bytes is not a before/after result. |
| Tests | 3 project tests and 6 focused CPython files passed. Default suite SUCCESS with 459 files passed, 97 skipped and 9 resource-denied. [Full results and limitations](reports/phase-0.md#verification). |
| Compatibility | Default GIL Linux x86-64 only. Eight optional modules missing and one disabled. No extension compatibility or cross-platform claim. |
| Rollback | The baseline is independent. No runtime switch or source patch to undo. Keep the reference unchanged. |
| Next | Establish the C-only candidate control and differential test harness. Proposed destination for the first Zig kernel is `src/stringlib/count_u8.zig`. |

## 📋 Required entry for each future change

Copy and complete the following fields. Link a commit or PR once available. Replace every placeholder with evidence or an explicit reason the measurement does not apply.

- **Identity and scope** — Date, phase, change ID, issue or PR, purpose, status and rejection criteria.
- **Original** — Pinned revision, folder, file, lines, function or generator, permanent source link, callers, behavior and constraints.
- **Replacement** — Tracked Zig and integration paths, symbols, design, algorithms, optimizations, tradeoffs and C fallback.
- **Correctness and compatibility** — Edge cases, error and ownership semantics, Python and C API/ABI, supported configurations, missing coverage and known limitations.
- **Tests** — Exact commands and environments for unit, integration, whole project and official CPython suites on both builds. Record results, skips, failures, repeat runs and regression analysis.
- **Performance** — Hardware, build flags, workload sizes, units, raw data links, before/after medians, spread, relative change, confidence, memory, startup and measured user benefit.
- **Release** — Remaining risks, rollback procedure, commit or PR reference, tracker updates, pending items and next target.
