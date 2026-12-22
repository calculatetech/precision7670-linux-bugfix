import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


GENERATOR = Path(__file__).resolve().parents[1] / "patch-dsdt.py"


def fix_checksum(data):
    data[9] = 0
    data[9] = -sum(data) % 256


class PatchDsdtTest(unittest.TestCase):
    def setUp(self):
        self.data = bytearray(485715)
        self.data[:9] = b"DSDT" + len(self.data).to_bytes(4, "little") + b"\x02"
        self.data[10:28] = b"DELL  Dell Inc\x02\x00\x00\x00"
        self.data[100:108] = b"\x15\\TPTS\x08\x01"
        self.data[200:220] = b"\x93DTFS\x01\xa0\x0d[\x12TPTS\x00TPTSh"
        self.data[-4:] = b"keep"
        fix_checksum(self.data)

    def generate(self, data, success=True):
        with tempfile.TemporaryDirectory() as directory:
            source = Path(directory) / "input"
            output = Path(directory) / "output"
            source.write_bytes(data)
            result = subprocess.run(
                [sys.executable, GENERATOR, source, output], capture_output=True
            )
            if success:
                self.assertEqual(result.returncode, 0, result.stderr)
                return output.read_bytes()
            self.assertNotEqual(result.returncode, 0)
            self.assertFalse(output.exists())

    def test_exact_edits_and_reinstall(self):
        expected = self.data.copy()
        for offset in (102, 210, 215):
            expected[offset:offset + 4] = b"ZTPS"
        expected[24] = 7
        fix_checksum(expected)
        patched = self.generate(self.data)
        self.assertEqual(patched, expected)
        self.assertEqual(self.generate(patched), patched)

        malformed = bytearray(patched)
        malformed[214] = 1
        fix_checksum(malformed)
        self.generate(malformed, success=False)

    def test_reject_incomplete_extra_or_invalid_input(self):
        for offset, value, valid_checksum in (
            (0, b"X", True),
            (4, b"\x00", True),
            (10, b"X", True),
            (215, b"X", True),
            (300, b"TPTS", True),
            (300, b"ZTPS", True),
            (24, b"\x03", True),
            (8, b"\x01", True),
            (36, b"\x01", False),
        ):
            with self.subTest(offset=offset, value=value):
                modified = self.data.copy()
                modified[offset:offset + len(value)] = value
                if valid_checksum:
                    fix_checksum(modified)
                self.generate(modified, success=False)
        truncated = self.data[:-1]
        truncated[4:8] = len(truncated).to_bytes(4, "little")
        fix_checksum(truncated)
        self.generate(truncated, success=False)


if __name__ == "__main__":
    unittest.main()
