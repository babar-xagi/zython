"""Run from the repo root under taskset on an otherwise idle machine."""
import json
import os
from pathlib import Path
import resource
import subprocess
import sys
import time
import timeit


def child():
    text = ("record=alpha,type=1\n" * 55000)[:1048576]
    raw = text.encode()
    records = [raw[i:i+8192] for i in range(0, len(raw), 8192)]
    chunks = {n: b"x" * n for n in (16, 32, 64, 128, 256, 512, 4096)}
    cases = {
        "str_1MiB": lambda: text.count("\n"),
        "bytes_1MiB": lambda: raw.count(b"\n"),
        "dense": lambda: dense.count(120),
        "absent": lambda: raw.count(255),
        "offset": lambda: raw.count(10, 3, -2),
        "stream": lambda: sum(chunk.count(b"\n") for chunk in records),
        "multi": lambda: raw.count(b"type"),
        "wide": lambda: wide.count("\u0100"),
        "integer_loop": lambda: sum(i for i in range(20000)),
    }
    dense = b"x" * len(raw)
    wide = "\u0100" * len(raw)
    for n, value in chunks.items():
        cases[str(n)] = lambda value=value: value.count(120)
    timings = {}
    for key, fn in cases.items():
        timer = timeit.Timer(fn)
        loops = 1
        while timer.timeit(loops) < 0.005:
            loops *= 2
        timings[key] = round(min(timer.repeat(3, loops)) * 1e9 / loops, 2)
    timings["peak_kib"] = resource.getrusage(resource.RUSAGE_SELF).ru_maxrss
    print(json.dumps(timings))


if __name__ == "__main__":
    if sys.argv[1] == "child":
        child()
    else:
        os.environ["PYTHONHASHSEED"] = "0"
        pairs = []
        for i in range(int(sys.argv[1])):
            pair = {}
            builds = ["base", "candidate"]
            for name in builds[::(-1 if i % 2 else 1)]:
                exe = str(Path(".work") / name / "python")
                start = time.perf_counter_ns()
                subprocess.run([exe, "-c", "pass"], check=True)
                startup = time.perf_counter_ns() - start
                values = json.loads(subprocess.check_output([exe, __file__, "child"]))
                values["startup_ns"] = startup
                pair[name] = values
            pairs.append(pair)
        print(json.dumps(pairs, indent=2))
