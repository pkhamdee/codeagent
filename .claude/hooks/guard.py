#!/usr/bin/env python3
"""PreToolUse guard for the factory.

Factory agents (the stage runner and the seats it starts) are confined: they write only in a
product clone, learnings/, or a temp dir, and everything that moves code or changes what runs
(push, pull requests, tags, releases, repo settings, the cluster, image pushes, the conductor's
scripts) is refused. So is anything that could pass for the human's approval (commenting on or
reviewing a pull request), any repository that is not a factory product, any handling of
tokens or credentials, skipping the product's git hooks, a container that can reach the whole
machine, and any write to the factory's own files. They are recognised by the `agent_type`
Claude Code puts in a subagent's hook input, and they may start only the factory's seats, so a
nested agent of another type cannot slip out of these rules.

The main session (the human, or the conductor following the factory skill) is not confined,
except that changes to a product clone or the fleet repo must go through the factory's scripts,
so nothing reaches GitHub or the cluster without its gate, its pull request, and its smoke test.

It is a brake, not a sandbox. Exit 2 blocks the tool call and hands stderr to the model.
"""
import json
import os
import re
import sys
import time
from pathlib import Path

def _crashed(kind, err, tb):
    """Exit 1 is 'hook error, run the tool anyway'. A guard that crashes must refuse instead: a rule
    that raised once let every command it was meant to judge through (found in the hello-word run)."""
    print(f"factory guard: internal error ({kind.__name__}: {err}), so this call is refused. "
          "Tell the human: the guard needs fixing; this is not a ruling on the command.", file=sys.stderr)
    os._exit(2)


sys.excepthook = _crashed

try:
    call = json.load(sys.stdin)
except Exception:
    sys.exit(0)

FACTORY_AGENTS = {"stage-runner", "reviewer", "cold-reader", "adversary", "security-architect", "scorer"}
SEATS = {"reviewer", "cold-reader", "adversary", "scorer"}
MARK = "🤖 codeagent"
ROOT = Path(os.environ.get("CLAUDE_PROJECT_DIR") or Path(__file__).resolve().parents[2]).resolve()


def cfg(key: str, default: str) -> str:
    for name in ("factory.local.toml", "factory.toml"):
        try:
            for line in (ROOT / name).read_text().splitlines():
                m = re.match(rf'\s*{key}\s*=\s*"?([^"#]*)"?', line)
                if m and m.group(1).strip():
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


def deny(msg: str, matched: str = "") -> None:
    """Refuse, and say what matched, so a refusal can be diagnosed instead of guessed at."""
    hit = f" [matched: {matched.strip()[:80]!r}]" if matched and matched.strip() else ""
    print(f"factory guard: {msg}{hit}", file=sys.stderr)
    sys.exit(2)


def inside(path: Path, parent: Path) -> bool:
    try:
        path.relative_to(parent)
        return True
    except ValueError:
        return False


def product_repos() -> set:
    """owner/name of every product clone under the work dir (not the fleet)."""
    out = set()
    try:
        for d in WORK.iterdir():
            cfgf = d / ".git" / "config"
            if d.name == "_fleet" or not cfgf.exists():
                continue
            m = re.search(r"url\s*=\s*\S*github\.com[:/]([\w.-]+/[\w.-]+?)(?:\.git)?\s*$", cfgf.read_text(), re.M)
            if m:
                out.add(m.group(1).lower())
    except OSError:
        pass
    return out


if tool in ("Agent", "Task"):
    want = inp.get("subagent_type") or "general-purpose"
    if confined and want not in SEATS:
        deny(f"a factory agent may start only the seats {sorted(SEATS)}, not '{want}'. "
             "Do the work yourself, or hand back to the conductor.")
    sys.exit(0)

# Where this machine keeps credentials. No factory agent reads them, with any tool.
HOME = Path.home()
SECRET_DIRS = (".ssh", ".aws", ".kube", ".gnupg", ".docker", ".netrc", ".git-credentials", ".npmrc", ".pypirc",
               ".config/gh", ".config/codeagent", ".claude/.credentials.json", "Library/Keychains")
if tool in ("Read", "Grep", "Glob"):
    raw = inp.get("file_path") or inp.get("path") or ""
    if confined and raw:
        target = Path(raw).expanduser()
        target = (target if target.is_absolute() else Path(call.get("cwd") or os.getcwd()) / target).resolve()
        secrets = [(HOME / d).resolve() for d in SECRET_DIRS] + [Path(os.path.expanduser(cfg("bot_token_file", "~/.config/codeagent/bot-token"))).resolve()]
        # A search from above a credential directory reads it too.
        if any(inside(target, s) or (tool == "Grep" and inside(s, target)) for s in secrets):
            deny(f"a factory agent never reads credentials. Refused: {target}")
    sys.exit(0)

if tool in ("Edit", "Write", "NotebookEdit"):
    # Delegating checkpoint approval (approve.sh) is the human's own edit, in any session.
    if Path(inp.get("file_path") or "").name == "factory.local.toml" and \
            "delegate_checkpoints" in (inp.get("content") or "") + (inp.get("new_string") or ""):
        deny("delegate_checkpoints in factory.local.toml is set by the human, in their own editor: it lets the factory merge a product's checkpoints.")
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
    (r"\bFACTORY_LOCAL_TOML=", "pointing the factory at other machine settings (they hold delegate_checkpoints, which only the human sets)"),
    (r"\bFACTORY_UNREVIEWED=", "skipping the factory's own review check (the human sets it when starting Claude Code)"),
    (r"\b(npm|pnpm|yarn|bun)\s+publish\b|\bcargo\s+publish\b|\btwine\s+upload\b|\bgem\s+push\b", "package publish"),
]
# Only a write to that file counts: a commit message, a grep, or a note that names both is not one.
if "delegate_checkpoints" in cmd and re.search(
        r">>?\s*[\"']?\S*factory\.local\.toml|\b(tee|sed\s+-i\S*|cp|mv|ln|dd|truncate|python3?|perl|awk|ed)\b[^;&|]*factory\.local\.toml", cmd):
    deny("delegate_checkpoints in factory.local.toml is set by the human, in their own editor: it lets the factory merge a product's checkpoints.")
for pat, what in always:
    if m := re.search(pat, cmd, re.I):
        deny(f"{what} is never allowed here. Find another way, or stop and say why.", m.group(0))


def statements(src: str) -> str:
    """The command as the confined rules read it: each unquoted line end becomes ';', so a pattern
    cannot join one command to the next, and a continued line is one line. Text in a heredoc is
    still read, except a document: `cat > x.md <<'E'` that the same command does not run."""
    out, docs, i, quote, start = [], [], 0, "", 0
    while i < len(src):
        c = src[i]
        if quote:
            if c == "\\" and quote != "'":
                out.append(src[i:i + 2]); i += 2; continue
            if c == quote[-1]:
                quote = ""
        elif c == "\\":
            out.append("" if src[i + 1:i + 2] == "\n" else src[i:i + 2]); i += 2; continue
        elif c in "'\"":
            quote = "$'" if c == "'" and src[i - 1:i] == "$" else c
        elif c == "#" and (i == 0 or src[i - 1] in " \t\n;&|("):
            end = src.find("\n", i); end = len(src) if end < 0 else end
            out.append(src[i:end]); i = end; continue
        elif src.startswith("<<<", i):
            out.append("<<<"); i += 3; continue
        elif c == "<" and (m := re.compile(r"<<-?[ \t]*(['\"]?)([\w-]+)\1").match(src, i)):
            line = src[start:src.find("\n", i)] if "\n" in src[i:] else src[start:]
            d = re.search(r"(?:^|[;&|])\s*cat\s*>>?\s*[\"']?([^\s;&|<>\"'()]+\.(?:md|tsv|csv|txt|json|ya?ml|html|log))[\"']?\s*<<-?\s*(['\"])[\w-]+\2\s*$", line)
            run = d and re.search(rf"(?:\b(?:bash|sh|zsh|source)|(?:^|[\s;&|])\.)\s+(?:-\S+\s+)*\S*{re.escape(os.path.basename(d.group(1)))}", src)
            docs.append((m.group(2), bool(d) and not run)); out.append(m.group(0)); i = m.end(); continue
        elif c == "\n":
            i += 1
            for word, document in docs:
                end = re.compile(rf"^\t*{re.escape(word)}$", re.M).search(src, i)
                if end:
                    out.append("" if document else " ; " + statements(src[i:end.start()])); i = end.end()
            docs, start = [], i
            out.append(" ; "); continue
        out.append(c); i += 1
    return "".join(out)


EXECUTES = re.compile(r"(?:\b(?:bash|sh|zsh|dash|ksh|python3?|node|perl|ruby)\s+(?:-\S+\s+)*-c|\beval|\bssh\s+(?:-\S+\s+)*\S+|\bxargs(?:\s+-\S+)*|\bwatch(?:\s+-\S+)*)\s*$")


def unquoted(src: str) -> str:
    """The command without its quoted prose, for the rules that match command words. A quoted
    string that runs stays in: the argument of `bash -c`, `eval`, `ssh host` and the like, and any
    `$(...)` or backtick inside double quotes. Paths are not read from here: a quoted path is real."""
    out, i = [], 0
    for m in re.finditer(r"'[^']*'|\"(?:\\.|[^\"\\])*\"", src):
        out.append(src[i:m.start()])
        s = m.group(0)
        if EXECUTES.search(src[:m.start()]):
            out.append(s[1:-1])
        elif s[0] == '"':
            out.append(" ".join(re.findall(r"\$\((?:[^()]|\([^()]*\))*\)|`[^`]*`|\$\{?\w+", s)) or "''")
        else:
            out.append("''")
        i = m.end()
    return "".join(out) + src[i:]


# The scripts live in skills/; .claude/skills is a link to it, so either path runs the same file.
SCRIPTS = r"(?:\.claude/)?skills/(factory|platform)/scripts/(\w+)\.sh"
WRITES = r"(>>?|\btee\b|\bsed\s+-i|\brm\b|\bmv\b|\bcp\b|\bchmod\b|\bln\b|\btruncate\b|\bdd\b)"
FACTORY_FILES = ("skills", "workers", "stages", "factory.yaml")   # at the factory root, beside .claude/


def factory_write(cmd: str) -> str:
    """The first path this command would write inside the factory's own definition, or "".
    Only what a command writes counts: a redirect's target, the destination of cp or ln, every
    argument of rm, mv, chmod, truncate, tee and sed -i. Reading a skill or copying a template out
    is fine. A relative path is read from the last literal `cd` before it, else from the agent's
    cwd, so a product's own workers/ or skills/ folder is not mistaken for the factory's."""
    here = Path(call.get("cwd") or os.getcwd())
    cds = [(m.start(), m.group(1)) for m in re.finditer(r"(?:^|[;&|(]\s*)cd\s+[\"']?([^\s\"';&|)]+)", cmd)]
    tok = r"[^\s\"';&|()<>]+"
    for st in re.finditer(r"[^;&|]+", cmd):
        text, found = st.group(0), []
        found += [(m.start(1), m.group(1)) for m in re.finditer(rf">>?\s*[\"']?({tok})", text)]
        found += [(m.start(1), m.group(1)) for m in re.finditer(rf"\bof=[\"']?({tok})", text)] if re.search(r"\bdd\b", text) else []
        if v := re.search(r"(?:^|[\s(])(rm|mv|chmod|truncate|tee|sed\s+-i\S*|cp|ln)\s", text):
            args = [(m.start(), m.group(0)) for m in re.finditer(tok, re.sub(r">>?\s*\S+", lambda x: " " * len(x.group(0)), text))
                    if m.start() >= v.end() and not m.group(0).startswith("-")]
            found += args[-1:] if v.group(1) in ("cp", "ln") else args
        for at, raw in found:
            if not re.search(r"(?:^|/)(?:skills|workers|stages)(?:/|$)|(?:^|/)factory\.yaml$", raw):
                continue
            base = here
            for pos, d in cds:
                if pos < st.start() + at:
                    d = None if "$" in d or "`" in d else Path(os.path.expanduser(d))
                    base = d if d is None or d.is_absolute() else (base / d if base else None)
            target = Path(os.path.expanduser(raw))
            if "$" in raw or "`" in raw or (not target.is_absolute() and base is None):
                continue
            target = Path(os.path.normpath(str(target if target.is_absolute() else base / target)))
            for cand in (target, target.resolve()):
                if any(inside(cand, ROOT / f) for f in FACTORY_FILES):
                    return raw
    return ""

# Running a script: at the start of a command, or after bash/sh/exec. Reading or grepping one is fine.
RUNS = r"(?:^|[;&|(]\s*|\b(?:bash|sh|zsh|exec|source|\.)\s+)\S*" + SCRIPTS

if confined:
    raw_cmd, cmd = cmd, statements(cmd)
    bare = unquoted(cmd)   # command words only: a message or a decision row that mentions a command is not the command
    if m := (re.search(r"\bgit\b[^;&|]*(\s--no-verify\b|\bcommit\b[^;&|]*\s-[a-zA-Z]*n[a-zA-Z]*\b)", bare) or re.search(
            r"\bgit\b[^;&|]*core\.hookspath[\"']?(\s*=|\s+(?![\"']?\.githooks\b)[\"']?[^\s;&|)>])|\bgit\b[^;&|]*--unset\S*\s+core\.hookspath", cmd, re.I)):
        deny("the product's git hooks (its secret scan) are never skipped. Fix what the hook reports.", m.group(0))
    home = r"(?:~|\$HOME|\$\{HOME\}|/Users/[^/\s:\"']+|/home/[^/\s:\"']+|/root)"
    names = "|".join(re.escape(d) for d in SECRET_DIRS)
    if m := (re.search(rf"{home}[\"']?/({names})(?![\w-])|(?:^|[\s\"'=@<])\.(ssh|aws|kube|gnupg)/", cmd) or re.search(
            r"\bkubectl\b[^;&|]*(\b(get|describe)\b[^;&|]*\ssecrets?\b|\bconfig\s+view\b[^;&|]*--raw)", bare)):
        deny("a factory agent never reads credentials.", m.group(0))
    host = rf"[\"']?(?:/|{home}/?|/(?:Users|home|etc|var|private|root)/?|[^\s:,]*docker\.sock)[\"']?"
    if m := re.search(rf"\bdocker\b[^;&|]*\s(--privileged\b|--(pid|ipc|userns|uts)[=\s]+host\b|--cap-add[=\s]+(ALL|SYS_ADMIN)\b"
                      rf"|(-v|--volume)[=\s]*{host}:|--mount[=\s]+\S*(source|src)={host}(,|\s|$))", cmd):
        deny("a container gets no access to the whole machine. Mount only the product clone.", m.group(0))
    for m in re.finditer(RUNS, cmd):
        if m.group(2) not in ("gate", "checkpoint", "where", "risk", "sast", "manifests"):   # each only reads, or checks
            deny(f"{m.group(2)}.sh belongs to the conductor. Commit on your branch and hand back; "
                 "the conductor lands, releases, and promotes.", m.group(0))
    # A clean environment that keeps the real HOME, or that runs gh or git, lets gh fall back to the
    # human's stored credentials instead of the factory's identity. One without them is a test.
    for m in re.finditer(r"\benv\s+(?:-\S+\s+)*-i\b[^;&|]*", bare):
        if re.search(r"\bHOME=(?!/tmp/|/private/tmp/|\$TMPDIR|\$\{TMPDIR|" + re.escape(str(WORK)) + r"/)|\b(gh|git)\b", m.group(0)):
            deny("handling GitHub tokens or credentials is not a factory agent's job. A clean environment "
                 "for a test may set HOME only to a temp dir or the product clone, and may not run gh or git.", m.group(0))
    # Paths are read from the full text (a quoted path is real); command words from the text without quoted prose.
    paths = [
        (r"bot-token|\.config/gh\b", "handling GitHub tokens or credentials"),
        (WRITES + r"[^;&|]*(\.claude/|factory\.toml|\.factory/ledger|\.factory/lock)",
         "writing the factory's own files (skills, hooks, settings, ledger)"),
    ]
    for pat, what in paths:
        if m := re.search(pat, cmd, re.I):
            deny(f"{what} is not a factory agent's job. Commit on your branch and hand back to the conductor.", m.group(0))
    if hit := factory_write(cmd):
        deny("writing the factory's own files (skills, workers, stages, factory.yaml) is not a factory agent's job. "
             "Skill changes go to learnings/ as proposals for the human.", hit)
    rules = [
        (GITPUSH, "git push"),
        (r"\bgh\s+pr\s+(comment|review)\b", "commenting on or reviewing a pull request (that is how the human answers a checkpoint)"),
        (r"\b(GH_TOKEN|GITHUB_TOKEN|GH_ENTERPRISE_TOKEN)\b|\bgh\s+auth\b|\bsecurity\s+find-|\bgit\s+credential\b",
         "handling GitHub tokens or credentials"),
        # Listing is fine wherever the flag sits (`git tag --sort=-v:refname -l 'v*'`, or a bare `git tag`):
        # ship-release picks the next version from it, and hello-word's ship run was refused for it.
        (r"\bgit\s+tag\b(?!\s*($|[;&|)]))(?![^;&|]*\s(-l|--list|--points-at|--contains|--merged|--no-merged)\b(?![^;&|]*\s(-d|--delete|-f|--force|-a|-s|-m)\b))", "creating or moving a tag"),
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
        if m := re.search(pat, bare, re.I):
            deny(f"{what} is not a factory agent's job. Commit on your branch and hand back to the conductor.", m.group(0))
    # What an agent writes on GitHub carries the marker, so the human can tell it was the factory.
    if re.search(r"\bgh\s+issue\s+(create|comment|edit)\b", bare) and re.search(r"--body(-file)?\b|\s-[bF]\s", cmd):
        text = raw_cmd
        # The body may come from a file: --body-file <f>, or --body "$(cat <f>)". A relative path is the
        # agent's, so read it from the agent's cwd, not the hook's (bangkok-weather-lite's runners were
        # refused a marked body file for that).
        m = (re.search(r"(?:--body-file|-F)[\s=]+[\"']?([^\s\"';&|]+)", cmd)
             or re.search(r"--body[\s=]+\"\$\(\s*cat\s+[\"']?([^\s\"')]+)[\"']?\s*\)\"", raw_cmd))
        if m and m.group(1) != "-":
            f = Path(os.path.expanduser(m.group(1)))
            if not f.is_absolute():
                # ... or from the last literal `cd <dir>` before it in the same command (hello-word #6
                # was refused twice for `cd <clone> && gh issue edit --body-file .factory/out/x.md`).
                base = Path(call.get("cwd") or os.getcwd())
                for d in re.findall(r"(?:^|[;&|(]\s*)cd\s+[\"']?([^\s\"';&|)]+)", cmd[:m.start()]):
                    if "$" not in d and "`" not in d:
                        base = base / os.path.expanduser(d)
                f = base / f
            try:
                text = f.read_text()[:500]
                # A body file from an earlier run is someone else's ticket (hello-world #22 to #24 went
                # out with bangkok-weather's text: a fixed /tmp name, and a write that never landed).
                if time.time() - f.stat().st_mtime > 3600:
                    deny(f"{f} was last written over an hour ago, so it is not this run's text. Write the body again (a heredoc in <clone>/.factory/out/ overwrites), read it back, then post it.")
            except OSError:
                text = ""
        if MARK not in text:
            deny(f"start every issue body and comment you write with '{MARK}:' so the human can tell it was the factory, not them.")
    # GitHub: only the factory's product repositories, always named with -R.
    if re.search(r"\bgh\s+(issue|pr|run|api|release|repo|search|label|workflow)\b", bare):
        allowed = product_repos()
        named = [next(g for g in m.groups() if g).lower() for m in re.finditer(
            r"(?:-R|--repo)[\s=]+[\"']?([\w.-]+/[\w.-]+)|\brepos/([\w.-]+/[\w.-]+)|\bgh\s+repo\s+(?:clone|view)\s+[\"']?([\w.-]+/[\w.-]+)", cmd)]
        if not named:
            deny("name the product repository on every gh command: -R <owner/repo>.")
        for r in named:
            if r not in allowed:
                deny(f"a factory agent works only on factory products ({', '.join(sorted(allowed)) or 'none'}). Refused: {r}")
    sys.exit(0)

# Main session: changes that reach GitHub or the cluster for a product or the fleet go through
# the scripts, which carry the gate, the pull request, and the smoke test.
if re.search(RUNS, cmd):
    sys.exit(0)
touches_factory = str(WORK) in cmd or str(WORK).replace(str(Path.home()), "~") in cmd \
    or inside(Path(call.get("cwd") or os.getcwd()).resolve(), WORK)
if re.search(r"\bgh\s+pr\s+merge\b|\bgh\s+api\b[^;&|]*/pulls/\d+/merge\b", cmd):
    deny("merging a pull request here goes through land.sh (it waits for CI and never merges a checkpoint). "
         "A checkpoint pull request is merged by the human, on GitHub, "
         "or by approve.sh for a product the human listed in delegate_checkpoints.")
if touches_factory:
    rules = [
        (GITPUSH, "git push", "land.sh / release.sh"),
        (r"\bgh\s+release\s+create\b", "creating a release", "release.sh final"),
        (r"\bgit\s+tag\s+-a\b", "tagging", "release.sh"),
    ]
    for pat, what, script in rules:
        if re.search(pat, cmd, re.I):
            deny(f"{what} for a factory product goes through {script}, which checks and records it.")
if re.search(r"\bkubectl\b[^;&|]*\b(apply|create|replace|patch)\b[^;&|]*-n\s+\S+-(dev|qa|prod)\b", cmd):
    deny("a factory environment changes only by promotion (platform/scripts/promote.sh), so Flux and git agree.")
sys.exit(0)
