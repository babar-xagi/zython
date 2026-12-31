# ⚙️ Phase 2 · Ten core helpers in one build

[Raw timings](core-data.json) · [Tests](core-tests.txt) · [Build driver](../tools/build_count.sh) · [Tracker](../migration.tsv)

## 🎯 Scope and decision

The batch replaces ten objects from `Python/` on x86-64 Linux with glibc and the GIL enabled. The original files span 861 lines. Every replacement has its own Zig object and the same symbol names, visibility and exported data sizes as its compiled C counterpart. This is the first group of Phase 2 helpers. The previous three counting kernels remain active.

We expected less work in the ASCII comparison and numeric parsing loops. The other ports preserve the ABI and let us test several objects in one build. Reject mismatched behavior, missing exports or a repeatable unexplained slowdown. Benchmark each loop separately so fast cases do not hide a regression.

| Original at the pinned revision | Replacement | Contract |
| --- | --- | --- |
| [pyctype.c](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Python/pyctype.c) | [pyctype.zig](../src/core/pyctype.zig) | Generate three byte tables at compile time. Preserve all flag bits for consumers of Py_ISSPACE and Py_TOLOWER. |
| [pystrcmp.c](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Python/pystrcmp.c) | [pystrcmp.zig](../src/core/pystrcmp.zig) | Compare unsigned bytes until NUL, mismatch or the requested length. Return the exact difference. SQLite and unicodedata use the bounded form. |
| [mystrtoul.c](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Python/mystrtoul.c) | [mystrtoul.zig](../src/core/mystrtoul.zig) | Parse bases 2–36 and prefixes. Derive safe digit counts at compile time and check the final multiply and add. Preserve end pointers and ERANGE for C callers. |
| [getopt.c](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Python/getopt.c) | [getopt.zig](../src/core/getopt.zig) | Borrow wide argv for preconfig.c and initconfig.c. Preserve clustered flags, option arguments, errors and stderr. Retain the upstream notice. |
| [getcompiler.c](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Python/getcompiler.c) | [getcompiler.zig](../src/core/getcompiler.zig) | Return the configured C compiler string for version reporting. |
| [getcopyright.c](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Python/getcopyright.c) | [getcopyright.zig](../src/core/getcopyright.zig) | Return the pinned copyright notice for sys.copyright. |
| [getplatform.c](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Python/getplatform.c) | [getplatform.zig](../src/core/getplatform.zig) | Return the configured MACHDEP for sys.platform. |
| [getversion.c](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Python/getversion.c) | [getversion.zig](../src/core/getversion.zig) | Keep the process-lifetime version buffer, 80-byte field limits and Py_Version. Reuse Py_GetBuildInfo and PyOS_snprintf. |
| [pymath.c](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Python/pymath.c) | [pymath.zig](../src/core/pymath.zig) | Load and store the x87 control word for numeric conversions. Keep SSE control untouched. |
| [pyfpe.c](https://github.com/python/cpython/blob/ee496ee14194dd3a3f86047d8697ebd07f90e708/Python/pyfpe.c) | [pyfpe.zig](../src/core/pyfpe.zig) | Retain the counter and dummy function for this build. The pinned Linux object has no PyFPE_jbuf. |

[core.mk](../tools/core.mk) compiles a [build-time probe](../tools/core_config.c) with CPython's flags to derive version, compiler and platform constants and check ABI assumptions. The executable does not link this probe. Existing CPython headers, generated inputs, the digit table in longobject.c and the build timestamp provider remain C. The port borrows caller buffers, returns static strings and does not transfer Python references. There is no change to Python exception handling.

## 📊 Measurements

Across 21 triples, the 4 KiB ASCII comparison ran **2.00×** faster and its length-limited variant **2.59×** faster than the previous hybrid. Decimal conversion improved **1.14×**. No clear change in startup, peak RSS or summing Python integers emerged. Python's general `int()` uses different code. These results measure specific C API calls on one machine.

| Case | Unit | CPython | Prior hybrid | New hybrid | Paired ratio | Range |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| ASCII compare, 8 | ns | 11.151 | 11.055 | 6.935 | 1.557x | 1.405 to 1.621 |
| ASCII compare, 4096 | ns | 4348.333 | 4403.500 | 2242.900 | 2.003x | 1.850 to 2.060 |
| Bounded compare, 8 | ns | 12.690 | 13.521 | 7.048 | 1.903x | 1.806 to 2.019 |
| Bounded compare, 4096 | ns | 6585.367 | 6748.367 | 2679.067 | 2.586x | 2.388 to 2.687 |
| Unsigned decimal | ns | 11.626 | 11.751 | 10.192 | 1.143x | 1.051 to 1.257 |
| Hex with prefix | ns | 13.933 | 14.394 | 12.694 | 1.142x | 1.047 to 1.195 |
| Signed minimum | ns | 23.062 | 22.624 | 20.687 | 1.087x | 1.031 to 1.145 |
| Unsigned overflow | ns | 23.792 | 24.154 | 21.078 | 1.116x | 1.080 to 1.191 |
| Version | ns | 1.778 | 1.655 | 1.621 | 1.009x | 0.956 to 1.058 |
| Metadata | ns | 5.844 | 5.295 | 5.267 | 0.992x | 0.974 to 1.029 |
| Startup | ms | 14.518 | 14.930 | 14.357 | 0.984x | 0.946 to 1.091 |
| Python sum | us | 578.840 | 562.920 | 560.760 | 1.011x | 0.966 to 1.057 |
| Peak RSS | KiB | 15856.000 | 15896.000 | 15820.000 | 1.003x | 0.997 to 1.009 |

Each row shows independent medians. Ratios divide the previous hybrid time by the new time within each round. The range spans sorted ratios 6 through 16. C API rows measure repeated calls inside a [native loop](../tools/bench_core.c). Version is the cached getter. Metadata combines three getters. The Python workload sums 10,000 strings converted to integers. Startup includes process creation. Peak RSS includes benchmark infrastructure.

The [driver](../tools/bench_core.py) shuffles three fresh processes per round and uses the best of three batches per call. Raw values are nanoseconds except RSS in KiB. The pilot's cached version ratio was 0.857×. Marking the initialized path likely moved the common return ahead of initialization in machine code. The final ratio was 1.009×. Both samples are retained. No separate speed claims for option parsing, floating point or table generation.

## 🧪 Reproduction

Use [setup](../README.md) with fresh destinations. Local setup was WSL2, Intel Core i5-10210U, GCC 15.2.0 at -O3, Zig 0.17.1 ReleaseFast with LLVM and baseline CPU features, default GIL, no PGO, LTO or JIT. Keep the original read-only. Use an idle machine for timings.

```bash
set -eu
mkdir -p .work/batch
bash tools/build_count.sh counts
cp .work/candidate/python .work/candidate/python-counts
bash tools/build_count.sh zig
gcc -O3 -shared -fPIC -I.work/base -I.work/cpython/Include tools/bench_core.c -o .work/batch/bench.so
PYTHONHASHSEED=0 taskset -c 2 .work/base/python tools/bench_core.py 21 .work/batch/bench.so > .work/batch/core.json
.work/base/python tests/verify_core.py
for side in base candidate; do
    gcc -DPy_BUILD_CORE -I.work/$side -I.work/cpython/Include -I.work/cpython/Include/internal \
        tests/verify_core.c .work/$side/libpython3.16.a -ldl -lm -o .work/batch/$side-native
    .work/batch/$side-native
done
```

Run the [full verification workflow](../AGENTS.md#verification). This run also included test_cmd_line, test_sys, test_math and test_float in the focused set. Check the symbols and the module configuration using the commands below.

```bash
diff -u <(nm -D --defined-only .work/candidate/python-counts | awk '{print $2, $3}' | sort) <(nm -D --defined-only .work/candidate/python | awk '{print $2, $3}' | sort)
diff <(grep '^MODULE_.*_STATE=' .work/base/Makefile) <(grep '^MODULE_.*_STATE=' .work/candidate/Makefile)
ar t .work/candidate/libpython3.16.a | grep '^zython_'
```

<details>
<summary>Native tests with both optimization modes</summary>

```bash
set -eu
bash tests/verify_core.sh
```

</details>

## 🔎 Compatibility and rollback

All 565 file outcomes matched (459 passed, 97 skipped, 9 resource-denied). All 51,693 JUnit outcomes matched, including 3,208 skips. Both builds passed 14 project tests and 14 focused CPython files (1,868 tests run, 77 skipped). Module states and dynamic symbol lists matched their controls. Separate rollback builds passed all 14 project tests with 3, 0 and 13 Zig objects in counts, c and zig modes. The standalone ReleaseSafe link requires Zig compiler-rt for stack probes. The test script supplies it without changing interpreter build flags.

The [API tests](../tests/test_runtime.py) cover all byte pairs and all table entries. The [transcript comparison](../tests/verify_core.py) checks 18,980 numeric conversions including signed and unsigned boundaries, end offsets and errno, plus 16 CLI outcomes including errors. The [native checks](../tests/verify_core.c) exercise private symbols, real argv pointers and restoration of the x87 control word.

This covers the pinned Linux configuration only. Other compilers, operating systems, free-threaded builds, debug interpreters and third-party extension collections remain unverified. The baseline and candidate version strings reflect their respective source tree and build time. Use `bash tools/build_count.sh counts` to restore just the previous counting kernels or `bash tools/build_count.sh c` for all C. Use `bash tools/build_count.sh zig` to restore the full batch.
