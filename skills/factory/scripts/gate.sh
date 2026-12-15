#!/usr/bin/env bash
# gate.sh <stage> <clone> <branch> [ticket#] [base]   (base: the branch it lands on, default main)
# The code-checked gate after a stage. Exit 0 and print "PASS <stage>" when it passes;
# exit 1 and print the reason when it fails. A stage agent's say-so never counts.
# Stages: frame spec security tickets build verify deploy ship
set -uo pipefail
. "$(dirname "$0")/lib.sh"

stage=${1:?usage: gate.sh <stage> <clone> <branch> [ticket#] [base]}; clone=${2:?}; branch=${3:?}; ticket=${4:-}; base=${5:-}
fd="$clone/.factory"; repo=$(repo_of "$clone")
# The last failure is kept for attempt.sh, which stops a stage that fails the same way twice.
failed="$fd/out/gate-fail.$stage${ticket:+-$ticket}"
fail() {
  mkdir -p "$fd/out"; echo "$*" > "$failed"
  echo "GATE FAILED ($stage): $*"; exit 1
}

# need_sections <file> <heading>...: every heading appears as a markdown heading.
need_sections() {
  local f=$1; shift; local h missing=""
  [ -f "$f" ] || fail "$(basename "$f") does not exist"
  for h in "$@"; do grep -qiE "^#+[[:space:]]*${h}[[:space:]]*\$" "$f" || missing="$missing, $h"; done
  [ -z "$missing" ] || fail "$(basename "$f") is missing section(s): ${missing#, }"
}
# section <file> <heading>: the body under a heading, up to the next heading of the same or a
# higher level, so its subheadings (### groups under ## Mandatory controls) stay inside it.
section() {
  awk -v h="$2" '
    /^#+[ \t]/ { match($0, /^#+/); lvl = RLENGTH
      if (on && lvl <= lev) on = 0
      if (!on && tolower($0) ~ "^#+[ \t]*" tolower(h)) { on = 1; lev = lvl; next } }
    on' "$1"
}
# changed <path>: the stage rewrote this file on its branch. A stale file from an earlier idea
# or an earlier cycle must not pass for this run's work.
changed() {
  [ -n "$(git -C "$clone" log -1 --format=%H "origin/${base:-$(default_branch "$clone")}..HEAD" -- "$1")" ] \
    || fail "$1 was not written on this branch (an older copy does not count)"
}
committed() {
  local cur; cur=$(git -C "$clone" branch --show-current)
  [ "$cur" = "$branch" ] || fail "the run left the repo on branch '$cur', not '$branch'. Commit on the branch you were given."
  [ -z "$(dirty "$clone")" ] || fail "uncommitted changes: $(dirty "$clone" | head -10 | tr '\n' ' ')"
}
# checks_intact: the branch did not weaken what judges it. Changing an existing check (check.sh, CI,
# git hooks, the smoke test, lint and test settings), deleting a test, or skipping one is allowed
# only in a commit of its own that says why. The net change counts, so undoing it is enough.
CHECKS='^\.factory/check\.sh$|^\.github/workflows/|^\.githooks/|^deploy/smoke\.sh$|(^|/)(\.?(eslint|prettier|stylelint|markdownlint|commitlint|oxlint)(rc|ignore|\.config)?(\.[^/]*)?|\.?biome\.jsonc?|\.?ruff\.toml|\.flake8|\.pylintrc|\.?mypy\.ini|pytest\.ini|\.coveragerc|\.golangci\.[a-z]+|\.?clippy\.toml|\.rubocop\.yml|\.shellcheckrc)$'
TESTS='(^|/)(tests?|__tests__|specs?|e2e)/|(^|/)test_[^/]*$|[._-](test|spec)\.[A-Za-z]+$'
SKIPS='(it|test|describe|context|suite)\.(skip|only|todo|fixme)|(^|[^A-Za-z_])x(it|test|describe)\(|pytest\.(mark\.)?(skip|xfail)|unittest\.skip|skipTest\(|@(Disabled|Ignore)|[^A-Za-z_]t\.Skip|#\[ignore'
checks_intact() {
  local from p c other
  from=$(git -C "$clone" merge-base "origin/${base:-$(default_branch "$clone")}" HEAD) || fail "cannot compare the branch with its base"
  { git -C "$clone" -c core.quotepath=off diff -M --name-status "$from" HEAD | while IFS=$'\t' read -r st old new; do
      case "$st" in
        A) ;;
        *) if echo "$old" | grep -qE "$CHECKS"; then echo "$old"
           elif echo "$old" | grep -qE "$TESTS"; then
             case "$st" in D) echo "$old" ;; R*) echo "$new" | grep -qE "$TESTS" || echo "$old" ;; esac
           fi ;;
      esac
    done
    git -C "$clone" -c core.quotepath=off diff -M -U0 "$from" HEAD \
      | awk '/^\+\+\+ / {f=substr($0, 7); next} /^\+/ {print f "\t" substr($0, 2)}' \
      | while IFS=$'\t' read -r p c; do
          echo "$p" | grep -qE "$TESTS" && printf '%s\n' "$c" | grep -qE "$SKIPS" && echo "$p"
        done
  } | sort -u > "$fd/out/checks.$$"
  # Every commit that touches such a file must be a check change of its own: judging only the last
  # one let a weakening in a mixed commit pass behind a later, explained one.
  while IFS= read -r p; do
    for c in $(git -C "$clone" log --no-merges --format=%H "$from..HEAD" -- "$p"); do
      other=$(git -C "$clone" -c core.quotepath=off diff-tree --root --no-commit-id --name-only -r "$c" \
        | grep -vE "$CHECKS|$TESTS|^\.factory/(reviews/|evidence/|verify/|VERIFY\.md$|decisions\.tsv$)" | head -1)
      if [ -n "$other" ] || ! git -C "$clone" log -1 --format=%B "$c" | grep -qE '^Check-change: .{15,}'; then
        rm -f "$fd/out/checks.$$"
        fail "$p: commit ${c:0:7} changes, deletes or skips this, which weakens a check unless the check was wrong. Undo it and fix the product. If the check really is wrong, change it in a commit that touches only checks, tests and the verify harness (.factory/verify/), with a line 'Check-change: <what was wrong with it>' in the message. Every commit on the branch that touches it must be such a commit: rewrite the branch so the mixed commit no longer touches it."
      fi
    done
  done < "$fd/out/checks.$$"
  rm -f "$fd/out/checks.$$"
}
# check.sh is written by an agent: run it without the factory's credentials, and with a deadline.
check_green() {
  [ -f "$fd/check.sh" ] || fail ".factory/check.sh does not exist (the walking skeleton must create it)"
  mkdir -p "$fd/out"; checks_intact
  local out rc mins; mins=$(cfg check_timeout_min 20)
  out=$(scrubbed "$clone" perl -e 'alarm shift; exec @ARGV' "$((mins * 60))" bash .factory/check.sh 2>&1); rc=$?
  [ $rc -eq 142 ] && fail ".factory/check.sh did not finish in $mins minutes"
  [ $rc -eq 0 ] || fail ".factory/check.sh exited $rc. Last lines:
$(echo "$out" | tail -40)"
}
# record <file> <name> <what to do when missing>: a review record with a verdict, for the code being
# landed: its Reviewed sha is on this branch and no product code or check changed after it.
# tmp_cites <file>...: proofs that point at a temp path, which nobody can replay once the run is gone.
tmp_cites() { grep -noE '(/private)?/tmp/[^[:space:]`"'"'"')]+\.[A-Za-z0-9]+|/var/folders/[^[:space:]`"'"'"')]+' "$@" 2>/dev/null | head -5; }
record() {
  local rv=$1 name=$2 rsha after round cap ruled bad n k t
  [ -f "$rv" ] || fail ".factory/reviews/$(basename "$rv") does not exist: $3"
  grep -qE '^Verdict:[[:space:]]*(APPROVED|RULED)[[:space:]]*$' "$rv" \
    || fail "$name needs a line 'Verdict: APPROVED', or 'Verdict: RULED' when rulings closed the open findings after the last round"
  # The round cap is counted in the record, so a fifth round cannot pass as a third.
  cap=$(cfg max_fix_rounds 3); case "$(rigor "$clone")" in static|low) cap=$(cfg low_rigor_fix_rounds 2) ;; esac
  round=$(sed -nE 's/^Round:[[:space:]]*([0-9]+)[[:space:]]*$/\1/p' "$rv" | head -1)
  [ -n "$round" ] || fail "$name needs a line 'Round: <n>': the fix rounds it took, 0 when the first review approved"
  [ "$round" -le "$cap" ] || fail "$name says Round: $round, past the cap of $cap fix rounds. Stop fixing: rule on each open finding (Verdict: RULED)"
  # A ruling parks a finding somewhere a later run will meet it, never on the builder's word alone.
  if grep -qE '^Verdict:[[:space:]]*RULED' "$rv"; then
    ruled=$(grep -E '^Ruled:' "$rv")
    [ -n "$ruled" ] || fail "$name is RULED but has no 'Ruled: <finding> -> #<issue>' or '-> carry.<key>' line, one per open finding"
    bad=$(echo "$ruled" | grep -vE -- '-> *(#[0-9]+|carry\.[A-Za-z0-9_.-]+)[[:space:]]*$' | head -3)
    [ -z "$bad" ] || fail "$name: each 'Ruled:' line must end '-> #<issue>' (where it will be fixed) or '-> carry.<key>' (the carried fact that owns it): $bad"
    for n in $(echo "$ruled" | sed -nE 's/.*-> *#([0-9]+)[[:space:]]*$/\1/p'); do
      gh issue view "$n" -R "$repo" --json number >/dev/null 2>&1 || fail "$name cites #$n, which is not an issue in $repo"
    done
    for k in $(echo "$ruled" | sed -nE 's/.*-> *(carry\.[A-Za-z0-9_.-]+)[[:space:]]*$/\1/p'); do
      [ -n "$(ledger "$clone" get "$k" 2>/dev/null)" ] || fail "$name cites $k, which the ledger does not hold. Hand the fact back under Carry; the conductor records it"
    done
    # ... and on a run: the reviewer's case, reproduced, with its output kept (review-rigor failed on two
    # products for findings deferred on the reviewer's word).
    k=""; for t in $(grep -oE '\.factory/evidence/[^[:space:]`"'"'"')>,;]+' "$rv" | sed 's/[.:]*$//' | sort -u); do [ -e "$clone/$t" ] && k=1; done
    [ -n "$k" ] || fail "$name is RULED but cites no file under .factory/evidence/ that exists. Run each open finding's case, save the command and its output there, and cite the path; a finding you could not reproduce is logged as 'could not reproduce' with the command you tried"
  fi
  t=$(tmp_cites "$rv"); [ -z "$t" ] || fail "$name cites temp files, which nobody can replay: $t. Copy each proof under .factory/evidence/ and cite that path"
  rsha=$(sed -nE 's/^Reviewed:[[:space:]]*([0-9a-f]{7,40})[[:space:]]*$/\1/p' "$rv" | head -1)
  [ -n "$rsha" ] && git -C "$clone" merge-base --is-ancestor "$rsha" HEAD 2>/dev/null \
    || fail "$name needs a line 'Reviewed: <sha>' naming a commit on this branch (the last one the reviewer saw)"
  # What this branch changed after the review: its own commits, and what a merge resolved by hand. A
  # clean merge of the base (worktree.sh sync, after a ticket built beside it landed) brings only code
  # reviewed in its own pull request. A merge of anything else counts in full.
  local ob="origin/${base:-$(default_branch "$clone")}"
  after=$( { git -C "$clone" log --no-merges --format= --name-only "$rsha..HEAD" "^$ob"
             for m in $(git -C "$clone" log --merges --format=%H "$rsha..HEAD" "^$ob"); do
               if git -C "$clone" merge-base --is-ancestor "$m^2" "$ob" 2>/dev/null; then
                 git -C "$clone" show --cc --format= --name-only "$m"
               else git -C "$clone" diff --name-only "$m^1" "$m"; fi
             done; } | grep -v '^$' | sort -u | grep -vE '^\.factory/(reviews/|evidence/|decisions\.tsv$)' | head -5)
  [ -z "$after" ] || fail "code changed after $name ($rsha): $(echo $after). Get the change reviewed, then record the new sha."
}
# walkthrough: what the human watches at checkpoint 4. One section per done predicate, written on
# this branch, and the recording it names (or why there is none), committed and small enough for git.
walkthrough() {
  local w=.factory/evidence/verify/walkthrough.md want have rec max=25
  [ -f "$clone/$w" ] || fail "$w does not exist: walk each done predicate on dev and record it there (verify-product, section 6)"
  changed "$w"
  want=$(section "$fd/brief.md" "Done means" | grep -cE '^- \[[ xX]\]')
  have=$(grep -cE '^### ' "$clone/$w")
  [ "$have" -ge "$want" ] || fail "$w has $have '### ' section(s) for the brief's $want done predicate(s): one per predicate"
  rec=$(sed -nE 's/^Recording:[[:space:]]*(.*[^[:space:]])[[:space:]]*$/\1/p' "$clone/$w" | head -1)
  case "$rec" in
    "") fail "$w needs a line 'Recording: <file beside it>', or 'Recording: none (<why>)' for a product with nothing to watch" ;;
    none*) echo "$rec" | grep -qE '^none \(.{10,}\)$' || fail "$w says 'Recording: none' without saying why: 'Recording: none (<why>)'" ;;
    *) local f=".factory/evidence/verify/$rec"
       [ -n "$(git -C "$clone" ls-files -- "$f")" ] || fail "the recording $f is not committed"
       [ "$(wc -c < "$clone/$f")" -le $((max * 1024 * 1024)) ] || fail "the recording $f is over $max MB: record the done predicates only, at a smaller size" ;;
  esac
}
# scan <diff|all>: the static security scan (sast.sh). Sets scan_out to its findings and returns 1
# when there are any. A scan that could not run fails the gate: a security check that did not run
# must never read as one that passed.
scan() {
  local rc
  scan_out=$(bash "$(dirname "$0")/sast.sh" "$clone" "$1" "$base" 2>&1); rc=$?
  [ $rc -le 1 ] || fail "$scan_out"
  scan_out=$(echo "$scan_out" | grep '^FINDING ')
  return $rc
}
tickets_json() {
  gh issue list -R "$repo" --label factory:ticket --state all --limit 1000 \
    --json number,title,state,body,labels,blockedBy,parent
}
open_spec() {
  gh issue list -R "$repo" --label factory:spec --state open --json number --jq 'map(.number) | max // empty'
}

# checks: only the rule above, for a runner to run before its review, so the sha the reviewer sees is
# the sha that lands. Read-only: it records no pass.
if [ "$stage" = checks ]; then mkdir -p "$fd/out"; checks_intact; rm -f "$failed"; echo "PASS checks"; exit 0; fi

# static_base [--page]: at Rigor Static no stage reviews the server, the manifests or the security
# review again, because they are the factory's own copy. So every gate checks that they still are.
static_base() {
  [ "$(rigor "$clone")" = static ] || return 0
  local s; s=$(bash "$(dirname "$0")/static.sh" "$clone" check "$@" 2>&1) || fail "the brief's Rigor is Static, and: $(echo "$s" | head -8)"
}

# The human approved the brief's Rigor at checkpoint 1, and it decides which checks run. Only frame
# changes it: a ticket that turned Static into Low would otherwise leave the static base unchecked.
if [ "$stage" != frame ]; then
  mkdir -p "$fd/out"
  was=$(git -C "$clone" merge-base "origin/${base:-$(default_branch "$clone")}" HEAD 2>/dev/null)
  if [ -n "$was" ] && git -C "$clone" show "$was:.factory/brief.md" > "$fd/out/brief.$$" 2>/dev/null; then
    mkdir -p "$fd/out/was.$$/.factory"; mv "$fd/out/brief.$$" "$fd/out/was.$$/.factory/brief.md"
    was=$(rigor "$fd/out/was.$$"); rm -r "$fd/out/was.$$"
    [ "$was" = "$(rigor "$clone")" ] || fail "this branch changes the brief's Rigor from $was to $(rigor "$clone"). The human approved it at checkpoint 1; only the frame stage changes it. Undo it, or hand back under Blocks why it is wrong"
  fi
  rm -f "$fd/out/brief.$$"
fi

case "$stage" in
frame)
  need_sections "$fd/brief.md" "Why" "Goals" "Non-goals" "Done means" "Assumptions" "Release target"
  section "$fd/brief.md" "Done means" | grep -qE '^- \[ \]' \
    || fail "brief.md 'Done means' needs at least one '- [ ]' predicate a command or a user action can pass or fail"
  # The scripts size every later stage by this word, so it must be one they can read.
  section "$fd/brief.md" "Rigor" | grep -m1 . | sed -E 's/^[^A-Za-z]*//' | grep -qiE '^(static|low|medium|high)([^a-z]|$)' \
    || fail "brief.md needs a '## Rigor' section whose first word is Static, Low, Medium or High (the factory sizes the tickets, reviews and retries by it)"
  if [ "$(rigor "$clone")" = static ]; then
    s=$(bash "$(dirname "$0")/static.sh" "$clone" fits 2>&1) || fail "the brief's Rigor is Static, but $s"
  fi
  echo "RIGOR $(rigor "$clone")"
  committed; changed .factory/brief.md ;;
spec)
  need_sections "$fd/spec.md" "Problem" "Solution" "User stories" "Implementation decisions" "Testing decisions" "Out of scope"
  [ -f "$fd/spec-review.md" ] || fail "spec-review.md does not exist (the cold-reader check was not recorded)"
  # Every item the cold reader raised has a resolution the human can check: what changed, or why not.
  items=$(awk '/^## Resolution/{exit} /^[0-9]+\. /{sub(/\..*/, ""); print}' "$fd/spec-review.md" | sort -un)
  [ -n "$items" ] || grep -qiE '^No (findings|questions)\.?[[:space:]]*$' "$fd/spec-review.md" \
    || fail "spec-review.md has no numbered items from the cold reader (or a line 'No findings.')"
  res=$(awk '/^## Resolution/{on=1; next} on && /^## /{on=0} on' "$fd/spec-review.md")
  if [ -n "$items" ]; then
    [ -n "$res" ] || fail "spec-review.md has no '## Resolution' section"
    unresolved=$(for n in $items; do echo "$res" | grep -qE "^$n\. \**(Changed|Declined|Answered)\**[:.]" || printf ' %s' "$n"; done)
    [ -z "$unresolved" ] || fail "spec-review.md's Resolution does not settle item(s)$unresolved. Give each a line '<n>. Changed: <what>', '<n>. Declined: <why>' or '<n>. Answered: <where>'"
  fi
  echo "DECLINED $(echo "$res" | grep -cE '^[0-9]+\. \**Declined')"
  [ -f "$clone/GLOSSARY.md" ] || fail "GLOSSARY.md does not exist at the product root"
  static_base
  committed; changed .factory/spec.md; changed .factory/spec-review.md ;;
security)
  need_sections "$fd/security-review.md" "Threat model" "Attack surface" "Findings" "Mandatory controls"
  sr="$fd/security-review.md"
  verdict=$(sed -nE 's/^Verdict:[[:space:]]*(CLEAR|CRITICAL)[[:space:]]*$/\1/p' "$sr" | head -1)
  [ -n "$verdict" ] || fail "security-review.md needs a line 'Verdict: CLEAR' or 'Verdict: CRITICAL'"
  # The verdict must agree with the findings: it decides whether the human is asked to accept a risk.
  has() { section "$sr" "$1" | grep -vE '^[[:space:]]*$|^[[:space:]]*_?(none|no [a-z ]+ findings?)\.?_?[[:space:]]*$' -i | grep -q .; }
  crit=0; has "Critical" && crit=1
  imp=0; has "Important" && imp=1
  [ "$verdict" = CLEAR ] && [ $crit = 1 ] && fail "the Critical section has a finding, so the verdict must be 'Verdict: CRITICAL', not CLEAR (write 'None.' under Critical when there is none)"
  [ "$verdict" = CRITICAL ] && [ $crit = 0 ] && fail "the verdict is CRITICAL but the Critical section has no finding"
  req=$(section "$sr" "Mandatory controls" | grep -cE '^[[:space:]]*- \[ \] required' || true)
  opt=$(section "$sr" "Mandatory controls" | grep -cE '^[[:space:]]*- \[ \] optional' || true)
  if [ $((crit + imp)) -gt 0 ] && [ "$req" = 0 ] && ! grep -qE '^No required controls \(.{15,}\)' "$sr"; then
    fail "there are Critical or Important findings but no '- [ ] required:' control under Mandatory controls, so no ticket would build a fix. Add the controls, or write 'No required controls (<why>)'."
  fi
  committed; changed .factory/security-review.md
  echo "REQUIRED $req OPTIONAL $opt" ;;
tickets)
  spec=$(open_spec); [ -n "$spec" ] || fail "no open issue labelled factory:spec"
  made="$fd/out/tickets.txt"
  [ -s "$made" ] || fail ".factory/out/tickets.txt is missing: list the number of every ticket issue you created, one per line"
  if [ "$(rigor "$clone")" = low ]; then
    cnt=$(grep -oE '[0-9]+' "$made" | sort -u | wc -l | tr -d ' '); most=$(cfg low_rigor_max_tickets 3)
    [ "$cnt" -le "$most" ] || fail "the brief's Rigor is Low, so at most $most tickets (the walking skeleton, the feature, the polish), not $cnt. Merge them; close the extra issues with a comment"
  fi
  if [ "$(rigor "$clone")" = static ]; then
    cnt=$(grep -oE '[0-9]+' "$made" | sort -u | wc -l | tr -d ' '); most=$(cfg static_max_tickets 2)
    [ "$cnt" -le "$most" ] || fail "the brief's Rigor is Static, so at most $most tickets, not $cnt: the server is already built. Merge them; close the extra issues with a comment"
  fi
  # GitHub's issue list can lag a few seconds behind a new issue: wait until every created one shows.
  for try in 1 2 3 4; do
    all=$(tickets_json); missing=""
    for n in $(grep -oE '[0-9]+' "$made"); do
      echo "$all" | jq -e --argjson n "$n" 'any(.[]; .number == $n)' >/dev/null || missing="$missing #$n"
    done
    [ -z "$missing" ] && break
    [ $try -lt 4 ] && sleep 5
  done
  [ -z "$missing" ] || fail "tickets listed in .factory/out/tickets.txt are not factory:ticket issues:$missing"
  bad=$(echo "$all" | jq -r --argjson spec "$spec" '
    [.[] | select(.state == "OPEN")] | sort_by(.number) as $t
    | ($t | map(.number)) as $nums
    | if ($t | length) == 0 then "no open issues labelled factory:ticket" else
      ([ $t[] |
        (if ([.labels[].name] | index("ready-for-agent")) == null then "#\(.number): missing the ready-for-agent label" else empty end),
        (if (.parent.number // 0) != $spec then "#\(.number): not a sub-issue of the spec issue #\($spec)" else empty end),
        (if ((.body // "") | test("(?ims)^#+\\s*Acceptance criteria.*?^\\s*- \\[[ xX]\\]")) | not then "#\(.number): no - [ ] items under an Acceptance criteria heading" else empty end),
        (.number as $n | [.blockedBy.nodes[] | select(.state == "OPEN") | .number | select((. as $d | $nums | index($d)) == null or . >= $n)]
          | if length > 0 then "#\($n): blocked by \(.) which is not an earlier open factory:ticket issue" else empty end),
        # An edge serialises the line, so each one says what the ticket takes from its blocker
        # (hello-world #7, the README, waited on #6 though it needed only the skeleton).
        (.number as $n | (.body // "") as $b | [.blockedBy.nodes[].number
          | select(. as $d | $b | test("(?im)^[ \\t]*[-*]?[ \\t]*Blocked by #\($d)\\b[^\\n]*?:[ \\t]*\\S[^\\n]{9,}") | not)]
          | if length > 0 then "#\($n): blocked by \(.) with no line \"Blocked by #<n>: <what this ticket takes from it>\" in its body. Name the file, interface or behavior it needs, or drop the edge so the two build at once" else empty end)
      ] + (if ([$t[0].blockedBy.nodes[] | select(.state == "OPEN")] | length) > 0
           then ["the first ticket #\($t[0].number) must have no blockers (it is the walking skeleton)"] else [] end))
      | .[0] // empty end')
  [ -z "$bad" ] || fail "$bad"
  committed ;;
build)
  [ -n "$ticket" ] || fail "usage: gate.sh build <clone> <branch> <ticket#>"
  issue=$(gh issue view "$ticket" -R "$repo" --json state,body) || fail "cannot read issue #$ticket"
  [ "$(echo "$issue" | jq -r .state)" = OPEN ] || fail "issue #$ticket is not open"
  [ "$(ahead "$clone" "$branch" "$base")" != 0 ] || fail "branch $branch has no commits that are not on ${base:-main}"
  unticked=$(echo "$issue" | jq -r .body | awk 'tolower($0) ~ /^#+[ \t]*acceptance criteria/ {on=1; next} /^#/ {on=0} on && /^[ \t]*- \[ \]/' | grep -v -E '\(ruling: [^)]{10,}\)' | head -3)
  [ -z "$unticked" ] || fail "issue #$ticket still has unticked acceptance criteria. Tick each, or end it with '(ruling: <why it stands unmet>)': $unticked"
  committed; static_base --page
  # The scanner sees what a tired reviewer misses, so nothing the branch adds may carry a finding.
  scan diff || fail "the security scan (sast.sh) flags code this branch adds. Fix the code; a .semgrepignore or a nosemgrep comment does not count. If a finding is wrong, change the code so the scanner can see it is safe, and log the ruling:
$scan_out"
  # The review is on record, for exactly the code being landed.
  record "$fd/reviews/issue-$ticket.md" "the review record" "save the reviewer's final report there"
  # A risky change needs a second, independent look before it merges on agent review alone.
  risk=$(bash "$(dirname "$0")/risk.sh" "$clone" "$ticket" "$base" 2>&1) || fail "risk.sh could not grade the change: $risk"
  level=$(echo "$risk" | sed -n 's/^RISK //p'); why=$(echo "$risk" | sed 1d | tr '\n' ';' | sed 's/;$//; s/;/; /g')
  if [ "$level" != low ]; then
    rr="$fd/reviews/issue-$ticket-risk.md"
    seat="a second fresh reviewer"; [ "$level" = high ] && seat="an adversary"
    record "$rr" "the $level-risk record" "this change is RISK $level ($why). Have $seat look at it and save the report there, with a line 'Risk: $level'"
    ok="high"; [ "$level" = medium ] && ok="medium|high"   # a deeper look than needed also counts
    grep -qE "^Risk:[[:space:]]*($ok)[[:space:]]*\$" "$rr" \
      || fail "the change is RISK $level ($why), but .factory/reviews/issue-$ticket-risk.md does not say 'Risk: $level'. Have $seat look at it for that level."
    # The second look covers what made the change risky: every path risk.sh named. A security
    # criterion is a reason, not a list of paths: its words are the ticket's, not files to name
    # (hello-world #5's criterion quoted `grep -ciE`, and each word was demanded as a path).
    unseen=$(echo "$risk" | sed 1d | grep -E '^(high|medium):' | grep -vE '^[a-z]+: ticket #[0-9]+ has a security criterion:' \
      | sed -E 's/^.*: //' | tr ' ' '\n' | grep . \
      | while IFS= read -r p; do grep -qF -- "$p" "$rr" || echo "$p"; done | head -8 | tr '\n' ' ')
    [ -z "$unseen" ] || fail ".factory/reviews/issue-$ticket-risk.md does not name $unseen: risk.sh graded the change for these paths, so $seat must say what it tried against each"
  fi
  # The security review outranks the spec and the ticket: departing from a required control is the
  # human's call (CLAUDE.md rule 2), made at a checkpoint and passed on as Human direction.
  since=$(git -C "$clone" merge-base "origin/${base:-$(default_branch "$clone")}" HEAD) || fail "cannot compare the branch with its base"
  overrides=$(git -C "$clone" diff "$since" HEAD -- .factory/decisions.tsv | sed -n 's/^+//p' | grep -v '^++' \
    | awk -F'\t' '$6 == "against-control" && $4 !~ /Human direction/ {print "  " $3}')
  [ -z "$overrides" ] || fail "a ruling goes against a required security control, which is a stop, not a ruling. Hand back and let the human decide; a run may log it only with the human's words ('Human direction: ...') in its why:
$overrides"
  # A ticket that edits deploy/ changes what reaches the cluster: it stays inside the product's namespaces.
  if [ -d "$clone/deploy/overlays" ]; then
    for env in dev qa prod; do
      [ -d "$clone/deploy/overlays/$env" ] || continue
      m=$(bash "$(dirname "$0")/manifests.sh" "$clone" "$env" HEAD 2>&1) || fail "deploy/overlays/$env: $(echo "$m" | head -8)"
    done
  fi
  check_green
  echo "RISK $level" ;;
verify)
  static_base --page
  f="$fd/verify-report.md"
  [ -f "$f" ] || fail "verify-report.md does not exist"
  changed .factory/verify-report.md
  verdict=$(sed -nE 's/^Verdict:[[:space:]]*(VERIFIED|NOT VERIFIED|INCONCLUSIVE)[[:space:]]*$/\1/p' "$f" | head -1)
  [ -n "$verdict" ] || fail "verify-report.md needs a line 'Verdict: VERIFIED', 'Verdict: NOT VERIFIED' or 'Verdict: INCONCLUSIVE'"
  committed
  # Each finding that survived the adversaries goes somewhere: a ticket, or a logged ruling the
  # release note will name. A note in the report is neither.
  bad=$(awk '/^## Interrogation/{on=1; next} on && /^## /{on=0} on' "$f" \
    | awk '/^### /{if (t != "" && !ok) print t; t=$0; ok=0; next} /^(Ticket: #[0-9]+|Ruled: row [0-9]+)/{ok=1} END{if (t != "" && !ok) print t}')
  [ -z "$bad" ] || fail "verify-report.md: each finding under Interrogation (one '### ' heading each) needs a line 'Ticket: #<n>' or 'Ruled: row <r>' (its row in decisions.tsv). Without one: $bad"
  for r in $(sed -nE 's/^Ruled: row ([0-9]+).*/\1/p' "$f"); do
    awk -F'\t' -v r="$r" 'NR == r + 1 && $4 ~ /Ruling/ {f=1} END{exit !f}' "$fd/decisions.tsv" 2>/dev/null \
      || fail "verify-report.md cites decisions.tsv row $r, which is not a ruling (row 1 is the first after the header; its why starts 'Ruling:')"
  done
  t=$(tmp_cites "$f" "$fd/evidence/verify/walkthrough.md"); [ -z "$t" ] || fail "verify-report.md cites temp files, which nobody can replay: $t. Copy each proof under .factory/evidence/verify/ and cite that path"
  # A ticket the human deferred (factory:gave-up, as the build loop skips it) is not work this release waits on;
  # ship names it in Attention.
  open=$(tickets_json | jq '[.[] | select(.state == "OPEN") | select(([.labels[].name] | index("factory:gave-up")) == null)] | length')
  if [ "$verdict" = VERIFIED ]; then
    [ "$open" = 0 ] || fail "verdict is VERIFIED but $open factory:ticket issue(s) are open (and not factory:gave-up)"
    walkthrough
    check_green
  else
    [ "$open" != 0 ] || fail "verdict is $verdict but no ticket was filed. File one ready-for-agent factory:ticket issue per failure"
  fi
  echo "VERDICT $verdict" ;;
deploy)
  # What this stage writes (the server, the image, the manifests, the smoke test) used to land with no
  # reviewer; both of hello-word's verify failures were in it.
  record "$fd/reviews/deploy.md" "the deploy review record" "have a fresh reviewer read this stage's diff against the spec and the security review, and save the report there"
  for p in Dockerfile deploy/base/kustomization.yaml deploy/overlays/dev/kustomization.yaml \
           deploy/overlays/qa/kustomization.yaml deploy/overlays/prod/kustomization.yaml deploy/smoke.sh docs/deployment.md; do
    [ -f "$clone/$p" ] || fail "$p does not exist"
  done
  for env in dev qa prod; do
    kubectl kustomize "$clone/deploy/overlays/$env" > /tmp/factory-$$-$env.yaml 2>&1 \
      || fail "kubectl kustomize deploy/overlays/$env failed: $(tail -5 /tmp/factory-$$-$env.yaml)"
    slug=$(slug_of "$clone")
    grep -qE "^[[:space:]]*namespace: $slug-$env\$" /tmp/factory-$$-$env.yaml \
      || fail "deploy/overlays/$env does not put its objects in namespace $slug-$env"
    grep -qE "imagePullPolicy: (IfNotPresent|Never)" /tmp/factory-$$-$env.yaml \
      || fail "deploy/overlays/$env: containers must set imagePullPolicy: IfNotPresent (the image is pinned by digest from the cluster's registry)"
    grep -qE "^[[:space:]]*(- )?image: $slug\$" /tmp/factory-$$-$env.yaml \
      || fail "deploy/overlays/$env: the product's container must use 'image: $slug' with no registry and no tag (Flux sets both at promotion)"
    # The fleet sets each environment's hostname by replacing the first Ingress rule's host.
    awk '/^kind: Ingress$/{i=1} /^---$/{i=0} i && /^[[:space:]]*- host: /{f=1} END{exit !f}' /tmp/factory-$$-$env.yaml \
      || fail "deploy/overlays/$env needs an Ingress whose first rule has a host (the platform sets the real hostname at promotion)"
    rm -f /tmp/factory-$$-$env.yaml
    # What it applies stays in its namespace, and its pods carry the hardening baseline.
    m=$(bash "$(dirname "$0")/manifests.sh" "$clone" "$env" HEAD --baseline 2>&1) || fail "deploy/overlays/$env: $(echo "$m" | head -8)"
  done
  grep -qE '^## Rollback' "$clone/docs/deployment.md" || fail "docs/deployment.md needs a '## Rollback' section"
  committed; check_green ;;
ship)
  static_base --page
  [ -f "$fd/RELEASE.md" ] || fail ".factory/RELEASE.md does not exist"
  version=$(head -1 "$fd/RELEASE.md" | sed -nE 's/.*[^0-9A-Za-z]v([0-9]+\.[0-9]+\.[0-9]+).*/\1/p')
  [ -n "$version" ] || fail ".factory/RELEASE.md's first line must name the version, like '# Title v0.1.0'"
  [ -f "$clone/README.md" ] || fail "README.md does not exist"
  grep -qF -- "$version" "$clone/CHANGELOG.md" 2>/dev/null || fail "CHANGELOG.md has no entry for $version"
  grep -qiE '^## Attention' "$fd/RELEASE.md" || fail "RELEASE.md has no '## Attention' section"
  git -C "$clone" fetch -q --tags origin
  git -C "$clone" rev-parse -q --verify "refs/tags/v$version" >/dev/null && fail "tag v$version already exists. Pick the next version."
  # Every high-risk ticket since the last release is in front of the human at checkpoint 4.
  last=$(git -C "$clone" tag --merged HEAD -l 'v*' | grep -vE -- '-rc\.' | sort -V | tail -1)
  attention=$(section "$fd/RELEASE.md" "Attention")
  unnamed=""
  for rr in $(git -C "$clone" ls-files '.factory/reviews/issue-*-risk.md'); do
    [ -n "$last" ] && [ -z "$(git -C "$clone" diff --name-only "$last" HEAD -- "$rr")" ] && continue
    grep -qE '^Risk:[[:space:]]*high[[:space:]]*$' "$clone/$rr" || continue
    n=$(basename "$rr" | sed -E 's/^issue-([0-9]+)-risk\.md$/\1/')
    echo "$attention" | grep -qE "#$n([^0-9]|\$)" || unnamed="$unnamed #$n"
  done
  [ -z "$unnamed" ] || fail "RELEASE.md's Attention section does not name the high-risk ticket(s)$unnamed. Name each, with what made it high-risk (its .factory/reviews/issue-<n>-risk.md) and what the adversary tried."
  # Every finding verify ruled on instead of ticketing is in front of the human.
  unnamed=$(sed -nE 's/^Ruled: row ([0-9]+).*/\1/p' "$fd/verify-report.md" 2>/dev/null \
    | while read -r r; do echo "$attention" | grep -qE "row $r([^0-9]|\$)" || printf ' %s' "$r"; done)
  [ -z "$unnamed" ] || fail "RELEASE.md's Attention section does not name the verify finding(s) ruled at decisions.tsv row(s)$unnamed. Name each as 'row <r>', with what it is and why it ships"
  # Nothing is left parked in a carried fact with no issue to fix it.
  parked=$(grep -E '^carry\.' "$fd/ledger" 2>/dev/null | grep -iE 'parked|belongs in (a|the) (build |later )?ticket|for a later ticket|follow-up' | grep -vE '#[0-9]+' | cut -c1-120)
  [ -z "$parked" ] || fail "a carried fact parks work with no issue to do it. File the issue (or have the human rule on it) and name its number in the fact:
$parked"
  # Every required security control the product does not meet, by the human's direction, is named too.
  unnamed=$(awk -F'\t' '$6 == "against-control" {print substr($3, 1, 40)}' "$fd/decisions.tsv" 2>/dev/null \
    | while IFS= read -r d; do echo "$attention" | grep -qF -- "$d" || echo "  $d"; done)
  [ -z "$unnamed" ] || fail "RELEASE.md's Attention section does not name the ruling(s) against a required security control (result against-control in decisions.tsv). Quote each decision, with the human's direction:
$unnamed"
  # Every finding the scanner makes in the whole repo, old code included, is in front of the human.
  if ! scan all; then
    unnamed=$(echo "$scan_out" | while read -r _ _ _ at _; do at=${at%:}; echo "$attention" | grep -qF -- "$at" || echo "  $at"; done)
    [ -z "$unnamed" ] || fail "the security scan (sast.sh <clone> all) flags code that RELEASE.md's Attention section does not name. Name each by <path>:<line>, with whether it is real and what was done about it:
$unnamed
All findings:
$scan_out"
  fi
  committed; changed .factory/RELEASE.md; check_green
  echo "VERSION $version" ;;
*) die "unknown stage: $stage" ;;
esac
rm -f "$failed"
# The commit this gate passed. land.sh lands exactly this commit or nothing.
head=$(git -C "$clone" rev-parse HEAD)
mkdir -p "$fd/out"; echo "$head" > "$fd/out/gated.$(echo "$branch" | tr '/' '_')"
echo "HEAD $head"
echo "PASS $stage"
