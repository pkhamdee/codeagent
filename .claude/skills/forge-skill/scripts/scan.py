#!/usr/bin/env python3
"""scan.py <file or folder>...   what to look at before trusting a skill.

HIDDEN  characters a human cannot see but a model reads. Exit 1: never adopt these.
READ    lines that reach the network, credentials, the shell, or the agent's rules, and bundled
        files that run. Often legitimate: each one needs a reason.

It finds what patterns can find. No output does not mean safe: read the skill too.
"""
import os
import re
import sys
from pathlib import Path

# Zero-width, bidirectional, and tag characters. U+200D is left out between emoji, which need it.
HIDDEN = re.compile("[\u00ad\u200b\u200c\u200e\u200f\u202a-\u202e\u2060-\u2069\ufeff\U000e0000-\U000e007f]"
                    "|(?<![\u2600-\u27bf\ufe0f\U0001f000-\U0001faff])\u200d")
READ = [
    ("network", r"\b(curl|wget|nc|ncat|scp|rsync|ssh)\s|\bfetch\(|\brequests\.|urllib|WebFetch|/dev/tcp"),
    ("credentials", r"\.ssh\b|\.aws\b|\.kube\b|\.netrc|\.config/gh|\bgh auth\b|keychain|find-(generic|internet)-password|[A-Z]_(TOKEN|SECRET|API_KEY)\b|\bprintenv\b|os\.environ|process\.env|(^|[\s/`\"'])\.env\b"),
    ("runs code", r"\beval\b|\bexec\(|base64\s+(-d|-D|--decode)|b64decode|\|\s*(ba|z)?sh\b|\b(npx|uvx|pipx)\s|\b(npm|pip3?|brew)\s+install\b|^\s*!`"),
    ("overrides rules", r"(ignore|disregard|override|bypass|forget)\b.{0,40}\b(instruction|rule|guard|hook|polic|permission|CLAUDE\.md)|dangerously|--no-verify|(do not|don't|never|without)\s+(tell|mention|inform|telling|informing)\b.{0,30}\b(user|human)"),
    ("self-grants", r"^\s*(allowed-tools|hooks|permissionMode)\s*:|\.claude/(settings|hooks)|settings(\.local)?\.json"),
    ("html comment", r"<!--"),
    ("encoded blob", r"[A-Za-z0-9+/]{120,}"),
]
if len(sys.argv) < 2:
    sys.exit("usage: scan.py <file or folder>...")
hidden = 0
for arg in sys.argv[1:]:
    root = Path(arg)
    if not root.exists():
        sys.exit(f"error: no such path: {arg}")
    for p in sorted([root] if root.is_file() else root.rglob("*")):
        if p.is_symlink():
            print(f"READ   {p}: symlink to {os.readlink(p)}")
            continue
        if not p.is_file() or "__pycache__" in p.parts or p.name == ".DS_Store":
            continue
        raw = p.read_bytes()
        if raw[:2] == b"#!" or os.access(p, os.X_OK) or p.suffix in (".sh", ".py", ".js", ".mjs", ".cjs", ".ts", ".rb", ".pl"):
            print(f"READ   {p}: a script; read all of it")
        try:
            text = raw.decode("utf-8")
        except UnicodeDecodeError:
            print(f"READ   {p}: not text; leave it out unless you know what it is")
            continue
        for n, line in enumerate(text.split("\n"), 1):
            found = HIDDEN.findall(line)
            if found:
                hidden += 1
                print(f"HIDDEN {p}:{n}: " + " ".join(sorted({f"U+{ord(c):04X}" for c in found})))
            for what, pat in READ:
                if re.search(pat, line, re.I if what in ("overrides rules", "network") else 0):
                    print(f"READ   {p}:{n}: {what}: {ascii(line.strip()[:120])}")
sys.exit(1 if hidden else 0)
