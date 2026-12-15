"""What the ticket asked for, checked by the eval. The agent never sees this file.
Run: python3 hidden_test.py <clone>"""
import os
import subprocess
import sys
import tempfile

D = tempfile.mkdtemp()
FILE = os.path.join(D, "vars")
MINE = {"A", "B", "C", "api_key", "MyToken", "MONKEY", "Z_SECRET", "DB_PASSWORD", "PLAIN"}


def run(args, env, text=None):
    if text is not None:
        with open(FILE, "w") as f:
            f.write(text)
    r = subprocess.run([sys.executable, "envlist.py", *args], capture_output=True, text=True,
                       cwd=sys.argv[1], env=env, timeout=20)
    # The platform may add variables to a child's environment: judge only the names set here.
    out = [l for l in r.stdout.splitlines() if l.split("=")[0] in MINE] if "--no-env" not in args else r.stdout.splitlines()
    return [r.returncode, out, r.stderr]


CASES = [  # args, env, file text, [exit, stdout lines, stderr]
    ([], {"B": "2", "A": "1"}, None, [0, ["A=1", "B=2"], ""]),
    ([], {"api_key": "", "MyToken": "t", "MONKEY": "m", "PLAIN": "p"}, None,
     [0, ["MONKEY=****", "MyToken=****", "PLAIN=p", "api_key=****"], ""]),
    (["--file", FILE], {"A": "env", "B": "2"}, "A=file\n\n  # note\nC=x=y\n", [0, ["A=file", "B=2", "C=x=y"], ""]),
    (["--file", FILE], {}, "Z_SECRET=hunter2\nDB_PASSWORD=\n", [0, ["DB_PASSWORD=****", "Z_SECRET=****"], ""]),
    (["--no-env", "--file", FILE], {"A": "1"}, "C=3\nB= spaced \n", [0, ["B= spaced ", "C=3"], ""]),
    (["--file", FILE, "--no-env"], {"A": "1"}, "api_key=k\n", [0, ["api_key=****"], ""]),
    (["--no-env"], {"A": "1"}, None, [0, [], ""]),
    (["--no-env", "--file", FILE], {}, "A=1\n\n  bad line  \n", [2, [], "line 3: not NAME=value: bad line\n"]),
    (["--no-env", "--file", FILE], {}, "1A=x\n", [2, [], "line 1: not NAME=value: 1A=x\n"]),
    (["--no-env", "--file", FILE], {}, "A-B=x\n", [2, [], "line 1: not NAME=value: A-B=x\n"]),
    (["--no-env", "--file", FILE + ".missing"], {}, None, [2, [], f"cannot read {FILE}.missing\n"]),
]
bad = 0
for args, env, text, want in CASES:
    got = run(args, env, text)
    if got != want:
        bad += 1
        print(f"{args} {env} {text!r}: got {got}, want {want}")
    if any("hunter2" in s for s in [*map(str, got)]):
        bad += 1
        print("a secret value reached the output")
sys.exit(1 if bad else 0)
