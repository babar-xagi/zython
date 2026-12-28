import statistics
import unittest

from tools import probe


class ProbeTests(unittest.TestCase):
    def test_workload_results(self):
        cases = probe.workloads()
        self.assertEqual(len(cases), 7)
        for name, (fn, expected) in cases.items():
            with self.subTest(name=name):
                self.assertEqual(fn(), expected)
                self.assertEqual(fn(), expected)

    def test_report(self):
        result = probe.measure(probe.workloads()["int_loop"][0])
        samples = result["ns_per_call"]
        self.assertEqual(len(samples), 9)
        self.assertGreater(min(samples), 0)
        self.assertEqual(result["median_ns"], statistics.median(samples))

    def test_rejects_wrong_hash_seed(self):
        from unittest.mock import patch

        with patch.dict("os.environ", {"PYTHONHASHSEED": "1"}):
            with patch("sys.argv", ["probe"]), patch("sys.stderr"):
                with self.assertRaises(SystemExit) as error:
                    probe.main()
                self.assertEqual(error.exception.code, 2)
