import sys
from pathlib import Path
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts"))
from vhdl_layout import tokens, fingerprint, expand, finish


class LayoutTest(unittest.TestCase):
    def test_literals_and_comments(self):
        source = 'signal s:string := "then; -- <="; -- ordinary; then\nbegin s <= "a""b";end;'
        self.assertEqual(tokens(source), tokens(finish(expand(source))))
        self.assertIn('"then; -- <="', tokens(source))
        self.assertIn('"a""b"', tokens(source))

    def test_case_and_spacing(self):
        self.assertEqual(
            fingerprint("signal COUNT: integer:=2;"),
            fingerprint("SIGNAL count : INTEGER := 2; -- note"),
        )

    def test_values_and_characters_are_significant(self):
        self.assertNotEqual(fingerprint("x <= 'A';"), fingerprint("x <= 'a';"))
        self.assertNotEqual(fingerprint("x<=16;"), fingerprint("x<=17;"))
        self.assertNotEqual(fingerprint("x<=16;"), fingerprint("x<=1 6;"))
        self.assertNotEqual(fingerprint("x<=1e-3;"), fingerprint("x<=1e - 3;"))
        self.assertNotEqual(fingerprint('x<="A";'), fingerprint('x<="a";'))

    def test_pragmas_are_significant(self):
        self.assertNotEqual(fingerprint("-- synthesis translate_off\nx<=1;"), fingerprint("x<=1;"))

    def test_positional_maps_and_extended_identifiers(self):
        source = "u:entity work.e\nport map(\nclk,\nf(1),\n\\when\\\n);"
        result = finish(source)
        self.assertEqual(tokens(source), tokens(result))
        self.assertIn("\n  clk,", result)


if __name__ == "__main__":
    unittest.main()
