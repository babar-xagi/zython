# 🧭 Zython developer and agent guide

Before every implementation read this guide, [WHAT_WE_CHANGED.md](WHAT_WE_CHANGED.md), [MIGRATION.md](MIGRATION.md), the relevant [tracker rows](migration.tsv), the [Unicode profile](reports/unicode.md), [four-byte results](reports/count-u32.md), the [core batch report](reports/core.md), the [text batch report](reports/text.md), the [front-end profile](reports/frontend.md) and the [parser input report](reports/input.md). Verify the checkout matches the records before coding.

## 🎯 Mission and status

Move CPython to Zig in small, measured steps. Preserve Python semantics, exceptions, ownership, extension compatibility and maintainability. Reject any speedup that compromises them.

- **Phase 0** · [C baseline](reports/phase-0.md) and profiling are complete.
- **Phase 1** · [One-byte counting](src/stringlib/count_u8.zig) handles unrestricted scans of at least 32 bytes through a [small adapter](patches/count_u8.patch). The [two-byte kernel](src/stringlib/count_u16.zig) handles the same mode for at least 32 two-byte elements. The [four-byte kernel](src/stringlib/count_u32.zig) uses the same threshold through [the four-byte adapter](patches/count_u32.patch). Use `bash tools/build_count.sh u16` to restore the previous hybrid or `u8` for one-byte counting alone.
- **Phase 2** · [Ten core helpers](reports/core.md) in [src/core](src/core) replace matching C objects on Linux x86-64 glibc. The full build mode is `zig`. Use `counts` for the three earlier kernels alone.
- **Text and parser batch** · [Eight more C objects](reports/text.md) plus bounded counts at 256 elements. Use `bash tools/build_count.sh core` to remove this batch. Preserve [macro access](src/text/bridge.c) and [grammar-derived inputs](tools/token_data.py).
- **Front end** · [Seven lexer, tokenizer and AST objects](reports/frontend.md) plus two partial ports in [src/frontend](src/frontend). Use `bash tools/build_count.sh text` for the previous hybrid. Keep the original PEG lookups for the interpreter and standalone extensions. Their Zig pilot slowed parsing.
- **Parser input** · [Four more C objects](reports/input.md) plus PEG insertion, updates, NAME nodes and the identifier cache. Retain C for identifier decoding, normalization and interning. Use `bash tools/build_count.sh frontend` to restore the preceding 25-object hybrid.
- **Next** · Profile `Parser/tokenizer/reader.c` with file and readline sources. Measure decoding, buffering and parser-only costs separately from Python AST conversion. Keep the generated grammar and remaining CFG passes in C until verified.
- **Later** · Helpers, parser, compiler, objects and memory, execution and startup, modules, platforms and cutover. Follow the [phase gates](MIGRATION.md).

## 🔒 Workspace boundaries

| Path | Role |
| --- | --- |
| `cpython/` | Original reference at `ee496ee14194dd3a3f86047d8697ebd07f90e708`. **Never modify this tree, including .git.** |
| `.work/cpython/`, `.work/base/` | Independent source copy and out-of-tree C baseline. Keep free of candidate edits. |
| `.work/candidate-src/`, `.work/candidate/` | Disposable source and build for the hybrid interpreter. |
| `src/`, `patches/`, `tools/build_count.sh` | Tracked Zig code, minimal integration patch and reversible build driver. |
| `tools/`, `tests/`, `reports/` | Probes, regression tests and reviewed evidence. |

Never run builds, tests, formatters, generators, installations or Git operations that write metadata inside the original. Never rename, clean, chmod, update or stage it. No hard links or writable symlinks to it. Stop and investigate a pin mismatch. Follow the [setup guide](README.md) and copied tree's instructions. Reproduce all candidate changes from tracked files. Keep local copies, logs and binaries out of Git.

## 🔁 One change per cycle

1. **Sync.** Read the records above. Check `git status --short --branch` and preserve unrelated edits. From clean main, run `git pull --ff-only origin main` and create a topic branch. For existing branches integrate current upstream before coding.
2. **Choose.** Define one measurable hypothesis and rejection criterion. Rank by CPU cost, application frequency, removable work, risk and testability. Aim for 100–200 implementation lines where practical. Keep every diff independently reviewable. For a batch, map each object to its original and compare all affected contracts in the same verified build.
3. **Prepare.** Record the pinned file, callers, generated inputs, ABI, ownership and affected tests. Update the tracker. Add differential cases first. Use C as the oracle.
4. **Implement.** Stage only in the candidate. Keep a reversible C path. Respect type widths, alignment, reference lifetimes, exceptions, bounds, aliasing and allocation failures. Assume no padding or implicit ASCII. Use clear names, explicit allocators and scoped cleanup. Explain unsafe assumptions. Modify generators at their source and confirm deterministic output.
5. **Verify.** Run every gate below. Investigate failures and fix affected coverage gaps. Never suppress tests or trade compatibility for faster timings. Leave unverifiable changes local.
6. **Document.** Update the change log, performance report, tracker, current status and next target. Keep Markdown easy to scan with short sections, consistent units and informative emoji headings.
7. **Publish.** Stage explicit paths. Review the diff and `git diff --cached --check`. Commit one purpose with a descriptive message. Fetch origin again, integrate any upstream changes and rerun checks if the tested tree changed. Never force push. Push only the verified topic branch.
8. **Review.** For runtime and shared changes open a PR with evidence, limitations and rollback. Review code, CI checks and feedback. Merge the verified head only when policies and reviews allow. Sync main and confirm the merged tree before continuing. Use issues for reproducible problems where helpful. Avoid activity-only commits.

<a id="verification"></a>

## 🧪 Verification

**Parity is mandatory.** Every baseline pass must pass in Zython. Require identical test identities, outcomes, skips and resource denials. If the baseline passes 565 files with zero skips and zero denials, the candidate must do the same. Never count a skip as a pass. Check module availability too.

Run from the Zython root after [building both interpreters](README.md). Use a fresh log directory for every comparison. Add component-specific tests as needed.

```bash
set -euo pipefail
zig fmt --check src/stringlib/*.zig src/core/*.zig src/text/*.zig src/frontend/*.zig
bash tests/verify_frontend.sh
bash tests/verify_input.sh
bash tests/verify_text.sh
bash tests/verify_core.sh
.work/base/python tests/verify_core.py
for mode in ReleaseSafe ReleaseFast; do
  for file in src/stringlib/*.zig; do
    zig test "$file" -O "$mode" -mcpu baseline -fllvm
  done
done

logs=$(mktemp -d "$PWD/.work/check.XXXXXX")
for side in base candidate; do
  .work/"$side"/python -m unittest discover -s tests -v
  PYTHONHASHSEED=0 .work/"$side"/python tests/compare_library.py > "$logs/$side-library.out"
  (
    cd ".work/$side"
    ./python -m test -j4 --randseed 42 test_str test_bytes test_dict test_int \
      test_json test_compile test_memoryview test_unicodedata test_unicode_identifiers \
      test_capi.test_unicode test_cmd_line test_sys test_math test_float \
      test_tokenize test_ast test_grammar test_binascii test_fstring test_gc test_audit test_exceptions \
      test_peg_generator test_compiler_codegen test_compiler_assemble test_dis test_tstring \
      test_future_stmt test_syntax test_symtable test_codeop test_traceback test_compileall \
      test_string_literals test_source_encoding test_utf8source test_codecs test_int_literal test_multibytecodec > "$logs/$side-focus.log" 2>&1
    ./python -m test -u cpu --randseed 42 test_peg_generator \
      --junit-xml "$logs/$side-peg.xml" > "$logs/$side-peg.log" 2>&1
    ./python -m test -j6 --randseed 42 --timeout 300 \
      --junit-xml "$logs/$side.xml" > "$logs/$side.log" 2>&1
  )
done
cmp "$logs/base-library.out" "$logs/candidate-library.out"
.work/base/python tools/compare_suite.py "$logs"
.work/base/python tests/compare_peg.py "$logs"
```

- **Integration** · Ensure the intended candidate path executes using tracing or instrumentation. Check fallback builds, stdout, stderr, exception types, exit codes, imports, scripts, extensions and edge cases. Exercise the full Zig test target once present. Review focused logs, reruns, environment changes and failures manually.
- **Performance** · Follow the [parser input protocol](reports/input.md), [front-end protocol](reports/frontend.md), [text protocol](reports/text.md), [core protocol](reports/core.md), [four-byte protocol](reports/count-u32.md), [two-byte protocol](reports/unicode.md) or [one-byte protocol](reports/phase-1.md). Interleave fresh processes on an idle machine. Match CPU, compiler flags, GIL, JIT, PGO/LTO, modules and hash seed. Compare spread, control timings, startup, memory and application impact. Recheck outliers. Reject unexplained regressions or gains within noise. Use pyperformance for broader claims.
- **Evidence** · Publish commands, environment, raw timings, test summaries, compatibility limits and rollback. Record unmeasured fields explicitly. Never mark a whole file verified while any implementation in it remains pending.
