"""Direct PEG parser workloads. See reports/input.md for reproduction."""
import json
import os
from pathlib import Path
import sys
from bench_frontend import FILES


def corpus():
    return {
        "stdlib": [Path(".work/cpython/Lib", f).read_bytes() for f in FILES],
        "repeat": [b"answer = left + right * left\n" * 1000],
        "unique": ["".join(f"value_{i} = input_{i}\n" for i in range(1500)).encode()],
        "unicode": ["\u03b1 = \u212a + \u4e2d\n".encode() * 1000],
        "strings": [b"a = 'abc' + f'x{v!r:>10}'\n" * 700],
    }


def jobs():
    from _parser_probe import parse
    def batch(inputs):
        for src in inputs:
            parse(src)
    return {key: lambda data=data: batch(data) for key, data in corpus().items()}


def profile(command):
    from _parser_probe import events
    from probe import sample
    results = {}
    for name, fn in jobs().items():
        fn()
        events()
        fn()
        if command == "counts":
            results[name] = dict(zip(("memo", "cache", "new", "hits", "nfkc"), events()))
        else:
            results[name] = sample(fn, 7, top=100)
        print(name, str(results[name])[:190], file=sys.stderr)
    return results


def worker(seed):
    from _parser_probe import names, memo
    from bench_frontend import workloads
    import random
    import resource
    import time
    import timeit

    repeated = tuple(f"item_{i % 10}".encode() for i in range(3000))
    distinct = tuple(f"item_{i}".encode() for i in range(3000))
    funcs = jobs()
    funcs.update(memo=memo, cached_names=lambda: names(repeated),
                 new_names=lambda: names(distinct))
    for name, fn in workloads().items():
        if name in ("full", "parse", "tokens", "control", "synthetic"):
            funcs[name] = fn
    order = list(funcs)
    random.Random(seed).shuffle(order)
    results = {}
    for name in order:
        fn = funcs[name]
        fn()
        count = dict(memo=150, cached_names=25, new_names=12, control=25,
                     synthetic=20, repeat=5, strings=4, unique=8, unicode=5).get(name, 1)
        results[name] = round(min(timeit.repeat(fn, number=count, repeat=3,
                                                timer=time.process_time_ns)) / count)
    results["rss_kib"] = resource.getrusage(resource.RUSAGE_SELF).ru_maxrss
    return results


def measure(rounds):
    import random
    import subprocess
    import time

    paths = dict(c="base/parse-c", prior="candidate/parse-previous",
                 zig="candidate/parse-new")
    rows = []
    for seed in range(rounds):
        row = {}
        labels = list(paths)
        random.Random(seed + 231).shuffle(labels)
        for label in labels:
            exe = ".work/" + paths[label]
            start = time.perf_counter_ns()
            subprocess.run([exe, "-c", "pass"], check=True)
            elapsed = time.perf_counter_ns() - start
            data = subprocess.check_output([exe, __file__, "child", str(seed)])
            row[label] = dict(json.loads(data), startup=elapsed)
        rows.append(row)
    return rows


if __name__ == "__main__":
    assert os.environ["PYTHONHASHSEED"] == "0"
    if sys.argv[1] in ("counts", "sample"):
        result = profile(sys.argv[1])
    elif sys.argv[1] == "child":
        result = worker(int(sys.argv[2]))
    else:
        result = measure(int(sys.argv[1]))
    print(json.dumps(result))
