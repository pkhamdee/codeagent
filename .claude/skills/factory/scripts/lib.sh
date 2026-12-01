# Shared helpers for the factory scripts. Sourced, never run. Works on macOS bash 3.2.
# The scripts do the mechanical, must-be-exact steps; the factory skill decides when.

FACTORY_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"
export GH_PROMPT_DISABLED=1 NO_COLOR=1

die() { echo "error: $*" >&2; exit 1; }
info() { echo "$*" >&2; }

# cfg <key> <default>: read a `key = value` line from factory.toml.
cfg() {
  local v
  v=$(sed -n "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*//p" "$FACTORY_ROOT/factory.toml" 2>/dev/null \
      | head -1 | sed 's/[[:space:]]*#.*$//; s/^"//; s/"$//')
  echo "${v:-$2}"
}

work_dir() { local d; d=$(cfg work_dir "~/repos/factory-work"); echo "${d/#\~/$HOME}"; }

owner() {
  local o; o=$(cfg github_owner "")
  [ -n "$o" ] && { echo "$o"; return; }
  gh api user --jq .login 2>/dev/null || die "gh is not logged in. Run: gh auth login"
}

slugify() {
  echo "$1" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9]+/-/g; s/^-+//; s/-+$//' \
    | cut -d- -f1-6 | cut -c1-48 | sed -E 's/-+$//'
}

# repo_of <clone>: owner/name from the clone's origin.
repo_of() {
  git -C "$1" remote get-url origin 2>/dev/null \
    | sed -E 's#^(https://github.com/|git@github.com:|ssh://git@github.com/)##; s#\.git$##'
}

default_branch() {
  local b
  b=$(git -C "$1" symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null)
  if [ -z "$b" ]; then
    git -C "$1" remote set-head origin --auto >/dev/null 2>&1
    b=$(git -C "$1" symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null)
  fi
  b=${b#origin/}; echo "${b:-main}"
}

# ahead <clone> <branch> [base]: commits on branch not on base (default: main).
ahead() { git -C "$1" rev-list --count "origin/${3:-$(default_branch "$1")}..$2" 2>/dev/null || echo 0; }

dirty() { git -C "$1" status --porcelain; }

commit_all() {
  git -C "$1" add -A
  git -C "$1" commit -q -m "$2" 2>/dev/null \
    || git -C "$1" -c user.name=factory -c user.email=factory@localhost commit -q -m "$2"
}

# carry <clone> <target>: what every later run must be told. Prints each human direction
# (ledger direction.*, recorded verbatim at checkpoints) and each fact carried to this target
# (ledger carry.<target>.*, where target is a stage name or a ticket number).
carry() {
  local f="$1/.factory/ledger"; [ -f "$f" ] || return 0
  sed -n "s/^direction\.\([^=]*\)=/Human direction at checkpoint \1: /p" "$f"
  sed -n "s/^carry\.$2\.[^=]*=/Carried fact: /p" "$f"
  sed -n "s/^carry\.all\.[^=]*=/Carried fact: /p" "$f"
}

# ledger <clone> get <key> | set <key> <value> | show
# The conductor's own record of where a product stands. Local, not committed.
ledger() {
  local f="$1/.factory/ledger"; touch "$f"
  case "$2" in
    get) sed -n "s/^$3=//p" "$f" | tail -1 ;;
    set) grep -v "^$3=" "$f" > "$f.tmp" || true; echo "$3=$4" >> "$f.tmp"; mv "$f.tmp" "$f" ;;
    show) cat "$f" ;;
  esac
}

# wait_checks <repo> <pr> <branch> <clone>: wait until every check on the PR is done.
# Prints nothing and returns 0 when all passed; prints the reason and returns 1 otherwise.
wait_checks() {
  local repo=$1 pr=$2 branch=$3 clone=$4 deadline first rollup n pending bad run
  local has_ci=""
  [ -n "$(git -C "$clone" ls-tree -r --name-only "$branch" .github/workflows 2>/dev/null)" ] && has_ci=1
  deadline=$(( $(date +%s) + $(cfg ci_timeout_min 30) * 60 ))
  first=$(( $(date +%s) + 180 ))
  while :; do
    rollup=$(gh pr view "$pr" -R "$repo" --json statusCheckRollup --jq '.statusCheckRollup')
    n=$(echo "$rollup" | jq 'length')
    if [ "$n" = 0 ]; then
      [ -z "$has_ci" ] && return 0
      if [ "$(date +%s)" -gt "$first" ]; then
        echo "the repo has workflows but no check started on pull request #$pr within 3 minutes"; return 1
      fi
    else
      pending=$(echo "$rollup" | jq '[.[] | select((.status // .state) | IN("QUEUED","IN_PROGRESS","PENDING","WAITING","REQUESTED","EXPECTED"))] | length')
      if [ "$pending" = 0 ]; then
        bad=$(echo "$rollup" | jq -r '.[] | select((.conclusion // .state) | IN("SUCCESS","NEUTRAL","SKIPPED") | not) | "\(.name // .context): \(.conclusion // .state) \(.detailsUrl // .targetUrl // "")"')
        [ -z "$bad" ] && return 0
        echo "CI failed on pull request #$pr:"; echo "$bad"
        run=$(echo "$bad" | sed -nE 's#.*/actions/runs/([0-9]+).*#\1#p' | head -1)
        if [ -n "$run" ]; then
          echo "Failed log, last lines:"
          gh run view "$run" -R "$repo" --log-failed 2>/dev/null | tail -40
        fi
        return 1
      fi
    fi
    [ "$(date +%s)" -gt "$deadline" ] && { echo "checks on #$pr still running after $(cfg ci_timeout_min 30) minutes"; return 1; }
    sleep 20
  done
}

# land <clone> <branch> <title> <body-file> [--checkpoint] [--base <branch>]: push, open or update
# the PR (into main, or --base, e.g. release/0.x for a hotfix), wait for CI, merge (--method
# squash|merge|rebase overrides factory.toml), and bring local main up to date. Returns 0 when merged or nothing to land.
# With --checkpoint the PR is labelled factory:checkpoint and left open for the human, whose
# merge is the approval; it prints the PR number once CI is green. A checkpoint PR is never
# merged by the factory, with or without the flag.
land() {
  local clone=$1 branch=$2 title=$3 body=$4 mode="" base="" method="" repo main pr url err
  shift 4
  while [ $# -gt 0 ]; do
    case "$1" in --checkpoint) mode=--checkpoint; shift ;; --base) base=$2; shift 2 ;; --method) method=$2; shift 2 ;; *) echo "land: unknown argument $1"; return 1 ;; esac
  done
  repo=$(repo_of "$clone"); main=$(default_branch "$clone"); base=${base:-$main}
  git -C "$clone" fetch -q --prune origin
  [ "$(ahead "$clone" "$branch" "$base")" = 0 ] && { info "nothing to land on $branch"; return 0; }
  git -C "$clone" push -q -u origin "$branch" 2>/dev/null \
    || git -C "$clone" push -q -u --force-with-lease origin "$branch" || { echo "push of $branch failed"; return 1; }
  pr=$(gh pr list -R "$repo" --head "$branch" --state open --json number --jq '.[0].number // empty')
  if [ -n "$pr" ]; then
    gh pr edit "$pr" -R "$repo" --title "$title" --body-file "$body" >/dev/null
  else
    url=$(gh pr create -R "$repo" --base "$base" --head "$branch" --title "$title" --body-file "$body") \
      || { echo "could not open a pull request for $branch"; return 1; }
    pr=${url##*/}
  fi
  if [ "$mode" = --checkpoint ]; then
    gh label create factory:checkpoint -R "$repo" --color d93f0b --description "Waiting for the human: merge to approve, /revise to change, close to stop" --force >/dev/null 2>&1 || true
    gh pr edit "$pr" -R "$repo" --add-label factory:checkpoint >/dev/null
  fi
  info "pull request #$pr: waiting for checks"
  err=$(wait_checks "$repo" "$pr" "$branch" "$clone") || { echo "$err"; return 1; }
  if [ "$mode" = --checkpoint ]; then info "checkpoint pull request #$pr is green and waits for the human"; echo "$pr"; return 0; fi
  if gh pr view "$pr" -R "$repo" --json labels --jq '.labels[].name' | grep -qx factory:checkpoint; then
    echo "pull request #$pr is a checkpoint: only the human merges it"; return 1
  fi
  if ! gh pr merge "$pr" -R "$repo" "--${method:-$(cfg merge_method squash)}" --delete-branch >/dev/null 2>&1; then
    [ "$(gh pr view "$pr" -R "$repo" --json state --jq .state)" = MERGED ] \
      || { echo "merging pull request #$pr failed"; return 1; }
  fi
  git -C "$clone" fetch -q --prune origin
  git -C "$clone" checkout -q "$main" 2>/dev/null
  git -C "$clone" reset -q --hard "origin/$main"
  git -C "$clone" branch -q -D "$branch" 2>/dev/null
  info "merged pull request #$pr"
  echo "$pr"
}
