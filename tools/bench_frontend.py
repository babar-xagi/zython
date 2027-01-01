"""Profile real library files or compare three interpreters from the repo root."""
import ast
import collections
import io
import json
import os
from pathlib import Path
import random
import resource
import subprocess
import sys
import time
import timeit
import _tokenize

FILES = ("json/decoder.py", "dataclasses.py", "asyncio/base_events.py", "ast.py")
BUILDS = {"c": "base/python", "text": "candidate/python-text", "zig": "candidate/python"}


def workloads():
    files = [(name, Path(".work/cpython/Lib", name).read_bytes()) for name in FILES]
    trees = [(name, ast.parse(src, name)) for name, src in files]
    synthetic = "def f(x):\n" + "    x = (x + 1) * 2\n" * 100 + "    return x\n"

    def tokens():
        for _, src in files:
            it = _tokenize.TokenizerIter(io.BytesIO(src).readline, extra_tokens=True, encoding="utf-8")
            collections.deque(it, maxlen=0)

    def parse():
        for name, src in files:
            ast.parse(src, name)

    def compiler():
        for name, tree in trees:
            compile(tree, name, "exec")

    def full():
        for name, src in files:
            compile(src, name, "exec")

    return dict(tokens=tokens, parse=parse, compiler=compiler, full=full,
                synthetic=lambda: compile(synthetic, "bench", "exec"),
                control=lambda: sum(range(30000)))


def worker(seed):
    jobs = list(workloads().items())
    random.Random(seed).shuffle(jobs)
    row = {}
    for name, fn in jobs:
        fn()
        loops = {"synthetic": 60, "control": 40}.get(name, 1)
        row[name] = round(min(timeit.repeat(fn, timer=time.process_time_ns,
                                            number=loops, repeat=3)) / loops)
    row["rss_kib"] = resource.getrusage(resource.RUSAGE_SELF).ru_maxrss
    return row


def measure(rounds):
    runs = []
    for seed in range(rounds):
        row = {}
        builds = list(BUILDS.items())
        random.Random(seed).shuffle(builds)
        for label, path in builds:
            exe = ".work/" + path
            start = time.perf_counter_ns()
            subprocess.run([exe, "-c", "pass"], check=True)
            elapsed = time.perf_counter_ns() - start
            row[label] = json.loads(subprocess.check_output([exe, __file__, "child", str(seed)]))
            row[label]["startup"] = elapsed
        runs.append(row)
    return runs


if __name__ == "__main__":
    if os.environ.get("PYTHONHASHSEED") != "0":
        sys.exit("set PYTHONHASHSEED=0")
    if sys.argv[1] == "profile":
        from probe import sample
        results = {}
        for name, fn in list(workloads().items())[:4]:
            fn()
            results[name] = sample(fn, 10, top=40)
            print(name, results[name]["top"][:6], file=sys.stderr)
    elif sys.argv[1] == "child":
        results = worker(int(sys.argv[2]))
    else:
        results = measure(int(sys.argv[1]))
    print(json.dumps(results))
