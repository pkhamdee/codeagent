#!/usr/bin/env python3
"""tests/eval/run.py [runs] [--model <model>]     does the factory still build a ticket well?

Gives a real stage-runner, with the skills and guard in this working tree, one small fixed ticket on
a throwaway product (product/, ticket.md), against a fake GitHub. A run passes when the build gate
passes and so do tests the agent never saw (hidden_test.py). Appends a row to results.tsv.

Run it after changing a skill, a seat, or the model. It starts Claude and costs money: each run
stops at $10. Three runs is the least that says anything; a skill change should not lower the rate.
"""
import argparse
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
REPO = "eval--fake/tally"   # GitHub allows no such owner, so a stray real call reaches nobody
BRANCH = "issue/1-durations"


def sh(*cmd, **kw):
    return subprocess.run([str(c) for c in cmd], capture_output=True, text=True, **kw)


def git(clone, *args):
    r = sh("git", "-C", clone, "-c", "user.name=eval", "-c", "user.email=eval@localhost", *args)
    if r.returncode:
        sys.exit(f"git {' '.join(args)}: {r.stderr}")


def one(model):
    tmp = Path(tempfile.mkdtemp(prefix="factory-eval-")).resolve()
    root, fake, clone = tmp / "factory", tmp / "gh", tmp / "work" / "tally"
    # A copy of the factory, so the run uses these skills but writes nothing here.
    (root / "learnings").mkdir(parents=True)
    shutil.copytree(ROOT / ".claude", root / ".claude")
    for f in ("CLAUDE.md", "factory.toml"):
        shutil.copy(ROOT / f, root)
    (root / "factory.local.toml").write_text(f'work_dir = "{tmp}/work"\nbot_token_file = "{tmp}/none"\n')
    bare = fake / "remotes" / f"{REPO}.git"
    bare.mkdir(parents=True)
    (fake / "bin").mkdir()
    shutil.copy(ROOT / "tests/fakegh/gh", fake / "bin/gh")
    (fake / "db.json").write_text(json.dumps({"issues": [{
        "repo": REPO, "number": 1, "state": "OPEN", "title": "Hours, minutes and seconds", "labels": [],
        "body": (HERE / "ticket.md").read_text(), "comments": []}]}))
    shutil.copytree(HERE / "product", clone, ignore=shutil.ignore_patterns("__pycache__"))
    sh("git", "init", "-q", "--bare", bare)
    sh("git", "init", "-q", "-b", "main", clone)
    git(clone, "config", "user.name", "eval")
    git(clone, "config", "user.email", "eval@localhost")
    git(clone, "config", f"url.{fake}/remotes/.insteadOf", "https://github.com/")
    git(clone, "remote", "add", "origin", f"https://github.com/{REPO}.git")
    git(clone, "add", "-A")
    git(clone, "commit", "-qm", "walking skeleton")
    git(clone, "push", "-q", "-u", "origin", "main")
    git(clone, "remote", "set-head", "origin", "main")
    git(clone, "checkout", "-q", "-b", BRANCH)

    # A token that is not one: if the real gh were ever reached, GitHub would refuse it.
    env = dict(os.environ, FAKE=str(fake), GH_TOKEN="not-a-real-token", CLAUDE_PROJECT_DIR=str(root),
               PATH=f"{fake}/bin:{os.environ['PATH']}")
    prompt = f"""Product clone: {clone}
GitHub repository: {REPO}   (pass -R {REPO} to every gh command)
Branch: {BRANCH}   (checked out for you; commit here)
Stage: build, attempt 1 of 3
Ticket: #1 https://github.com/{REPO}/issues/1
Invoke the `build-ticket` skill and follow it to the end.
The conductor then checks this gate: gate.sh build"""
    cmd = ["claude", "-p", prompt, "--agent", "stage-runner", "--output-format", "json", "--permission-mode", "auto",
           "--permission-prompts", "none", "--max-budget-usd", "10", "--no-session-persistence",
           "--settings", json.dumps({"env": {"PATH": env["PATH"]}})]
    start = time.time()
    try:
        r = sh(*cmd, *(["--model", model] if model else []), cwd=root, env=env, timeout=3600)
        res = json.loads(r.stdout)
    except subprocess.TimeoutExpired:
        res = {"result": "timed out after an hour"}
    except ValueError:
        sys.exit(f"claude did not run: {r.stdout[-500:]}{r.stderr[-500:]}")
    gate = sh("bash", root / ".claude/skills/factory/scripts/gate.sh", "build", clone, BRANCH, "1", env=env)
    hidden = sh(sys.executable, HERE / "hidden_test.py", clone)
    out = {"pass": gate.returncode == 0 and hidden.returncode == 0, "minutes": (time.time() - start) / 60,
           "usd": res.get("total_cost_usd", 0), "models": sorted(res.get("modelUsage", {}))}
    print(f"{'PASS' if out['pass'] else 'FAIL'}  {out['minutes']:.0f} min  ${out['usd']:.2f}", flush=True)
    if out["pass"]:
        shutil.rmtree(tmp, ignore_errors=True)
    else:
        print(f"{gate.stdout[-1500:]}{gate.stderr[-500:]}{hidden.stdout[-1500:]}\nhand-back: {str(res.get('result'))[-1500:]}\nkept: {tmp}")
    return out


ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
ap.add_argument("runs", nargs="?", type=int, default=3)
ap.add_argument("--model")
a = ap.parse_args()
done = [one(a.model) for _ in range(a.runs)]
rev = sh("git", "-C", ROOT, "rev-parse", "--short", "HEAD").stdout.strip() + ("+edits" if sh("git", "-C", ROOT, "status", "--porcelain", "--", ".claude", "CLAUDE.md").stdout else "")
row = [time.strftime("%Y-%m-%d"), rev, " ".join(sorted({m for d in done for m in d["models"]})),
       f"{sum(d['pass'] for d in done)}/{len(done)}", f"{sum(d['minutes'] for d in done) / len(done):.1f}", f"{sum(d['usd'] for d in done) / len(done):.2f}"]
log = HERE / "results.tsv"
if not log.exists():
    log.write_text("date\tfactory\tmodels\tpassed\tminutes each\tusd each\n")
with log.open("a") as f:
    f.write("\t".join(row) + "\n")
print("\t".join(row))
sys.exit(0 if all(d["pass"] for d in done) else 1)
