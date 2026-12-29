"""Pair adjacent batches in two warmed interpreters on one CPU."""
import json
import random
import subprocess
import sys
import time
import timeit


def worker():
    for line in sys.stdin:
        size = int(line)
        data = b"x" * size
        if data.count(120) != size:
            raise ValueError(size)
        timer = timeit.Timer("data.count(120)", globals={"data": data},
                             timer=time.process_time_ns)
        timer.timeit(500)
        print(timer.timeit(50000) / 50000, flush=True)


def launch(side):
    return subprocess.Popen([f".work/{side}/python", __file__, "worker"],
                            text=True, stdin=subprocess.PIPE, stdout=subprocess.PIPE)


def measure(proc, size):
    print(size, file=proc.stdin, flush=True)
    return float(proc.stdout.readline())


if __name__ == "__main__":
    if sys.argv[1:] == ["worker"]:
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
