# Zython migration plan

Port the CPython implementation to Zig in small, reversible steps. Keep a runnable interpreter throughout the migration. The first deliverable is a working candidate with one measured hot loop supplied by Zig.

## Scope and starting point

- Reference checkout is `cpython/` at `ee496ee14194dd3a3f86047d8697ebd07f90e708` (3.16.0a3+dev). It is a separate, untracked repository. Record a reproducible fetch and revision check for fresh clones before CI work. Keep the reference clean.
- Start on Ubuntu x86_64 under WSL, with Zig 0.17.1, the default GIL build and JIT disabled. Expand to other configurations in phase 8. Use the same build settings on both sides of each comparison.
- The inventory covers 491 tracked .c files and 665 tracked .h files. Include generated implementations, bundled sources, tools, tests and platform code. Preserve the Python standard library and Python-based tooling. Track C embedded in templates, macros, generators and build outputs separately.
- Keep the Python C API and ABI for extension users. Move implementation logic in headers to Zig or generate compatible adapters. Record each retained declaration, macro or shim and its purpose. A Zig implementation can still expose C headers and link system libraries.
- Preserve upstream attribution and review CPython and bundled component notices before redistribution. Keep third-party origins visible.

## How the build changes

1. Maintain separate out-of-tree reference and candidate builds. Keep orchestration, Zig sources, patches and tests under the Zython root. Apply any required source changes to a disposable staging copy.
2. Initially use CPython's configure and Make machinery. A Zython build driver compiles selected Zig objects with matching target, ABI and relocation settings. Replace the corresponding object **before** archive creation and linking, including bootstrap and shared builds. Check the link map for one definition per exported symbol.
3. Use the configured headers and pyconfig.h for the initial boundary. Verify calling convention, signed widths, field offsets, alignment, ownership and Python exception state. Isolate macros, variadics and inline C behind small audited bridges until their callers move.
4. Track each switch independently. Reverting one switch should restore the C component. Keep the C baseline available for comparison even when the final candidate build no longer compiles it.

## Delivery sequence

| Phase | Work | Evidence required to advance |
| --- | --- | --- |
| 0. Baseline | Pin revisions, build clean CPython, capture configure flags, available modules, test outcomes, exported symbols and benchmark results. Inspect actual compile commands and generator inputs. | Reproduce results from a fresh checkout. Record existing failures, skips and unavailable modules. |
| 1. First Zig object | Evaluate the one-byte count loop in Objects/stringlib/fastsearch.h. | Verify the candidate selects Zig only for supported inputs. The interpreter starts and passes direct comparisons and regression tests. |
| 2. Low-level helpers | Port Python/pyctype.c, then independent string, numeric and platform helpers. Establish shared ABI types and error conventions. | Boundary-value tests, debug and optimized builds, layout probes and an extension import pass. |
| 3. Front end | Port Parser/lexer, token handling and PEG helpers. Teach the PEG and ASDL generators to emit Zig for the parser and AST. | Compare tokens, AST dumps with locations, and SyntaxError messages and spans on valid and invalid input. Run test_tokenize, test_grammar, test_peg_generator and test_ast. |
| 4. Compiler | Move symbol analysis, codegen, flow graph optimization, assembly and code object creation in dependency order. Retain the existing VM as a consumer. | Compare disassembly, constants, exception tables and line mappings. Run test_compile, test_compiler_codegen, test_compiler_assemble and test_dis. |
| 5. Objects and memory | Establish reference ownership, type slots and allocation interfaces first. Move numeric types, strings, containers, descriptors, functions and classes in batches. Then switch allocator and GC internals. | Run test_int, test_str, test_list, test_dict, test_gc and test_capi. Check cycles, finalizers, weakrefs, exceptions, leaks and allocation failures. |
| 6. Execution and startup | Migrate opcode definitions and generators, evaluation loop, frames, exceptions, imports, builtins, initialization and CLI. Keep opcode IDs and stack effects synchronized. | Compare tracebacks, tracing, generators, async execution, imports, REPL, script and embedding behavior. Run test_importlib, test_sys, test_embed and the full default suite. |
| 7. Modules and bundled code | Add Zig output to Argument Clinic. Migrate modules by dependency group, starting with small builtins, then I/O, OS, networking and extension bindings. Include test modules, tools and examples. Track bundled components separately. | Compare module availability and signatures. Run each module's tests and build representative external extensions against the candidate. Verify all bundled replacements separately. |
| 8. Other configurations | Complete free-threaded runtime and GC, subinterpreters, optimizer and optional JIT. Cover Windows, macOS and other targets represented by the source tree. | Run per-target builds and relevant suites including test_threading, test_free_threading and test_interpreters. Label untested combinations explicitly. |
| 9. Cutover | Finish the Zig build graph, retire migration switches, scan link inputs, generated sources and header implementations. Reconcile every tracker row. | A clean candidate build uses no original CPython C implementation objects. No unreviewed residual C, new test failures, unexplained skips, missing modules or unresolved ABI regressions. |

## Phase 1 decision and acceptance criteria

The [Phase 0 profile](reports/phase-0.md) replaces the original pystrcmp pilot. The two comparison helpers remain pending. There was no measured reason to prioritize them. The chosen operation dominates two targeted probes and has a narrow input contract. General Python execution remains a separate performance problem.

1. Build an unchanged C-only candidate from a second independent copy. Verify equivalent output, module coverage and baseline timings. Establish the timing noise floor before editing the candidate.
2. Add a differential harness for the one-byte, one-character, unrestricted count case in `Objects/stringlib/fastsearch.h` (lines 757–769, dispatched at 793). First compare the C oracle against known counts. Test empty and very short inputs, NULs, all byte values, random buffers, all/no matches, odd alignments, vector boundaries and tail lengths. Include slices, negative indices, bytearray, memoryview needles, non-ASCII text, wider Unicode and multi-character fallback paths.
3. Implement a single bounded Zig function in `src/stringlib/count_u8.zig`. Try vector comparison and a cheaper reduction with a scalar tail. Track length and count without overflow. Never read past the supplied buffer. Compare equivalent CPU feature levels and keep a portable path. Verify the ABI and symbol with a standalone harness before integrating.
4. In a separate reviewed integration step route only eligible large inputs through the kernel in candidate staging. Keep the C path for short buffers, bounded counts, other widths, unsupported CPUs and all other search modes. Choose a size threshold from measurements. Confirm both paths run with instrumentation before timing a clean release build.
5. Run all [verification gates](AGENTS.md). Compare C and Zig for equal flags, sizes and match densities, plus a real text-processing workload. Keep the existing implementation if the measured advantage disappears, breaks compatibility or regresses unaffected cases. Verify the fallback by rebuilding without the switch.
6. Leave the header partially migrated until all its operations are accounted for. Do not assume this experiment accelerates application code in general.

## Coverage and review

Use [migration.tsv](migration.tsv) as the per-file checklist. The initial group is a routing hint. Inspect the implementation and its generator before assigning work. A header may contain executable code and a .c file may be included by another file. Three extra rows cover `Modules/config.c.in`, `pyconfig.h.in` and `Modules/_testcapi_feature_macros.inc`. Add any other embedded C and generated build products discovered during the build audit.

- **Generated files** - Track the input, generator and outputs together. Examples include Parser/parser.c, Parser/parser_invalid.c, Python/Python-ast.c, Python/generated_cases.c.h and Modules/clinic. Regenerate twice and compare outputs. Port the instruction bodies in Python/bytecodes.c along with their generator.
- **Bundled code** - Review mimalloc, Expat and HACL* independently. Use reviewed, compatible Zig implementations where available. Validate behavior and interoperability before switching. Any retained C dependency stays visible as pending for a full conversion claim.
- **Compatibility** - Test real C extension consumers, including limited API and full API clients. Keep external C fixtures for compatibility testing outside the shipped implementation. Record their role in the tracker.
- **Progress** - Move rows from planned to in-progress to verified. Record the Zig destination or generated replacement and a test log or commit. Mark retained interfaces as reviewed-interface with a rationale. Track implementation coverage separately from reviewed headers. Generated line counts alone do not measure progress.
- **Regression policy** - Compare against the pinned baseline on each target. Run focused tests per change and the full suite for every implementation. Investigate new failures and skips without weakening upstream tests. Compare startup time, peak memory and representative workloads on the same machine.
- **Estimation** - Measure the pilot and a representative object, generator and module port before projecting a schedule. Reassess after each phase. Upgrade the CPython revision in a separate change after parity.
