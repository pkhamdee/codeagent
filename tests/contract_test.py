#!/usr/bin/env python3
"""The factory's parts must agree with each other: python3 tests/contract_test.py

factory.yaml is the declaration: its blueprint names every stage, the worker that runs it, its
prompt file, its gate and its human checkpoints, in the Open Factory Spec's format. Everything that
repeats it is checked against it here, so a stage changed in one place and not another fails CI
instead of a run. This test needs only Python's standard library (tests/spec_test.py validates the
same files against the spec's JSON Schemas, where PyYAML and jsonschema are installed).

- The blueprint: one foreman drives it, every stage's worker and prompt file exist, every transition
  names a stage, every stage can reach `end`, and no stage file is left without a stage.
- gate.sh has a case for every stage the blueprint gives a gate, and no other; its header lists them.
- Every skill a stage file invokes exists, and every skill and worker has its row in docs/SKILL-MAP.md.
- .claude/agents is what bin/sync-agents writes from workers/, and .claude/skills is a link to skills/.
- The guard confines every worker but the foreman, and the seats it lets a runner start are the
  ones the stage-runner names.
- factory.toml declares every setting the scripts read, and every key the example local file sets.
- Every scorer is well formed, names stages of the blueprint, and has a unique name.
- Every benchmark suite names a stage, and its task list matches its task files one to one.

Prints one line per disagreement and exits 1, or exits 0 silently.
"""
import importlib.util
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SK = ROOT / "skills"
AG = ROOT / ".claude" / "agents"
WK = ROOT / "workers"
sys.path.insert(0, str(SK / "factory" / "scripts"))
import yamlite  # noqa: E402
problems = []


def code(p):
    """A script's text without its comment lines."""
    return "\n".join(l for l in p.read_text().splitlines() if not l.lstrip().startswith("#"))


def bad(msg):
    problems.append(msg)


def read(p):
    return (ROOT / p).read_text()


# ---- the blueprint
def load(rel, front=False):
    try:
        text = read(rel)
        return yamlite.frontmatter(text)[0] if front else yamlite.load(text)
    except (OSError, ValueError) as e:
        bad(f"{rel}: {e}")
        return {}


factory = load("factory.yaml") or {}
bp = factory.get("blueprint") or {}
table = bp.get("stages") or {}
if not table:
    bad("factory.yaml: no blueprint.stages")
stages = set(table)
workers = {p.parent.name: load(f"workers/{p.parent.name}/worker.md", front=True) for p in sorted(WK.glob("*/worker.md"))}
foremen = sorted(n for n, m in workers.items() if m.get("workerRole") == "foreman")
if len(foremen) != 1:
    bad(f"workers/: exactly one worker has workerRole: foreman, found {foremen or 'none'}")
elif bp.get("worker") != foremen[0]:
    bad(f"factory.yaml: blueprint.worker is '{bp.get('worker')}', but the foreman is '{foremen[0]}'")


def edges(to):
    return [to] if isinstance(to, str) else [e.get("stage") for e in to or []]


stage_skill = {}
for name, st in table.items():
    if name in ("start", "end", "foreman") or "/" in name:
        bad(f"factory.yaml: '{name}' is not a usable stage name")
    if st.get("worker") not in workers:
        bad(f"factory.yaml: stage '{name}' names worker '{st.get('worker')}', but workers/{st.get('worker')}/worker.md does not exist")
    pf = (st.get("prompt") or {}).get("file") if isinstance(st.get("prompt"), dict) else None
    if pf != f"stages/{name}.md":
        bad(f"factory.yaml: stage '{name}' should have prompt.file stages/{name}.md")
    elif not (ROOT / pf).is_file():
        bad(f"factory.yaml: stage '{name}' names {pf}, which does not exist")
    else:
        stage_skill[name] = re.findall(r"[Ii]nvokes? the `([\w-]+)` skill", read(pf))
        want = (st.get("x-codeagent") or {}).get("gate")
        if want and "The conductor then checks this gate: " not in read(pf):
            bad(f"{pf}: the stage has a gate, so its last line is 'The conductor then checks this gate: ...'")
    for t in edges(st.get("to")):
        if t != "end" and t not in stages:
            bad(f"factory.yaml: stage '{name}' goes to '{t}', which is not a stage")
    whens = " ".join(e.get("when") or "" for e in st.get("to") or [] if isinstance(e, dict)) if isinstance(st.get("to"), list) else ""
    for g in st.get("gates") or {}:
        if g not in whens:
            bad(f"factory.yaml: no transition of stage '{name}' reads the answer of its gate '{g}'")
for t in edges((bp.get("start") or {}).get("to")):
    if t not in stages:
        bad(f"factory.yaml: blueprint.start goes to '{t}', which is not a stage")
reach = {"end"}
while True:
    more = {n for n, st in table.items() if n not in reach and reach & set(edges(st.get("to")))}
    if not more:
        break
    reach |= more
for n in sorted(stages - reach):
    bad(f"factory.yaml: stage '{n}' cannot reach 'end'")
for f in sorted((ROOT / "stages").glob("*.md")):
    if f.stem not in stages:
        bad(f"stages/{f.name}: no stage '{f.stem}' in factory.yaml")
gated = {n for n, st in table.items() if (st.get("x-codeagent") or {}).get("gate")}
for n in sorted(gated):
    if table[n]["x-codeagent"]["gate"] != n:
        bad(f"factory.yaml: stage '{n}' names gate '{table[n]['x-codeagent']['gate']}'; a stage's gate is the gate.sh case of the same name")

# ---- gate.sh
gate = read("skills/factory/scripts/gate.sh")
m = re.search(r'^case "\$stage" in\n(.*?)^esac', gate, re.S | re.M)
cases = set(re.findall(r"^([a-z][a-z-]*)\)", m.group(1), re.M)) if m else set()
if not m:
    bad('gate.sh: no top-level `case "$stage" in`')
for s in sorted(gated - cases):
    bad(f"factory.yaml gives stage '{s}' a gate, but gate.sh has no case for it")
for s in sorted(cases - gated):
    bad(f"gate.sh has a case '{s}' that factory.yaml gives no gate")
hm = re.search(r"^# Stages: (.*)$", gate, re.M)
if not hm or set(hm.group(1).split()) != cases:
    bad(f"gate.sh header '# Stages:' should list exactly: {' '.join(sorted(cases))}")

# ---- skills and workers exist, and are mapped
skill_map = read("docs/SKILL-MAP.md")
for name, st in table.items():
    if st.get("worker") in foremen:
        continue
    if not stage_skill.get(name):
        bad(f"stages/{name}.md names no skill ('Invoke the `<skill>` skill')")
    for n in stage_skill.get(name, []):
        if not (SK / n / "SKILL.md").is_file():
            bad(f"stages/{name}.md names skill '{n}', but skills/{n}/SKILL.md does not exist")
for d in sorted(SK.iterdir()):
    if (d / "SKILL.md").is_file() and f"| `{d.name}` |" not in skill_map:
        bad(f"docs/SKILL-MAP.md has no row for skill '{d.name}'")
agents = sorted(p.stem for p in AG.glob("*.md"))
for a in sorted(set(agents) | set(workers)):
    if f"| `{a}` |" not in skill_map:
        bad(f"docs/SKILL-MAP.md has no row for worker '{a}'")

# ---- what Claude Code loads is what the factory declares
link = ROOT / ".claude" / "skills"
if not link.is_symlink() or link.resolve() != SK.resolve():
    bad(".claude/skills must be a link to ../skills: Claude Code loads skills only from .claude/skills")
sync = subprocess.run([sys.executable, str(ROOT / "bin" / "sync-agents"), "--check"], capture_output=True, text=True)
if sync.returncode:
    for line in (sync.stdout + sync.stderr).strip().splitlines():
        bad(line)

# ---- the guard confines every factory agent; runners start only the named seats
guard = read(".claude/hooks/guard.py")


def guard_set(name):
    gm = re.search(rf"^{name} = \{{(.*?)\}}", guard, re.M)
    return set(re.findall(r'"([\w-]+)"', gm.group(1))) if gm else set()


confined, seats = guard_set("FACTORY_AGENTS"), guard_set("SEATS")
for a in agents:
    if a not in confined:
        bad(f"guard.py FACTORY_AGENTS lacks '{a}': that agent would run unconfined")
runner = read("workers/stage-runner/worker.md")
rm = re.search(r"You may start the factory's seats \(([^)]*)\)", runner)
named = set(re.findall(r"`([\w-]+)`", rm.group(1))) if rm else set()
if named != seats:
    bad(f"workers/stage-runner/worker.md names seats {sorted(named)}, guard.py SEATS allows {sorted(seats)}")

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
for p in sorted((ROOT / "scorers").glob("*/scorer.md")):
    rel = f"scorers/{p.parent.name}/scorer.md"
    try:
        meta, _ = score.parse(p)
    except ValueError as e:
        bad(f"{rel}: {e}")
        continue
    for st in meta["stages"]:
        if st not in stages:
            bad(f"{rel}: stage '{st}' is not in the blueprint")
    if meta["name"] in seen:
        bad(f"{rel}: name '{meta['name']}' is also used by {seen[meta['name']]}")
    seen[meta["name"]] = rel
for p in sorted((ROOT / "scorers").glob("*.md")):
    bad(f"scorers/{p.name}: a scorer is scorers/<slug>/scorer.md")

# ---- benchmarks
names = {}
for sp in sorted((ROOT / "benchmarks").glob("*/suite.yaml")):
    rel = f"benchmarks/{sp.parent.name}"
    suite = load(f"{rel}/suite.yaml") or {}
    if suite.get("name") in names:
        bad(f"{rel}/suite.yaml: name '{suite.get('name')}' is also used by {names[suite.get('name')]}")
    names[suite.get("name")] = rel
    if suite.get("stage") not in stages:
        bad(f"{rel}/suite.yaml: stage '{suite.get('stage')}' is not in the blueprint")
    listed, files = suite.get("tasks") or [], sorted(t.stem for t in (sp.parent / "tasks").glob("*.yaml"))
    for t in sorted(set(listed) - set(files)):
        bad(f"{rel}/suite.yaml lists task '{t}', but tasks/{t}.yaml does not exist")
    for t in sorted(set(files) - set(listed)):
        bad(f"{rel}/tasks/{t}.yaml is not listed in suite.yaml")
    for t in sorted(set(files) & set(listed)):
        task = load(f"{rel}/tasks/{t}.yaml") or {}
        for k in ("title", "prompt", "successCriteria"):
            if not task.get(k):
                bad(f"{rel}/tasks/{t}.yaml: missing '{k}'")
        seed = sp.parent / str((task.get("x-codeagent") or {}).get("seed"))
        if not (seed / "product").is_dir() or not (seed / "hidden_test.py").is_file():
            bad(f"{rel}/tasks/{t}.yaml: x-codeagent.seed must name a folder with product/ and hidden_test.py")

for line in problems:
    print(line)
sys.exit(1 if problems else 0)
