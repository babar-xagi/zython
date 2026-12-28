# Zython developer and agent guide

Read this file and [WHAT_WE_CHANGED.md](WHAT_WE_CHANGED.md) **before every implementation**. Then read [MIGRATION.md](MIGRATION.md), the relevant [tracker rows](migration.tsv) and the [performance report](reports/phase-0.md). Verify the checkout matches these records. Update stale records in the change that made them stale.

## Mission and current state

Zython ports CPython to Zig one measured change at a time. Preserve Python semantics, extension compatibility, error behavior and maintainability. Reject a faster result if it breaks any of them.

- Phase 0 has a C baseline, a workload probe and project tests. Zero CPython implementations have moved to Zig. No candidate interpreter has been built. See the report for test coverage and limitations.
- Next target is the one-byte unbounded count loop in `Objects/stringlib/fastsearch.h`. Validate this choice against the intended application before expanding it. The pilot applies to a function, not its whole file.
- All other components are pending. The sequence in MIGRATION.md covers baseline, pilot, helpers, parser, compiler, objects and memory, execution and startup, modules, platforms and final cutover. Re-rank small changes using evidence within those dependencies.

## Paths and hard boundaries

| Path | Role |
| --- | --- |
| `cpython/` | Original local reference at `ee496ee14194dd3a3f86047d8697ebd07f90e708`. **Never modify this tree, including .git.** |
| `.work/cpython/` and `.work/base/` | Private source copy and out-of-tree C baseline. Keep them free of candidate changes. |
| `.work/candidate-src/` and `.work/candidate/` | Future disposable source and build for one candidate. Recreate from clean inputs when switching changes. |
| `src/`, `patches/`, `build.zig` | Planned tracked Zig sources, minimal integration patches and build driver. Only add what the current slice needs. |
| `tools/`, `tests/`, `reports/` | Reproducible probes, Zython tests and reviewed measurements. |

Never run configure, make, Python, tests, code generators, formatters, Git operations that write metadata, or package installs inside the reference. Do not update, rename, chmod, clean or stage it. Never use hard links or writable symlinks to it. If the pin differs, stop and investigate. Use the [setup instructions](README.md) for a fresh copy. Do not commit local trees or binaries. Keep all actual implementation work reproducible from tracked sources. Follow the copied CPython tree's agent guidance when applicable.

## One change per cycle

1. Read the records above. Check `git status --short --branch`. Preserve unrelated edits. From a clean main, run `git pull --ff-only origin main`, then create a topic branch. On an existing branch fetch and integrate current upstream before coding.
2. Select one function or behavior based on measured CPU cost, frequency in real workloads, expected removable work, compatibility risk and testability. State the hypothesis and rejection criterion first. Target roughly 100–200 lines of implementation where practical. Keep the diff reviewable. Do not combine unrelated ports or push a whole phase.
3. Identify the exact upstream revision, function, callers, ownership, ABI, generated inputs and affected tests. Mark the relevant tracker entry in progress. Add failing or differential cases first. Use the C implementation as the oracle.
4. Keep a reversible C fallback in the candidate. Generate or apply patches only in candidate staging. Preserve calling conventions, widths, alignment, reference ownership, exception state and public APIs. Explicitly handle allocation failures, overflow, aliasing and bounds. Never assume arbitrary Python input is aligned, padded or ASCII.
5. Prefer simple Zig with explicit allocators, scoped cleanup, narrow C interfaces and meaningful names. Use `zig fmt` on changed Zig files. Explain unsafe assumptions and non-obvious optimizations in comments. Change a generator at its source and verify deterministic output. Avoid hand-editing generated artifacts.
6. Run every gate below. Record failures, investigate and fix them before publishing. If evidence is missing, leave the change local. Never weaken tests, hide skips or disable compatibility paths for speed.
7. Update the change log, report, tracker, current status and next target here. Review the entire staged diff and `git diff --cached --check`. Stage explicit paths. Make a descriptive commit with a single purpose.
8. Fetch origin again. Verify the tested commit includes the latest base and remote branch changes. Reconcile divergence without force pushing. Re-run verification after integration or any code change. Push the tested topic branch only after gates pass.
9. For shared or runtime changes open a PR with scope, evidence, risks and rollback. Review the diff, required checks and feedback. Merge only the verified head when reviews, policies and checks allow. Sync main and verify the merged result before the next slice. Track reproducible problems in Zython issues when useful. Avoid duplicate issues, empty commits and activity-only updates.

## Verification gates

- **Unit and whole project.** From the root run `.work/base/python -m unittest discover -s tests -v`. For Zig changes run `zig test <changed-test-root>` and the complete Zig test target once present, in safe and production configurations. Use the candidate Python for project tests too.
- **Integration.** Build and run both interpreters with matching flags. Confirm via the link map or instrumentation that the new path executed exactly where intended. Compare stdout, stderr, exceptions, exit codes, startup, imports, representative scripts, relevant C extensions and fallback behavior. Test edge cases, randomized inputs and memory safety.
- **Official CPython tests.** In each build directory run `./python -m test -j4 --randseed 42 test_str test_bytes test_dict test_int test_json test_compile` plus component-specific tests. Then run `./python -m test -j6 --randseed 42 --timeout 300` in both builds for each implementation. Capture complete output and exit status separately. Compare test names, counts, skips, environment changes, reruns and failures. Investigate baseline problems in isolation and resolve affected gaps before shipping. Never count an unavailable test as a pass.
- **Performance.** Follow the [report protocol](reports/phase-0.md) on an idle machine. Match CPU, compiler flags, PGO/LTO, build mode, modules, GIL, JIT and hash seed. Interleave repeated baseline and candidate processes. Record medians, spread, startup, memory and workload-level impact. Use pyperformance for broader claims. Re-check outliers. Reject unexplained regressions and gains indistinguishable from noise for a performance change.
- **Evidence.** Include commands, environment, raw timings, test summaries, before/after values, limitations and rollback in WHAT_WE_CHANGED.md or linked artifacts. Use "not measured" where appropriate. Only mark a whole file verified when every implementation in it is covered.
