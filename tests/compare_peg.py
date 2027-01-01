"""Require identical CPU-enabled PEG generator outcomes, including case names."""
from collections import Counter
from pathlib import Path
import sys
from xml.etree import ElementTree


def cases(path):
    results = Counter()
    for case in ElementTree.parse(path).iter("testcase"):
        if case.find("failure") is not None or case.find("error") is not None:
            raise ValueError(f"failed PEG case in {path}")
        results[case.get("classname"), case.attrib["name"], case.find("skipped") is None] += 1
    if not results:
        raise ValueError(f"no PEG results in {path}")
    return results


if __name__ == "__main__":
    root = Path(sys.argv[1])
    expected = cases(root / "base-peg.xml")
    actual = cases(root / "candidate-peg.xml")
    if expected != actual:
        sys.exit(f"PEG mismatch {expected - actual} / {actual - expected}")
    print("Matching PEG cases", actual.total())
