"""Require equal official CPython test coverage, including skip identities."""
from collections import Counter
from pathlib import Path
import re
import sys
import xml.etree.ElementTree as ET


def results(folder, build):
    log = (folder / f"{build}.log").read_text()
    if not log.rstrip().endswith("Result: SUCCESS"):
        raise ValueError(f"{build} suite did not finish cleanly")
    progress = re.findall(
        r"\[\s*(\d+)/(\d+)\] (test\S+) (passed|skipped \(resource denied\)|skipped)", log
    )
    if not progress or len(progress) != int(progress[-1][1]):
        raise ValueError(f"incomplete progress log for {build}")
    files = Counter((name, status) for _, _, name, status in progress)
    cases = Counter()
    for case in ET.parse(folder / f"{build}.xml").iter("testcase"):
        status = "passed"
        for tag in ("skipped", "failure", "error"):
            if case.find(tag) is not None:
                status = tag
        # test_urlparse embeds the wrapper repr, including its per-process
        # address. Preserve the callable type, all inputs, outcomes and counts.
        name = case.attrib["name"]
        if name.startswith("test.test_urlparse.UrlParseTestCase."):
            name = re.sub(r"(<functools\._lru_cache_wrapper object) at 0x[0-9a-f]+>",
                          r"\1>", name)
        cases[case.get("classname"), name, status] += 1
    if not cases:
        raise ValueError("empty test report")
    totals = re.findall(r"^Total test.*$", log, re.M)
    if len(totals) != 2:
        raise ValueError("missing suite totals")
    return files, cases, Counter(totals)


if __name__ == "__main__":
    directory = Path(sys.argv[1])
    failed = False
    for label, original, candidate in zip(
        ("files", "JUnit cases", "summary lines"),
        results(directory, "base"), results(directory, "candidate"), strict=True
    ):
        print(label, original.total(), candidate.total())
        if original != candidate:
            print("Only in baseline", (original - candidate).most_common(10))
            print("Only in candidate", (candidate - original).most_common(10))
            failed = True
    sys.exit(int(failed))
