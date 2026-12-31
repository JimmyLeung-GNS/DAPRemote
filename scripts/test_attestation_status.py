"""Offline checks for the public attestation denylist shipped with Companion."""
import json
from pathlib import Path
import unittest

try:
    from .import_attestation_status import compile_status
except ImportError:
    from import_attestation_status import compile_status


class AttestationStatus(unittest.TestCase):
    def test_normalize_both_unusable_states_and_sort(self):
        body = b'{"entries":{"00ab":{"status":"SUSPENDED"},"03":{"status":"REVOKED"}}}'
        self.assertEqual(compile_status(body, "2026-12-30"), "2026-12-30\n2\n3\nab\n")

    def test_reject_missing_unknown_or_ambiguous_data(self):
        for entries in ({}, [], {"z": {"status": "REVOKED"}}, {"02": {"status": "OK"}},
                        {"1": None}, {"2": {}}, {"0" * 65: {"status": "REVOKED"}},
                        {"1": {"status": "REVOKED"}, "01": {"status": "SUSPENDED"}}):
            with self.subTest(entries=entries), self.assertRaises(ValueError):
                compile_status(json.dumps({"entries": entries}).encode(), "2026-12-30")
        with self.assertRaises(ValueError):
            compile_status(b'{"entries":{"1":{"status":"REVOKED","status":"SUSPENDED"}}}', "2026-12-30")
        with self.assertRaises(ValueError):
            compile_status(b'{"entries":{"1":{"status":"REVOKED"}}}', "2026-13-01")

    def test_packaged_file_has_exactly_the_canonical_unique_serials(self):
        path = Path(__file__).resolve().parents[1] / "android/host-app/src/main/resources/dap-attestation-status.txt"
        data = path.read_text(encoding="ascii")
        date, count, *serials = data.splitlines()
        self.assertGreater(int(count), 0)
        entries = {serial: {"status": "REVOKED"} for serial in serials}
        self.assertEqual(compile_status(json.dumps({"entries": entries}).encode(), date), data)


if __name__ == "__main__":
    unittest.main()
