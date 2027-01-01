# 🗺️ Zython migration plan

Port the CPython implementation to Zig in small, reversible steps. Keep a runnable interpreter throughout the migration. The [first hybrid build](reports/phase-1.md) routes large single-byte counts through Zig.

## 📌 Scope and starting point

- Reference checkout is `cpython/` at `ee496ee14194dd3a3f86047d8697ebd07f90e708` (3.16.0a3+dev). It is a separate, untracked repository. Use the [pinned setup](README.md) for fresh clones. Keep the reference clean.
- Start on Ubuntu x86_64 under WSL, with Zig 0.17.1, the default GIL build and JIT disabled. Expand to other configurations in phase 8. Use the same build settings on both sides of each comparison.
- The inventory covers 491 tracked .c files and 665 tracked .h files. Include generated implementations, bundled sources, tools, tests and platform code. Preserve the Python standard library and Python-based tooling. Track C embedded in templates, macros, generators and build outputs separately.
- Keep the Python C API and ABI for extension users. Move implementation logic in headers to Zig or generate compatible adapters. Record each retained declaration, macro or shim and its purpose. A Zig implementation can still expose C headers and link system libraries.
- Preserve upstream attribution and review CPython and bundled component notices before redistribution. Keep third-party origins visible.

## 🛠️ How the build changes

1. Maintain separate out-of-tree reference and candidate builds. Keep orchestration, Zig sources, patches and tests under the Zython root. Apply any required source changes to a disposable staging copy.
2. Initially use CPython's configure and Make machinery. A Zython build driver compiles selected Zig objects with matching target, ABI and relocation settings. Replace the corresponding object **before** archive creation and linking, including bootstrap and shared builds. Check the link map for one definition per exported symbol.
3. Use the configured headers and pyconfig.h for the initial boundary. Verify calling convention, signed widths, field offsets, alignment, ownership and Python exception state. Isolate macros, variadics and inline C behind small audited bridges until their callers move.
4. Track each switch independently. Reverting one switch should restore the C component. Keep the C baseline available for comparison even when the final candidate build no longer compiles it.

## 🛤️ Delivery sequence

| Phase | Work | Evidence required to advance |
| --- | --- | --- |
| 0. Baseline | Pin revisions, build clean CPython, capture configure flags, available modules, test outcomes, exported symbols and benchmark results. Inspect actual compile commands and generator inputs. | Reproduce results from a fresh checkout. Record existing failures, skips and unavailable modules. |
| 1. First Zig object | Evaluate unrestricted counts for all three widths in Objects/stringlib/fastsearch.h. | Verify the candidate selects Zig only for supported inputs. The interpreter starts and passes direct comparisons and regression tests. |
| 2. Low-level helpers | Port Python/pyctype.c, then independent string, numeric and platform helpers. Establish shared ABI types and error conventions. | Boundary-value tests, debug and optimized builds, layout probes and an extension import pass. |
| 3. Front end | Port Parser/lexer, token handling and PEG helpers. Teach the PEG and ASDL generators to emit Zig for the parser and AST. | Compare tokens, AST dumps with locations, and SyntaxError messages and spans on valid and invalid input. Run test_tokenize, test_grammar, test_peg_generator and test_ast. |
| 4. Compiler | Move symbol analysis, codegen, flow graph optimization, assembly and code object creation in dependency order. Retain the existing VM as a consumer. | Compare disassembly, constants, exception tables and line mappings. Run test_compile, test_compiler_codegen, test_compiler_assemble and test_dis. |
| 5. Objects and memory | Establish reference ownership, type slots and allocation interfaces first. Move numeric types, strings, containers, descriptors, functions and classes in batches. Then switch allocator and GC internals. | Run test_int, test_str, test_list, test_dict, test_gc and test_capi. Check cycles, finalizers, weakrefs, exceptions, leaks and allocation failures. |
| 6. Execution and startup | Migrate opcode definitions and generators, evaluation loop, frames, exceptions, imports, builtins, initialization and CLI. Keep opcode IDs and stack effects synchronized. | Compare tracebacks, tracing, generators, async execution, imports, REPL, script and embedding behavior. Run test_importlib, test_sys, test_embed and the full default suite. |
| 7. Modules and bundled code | Add Zig output to Argument Clinic. Migrate modules by dependency group, starting with small builtins, then I/O, OS, networking and extension bindings. Include test modules, tools and examples. Track bundled components separately. | Compare module availability and signatures. Run each module's tests and build representative external extensions against the candidate. Verify all bundled replacements separately. |
| 8. Other configurations | Complete free-threaded runtime and GC, subinterpreters, optimizer and optional JIT. Cover Windows, macOS and other targets represented by the source tree. | Run per-target builds and relevant suites including test_threading, test_free_threading and test_interpreters. Label untested combinations explicitly. |
| 9. Cutover | Finish the Zig build graph, retire migration switches, scan link inputs, generated sources and header implementations. Reconcile every tracker row. | A clean candidate build uses no original CPython C implementation objects. No unreviewed residual C, new test failures, unexplained skips, missing modules or unresolved ABI regressions. |

## ⚡ Phase 1 scope

The [Phase 0 profile](reports/phase-0.md) prioritized byte counting over the initial pystrcmp idea. The [first experiment](reports/phase-1.md), [two-byte follow-up](reports/unicode.md) and [four-byte implementation](reports/count-u32.md) cover all three widths of `count_char_no_maxcount`.

| Input | Implementation |
| --- | --- |
| One-byte elements, one-character needle, no count limit, at least 32 elements | [Zig kernel](src/stringlib/count_u8.zig) |
| Two-byte elements, one-character needle, no count limit, at least 32 elements | [Zig kernel](src/stringlib/count_u16.zig) |
| Four-byte elements, one-character needle, no count limit, at least 32 elements | [Zig kernel](src/stringlib/count_u32.zig) |
| Positive bounded counts of a single character, at least 256 elements | [Zig blocks](src/text/bounded.zig) |
| Shorter inputs, other search modes | Original C |

The [one-byte](patches/count_u8.patch), [two-byte](patches/count_u16.patch) and [four-byte](patches/count_u32.patch) adapters keep C available. The header remains partially ported. The [bounded adapter](patches/bounded.patch) also uses the three count kernels. Require identical CPython test outcomes for every future change.

## ⚙️ Phase 2 helpers

The [first batch](reports/core.md) replaces ten C objects on the pinned Linux build. The build checks symbol contracts for each object before linking. Use `counts` for the previous hybrid. The [text batch](reports/text.md) adds eight C object replacements and a bounded scan. This includes the first three front-end objects. Use `core` to undo the text batch.

## 🧩 Phases 3 and 4 · Front end and compiler

The [real-file profile](reports/frontend.md) guided seven object replacements and two partial ports. Normal token scanning, indentation, numbers, lexer state, tokenizer views, ASDL constructors and future flags use Zig. The interpreter and standalone extensions retain C PEG lookups after a slower Zig pilot. The interpreter also uses Zig for the tokenizer result tuple and one CFG compaction pass. Use `text` to roll back this batch.

### 🧩 Parser input and memo insertion

The [parser input profile](reports/input.md) guided four more object replacements and a partial port of `Parser/pegen.c`. Zig handles source decoding, tokenizer diagnostics, string scanning and literal parsing. PEG insertion and update share the arena allocator. The NAME node path inlines identifier caching and memo insertion. Cache misses still call the C identifier constructor. Use `frontend` for the previous hybrid. Of 491 tracked C files, 29 are verified for this configuration, three are partial and 459 remain unported.

Next, profile file and readline sources in `Parser/tokenizer/reader.c`. The generated parser, PEG lookups, identifier construction, most AST constructors, symbol analysis, code generation and the rest of the compiler remain pending. Check the standard library at two optimization levels, including line and exception tables, and run the PEG generator with CPU resources enabled. Phases 2–4 remain open.

## 📋 Coverage and review

Use [migration.tsv](migration.tsv) as the per-file checklist. The initial group is a routing hint. Inspect the implementation and its generator before assigning work. A header may contain executable code and a .c file may be included by another file. Three extra rows cover `Modules/config.c.in`, `pyconfig.h.in` and `Modules/_testcapi_feature_macros.inc`. Add any other embedded C and generated build products discovered during the build audit.

- **Generated files** - Track the input, generator and outputs together. Examples include Parser/parser.c, Parser/parser_invalid.c, Python/Python-ast.c, Python/generated_cases.c.h and Modules/clinic. Regenerate twice and compare outputs. Port the instruction bodies in Python/bytecodes.c along with their generator.
- **Bundled code** - Review mimalloc, Expat and HACL* independently. Use reviewed, compatible Zig implementations where available. Validate behavior and interoperability before switching. Any retained C dependency stays visible as pending for a full conversion claim.
- **Compatibility** - Test real C extension consumers, including limited API and full API clients. Keep external C fixtures for compatibility testing outside the shipped implementation. Record their role in the tracker.
- **Progress** - Move rows from planned to in-progress, partially ported and verified. Record the Zig destination or generated replacement and a test log or commit. Mark retained interfaces as reviewed-interface with a rationale. Track implementation coverage separately from reviewed headers. Generated line counts alone do not measure progress.
- **Regression policy** - Compare against the pinned baseline on each target. Run focused tests per change and the full suite for every implementation. Investigate new failures and skips without weakening upstream tests. Compare startup time, peak memory and representative workloads on the same machine.
- **Estimation** - Measure the pilot and a representative object, generator and module port before projecting a schedule. Reassess after each phase. Upgrade the CPython revision in a separate change after parity.
