"""Tests of linux_check.py."""
import tempfile
import unittest
from pathlib import Path

import linux_check as lc


class ProblemsTest(unittest.TestCase):
    def test_broken_link_and_credential_are_reported(self):
        with tempfile.TemporaryDirectory() as d:
            Path(d, "a.md").write_text("[x](missing.md) [y](https://example.org) [z](#top)")
            Path(d, "b.txt").write_text("AKIA" + "A" * 16)
            self.assertEqual(lc.problems(d, ["a.md", "b.txt", "deleted.md"]),
                             ["a.md: broken link missing.md", "b.txt: looks like a credential"])


class GateTest(unittest.TestCase):
    def needs(self, linux="success", mac="skipped"):
        return {"linux": {"result": linux}, "mac": {"result": mac}}

    def test_pull_request_is_green_without_macs(self):
        self.assertEqual(lc.gate(self.needs(), mac_run=False), [])

    def test_mac_run_needs_every_job(self):
        self.assertEqual(lc.gate(self.needs(mac="success"), mac_run=True), [])
        self.assertEqual(lc.gate(self.needs(), mac_run=True), ["mac: skipped"])

    def test_failed_or_cancelled_is_never_green(self):
        self.assertEqual(lc.gate(self.needs(linux="failure"), mac_run=False), ["linux: failure"])
        self.assertEqual(lc.gate(self.needs(mac="cancelled"), mac_run=False), ["mac: cancelled"])
        self.assertEqual(lc.gate({}, mac_run=False), ["linux: missing"])


if __name__ == "__main__":
    unittest.main()
