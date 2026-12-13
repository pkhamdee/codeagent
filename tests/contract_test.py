#!/usr/bin/env python3
"""The factory's parts must agree with each other: python3 tests/contract_test.py

The conductor's stage table (.claude/skills/factory/SKILL.md) is the declaration, as a blueprint is
in the Open Factory Spec. Everything that repeats it is checked against it here, so a stage changed
in one place and not another fails CI instead of a run:

- gate.sh has a case for every stage the table gives a gate, and no other; its header lists them.
- Every skill and seat the table names exists.
- Every skill and seat has its row in docs/SKILL-MAP.md.
- The guard confines every agent in .claude/agents, and the seats it lets a runner start are the
  ones stage-runner.md names.
- factory.toml declares every setting the scripts read, and every key the example local file sets.
- Every rubric in scorers/ is well formed, names a stage in the table, and has a unique name.

Prints one line per disagreement and exits 1, or exits 0 silently.
"""
import importlib.util
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SK = ROOT / ".claude" / "skills"
AG = ROOT / ".claude" / "agents"
problems = []


def code(p):
    """A script's text without its comment lines."""
    return "\n".join(l for l in p.read_text().splitlines() if not l.lstrip().startswith("#"))


def bad(msg):
    problems.append(msg)


def read(p):
    return (ROOT / p).read_text()


# ---- the stage table
rows = []
lines = read(".claude/skills/factory/SKILL.md").splitlines()
start = next((i for i, l in enumerate(lines) if l.startswith("| Stage | Skill | Branch | Gate")), None)
if start is None:
    bad("factory/SKILL.md: no stage table ('| Stage | Skill | Branch | Gate ...')")
else:
    for l in lines[start + 2:]:
        if not l.startswith("|"):
            break
        cells = [c.strip() for c in l.strip("|").split("|")]
        rows.append({"stage": cells[0].split()[0], "skill": cells[1], "gate": cells[3]})
stages = {r["stage"] for r in rows}
gated = {r["stage"] for r in rows if r["gate"] and not r["gate"].startswith("(") and r["gate"] != "none"}

# ---- gate.sh
gate = read(".claude/skills/factory/scripts/gate.sh")
m = re.search(r'^case "\$stage" in\n(.*?)^esac', gate, re.S | re.M)
cases = set(re.findall(r"^([a-z][a-z-]*)\)", m.group(1), re.M)) if m else set()
if not m:
    bad('gate.sh: no top-level `case "$stage" in`')
for s in sorted(gated - cases):
    bad(f"stage table gives '{s}' a gate, but gate.sh has no case for it")
for s in sorted(cases - gated):
    bad(f"gate.sh has a case '{s}' that the stage table gives no gate")
hm = re.search(r"^# Stages: (.*)$", gate, re.M)
if not hm or set(hm.group(1).split()) != cases:
    bad(f"gate.sh header '# Stages:' should list exactly: {' '.join(sorted(cases))}")

# ---- skills and seats exist, and are mapped
skill_map = read("docs/SKILL-MAP.md")
for r in rows:
    names = re.findall(r"`([\w-]+)`", r["skill"])
    if not names:
        bad(f"stage table: '{r['stage']}' names no skill")
    for n in names:
        if r["skill"].startswith("seat"):
            if not (AG / f"{n}.md").is_file():
                bad(f"stage table: '{r['stage']}' names seat '{n}', but .claude/agents/{n}.md does not exist")
        elif not (SK / n / "SKILL.md").is_file():
            bad(f"stage table: '{r['stage']}' names skill '{n}', but .claude/skills/{n}/SKILL.md does not exist")
for d in sorted(SK.iterdir()):
    if (d / "SKILL.md").is_file() and f"| `{d.name}` |" not in skill_map:
        bad(f"docs/SKILL-MAP.md has no row for skill '{d.name}'")
agents = sorted(p.stem for p in AG.glob("*.md"))
for a in agents:
    if f"| `{a}` |" not in skill_map:
        bad(f"docs/SKILL-MAP.md has no row for seat '{a}'")

# ---- the guard confines every factory agent; runners start only the named seats
guard = read(".claude/hooks/guard.py")


def guard_set(name):
    gm = re.search(rf"^{name} = \{{(.*?)\}}", guard, re.M)
    return set(re.findall(r'"([\w-]+)"', gm.group(1))) if gm else set()


confined, seats = guard_set("FACTORY_AGENTS"), guard_set("SEATS")
for a in agents:
    if a not in confined:
        bad(f"guard.py FACTORY_AGENTS lacks '{a}': that agent would run unconfined")
runner = read(".claude/agents/stage-runner.md")
rm = re.search(r"You may start the factory's seats \(([^)]*)\)", runner)
named = set(re.findall(r"`([\w-]+)`", rm.group(1))) if rm else set()
if named != seats:
    bad(f"stage-runner.md names seats {sorted(named)}, guard.py SEATS allows {sorted(seats)}")

# ---- settings
declared = set(re.findall(r"^\s*([A-Za-z0-9_-]+)\s*=", read("factory.toml"), re.M))
used = set()
for p in list(SK.glob("*/scripts/*.sh")) + [p for p in (ROOT / "bin").glob("*") if p.is_file()]:
    used |= {(k, p) for k in re.findall(r"\bcfg ([a-z_]+)\b", code(p))}
for p in list(SK.glob("*/scripts/*.py")) + list((ROOT / ".claude" / "hooks").glob("*.py")):
    used |= {(k, p) for k in re.findall(r"\bcfg\(\"([a-z_]+)\"", code(p))}
for k, p in sorted(used):
    if k not in declared:
        bad(f"{p.relative_to(ROOT)} reads setting '{k}', which factory.toml does not declare")
ex = ROOT / "factory.local.toml.example"
if ex.is_file():
    for k in re.findall(r"^\s*([A-Za-z0-9_-]+)\s*=", ex.read_text(), re.M):
        if k not in declared and not k.startswith("x-"):
            bad(f"factory.local.toml.example sets '{k}', which factory.toml does not declare")

# ---- scorers
spec = importlib.util.spec_from_file_location("score", SK / "retro" / "scripts" / "score.py")
score = importlib.util.module_from_spec(spec)
spec.loader.exec_module(score)
seen = {}
for p in sorted((ROOT / "scorers").glob("*.md")):
    try:
        meta, _ = score.parse(p)
    except ValueError as e:
        bad(f"scorers/{p.name}: {e}")
        continue
    if meta["stage"] not in stages:
        bad(f"scorers/{p.name}: stage '{meta['stage']}' is not in the stage table")
    if meta["name"] in seen:
        bad(f"scorers/{p.name}: name '{meta['name']}' is also used by scorers/{seen[meta['name']]}")
    seen[meta["name"]] = p.name

for line in problems:
    print(line)
sys.exit(1 if problems else 0)
