"""Single-process Phase 0 probes. Run under the interpreter being measured."""

import argparse
import ctypes
import json
import os
from pathlib import Path
import statistics
import subprocess
import sys
import time
from collections import Counter


def workloads():
    keys = [f"item-{n}" for n in range(4096)]
    # Equal strings with different identities exercise content comparisons.
    table = {key.encode().decode(): i for i, key in enumerate(keys)}
    data = (b"record=alpha,type=1\n" * 55000)[:1048576]
    text = data.decode()
    source = "x = 42 + 15\n" * 500
    rows = [{"name": key, "value": i} for i, key in enumerate(keys)]
    payload = json.dumps(rows)

    # End-to-end control for the synthetic inner loops.
    logs = "ok 200\nmiss 404\nok 200\nfail 500\n" * 2048

    def aggregate():
        counts = {}
        for line in logs.splitlines():
            status, code = line.split()
            counts[status] = counts.get(status, 0) + int(code)
        return counts

    def arithmetic():
        total = 0
        for i in range(20000):
            total += i
        return total

    def lookup():
        total = 0
        for key in keys:
            total += table[key]
        return total

    def compile_module():
        return compile(source, "<probe>", "exec").co_names

    return {
        "aggregate": (aggregate, {"ok": 819200, "miss": 827392, "fail": 1024000}),
        "int_loop": (arithmetic, 199990000),
        "dict_hits": (lookup, 8386560),
        "str_count": (lambda: text.count("\n"), 52428),
        "bytes_count": (lambda: data.count(b"\n"), 52428),
        "json_loads": (lambda: json.loads(payload), rows),
        "compile": (compile_module, ("x",)),
    }


def sample(fn, seconds, top=8):
    """Linux/glibc profil counters for the main executable only, no DSOs."""
    exe = Path(sys.executable).resolve()
    maps = Path("/proc/self/maps").read_text().splitlines()
    row = next(line for line in maps if line.endswith(" " + str(exe))
               and " r-xp " in line)
    region, _, offset, *_ = row.split()
    start, end = (int(p, 16) for p in region.split("-"))
    # Resolve the executable mapping against its ELF program header.
    headers = subprocess.check_output(["readelf", "-lW", str(exe)], text=True)
    sections = subprocess.check_output(["readelf", "-SW", str(exe)], text=True)
    if ".debug_line " not in sections:
        raise RuntimeError("profiling requires a build with debug line information")
    loads = [line.split() for line in headers.splitlines()
             if line.strip().startswith("LOAD ")]
    base = next(int(fields[2], 16) for fields in loads
                if int(fields[1], 16) == int(offset, 16))
    counts = (ctypes.c_ushort * ((end - start) // 2))()
    profil = ctypes.CDLL(None).profil
    profil.argtypes = [ctypes.c_void_p, ctypes.c_size_t, ctypes.c_size_t,
                       ctypes.c_uint]
    if profil(counts, ctypes.sizeof(counts), start, 65536):
        raise OSError("profil start failed")
    try:
        stop = time.process_time() + seconds
        while time.process_time() < stop:
            fn()
    finally:
        if profil(None, 0, 0, 0):
            raise OSError("profil stop failed")

    hits = [(base + 2*i, n) for i, n in enumerate(counts) if n]
    if not hits:
        raise RuntimeError("no executable samples")
    lines = subprocess.check_output(
        ["addr2line", "-f", "-e", str(exe), *(hex(pc) for pc, _ in hits)],
        text=True).splitlines()
    by_name = Counter()
    for (_, n), name, loc in zip(hits, lines[::2], lines[1::2], strict=True):
        by_name[f"{Path(loc.split(':')[0]).name}/{name}"] += n
    return {"exe_samples": by_name.total(), "top": by_name.most_common(top)}


def measure(fn):
    loops = 1
    while True:
        start = time.perf_counter_ns()
        for _ in range(loops):
            fn()
        if time.perf_counter_ns() - start >= 50000000:
            break
        loops *= 2
    samples = []
    for _ in range(9):
        start = time.perf_counter_ns()
        for _ in range(loops):
            fn()
        samples.append(round((time.perf_counter_ns() - start) / loops))
    return {"loops": loops, "ns_per_call": samples,
            "median_ns": statistics.median(samples)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--profile-seconds", type=float, default=0)
    args = parser.parse_args()
    if os.environ.get("PYTHONHASHSEED") != "0":
        parser.error("set PYTHONHASHSEED=0 before startup")
    results = {}
    for name, (fn, expected) in workloads().items():
        for _ in range(5):
            if fn() != expected:
                raise ValueError(f"{name} returned unexpected result")
        results[name] = measure(fn)
        if args.profile_seconds:
            results[name].update(sample(fn, args.profile_seconds))
    print(json.dumps(results, indent=2))


if __name__ == "__main__":
    main()
