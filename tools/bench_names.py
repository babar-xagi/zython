"""Recheck noisy name timings in blocks balanced over all six interpreter orders."""
import itertools
import json
import os
import random
import statistics
import subprocess
import sys
import time
import timeit

from bench_parser import jobs


def worker(seed):
    from _parser_probe import names, memo
    shared = tuple(f"item_{i % 10}".encode() for i in range(3000))
    unique = tuple(f"item_{i}".encode() for i in range(3000))
    parse = jobs()
    cases = [
        ("memo", memo, 120),
        ("cached_names", lambda: names(shared), 80),
        ("new_names", lambda: names(unique), 12),
        ("unicode", parse["unicode"], 3),
        ("stdlib", parse["stdlib"], 1),
        ("control", lambda: sum(range(20000)), 25),
    ]
    random.Random(seed).shuffle(cases)
    for _, fn, _ in cases:
        fn()
    times = {}
    for name, fn, count in cases:
        samples = timeit.repeat(fn, number=count, repeat=5, timer=time.process_time_ns)
        times[name] = round(statistics.median(samples) / count)
    return times


def measure():
    paths = dict(c="base/parse-c", prior="candidate/parse-previous",
                 zig="candidate/parse-new")
    orders = list(itertools.permutations(paths)) * 5
    random.Random(380).shuffle(orders)
    rows = []
    for seed, order in enumerate(orders):
        row = {}
        for label in order:
            exe = ".work/" + paths[label]
            row[label] = json.loads(subprocess.check_output([exe, __file__, str(seed)]))
        rows.append(row)
    return rows


if __name__ == "__main__":
    assert os.environ["PYTHONHASHSEED"] == "0"
    print(json.dumps(worker(int(sys.argv[1])) if len(sys.argv) > 1 else measure()))
