"""Pair the C baseline, count-only control and full batch in fresh processes."""
import ctypes
import json
import random
import resource
import subprocess
import sys
import time
import timeit

CASES = ["cmp8", "cmp4096", "ncmp8", "ncmp4096", "decimal", "hex",
         "signed", "overflow", "version", "metadata"]


def worker(seed, path):
    fn = ctypes.CDLL(path).run_case
    fn.argtypes = ctypes.c_int, ctypes.c_ulong
    fn.restype = ctypes.c_ulong
    result = {}
    order = list(enumerate(CASES))
    random.Random(seed).shuffle(order)
    for idx, name in order:
        n = 3000 if name.endswith("4096") else 500000
        timer = timeit.Timer(lambda: fn(idx, n), timer=time.process_time_ns)
        result[name] = min(timer.repeat(3, 1)) / n
    # Public workload including import, parsing, iteration and arithmetic.
    timer = timeit.Timer("sum(map(int, rows))", 'rows = [str(i) for i in range(10000)]')
    result["sum_int"] = min(timer.repeat(3, 10)) * 1e8
    result["rss_kib"] = resource.getrusage(resource.RUSAGE_SELF).ru_maxrss
    return result


def collect(rounds, path):
    builds = {"base": ".work/base/python", "counts": ".work/candidate/python-counts",
              "candidate": ".work/candidate/python"}
    rows = []
    for i in range(rounds):
        row = {}
        order = list(builds)
        random.Random(i).shuffle(order)
        for key in order:
            exe = builds[key]
            start = time.perf_counter_ns()
            subprocess.run([exe, "-c", "pass"], check=True)
            elapsed = time.perf_counter_ns() - start
            data = subprocess.check_output([exe, __file__, "worker", str(i), path])
            row[key] = json.loads(data)
            row[key]["startup"] = elapsed
        rows.append(row)
    return rows


if __name__ == "__main__":
    if sys.argv[1] == "worker":
        print(json.dumps(worker(int(sys.argv[2]), sys.argv[3])))
    else:
        print(json.dumps(collect(int(sys.argv[1]), sys.argv[2]), sort_keys=True))
