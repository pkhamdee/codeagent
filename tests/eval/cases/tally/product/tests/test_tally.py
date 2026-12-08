import subprocess
import sys
import unittest


def tally(text):
    return subprocess.run([sys.executable, "tally.py"], input=text, capture_output=True, text=True)


class Tally(unittest.TestCase):
    def test_minutes_are_added_up(self):
        self.assertEqual(tally("20m\n25m\n").stdout, "45m\n")
