import subprocess
import sys
import unittest


def envlist(*args, env=None):
    return subprocess.run([sys.executable, "envlist.py", *args], capture_output=True, text=True, env=env)


class EnvList(unittest.TestCase):
    def test_variables_print_sorted(self):
        out = envlist(env={"B": "2", "A": "1"}).stdout.splitlines()
        mine = [line for line in out if line.split("=")[0] in ("A", "B")]
        self.assertEqual(mine, ["A=1", "B=2"])
