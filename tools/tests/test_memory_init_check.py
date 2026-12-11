import sys
from pathlib import Path
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts"))
from memory_init_check import verify_mif, check_critical_warnings


class MifTest(unittest.TestCase):
    def check(self, entries, expected=(1, 2, 3, 4)):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "test.mif"
            path.write_text(
                "WIDTH=4; DEPTH=4096; ADDRESS_RADIX=UNS; DATA_RADIX=BIN; CONTENT BEGIN\n"
                + entries
                + "\nEND;"
            )
            return verify_mif(path, 4, 4, expected)

    def test_unused_declared_addresses(self):
        result = self.check("0:0001;1:0010;2:0011;3:0100;")
        self.assertEqual(result["truncated_entries"], 0)

    def test_actual_truncated_data_rejected(self):
        with self.assertRaises(RuntimeError):
            self.check("0:0001;1:0010;2:0011;3:0100;4095:1111;")

    def test_wrong_data_rejected(self):
        with self.assertRaises(RuntimeError):
            self.check("0:0001;1:0010;2:0011;3:1111;")

    def test_missing_address_rejected(self):
        with self.assertRaises(RuntimeError):
            self.check("0:0001;1:0010;2:0011;")

    def test_unrecognized_critical_rejected(self):
        with self.assertRaises(RuntimeError):
            check_critical_warnings(Path("."), "Critical Warning (999999): unexpected")


if __name__ == "__main__":
    unittest.main()
