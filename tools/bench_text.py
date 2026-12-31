"""Run on one idle CPU. Timings are ns per call, RSS is KiB."""
import json
import os
import random
import resource
import subprocess
import sys
import time
import timeit


def cases():
    for width, ch in ((1, "x"), (2, chr(0x4e2d)), (4, chr(0x1f40d))):
        n = 1048576 // width
        fill = chr(ord(ch) + 1) * (n - 1)
        for position, text in (("early", ch + fill), ("late", fill + ch),
                               ("miss", fill), ("dense", ch * n)):
            yield f"replace{width}_{position}", lambda s=text, c=ch: s.replace(c, "ab", 1)
    for n in (16, 64, 4096, 1048576):
        yield f"hex{n}", (bytes(range(256)) * (1 + n // 256))[:n].hex
    raw = bytes(range(256)) * 16
    yield "hex_groups", lambda: raw.hex(":", 4)
    yield "hex_pairs", lambda: raw.hex(":", 1)
    import _suggestions
    names = [f"long_method_name_{i}" for i in range(100)]
    yield "suggest", lambda: _suggestions._generate_suggestions(names, "long_method_nam_17")
    code = "def f(x):\n" + "    x = (x + 1) * 2\n" * 100 + "    return x\n"
    yield "ast", lambda: compile(code, "bench", "exec", 1024)
    yield "compile", lambda: compile(code, "bench", "exec")
    yield "compile_short", lambda: compile("x = 1 + 2", "bench", "exec")
    yield "count", lambda: raw.count(10)


def worker(index):
    tasks = list(cases())
    random.Random(index).shuffle(tasks)
    data = {}
    for key, fn in tasks:
        timer = timeit.Timer(fn, timer=time.process_time_ns)
        loops = 1
        while timer.timeit(loops) < 2_000_000:
            loops *= 2
        data[key] = min(timer.repeat(3, loops)) / loops
    data["rss_kib"] = resource.getrusage(resource.RUSAGE_SELF).ru_maxrss
    return data


def collect(rounds):
    builds = {"base": ".work/base/python", "core": ".work/candidate/python-core",
              "candidate": ".work/candidate/python"}
    rows = []
    for i in range(rounds):
        row = {}
        order = list(builds)
        random.Random(i).shuffle(order)
        for name in order:
            exe = builds[name]
            start = time.perf_counter_ns()
            subprocess.run([exe, "-c", "pass"], check=True)
            elapsed = time.perf_counter_ns() - start
            row[name] = json.loads(subprocess.check_output([exe, __file__, "child", str(i)]))
            row[name]["startup"] = elapsed
        rows.append(row)
    return rows


if __name__ == "__main__":
    if os.getenv("PYTHONHASHSEED") != "0":
        sys.exit("Set PYTHONHASHSEED=0")
    if sys.argv[1] == "child":
        print(json.dumps(worker(int(sys.argv[2]))))
    elif sys.argv[1] == "profile":
        print(json.dumps([worker(i) for i in range(7)]))
    else:
        print(json.dumps(collect(int(sys.argv[1]))))
