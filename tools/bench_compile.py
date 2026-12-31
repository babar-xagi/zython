"""Isolate the mixed benchmark's compile case with alternate link inputs."""
import json
from pathlib import Path
import random
import subprocess
import sys
import time
import timeit


def link_variants():
    build = Path(".work/candidate")
    parser = ["Parser/peg_api.o", "Parser/token.o", "Parser/tokenizer/source.o"]
    arena = ["Python/pyarena.o"]
    for name, objects in [("plain", []), ("parser", parser), ("arena", arena),
                          ("both", parser + arena)]:
        subprocess.run(["gcc", "-Wl,-E", "Programs/python.o", *objects,
                        "libpython3.16.a", "-ldl", "-lm", "-o", name],
                       cwd=build, check=True)


def worker():
    code = "def f(x):\n" + "    x = (x + 1) * 2\n" * 100 + "    return x\n"

    def run():
        compile(code, "bench", "exec")

    return min(timeit.repeat(run, repeat=5, number=35, timer=time.process_time_ns)) / 35000


def measure():
    paths = ["base/python", "candidate/python-core", "candidate/python",
             "candidate/plain", "candidate/parser", "candidate/arena", "candidate/both"]
    runs = []
    for i in range(15):
        random.Random(i).shuffle(paths)
        runs.append({name: float(subprocess.check_output([".work/" + name, __file__, "child"]))
                     for name in paths})
    return runs


if __name__ == "__main__":
    if sys.argv[1:] == ["child"]:
        print(worker())
    else:
        link_variants()
        print(json.dumps(measure(), sort_keys=True))
