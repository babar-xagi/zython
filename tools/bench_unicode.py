"""Run pinned to one CPU. 'profile' measures C first, 'pair' compares builds."""
import json
import os
import random
import resource
import subprocess
import sys
import time
import timeit


def cases(width):
    ch = chr(0x4e2d if width == 2 else 0x1f40d)
    unit = ch + "abcdefg"
    for name, n in (("same_length", 262144), ("1MiB", 1048576 // width)):
        text = unit * (n // 8)
        yield name, (lambda s=text: s.count(ch)), n // 8
    yield "absent", lambda: text.count(chr(ord(ch) + 1)), 0
    dense = ch * len(text)
    yield "dense", lambda: dense.count(ch), len(dense)
    yield "offset", lambda: text.count(ch, 1, -1), len(text) // 8 - 1
    yield "ascii", lambda: text.count("g"), len(text) // 8
    yield "multi", lambda: text.count(unit[:2]), len(text) // 8
    lines = (unit * 64 + "\n") * 512
    yield "lines", lambda: sum(s.count(ch) for s in lines.splitlines()), 32768
    for n in (15, 16, 31, 32, 33, 64, 256, 4096):
        yield str(n), (lambda s=ch*n: s.count(ch)), n


def measure(fn, expected):
    if fn() != expected:
        raise ValueError("incorrect count")
    timer = timeit.Timer(fn)
    loops = 1
    while timer.timeit(loops) < 0.003:
        loops *= 2
    return round(min(timer.repeat(3, loops)) * 1e9 / loops, 2)


def run(index):
    tasks = [(f"u{w*8}_{key}", fn, expected)
             for w in (2, 4) for key, fn, expected in cases(w)]
    random.Random(index).shuffle(tasks)
    data = {name: measure(fn, expected) for name, fn, expected in tasks}
    data["rss_kib"] = resource.getrusage(resource.RUSAGE_SELF).ru_maxrss
    return data


def main():
    mode = sys.argv[1]
    if mode == "child":
        return run(int(sys.argv[2]))
    if mode == "profile":
        import probe
        timings = [run(i) for i in range(9)]
        samples = {str(w): probe.sample(next(cases(w))[1], 2) for w in (2, 4)}
        return dict(timings=timings, samples=samples)
    if mode != "pair":
        raise ValueError("use profile or pair N")
    pairs = []
    for i in range(int(sys.argv[2])):
        pair = {}
        for name in ("base", "candidate")[::(-1 if i % 2 else 1)]:
            exe = f".work/{name}/python"
            start = time.perf_counter_ns()
            subprocess.run([exe, "-c", "pass"], check=True)
            elapsed = time.perf_counter_ns() - start
            pair[name] = json.loads(subprocess.check_output([exe, __file__, "child", str(i)]))
            pair[name]["startup_ns"] = elapsed
        pairs.append(pair)
    return pairs


if __name__ == "__main__":
    if os.getenv("PYTHONHASHSEED") != "0":
        sys.exit("Set PYTHONHASHSEED=0")
    print(json.dumps(main(), sort_keys=True))
