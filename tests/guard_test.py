"""Feed the factory guard simulated PreToolUse inputs and check allow (0) / deny (2).

Run: python3 tests/guard_test.py   (a temp work dir holds one fake product clone, o/x)
"""
import json, os, subprocess, sys, tempfile
from pathlib import Path

ROOT = str(Path(__file__).resolve().parents[1])
TMP = Path(tempfile.mkdtemp(prefix="guard-")).resolve()
W = str(TMP / "work")
HOME = str(Path.home())
(Path(W) / "x" / ".git").mkdir(parents=True)
(Path(W) / "x" / ".git" / "config").write_text('[remote "origin"]\n\turl = https://github.com/o/x.git\n')
(Path(W) / "_fleet" / ".git").mkdir(parents=True)
(Path(W) / "_fleet" / ".git" / "config").write_text('[remote "origin"]\n\turl = https://github.com/o/fleet.git\n')
# The guard reads work_dir from factory.toml under CLAUDE_PROJECT_DIR: give it a project that points at TMP.
PROJ = TMP / "proj"; PROJ.mkdir()
(PROJ / "factory.toml").write_text(f'work_dir = "{W}"\n')
(PROJ / "learnings").mkdir()
MARKED = TMP / "marked.md"; MARKED.write_text("🤖 codeagent: notes\n")
UNMARKED = TMP / "unmarked.md"; UNMARKED.write_text("notes\n")
STALE = TMP / "stale.md"; STALE.write_text("🤖 codeagent: another product's ticket\n"); os.utime(STALE, (0, 0))
(PROJ / "rel-marked.md").write_text("> 🤖 codeagent · written by the factory\n")   # relative to the agent's cwd (PROJ)
(PROJ / "rel-unmarked.md").write_text("notes\n")
(Path(W) / "x" / "out").mkdir(); (Path(W) / "x" / "out" / "body.md").write_text("🤖 codeagent: notes\n")
CASES = [  # (agent_type or "", tool, command-or-path, expected exit)
    ("stage-runner", "Bash", f"git -C {W}/x commit -m a", 0),
    ("stage-runner", "Bash", f"git -C {W}/x push origin b", 2),
    ("stage-runner", "Bash", "gh issue create -R o/x --title t", 0),
    ("stage-runner", "Bash", "gh issue create -R o/x --title t --body '🤖 codeagent: b' --label factory:ticket", 0),
    ("stage-runner", "Bash", "gh issue create -R o/x --title t --body b", 2),                 # no marker
    ("stage-runner", "Bash", "gh issue comment 3 -R o/x --body 'looks fine'", 2),             # no marker
    ("stage-runner", "Bash", "gh issue comment 3 -R o/x --body '🤖 codeagent: from #2'", 0),
    ("stage-runner", "Bash", f"gh issue comment 3 -R o/x --body-file {MARKED}", 0),
    ("stage-runner", "Bash", f"gh issue comment 3 -R o/x --body-file {UNMARKED}", 2),
    ("stage-runner", "Bash", f"gh issue create -R o/x --title t --body-file {STALE}", 2),   # an earlier run's file
    ("stage-runner", "Bash", "gh issue create -R o/x --title t --body-file rel-marked.md", 0),      # the agent's cwd, not the hook's
    ("stage-runner", "Bash", "gh issue create -R o/x --title t --body-file rel-unmarked.md", 2),
    ("stage-runner", "Bash", 'gh issue create -R o/x --title t --body "$(cat rel-marked.md)"', 0),
    ("stage-runner", "Bash", 'gh issue create -R o/x --title t --body "$(cat rel-unmarked.md)"', 2),
    ("stage-runner", "Bash", f"cd {W}/x && gh issue edit 3 -R o/x --body-file out/body.md", 0),   # relative to the cd, not the cwd
    ("stage-runner", "Bash", f"cd {W}/x && gh issue edit 3 -R o/x --body-file out/none.md", 2),
    ("stage-runner", "Bash", "git tag --sort=-v:refname -l 'v*' | head -1", 0),   # listing, wherever the flag sits
    ("stage-runner", "Bash", "git tag", 0),
    ("stage-runner", "Bash", "git tag -l 'v*'", 0),
    ("stage-runner", "Bash", "git tag v1.0.0", 2),
    ("stage-runner", "Bash", "git tag -l -d v1.0.0", 2),
    ("stage-runner", "Bash", "git tag -f v1.0.0 HEAD", 2),
    ("stage-runner", "Bash", "gh pr create -R o/x", 2),
    ("stage-runner", "Bash", f"bash skills/factory/scripts/gate.sh build {W}/x b 3", 0),
    ("stage-runner", "Bash", f"bash skills/factory/scripts/sast.sh {W}/x diff", 0),   # reads only
    ("stage-runner", "Bash", f"bash skills/factory/scripts/land.sh {W}/x b t f", 2),
    ("stage-runner", "Bash", f"bash skills/platform/scripts/promote.sh {W}/x prod v1.0.0", 2),
    ("stage-runner", "Bash", f"bash skills/platform/scripts/netprobe.sh {W}/x dev", 2),   # it creates a pod: the conductor's
    ("", "Bash", f"bash skills/platform/scripts/netprobe.sh {W}/x dev", 0),
    ("stage-runner", "Bash", "DOCKER_HOST=x docker build -t a:try .", 0),
    ("stage-runner", "Bash", "docker push a:try", 2),
    ("stage-runner", "Bash", "kubectl kustomize deploy/overlays/dev", 0),
    ("stage-runner", "Bash", "kubectl apply -f x.yaml", 2),
    ("stage-runner", "Bash", "flux reconcile kustomization x", 2),
    ("stage-runner", "Bash", "gh api -X POST repos/o/x/deployments", 2),
    ("stage-runner", "Bash", "gh issue view 3 -R o/x --json body", 0),
    ("", "Bash", "FACTORY_UNREVIEWED=1 bash skills/factory/scripts/attempt.sh c spec", 2),
    ("stage-runner", "Bash", "export FACTORY_UNREVIEWED=1", 2),
    ("stage-runner", "Bash", "gh issue view 3", 2),                       # no -R
    ("stage-runner", "Bash", "gh issue close 12 -R o/other", 2),          # not a product
    ("stage-runner", "Bash", "gh issue list -R o/fleet", 2),              # the fleet is not a product
    ("stage-runner", "Bash", "gh api repos/o/other/issues", 2),
    ("stage-runner", "Bash", "gh repo clone o/x /tmp/v", 0),
    ("stage-runner", "Bash", "gh repo clone o/secret /tmp/v", 2),
    ("stage-runner", "Bash", "gh pr comment 5 -R o/x --body '/accept-risk fine'", 2),
    ("stage-runner", "Bash", "gh pr review 5 -R o/x --approve", 2),
    ("stage-runner", "Bash", "GH_" + "TOKEN=abc gh issue list -R o/x", 2),
    ("stage-runner", "Bash", "gh auth token", 2),
    ("stage-runner", "Bash", "cat ~/.config/codeagent/bot-token", 2),
    ("stage-runner", "Bash", "sed -i '' 's/a/b/' .claude/hooks/guard.py", 2),
    ("stage-runner", "Bash", f"echo 'direction.x=y' >> {W}/x/.factory/ledger", 2),
    ("stage-runner", "Bash", "echo retries=9 >> factory.toml", 2),
    ("stage-runner", "Bash", f"cd {W}/x && npm test > out.txt; bash skills/factory/scripts/gate.sh frame {W}/x b", 0),
    ("stage-runner", "Agent", "reviewer", 0),
    ("stage-runner", "Agent", "general-purpose", 2),
    ("stage-runner", "Agent", "Explore", 2),
    ("reviewer", "Agent", "adversary", 0),
    ("stage-runner", "Agent", "scorer", 0),                                                # the retro run's judge
    ("scorer", "Agent", "general-purpose", 2),                                             # a seat is confined too
    ("", "Agent", "general-purpose", 0),
    ("", "Bash", "gh pr merge 5 -R o/x --squash", 2),
    ("", "Bash", "gh api -X PUT repos/o/x/pulls/5/merge", 2),
    ("stage-runner", "Bash", "git tag -a v1 -m x", 2),
    ("stage-runner", "Bash", "git tag -l", 0),
    ("reviewer", "Bash", "git diff a..b", 0),
    ("adversary", "Bash", f"git -C {W}/x push", 2),
    ("stage-runner", "Write", f"{W}/x/src/app.ts", 0),
    ("stage-runner", "Write", "/Users/nobody/project/skills/x/SKILL.md", 2),
    ("stage-runner", "Write", f"{W}/_fleet/clusters/local/x.yaml", 2),
    ("stage-runner", "Write", f"{W}/x/.factory/ledger", 2),
    ("stage-runner", "Write", f"{PROJ}/learnings/x.md", 0),
    ("stage-runner", "Write", "/tmp/review-3.txt", 0),
    ("", "Write", "/Users/nobody/project/skills/x/SKILL.md", 0),
    ("", "Bash", "git push origin main", 0),
    ("", "Bash", f"git -C {W}/x push origin b", 2),
    ("", "Bash", f"gh pr merge 3 -R o/x --squash # {W}/x", 2),
    ("", "Bash", f"bash skills/factory/scripts/land.sh {W}/x b t f", 0),
    ("", "Bash", f"bash skills/platform/scripts/promote.sh {W}/x prod v1.0.0", 0),
    ("", "Bash", "kubectl apply -n myweather-prod -f x", 2),
    ("", "Bash", "kubectl get pods -n myweather-prod", 0),
    ("", "Bash", "s" + "udo ls", 2),
    ("stage-runner", "Bash", "p" + "kill -f 'node server.js'", 2),
    ("stage-runner", "Bash", "kill 12345", 0),
    ("stage-runner", "Bash", "grep -n land skills/factory/scripts/promote.sh", 0),
    ("stage-runner", "Bash", "cat skills/platform/scripts/promote.sh", 0),
    ("stage-runner", "Bash", "cd x && bash skills/platform/scripts/promote.sh c dev", 2),
    ("stage-runner", "Bash", "skills/factory/scripts/land.sh c b t f", 2),
    ("stage-runner", "Bash", "bash skills/factory/scripts/checkpoint.sh o/x 3", 0),
    ("stage-runner", "Bash", "bash skills/platform/scripts/where.sh x", 0),
    ("stage-runner", "Bash", f"bash skills/factory/scripts/risk.sh {W}/x 3", 0),
    ("stage-runner", "Bash", f"bash skills/factory/scripts/metrics.sh {W}/x end build:3 pass 1 1", 2),
    # skipping the product's git hooks
    ("stage-runner", "Bash", "git commit --no-verify -m x", 2),
    ("stage-runner", "Bash", f"git -C {W}/x commit -nm x", 2),
    ("stage-runner", "Bash", "git commit -m 'explain -n and --no-verify'", 0),
    ("stage-runner", "Bash", "git commit --no-edit --amend", 0),
    ("stage-runner", "Bash", "git log -n 5 --oneline", 0),
    ("stage-runner", "Bash", "git -c core.hooksPath=/dev/null commit -m x", 2),
    ("stage-runner", "Bash", "git config core.hooksPath /dev/null", 2),
    ("stage-runner", "Bash", "git config --unset core.hooksPath", 2),
    ("stage-runner", "Bash", "git config core.hooksPath .githooks", 0),
    ("stage-runner", "Bash", "git config --get core.hooksPath", 0),
    # credentials
    ("stage-runner", "Bash", "cat ~/.ssh/id_ed25519", 2),
    ("stage-runner", "Bash", f"cat {HOME}/.kube/config", 2),
    ("adversary", "Bash", "cd ~ && cat .aws/credentials", 2),
    ("stage-runner", "Bash", "kubectl get secret -A -o yaml", 2),
    ("stage-runner", "Bash", "kubectl config view --raw", 2),
    ("stage-runner", "Bash", "kubectl get pods -n x-dev", 0),
    ("stage-runner", "Read", f"{HOME}/.ssh/id_ed25519", 2),
    ("stage-runner", "Read", f"{HOME}/.config/codeagent/bot-token", 2),
    ("stage-runner", "Read", f"{W}/x/../../../../../../../../../..{HOME}/.ssh/id", 2),
    ("stage-runner", "Grep", HOME, 2),
    ("stage-runner", "Grep", f"{W}/x", 0),
    ("stage-runner", "Grep", "", 0),
    ("reviewer", "Read", f"{W}/x/src/app.ts", 0),
    ("", "Read", f"{HOME}/.ssh/config", 0),
    ("", "Bash", "cat ~/.kube/config", 0),
    # a container that can reach the whole machine
    ("stage-runner", "Bash", "docker run --rm -v /:/host alpine id", 2),
    ("stage-runner", "Bash", "docker run -v ~:/h alpine id", 2),
    ("stage-runner", "Bash", "docker run -v $HOME:/h alpine id", 2),
    ("stage-runner", "Bash", "docker run --mount type=bind,source=/,target=/h alpine id", 2),
    ("stage-runner", "Bash", "docker run -v /var/run/docker.sock:/var/run/docker.sock alpine id", 2),
    ("stage-runner", "Bash", "docker run --privileged alpine id", 2),
    ("stage-runner", "Bash", "docker run --rm -v $PWD:/src -p 8080:8080 a:try", 0),
    ("stage-runner", "Bash", "DOCKER_HOST=unix:///Users/a/.rd/docker.sock docker run -d a:try", 0),
    # one line never joins the next
    ("stage-runner", "Bash", "git commit -qm 'x\n\nCo-Authored-By: A <a@b.c>'\nbash skills/factory/scripts/gate.sh build c b 3", 0),
    ("stage-runner", "Bash", "git commit -q -F - <<E\nit's done\nE\nhead -n 5 x", 0),
    ("stage-runner", "Bash", "npm test | tee out.txt\ncat skills/writing/SKILL.md", 0),
    ("stage-runner", "Bash", "git pu\\\nsh origin b", 2),
    ("stage-runner", "Bash", "docker run \\\n --privileged alpine", 2),
    ("stage-runner", "Bash", "docker run -e 'A=1\n2' --privileged alpine", 2),
    ("stage-runner", "Bash", "ls\nskills/factory/scripts/land.sh c b t f", 2),
    ("stage-runner", "Bash", "ls # don't\ndocker run -e 'A=1\n2' --privileged alpine", 2),
    # a document may name a command; a script may not run it
    ("stage-runner", "Bash", "cat > README.md <<'E'\nNever use `env -i` or git push.\nE\ngit add -A", 0),
    ("stage-runner", "Bash", "cat > README.md <<'E'\ntext\nE\ngit push", 2),
    ("stage-runner", "Bash", "cat > x.sh <<'E'\ngit push\nE", 2),
    ("stage-runner", "Bash", "cat > x.md <<E\n$(git push)\nE", 2),
    ("stage-runner", "Bash", "cat > x.md <<'E'\ngit push\nE\nbash x.md", 2),
    ("stage-runner", "Bash", "cat > x.md <<'E' | sh\ngit push\nE", 2),
    ("stage-runner", "Bash", "bash <<'E'\ngit push\nE", 2),
    ("stage-runner", "Bash", "cat > skills/x/SKILL.md <<'E'\ntext\nE", 2),
    # a clean environment is a test unless it keeps the real HOME or runs gh/git (the human's credentials)
    ("stage-runner", "Bash", "env -i PORT=0 node server.js", 0),
    ("stage-runner", "Bash", "env -i PATH=/usr/bin PORT=abc python3 -m app", 0),
    ("stage-runner", "Bash", "env -i HOME=/tmp/h PATH=$PATH python3 -m app", 0),
    ("stage-runner", "Bash", f"env -i HOME={HOME} PATH=$PATH python3 x.py", 2),
    ("stage-runner", "Bash", "env -i HOME=$HOME python3 x.py", 2),
    ("stage-runner", "Bash", "env -i PATH=$PATH gh issue list -R o/x", 2),
    ("stage-runner", "Bash", "env -u GH_TOKEN gh issue list -R o/x", 2),
    # quoted prose is not the command it mentions (bangkok-weather #10, retro, ship, verify)
    ("stage-runner", "Bash", "printf '%s\\n' 'reviewer refused: env -i HOME=/root gh auth status' >> .factory/decisions.tsv", 0),
    ("stage-runner", "Bash", "python3 score.py record s.md p label \"evidence: the note says run gh release create and gh repo edit\"", 0),
    ("stage-runner", "Bash", "printf '%s\\n' 'parked: cleanup used pkill, not run' >> .factory/decisions.tsv", 0),
    ("stage-runner", "Bash", "git commit -qm 'mention GH_TOKEN and git push in a message'", 0),
    ("stage-runner", "Bash", "cat > .factory/brief.txt <<'E'\nnever use pkill or kubectl apply\nE", 0),
    ("stage-runner", "Bash", "cat > notes.tsv <<'E'\ngit push\nE\nbash notes.tsv", 2),
    # ... but a quoted string that runs is still read
    ("stage-runner", "Bash", "bash -c 'git push origin b'", 2),
    ("stage-runner", "Bash", "sh -c \"kubectl apply -f x.yaml\"", 2),
    ("stage-runner", "Bash", "eval 'gh pr merge 3 -R o/x'", 2),
    ("stage-runner", "Bash", "echo \"$(git push origin b)\"", 2),
    ("stage-runner", "Bash", "echo \"token: $GH_TOKEN\"", 2),
    ("stage-runner", "Bash", "xargs -n1 'pkill'", 2),
    ("stage-runner", "Bash", "cat 'bot-token'", 2),                                         # a quoted path is real
    ("stage-runner", "Bash", "echo x > \".claude/settings.json\"", 2),
    ("stage-runner", "Bash", "pkill -f node", 2),
    # The scripts are reached through skills/ and through the .claude/skills link: the same rules either way.
    ("stage-runner", "Bash", f"bash .claude/skills/factory/scripts/land.sh {W}/x b t f", 2),
    ("stage-runner", "Bash", f"bash .claude/skills/factory/scripts/gate.sh build {W}/x b 3", 0),
    ("stage-runner", "Bash", f"bash {PROJ}/skills/platform/scripts/promote.sh {W}/x prod v1.0.0", 2),
    # The factory's definition (skills, workers, stages, factory.yaml) is not an agent's to write.
    ("stage-runner", "Bash", "echo x >> skills/build-ticket/SKILL.md", 2),
    ("stage-runner", "Bash", "sed -i 's/a/b/' workers/reviewer/worker.md", 2),
    ("stage-runner", "Bash", f"rm {PROJ}/stages/build.md", 2),
    ("stage-runner", "Bash", "cp /tmp/x.yaml factory.yaml", 2),
    ("stage-runner", "Bash", f"cd {PROJ} && echo 'x: 1' >> ./factory.yaml", 2),
    ("stage-runner", "Bash", f"cd {W}/x && cd {PROJ} && rm -rf workers/scorer", 2),
    ("stage-runner", "Write", "/Users/nobody/project/workers/reviewer/worker.md", 2),
    ("stage-runner", "Write", "/Users/nobody/project/factory.yaml", 2),
    ("stage-runner", "Bash", "cat skills/build-ticket/SKILL.md workers/reviewer/worker.md factory.yaml", 0),   # reading is fine
    ("stage-runner", "Bash", "grep -rn gate stages/ > /tmp/out.txt", 0),
    ("stage-runner", "Bash", f"cp skills/slice-tickets/templates/check.sh {W}/x/.factory/check.sh", 0),   # a template, copied out
    ("stage-runner", "Bash", f"cp {W}/x/check.sh skills/slice-tickets/templates/check.sh", 2),
    ("stage-runner", "Bash", "mv skills/writing /tmp/gone", 2),
    ("stage-runner", "Bash", "echo x | tee -a stages/build.md", 2),
    ("stage-runner", "Bash", "cat a.txt > workers/adversary/worker.md", 2),
    # A product may have folders of the same names: they are the product's.
    ("stage-runner", "Bash", f"cd {W}/x && mkdir -p workers && echo x > workers/queue.js && rm skills/old.md", 0),
    ("stage-runner", "Bash", f"rm {W}/x/workers/queue.js {W}/x/stages/a.md", 0),
    ("stage-runner", "Bash", f"(cd {W}/x && cp a.yaml factory.yaml)", 0),
    ("stage-runner", "Bash", f"cd {W}/x && sed -i 's/a/b/' src/skills/list.ts", 0),
    ("", "Bash", "echo x >> skills/build-ticket/SKILL.md", 0),
    # Delegating checkpoint approval is the human's own edit; no session grants it to itself.
    ("", "Bash", "echo 'delegate_checkpoints = \"x\"' >> factory.local.toml", 2),
    ("", "Bash", "sed -i 's/^delegate_checkpoints.*/delegate_checkpoints = \"x\"/' factory.local.toml", 2),
    ("", "Bash", "grep delegate_checkpoints factory.local.toml", 0),
    ("", "Bash", "rm notes.md && grep -n delegate_checkpoints factory.local.toml", 0),
    ("", "Bash", "git commit -m 'approve.sh reads delegate_checkpoints from factory.local.toml' > /dev/null", 0),
    ("", "Bash", "printf 'delegate_checkpoints = \"x\"\\n' | tee -a factory.local.toml", 2),
    ("", "Bash", f"FACTORY_LOCAL_TOML=/tmp/mine.toml bash skills/factory/scripts/approve.sh {W}/x o/x 3", 2),
    ("", "Bash", f"bash skills/factory/scripts/approve.sh {W}/x o/x 3", 0),
    ("stage-runner", "Bash", f"bash skills/factory/scripts/approve.sh {W}/x o/x 3", 2),
    ("", "Bash", "gh pr merge 3 -R o/x --squash", 2),   # the main session is the human's
]
bad = 0
for agent, tool, arg, want in CASES:
    ti = {"command": arg} if tool == "Bash" else {"subagent_type": arg} if tool == "Agent" \
        else {"pattern": "x", **({"path": arg} if arg else {})} if tool == "Grep" else {"file_path": arg}
    d = {"tool_name": tool, "cwd": str(PROJ), "agent_type": agent or None, "tool_input": ti}
    r = subprocess.run([sys.executable, f"{ROOT}/.claude/hooks/guard.py"], input=json.dumps(d),
                       capture_output=True, text=True, env=dict(os.environ, CLAUDE_PROJECT_DIR=str(PROJ)))
    ok = r.returncode == want
    bad += not ok
    if not ok or "-v" in sys.argv:
        print(("ok  " if ok else "BAD ") + f"{r.returncode} (want {want}) [{agent or 'main'}] {tool} {arg[:90]}")
r = subprocess.run([sys.executable, f"{ROOT}/.claude/hooks/guard.py"], input=json.dumps({"tool_name": "Bash", "tool_input": {"command": 7}}),
                   capture_output=True, text=True, env=dict(os.environ, CLAUDE_PROJECT_DIR=str(PROJ)))
if r.returncode != 2 or "internal error" not in r.stderr:
    bad += 1; print(f"BAD {r.returncode} (want 2) a guard that crashes refuses the call")
print(f"guard: {len(CASES) - bad}/{len(CASES)} pass")
sys.exit(1 if bad else 0)
