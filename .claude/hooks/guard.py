#!/usr/bin/env python3
"""PreToolUse guard for the factory.

Factory agents (the stage runner and the seats it starts) are confined: they write only in a
product clone, learnings/, or a temp dir, and everything that moves code or changes what runs
(push, pull requests, tags, releases, repo settings, the cluster, image pushes, the conductor's
scripts) is refused. They are recognised by the `agent_type` Claude Code puts in a subagent's
hook input.

The main session (the human, or the conductor following the factory skill) is not confined,
except that changes to a product clone or the fleet repo must go through the factory's scripts,
so nothing reaches GitHub or the cluster without its gate, its pull request, and its smoke test.

It is a brake, not a sandbox. Exit 2 blocks the tool call and hands stderr to the model.
"""
import json
import os
import re
import sys
from pathlib import Path

try:
    call = json.load(sys.stdin)
except Exception:
    sys.exit(0)

FACTORY_AGENTS = {"stage-runner", "reviewer", "cold-reader", "adversary", "security-architect"}
ROOT = Path(os.environ.get("CLAUDE_PROJECT_DIR") or Path(__file__).resolve().parents[2]).resolve()


def cfg(key: str, default: str) -> str:
    try:
        for line in (ROOT / "factory.toml").read_text().splitlines():
            m = re.match(rf'\s*{key}\s*=\s*"?([^"#]*)"?', line)
            if m:
                return m.group(1).strip()
    except OSError:
        pass
    return default


WORK = Path(os.path.expanduser(cfg("work_dir", "~/repos/factory-work"))).resolve()
FLEET = WORK / "_fleet"
tool = call.get("tool_name", "")
inp = call.get("tool_input") or {}
agent = call.get("agent_type") or ""
confined = agent in FACTORY_AGENTS


def deny(msg: str) -> None:
    print(f"factory guard: {msg}", file=sys.stderr)
    sys.exit(2)


def inside(path: Path, parent: Path) -> bool:
    try:
        path.relative_to(parent)
        return True
    except ValueError:
        return False


if tool in ("Edit", "Write", "NotebookEdit"):
    if not confined:
        sys.exit(0)
    raw = inp.get("file_path") or inp.get("notebook_path") or ""
    target = Path(raw).expanduser()
    target = (target if target.is_absolute() else Path(call.get("cwd") or os.getcwd()) / target).resolve()
    tmps = [Path("/tmp").resolve(), Path("/private/tmp").resolve(), Path(os.environ.get("TMPDIR", "/tmp")).resolve()]
    if inside(target, FLEET):
        deny("the fleet repo changes only through promote.sh and onboard.sh, run by the conductor.")
    if not (inside(target, WORK) or inside(target, ROOT / "learnings") or any(inside(target, t) for t in tmps)):
        deny(f"a factory agent writes only in a product clone under {WORK}, learnings/, or a temp dir. "
             f"Refused: {target}. Skill changes go to learnings/ as proposals for the human.")
    if target.name == "ledger" and target.parent.name == ".factory":
        deny("the ledger belongs to the conductor.")
    sys.exit(0)

if tool != "Bash":
    sys.exit(0)

cmd = inp.get("command", "")
GITPUSH = r"\bgit(\s+-[cC]\s+\S+|\s+--?[\w-]+(=\S+)?)*\s+push\b"

always = [
    (r"\bsudo\b", "sudo"),
    (r"\brm\s+-[a-zA-Z]*[rR][a-zA-Z]*\s+(-[a-zA-Z]+\s+)*[\"']?(/|~|\$HOME|\$\{HOME\})/?[\"']?(\s|$|\*)", "recursive delete of / or the home directory"),
    (r"\b(curl|wget)\b[^|;&]*\|\s*(sudo\s+)?(ba|z)?sh\b", "piping a download into a shell"),
    (GITPUSH + r"[^;&|]*(--force\b|-f\b)", "force push"),
    (r"\b(npm|pnpm|yarn|bun)\s+publish\b|\bcargo\s+publish\b|\btwine\s+upload\b|\bgem\s+push\b", "package publish"),
]
for pat, what in always:
    if re.search(pat, cmd, re.I):
        deny(f"{what} is never allowed here. Find another way, or stop and say why.")

SCRIPTS = r"\.claude/skills/(factory|platform)/scripts/(\w+)\.sh"
# Running a script: at the start of a command, or after bash/sh/exec. Reading or grepping one is fine.
RUNS = r"(?:^|[;&|(]\s*|\b(?:bash|sh|zsh|exec|source|\.)\s+)\S*" + SCRIPTS

if confined:
    for m in re.finditer(RUNS, cmd):
        if m.group(2) not in ("gate", "checkpoint"):
            deny(f"{m.group(2)}.sh belongs to the conductor. Commit on your branch and hand back; "
                 "the conductor lands, releases, and promotes.")
    rules = [
        (GITPUSH, "git push"),
        (r"\bgit\s+tag\b(?!\s+(-l|--list|--points-at|--contains)\b)", "creating or moving a tag"),
        (r"\bgit\s+remote\s+(add|remove|rm|set-url|rename)\b", "changing remotes"),
        (r"\bgh\s+pr\s+(create|merge|close|reopen|ready|edit|review)\b", "opening, editing, or merging a pull request"),
        (r"\bgh\s+(release|repo|ruleset|secret|variable|workflow|label)\s+(?!view\b|list\b|clone\b)\w", "releases, repo settings, secrets, labels, or workflows"),
        (r"\bgh\s+issue\s+(delete|transfer|lock|pin)\b", "deleting, transferring, or locking an issue"),
        (r"\bgh\s+api\b[^;&|]*(-X\s*|--method[\s=]+)(DELETE|PUT|PATCH|POST)\b", "writing through gh api (use gh issue commands)"),
        (r"\bkubectl\b[^;&|]*\b(apply|create|delete|replace|patch|scale|edit|annotate|label|rollout\s+(restart|undo)|drain|cordon)\b", "changing the cluster"),
        (r"\bflux\s+(reconcile|suspend|resume|create|delete|bootstrap|install|uninstall)\b", "driving Flux"),
        (r"\bhelm\s+(install|upgrade|uninstall|rollback)\b", "changing Helm releases"),
        (r"\bdocker\s+(push|login)\b", "pushing images"),
        (r"\b(pkill|killall)\b", "killing processes by name (stop only the PIDs you started: save $! and kill that)"),
        (r"\b(terraform|pulumi)\s+(apply|destroy|up)\b", "infrastructure changes"),
        (r"\b(vercel|netlify|flyctl|fly|wrangler|firebase|railway|heroku)\b[^;&|]*\b(deploy|publish|--prod|up)\b", "deploying"),
    ]
    for pat, what in rules:
        if re.search(pat, cmd, re.I):
            deny(f"{what} is not a factory agent's job. Commit on your branch and hand back to the conductor.")
    sys.exit(0)

# Main session: changes that reach GitHub or the cluster for a product or the fleet go through
# the scripts, which carry the gate, the pull request, and the smoke test.
if re.search(RUNS, cmd):
    sys.exit(0)
touches_factory = str(WORK) in cmd or str(WORK).replace(str(Path.home()), "~") in cmd \
    or inside(Path(call.get("cwd") or os.getcwd()).resolve(), WORK)
if touches_factory:
    rules = [
        (GITPUSH, "git push", "land.sh / release.sh"),
        (r"\bgh\s+pr\s+merge\b", "merging a pull request", "land.sh"),
        (r"\bgh\s+release\s+create\b", "creating a release", "release.sh final"),
        (r"\bgit\s+tag\s+-a\b", "tagging", "release.sh"),
    ]
    for pat, what, script in rules:
        if re.search(pat, cmd, re.I):
            deny(f"{what} for a factory product goes through {script}, which checks and records it.")
if re.search(r"\bkubectl\b[^;&|]*\b(apply|create|replace|patch)\b[^;&|]*-n\s+\S+-(dev|qa|prod)\b", cmd):
    deny("a factory environment changes only by promotion (platform/scripts/promote.sh), so Flux and git agree.")
sys.exit(0)
