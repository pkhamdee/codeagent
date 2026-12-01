#!/usr/bin/env bash
# provision.sh <idea.md>
# Make sure the idea's GitHub repository exists, is cloned under work_dir, has the factory
# labels, and carries the idea on main. Prints two lines: the clone path, then the mode
# ("new" when the repo was created here, "feature" when it already existed).
set -euo pipefail
. "$(dirname "$0")/lib.sh"

idea=${1:?usage: provision.sh <idea.md>}
DOCKER_HOST=$(cfg docker_host "") docker info >/dev/null 2>&1 \
  || die "Docker is not reachable at $(cfg docker_host unset) (factory.toml docker_host). Start Rancher Desktop, then run again."
[ -f "$idea" ] || die "no idea file at $idea"
front() { sed -n '/^---$/,/^---$/p' "$idea" | sed -n "s/^$1:[[:space:]]*//p" | head -1 | sed 's/^"//; s/"$//'; }
title=$(front title); [ -n "$title" ] || title=$(basename "$idea" .md)
slug=$(slugify "$(basename "$idea" .md)")
repo=$(front repo); [ -n "$repo" ] || repo="$(owner)/$slug"
clone="$(work_dir)/$slug"
labels() {
  local l
  for l in "factory:spec|5319e7|The spec issue: parent of this product's tickets" \
           "factory:ticket|0e8a16|A ticket the factory builds" \
           "factory:verify|d93f0b|Filed by the verify stage for a proven failure" \
           "factory:building|fbca04|A factory run is building this ticket now" \
           "factory:built|0e8a16|Built, reviewed, and green; the conductor lands it" \
           "factory:gave-up|b60205|The factory gave up on this ticket; needs a human" \
           "factory:qa|e99695|Filed by the conductor for a failure a release candidate showed in QA" \
           "factory:hotfix|b60205|A patch built on a release branch and forward-ported to main" \
           "factory:review|e99695|Filed from the human's notes when production was rejected" \
           "factory:checkpoint|d93f0b|Waiting for the human: merge to approve, /revise to change, close to stop" \
           "ready-for-agent|c2e0c6|Fully specified, ready for an AFK agent"; do
    IFS='|' read -r n c d <<< "$l"
    gh label create "$n" -R "$repo" --color "$c" --description "$d" --force >/dev/null 2>&1 || true
  done
}
gitignore() {
  local l
  touch "$clone/.gitignore"
  for l in .factory/ledger .factory/logs/ .factory/out/; do
    grep -qxF "$l" "$clone/.gitignore" || echo "$l" >> "$clone/.gitignore"
  done
}
protect() {
  gh api "repos/$repo/rulesets" --jq '.[].name' 2>/dev/null | grep -qx "Protect main" && return 0
  gh api -X POST "repos/$repo/rulesets" --input - >/dev/null 2>&1 <<'JSON' || info "warning: could not protect main on $repo (GitHub Free does not enforce rulesets on private repos). Every change still lands by pull request."
{"name":"Protect main","target":"branch","enforcement":"active",
 "conditions":{"ref_name":{"include":["~DEFAULT_BRANCH"],"exclude":[]}},
 "rules":[{"type":"deletion"},{"type":"non_fast_forward"},
  {"type":"pull_request","parameters":{"required_approving_review_count":0,"dismiss_stale_reviews_on_push":false,
   "require_code_owner_review":false,"require_last_push_approval":false,"required_review_thread_resolution":false}}]}
JSON
}

mode=feature
if gh repo view "$repo" --json name >/dev/null 2>&1; then
  [ -d "$clone/.git" ] || { mkdir -p "$(dirname "$clone")"; gh repo clone "$repo" "$clone" -- -q; }
else
  mode=new
  mkdir -p "$clone/.factory"
  git -C "$clone" init -q -b main
  cp "$idea" "$clone/.factory/idea.md"
  gitignore
  commit_all "$clone" "factory: accept idea"
  vis=--private; [ "$(cfg private true)" = false ] && vis=--public
  gh repo create "$repo" $vis --source "$clone" --remote origin --push --description "$title" >/dev/null
  gh repo edit "$repo" --delete-branch-on-merge --enable-squash-merge >/dev/null 2>&1 || true
  git -C "$clone" remote set-head origin main >/dev/null 2>&1 || true
  labels; protect
  ledger "$clone" set mode new
  echo "$clone"; echo "$mode"; exit 0
fi

# An existing repository: the idea arrives through a pull request like any other change.
labels
mkdir -p "$clone/.factory"
git -C "$clone" fetch -q origin
main=$(default_branch "$clone")
if ! cmp -s "$idea" "$clone/.factory/idea.md" 2>/dev/null; then
  git -C "$clone" checkout -q -B factory/accept "origin/$main"
  cp "$idea" "$clone/.factory/idea.md"
  gitignore
  commit_all "$clone" "factory: accept idea"
  body=$(mktemp); echo "The idea this factory run works from." > "$body"
  land "$clone" factory/accept "factory: accept idea" "$body" >/dev/null || die "could not land the idea on $repo"
fi
ledger "$clone" set mode feature
echo "$clone"; echo "$mode"
