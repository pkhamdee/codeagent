#!/usr/bin/env python3
"""PreToolUse guard for factory runs.

Active only when the orchestrator started the session (FACTORY_RUN=1), so it never
gets in the way of a human working in this repo. It is a brake, not a sandbox: it
stops the common ways an unattended run reaches outside its own product repo.

Runs may read and write their product's GitHub issues. Everything that moves code on
GitHub (pushes, pull requests, merges, tags, releases, repo settings) belongs to the
orchestrator, so runs are refused those, and refused any other repository.

Exit 2 blocks the tool call and hands stderr to the model.
"""
import json
import os
import re
import sys
from pathlib import Path

if os.environ.get("FACTORY_RUN") != "1":
    sys.exit(0)

try:
    call = json.load(sys.stdin)
except Exception:
    sys.exit(0)

tool = call.get("tool_name", "")
inp = call.get("tool_input", {}) or {}
product = Path(os.environ.get("FACTORY_PRODUCT", "")).resolve()
root = Path(os.environ.get("FACTORY_ROOT", os.getcwd())).resolve()
repo = os.environ.get("FACTORY_REPO", "")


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
    raw = inp.get("file_path") or inp.get("notebook_path") or ""
    target = Path(raw).expanduser()
    target = (target if target.is_absolute() else Path.cwd() / target).resolve()
    allowed = [product, root / "learnings", Path("/tmp").resolve(), Path("/private/tmp").resolve(),
               Path(os.environ.get("TMPDIR", "/tmp")).resolve()]
    if not any(inside(target, a) for a in allowed):
        deny(f"this run may only write inside its product repo ({product}), learnings/, or a temp dir. "
             f"Refused: {target}. Skill changes go to learnings/ as proposals for the human.")
    if inside(target, product / ".factory") and target.name in ("state.json", "lock"):
        deny("state.json and lock belong to the orchestrator. Change the artifacts the gate reads instead.")
    sys.exit(0)

GITPUSH = r"\bgit(\s+-[cC]\s+\S+|\s+--?[\w-]+(=\S+)?)*\s+push\b"

if tool == "Bash":
    cmd = inp.get("command", "")
    always = [
        (r"\bsudo\b", "sudo"),
        (r"\brm\s+-[a-zA-Z]*[rR][a-zA-Z]*\s+(-[a-zA-Z]+\s+)*[\"']?(/|~|\$HOME|\$\{HOME\})/?[\"']?(\s|$|\*)", "recursive delete of / or the home directory"),
        (r"\b(curl|wget)\b[^|;&]*\|\s*(sudo\s+)?(ba|z)?sh\b", "piping a download into a shell"),
        (GITPUSH + r"[^;&|]*(--force|-f\b)", "force push"),
        (r"\bstate\.json\b.*(>|tee|sed -i|mv|rm)|(>|tee|mv|rm)[^;&|]*\bstate\.json\b", "writing the orchestrator's state.json"),
        (r"\b(terraform|pulumi)\s+(apply|destroy|up)\b", "infrastructure changes"),
        (r"\bkubectl\s+(apply|delete|create|replace|patch|scale)\b", "cluster changes"),
        (r"\bDROP\s+(DATABASE|SCHEMA)\b", "dropping a database"),
    ]
    orchestrator_only = [
        (GITPUSH, "git push"),
        (r"\bgit\s+(tag|remote)\b(?!\s+(-l|--list|-v|show|get-url)\b)", "creating tags or changing remotes"),
        (r"\bgh\s+pr\s+(create|merge|close|reopen|ready|edit)\b", "opening, editing, or merging a pull request"),
        (r"\bgh\s+(release|repo|ruleset|secret|variable|workflow)\s+(?!view\b|list\b|clone\b)\w", "releases, repo settings, secrets, or workflows on GitHub"),
        (r"\bgh\s+issue\s+(delete|transfer|lock)\b", "deleting, transferring, or locking an issue"),
        (r"\bgh\s+api\b[^;&|]*(-X\s*|--method[\s=]+)(DELETE|PUT|PATCH)\b", "gh api DELETE, PUT, or PATCH"),
        (r"\bgh\s+api\b[^;&|]*/(rulesets|branches|hooks|keys|collaborators|actions|environments|releases|git/refs)\b", "gh api on repo settings, refs, or releases"),
    ]
    publish = [
        (r"\b(npm|pnpm|yarn|bun)\s+publish\b", "package publish"),
        (r"\bcargo\s+publish\b|\btwine\s+upload\b|\bgem\s+push\b|\bdocker\s+push\b", "registry publish"),
        (r"\b(vercel|netlify|flyctl|fly|wrangler|firebase|railway|heroku)\b[^;&|]*\b(deploy|publish|--prod|up)\b", "deploy"),
    ]
    for pat, what in always + publish:
        if re.search(pat, cmd, re.I):
            deny(f"{what} is never allowed in a factory run. Find another way, or stop and write the "
                 f"reason into the decision log.")
    for pat, what in orchestrator_only:
        if re.search(pat, cmd, re.I):
            deny(f"{what} belongs to the orchestrator. Commit on your branch and exit: after the gate passes, "
                 f"bin/factory pushes the branch, opens and merges the pull request, and cuts the release.")
    if repo:
        for m in re.finditer(r"\bgh\b[^;&|]*?(?:-R|--repo)[\s=]+[\"']?([\w.-]+/[\w.-]+)", cmd):
            if m.group(1).lower() != repo.lower():
                deny(f"this run works only on {repo} (GH_REPO is already set to it). Refused: {m.group(1)}")
        for m in re.finditer(r"\bgh\s+api\b[^;&|]*?\brepos/([\w.-]+/[\w.-]+)", cmd):
            if m.group(1).lower() != repo.lower():
                deny(f"this run works only on {repo}. Refused gh api on {m.group(1)}")

sys.exit(0)
