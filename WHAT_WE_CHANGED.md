# What we changed

Read this record with [AGENTS.md](AGENTS.md) before implementation. New entries go first. Keep earlier results intact and link follow-ups. [migration.tsv](migration.tsv) is the per-file inventory.

## Phase 0 · 2026-12-28 · Reference isolation and profiling

**Status:** Baseline only. No CPython source, API, ABI or executable behavior changed. All 1,159 inventory rows remain planned. There is no Zig runtime or C-versus-Zig comparison yet.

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

## Required entry for each future change

Copy and complete the following fields. Link a commit or PR once available. Replace every placeholder with evidence or an explicit reason the measurement does not apply.

- **Identity and scope** — Date, phase, change ID, issue or PR, purpose, status and rejection criteria.
- **Original** — Pinned revision, folder, file, lines, function or generator, permanent source link, callers, behavior and constraints.
- **Replacement** — Tracked Zig and integration paths, symbols, design, algorithms, optimizations, tradeoffs and C fallback.
- **Correctness and compatibility** — Edge cases, error and ownership semantics, Python and C API/ABI, supported configurations, missing coverage and known limitations.
- **Tests** — Exact commands and environments for unit, integration, whole project and official CPython suites on both builds. Record results, skips, failures, repeat runs and regression analysis.
- **Performance** — Hardware, build flags, workload sizes, units, raw data links, before/after medians, spread, relative change, confidence, memory, startup and measured user benefit.
- **Release** — Remaining risks, rollback procedure, commit or PR reference, tracker updates, pending items and next target.
