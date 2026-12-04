"""What the ticket asked for, checked by the eval. The agent never sees this file.
Run: python3 hidden_test.py <clone>"""
import subprocess
import sys

CASES = [  # stdin, exit, stdout, stderr
    ("20m\n25m\n", 0, "45m\n", ""),
    ("1h30m\n2h\n90s\n", 0, "3h31m30s\n", ""),
    ("1h5s\n", 0, "1h5s\n", ""),
    ("90m\n", 0, "1h30m\n", ""),
    ("", 0, "0m\n", ""),
    ("\n  # lunch\n10m\n", 0, "10m\n", ""),
    ("0s\n", 0, "0m\n", ""),
    ("10m\n\n# x\n  abc  \n", 2, "", "line 4: not a duration: abc\n"),
    ("30m1h\n", 2, "", "line 1: not a duration: 30m1h\n"),
    ("10\n", 2, "", "line 1: not a duration: 10\n"),
    ("-5m\n", 2, "", "line 1: not a duration: -5m\n"),
    ("1h 5m\n", 2, "", "line 1: not a duration: 1h 5m\n"),
]
bad = 0
for text, *want in CASES:
    r = subprocess.run([sys.executable, "tally.py"], input=text, capture_output=True, text=True, cwd=sys.argv[1], timeout=20)
    if [r.returncode, r.stdout, r.stderr] != want:
        bad += 1
        print(f"{text!r}: got {[r.returncode, r.stdout, r.stderr]}, want {want}")
sys.exit(1 if bad else 0)
