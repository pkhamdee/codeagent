#!/usr/bin/env python3
"""PreToolUse guard for factory runs.

Active only when the orchestrator started the session (FACTORY_RUN=1), so it never
gets in the way of a human working in this repo. It is a brake, not a sandbox: it
stops the common ways an unattended run reaches outside its own product repo.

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
may_publish = os.environ.get("FACTORY_ALLOW_PUBLISH") == "1"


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
    publish = [
        (GITPUSH, "git push"),
        (r"\bgh\s+(release\s+create|repo\s+create|pr\s+merge|repo\s+delete)\b", "GitHub release or repo change"),
        (r"\b(npm|pnpm|yarn|bun)\s+publish\b", "package publish"),
        (r"\bcargo\s+publish\b|\btwine\s+upload\b|\bgem\s+push\b|\bdocker\s+push\b", "registry publish"),
        (r"\b(vercel|netlify|flyctl|fly|wrangler|firebase|railway|heroku)\b[^;&|]*\b(deploy|publish|--prod|up)\b", "deploy"),
    ]
    for pat, what in always:
        if re.search(pat, cmd, re.I):
            deny(f"{what} is never allowed in a factory run. Find another way, or stop and write the "
                 f"reason into the decision log.")
    if not may_publish:
        for pat, what in publish:
            if re.search(pat, cmd, re.I):
                deny(f"{what} reaches outside this machine. It is allowed only in the ship stage of an idea "
                     f"whose file says `release: github`. Finish the local release and say in RELEASE.md what "
                     f"the human must publish.")

sys.exit(0)
