"""Pair adjacent batches in two warmed interpreters on one CPU."""
import json
import random
import subprocess
import sys
import time
import timeit


def worker():
    wide = "--ucs2" in sys.argv or "--ucs4" in sys.argv
    if wide:
        unit = needle = chr(0x1f40d if "--ucs4" in sys.argv else 0x4e2d)
    else:
        unit, needle = b"x", 120
    for line in sys.stdin:
        size = int(line)
        data = unit * size
        if data.count(needle) != size:
            raise ValueError(size)
        expr = "data.count(needle)" if wide else "data.count(120)"
        timer = timeit.Timer(expr, globals={"data": data, "needle": needle},
                             timer=time.process_time_ns)
        timer.timeit(500)
        print(timer.timeit(50000) / 50000, flush=True)


def launch(side):
    return subprocess.Popen([f".work/{side}/python", __file__, "worker", *sys.argv[1:]],
                            text=True, stdin=subprocess.PIPE, stdout=subprocess.PIPE)


def measure(proc, size):
    print(size, file=proc.stdin, flush=True)
    return float(proc.stdout.readline())


if __name__ == "__main__":
    if sys.argv[1:2] == ["worker"]:
        worker()
    else:
        rng = random.Random(42)
        sizes = [15, 16, 31, 32, 33, 47, 63, 64, 65, 96, 127, 128, 129, 256, 512]
        results = {n: [] for n in sizes}
        with launch("base") as base, launch("candidate") as candidate:
            for i in range(41):
                rng.shuffle(sizes)
                for n in sizes:
                    order = (base, candidate) if i % 2 else (candidate, base)
                    t = {p: measure(p, n) for p in order}
                    results[n].append([t[base], t[candidate]])
        print(json.dumps(results, sort_keys=True))
