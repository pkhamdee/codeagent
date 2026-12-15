# shellcheck shell=bash
# Shared helpers for the factory scripts. Sourced, never run. Works on macOS (bash 3.2, BSD
# tools) and Linux (bash 5, GNU or uutils tools): use sed_i, fmt_time, and no GNU-only flags.
# The scripts do the mechanical, must-be-exact steps; the factory skill decides when.

FACTORY_ROOT="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
export GH_PROMPT_DISABLED=1 NO_COLOR=1

die() { echo "error: $*" >&2; exit 1; }
info() { echo "$*" >&2; }

# require_reviewed: refuse to run on factory instructions nobody reviewed. CLAUDE.md, factory.yaml and
# everything tracked in skills/, workers/, stages/ and .claude/ must match the newest commit this
# checkout shares with origin/main, and nothing extra may sit where instructions are loaded from.
# Being behind main is fine.
# FACTORY_UNREVIEWED=1 skips it: the human sets it when starting Claude Code, to try a skill before
# merging it. The guard refuses a command that sets it, so a session cannot give itself the pass.
require_reviewed() {
  local base changed
  check_config
  [ "${FACTORY_UNREVIEWED:-}" = 1 ] && return 0
  base=$(git -C "$FACTORY_ROOT" merge-base HEAD origin/main 2>/dev/null) \
    || die "UNREVIEWED: cannot compare the factory with origin/main. Run 'git fetch origin' in $FACTORY_ROOT."
  changed=$(cd "$FACTORY_ROOT" && {
    git diff --name-only --no-renames "$base" -- .claude CLAUDE.md factory.yaml skills workers stages || echo "(git diff failed)"
    # No --exclude-standard: an ignored file loads just the same. .claude/skills is a link to skills/.
    git ls-files -o -- skills workers stages .claude/agents .claude/hooks .claude/commands .claude/rules \
      | { grep -vE '(^|/)(\.DS_Store|__pycache__/.*)$' || true; }
  } | sort -u)
  [ -z "$changed" ] && return 0
  echo "$changed" | sed 's/^/  /' >&2
  die "UNREVIEWED: the factory files above are not what is on origin/main. A human reviews them, then merges or removes them."
}

# cfg <key> <default>: read a `key = value` line from factory.local.toml (this machine's own
# settings, not committed), else factory.toml (the shared defaults), else the default.
# rigor <clone>: static, low, medium or high, the first word of the brief's "## Rigor" section. The scripts
# size the work by it (factory.toml low_rigor_*). High when there is no brief yet or no clear word.
rigor() {
  local r
  r=$(awk 'tolower($0) ~ /^##[ \t]*rigor/ {on=1; next} /^#/ {on=0} on && NF {print; exit}' "$1/.factory/brief.md" 2>/dev/null \
      | sed -E 's/^[^A-Za-z]*//' | grep -oiE '^(static|low|medium|high)' | tr '[:upper:]' '[:lower:]')
  echo "${r:-high}"
}
# local_toml: this machine's settings file. FACTORY_LOCAL_TOML points elsewhere: tests/run.sh uses
# it, so the tests never move the real file, which the guard of a live run reads.
local_toml() { echo "${FACTORY_LOCAL_TOML:-$FACTORY_ROOT/factory.local.toml}"; }
cfg() {
  local v f
  for f in "$(local_toml)" "$FACTORY_ROOT/factory.toml"; do
    [ -f "$f" ] || continue
    v=$(sed -n "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*//p" "$f" 2>/dev/null \
        | head -1 | sed 's/[[:space:]]*#.*$//; s/^"//; s/"$//')
    [ -n "$v" ] && { echo "${v/#\~/$HOME}"; return; }
  done
  echo "${2/#\~/$HOME}"
}

# check_config: refuse settings cfg would silently ignore. Every key factory.toml declares is
# known; factory.local.toml may set only those, or its own keys starting with x-. A typo
# (max_attemps), a line that is not `key = value`, or a key set twice in one file (cfg reads the
# first) would otherwise leave the default in force without a word. Called by require_reviewed,
# so it runs when a conductor session starts, provisions, or counts an attempt.
check_config() {
  local known f keys bad="" k
  [ -f "$FACTORY_ROOT/factory.toml" ] || return 0
  known=$(sed -n 's/^[[:space:]]*\([A-Za-z0-9_-]*\)[[:space:]]*=.*/\1/p' "$FACTORY_ROOT/factory.toml")
  local path
  for path in "$FACTORY_ROOT/factory.toml" "$(local_toml)"; do
    [ -f "$path" ] || continue
    f=$(basename "$path")
    # `|| true` throughout: the callers run with set -e and pipefail, and no match is the good case.
    k=$(grep -nvE '^[[:space:]]*(#.*)?$|^[[:space:]]*[A-Za-z0-9_-]+[[:space:]]*=' "$path" | head -1 || true)
    [ -n "$k" ] && bad="$bad
  $f:${k%%:*}: not a 'key = value' line"
    keys=$(sed -n 's/^[[:space:]]*\([A-Za-z0-9_-]*\)[[:space:]]*=.*/\1/p' "$path")
    for k in $(printf '%s\n' "$keys" | sort | uniq -d || true); do bad="$bad
  $f: '$k' is set twice (only the first counts)"; done
    for k in $(printf '%s\n' "$keys" | grep -v '^x-' | grep -vxF "$known" || true); do bad="$bad
  $f: unknown key '$k' (factory.toml declares every key; a machine's own keys start with x-)"; done
  done
  [ -z "$bad" ] || die "factory settings would be ignored:$bad"
}

# sed_i <sed args...> <file>: edit a file in place, the same way on BSD and GNU sed.
sed_i() {
  local f a; f=$(eval "printf '%s' \"\${$#}\"")   # the last argument
  local n=$(($# - 1)) args=()
  for a in "$@"; do [ ${#args[@]} -lt $n ] && args+=("$a"); done
  sed "${args[@]}" "$f" > "$f.sed.$$" && cat "$f.sed.$$" > "$f" && rm -f "$f.sed.$$"
}
# fmt_time <epoch> [format]: format a Unix time (BSD date -r and GNU date -d differ; perl does not).
fmt_time() { perl -MPOSIX -e 'print strftime($ARGV[1] // "%H:%M", localtime($ARGV[0])), "\n"' "$1" "${2:-%H:%M}"; }

# --- identities -----------------------------------------------------------------------------
# The factory acts on GitHub as a bot account when one is set up (docs/BOT-SETUP.md): its token
# is in bot_token_file, and every script uses it by default. Only setup steps that need an admin
# (creating a repo, rulesets, deploy keys) call as_owner, which falls back to the human's own
# gh login. With no bot, the factory and the human share one identity and approvals cannot be
# told apart from the factory's own actions: checkpoint.sh says so.
bot_token_file() { local f; f=$(cfg bot_token_file "~/.config/codeagent/bot-token"); echo "${f/#\~/$HOME}"; }
have_bot() { [ -s "$(bot_token_file)" ]; }
as_bot() { if have_bot; then GH_TOKEN=$(cat "$(bot_token_file)"); export GH_TOKEN; fi; }
as_owner() { unset GH_TOKEN GITHUB_TOKEN; }
bot_login() { have_bot && GH_TOKEN=$(cat "$(bot_token_file)") gh api user --jq .login 2>/dev/null; }
# approvers: the GitHub logins whose merges and slash comments count at a checkpoint.
approvers() {
  local a; a=$(cfg approvers "")
  if [ -n "$a" ]; then echo "$a" | tr ', ' '\n\n' | sed '/^$/d'; else (as_owner; gh api user --jq .login 2>/dev/null); fi
}
is_approver() { approvers | grep -qixF "$1"; }
as_bot
# git_net <args>: git for pushes. With a bot, authenticate as the bot whatever credential
# helper the human's own git uses, so pushes are the factory's, not the human's.
git_net() {
  if have_bot; then git -c credential.helper= -c 'credential.helper=!gh auth git-credential' "$@"; else git "$@"; fi
}

# protect_repo <owner/repo>: main changes only by pull request; release tags are never moved or
# deleted. With a bot, files listed in CODEOWNERS also need the owner's approving review, which
# is what makes a checkpoint an approval GitHub enforces.
protect_repo() {
  local repo=$1 co=false bypass="[]" body id
  # With a bot: code owner review is required, and only a repository admin (the owner, never the
  # bot, which has write access) may bypass it, for their own setup pull requests.
  if have_bot; then co=true; bypass='[{"actor_id":5,"actor_type":"RepositoryRole","bypass_mode":"pull_request"}]'; fi
  body=$(cat <<JSON
{"name":"Protect main","target":"branch","enforcement":"active",
 "bypass_actors":$bypass,
 "conditions":{"ref_name":{"include":["~DEFAULT_BRANCH"],"exclude":[]}},
 "rules":[{"type":"deletion"},{"type":"non_fast_forward"},
  {"type":"pull_request","parameters":{"required_approving_review_count":0,"dismiss_stale_reviews_on_push":true,
   "require_code_owner_review":$co,"require_last_push_approval":false,"required_review_thread_resolution":false}}]}
JSON
)
  id=$(gh api "repos/$repo/rulesets" --jq '.[] | select(.name=="Protect main") | .id' 2>/dev/null)
  if [ -n "$id" ]; then echo "$body" | gh api -X PUT "repos/$repo/rulesets/$id" --input - >/dev/null 2>&1
  else echo "$body" | gh api -X POST "repos/$repo/rulesets" --input - >/dev/null 2>&1; fi \
    || info "warning: could not protect main on $repo (GitHub Free does not enforce rulesets on private repos)."
  gh api "repos/$repo/rulesets" --jq '.[].name' 2>/dev/null | grep -qx "Protect release tags" || \
  gh api -X POST "repos/$repo/rulesets" --input - >/dev/null 2>&1 <<'JSON' || true
{"name":"Protect release tags","target":"tag","enforcement":"active",
 "conditions":{"ref_name":{"include":["refs/tags/v*"],"exclude":[]}},
 "rules":[{"type":"deletion"},{"type":"update"}]}
JSON
}

# invite_bot <owner/repo>: give the bot write access and accept the invitation as the bot.
invite_bot() {
  have_bot || return 0
  local repo=$1 bot id; bot=$(bot_login) || return 0
  gh api "repos/$repo/collaborators/$bot" >/dev/null 2>&1 && return 0
  gh api -X PUT "repos/$repo/collaborators/$bot" -f permission=push >/dev/null || { info "warning: could not invite $bot to $repo"; return 0; }
  id=$(GH_TOKEN=$(cat "$(bot_token_file)") gh api user/repository_invitations --jq ".[] | select(.repository.full_name==\"$repo\") | .id" 2>/dev/null | head -1)
  [ -n "$id" ] && GH_TOKEN=$(cat "$(bot_token_file)") gh api -X PATCH "user/repository_invitations/$id" >/dev/null 2>&1
  info "invited $bot to $repo"
}

# codeowners <dir> <owner-login> <path>...: write .github/CODEOWNERS for the paths a human must approve.
codeowners() {
  local dir=$1 who=$2 p; shift 2
  mkdir -p "$dir/.github"
  { echo "# Changes to these files need the owner's approving review (the factory's checkpoints)."
    for p in "$@" /.github/CODEOWNERS; do echo "$p @$who"; done; } > "$dir/.github/CODEOWNERS"
}

# Everything the factory writes on GitHub (pull request descriptions, issues, comments) starts
# with this marker, so the human can tell it from their own actions at a glance. With no bot
# account the factory posts as the human, and this is the only sign it was the factory.
BOT_MARK="🤖 codeagent"
# mark_body <file>: put the marker line first, unless the file already starts with it.
mark_body() {
  local f=$1; [ -f "$f" ] || return 0
  head -1 "$f" | grep -qF "$BOT_MARK" && return 0
  { printf '> %s · written by the factory, not by a human.\n\n' "$BOT_MARK"; cat "$f"; } > "$f.mark.$$" && mv "$f.mark.$$" "$f"
}

# with_timeout <seconds> <command...>: run it, kill it at the deadline (exit 142). macOS has no timeout(1).
with_timeout() { local s=$1; shift; perl -e 'alarm shift; exec @ARGV or die "exec: $!"' "$s" "$@"; }

# scrubbed <dir> <command...>: run agent-written code (check.sh, smoke.sh) without the factory's
# credentials: an empty HOME (no gh login, no git credentials, no kubeconfig) and a minimal
# environment. Docker stays reachable, since tests build and run containers.
scrubbed() {
  local dir=$1 home; shift
  # A home of its own that persists per product, so package caches survive between runs.
  if [ -d "$dir/.factory" ]; then home="$dir/.factory/out/home"; mkdir -p "$home"; else home=$(mktemp -d); fi
  ( cd "$dir" && env -i HOME="$home" PATH="$PATH" LANG="${LANG:-en_US.UTF-8}" TMPDIR="${TMPDIR:-/tmp}" \
      DOCKER_HOST="$(docker_host)" CI=1 "$@" )
}

docker_host() {
  local d; d=$(cfg docker_host "")
  if [ -z "$d" ]; then
    if [ -S "$HOME/.rd/docker.sock" ]; then d="unix://$HOME/.rd/docker.sock"; else d="unix:///var/run/docker.sock"; fi
  fi
  echo "${d/unix:\/\/~/unix://$HOME}"
}
work_dir() { cfg work_dir "~/repos/factory-work"; }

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
  git -C "$1" config --get remote.origin.url 2>/dev/null \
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
  local f="$1/.factory/ledger" line; [ -f "$f" ] || return 0
  { sed -n "s/^direction\.\([^=]*\)=/Human direction at checkpoint \1: /p" "$f"
    sed -n "s/^carry\.$2\.[^=]*=/Carried fact: /p" "$f"
    sed -n "s/^carry\.all\.[^=]*=/Carried fact: /p" "$f"; } | while IFS= read -r line; do _dec "$line"; done
}

# Ledger values are one line each: newlines and backslashes are escaped on the way in.
_enc() { local s=${1//\\/\\\\}; s=${s//$'\n'/\\n}; printf '%s' "$s"; }
_dec() { printf '%b\n' "$1"; }

# ledger <clone> get <key> | set <key> <value> | show
# The conductor's own record of where a product stands. Local, not committed.
# main_clone <dir>: the product's clone, also when <dir> is one of its worktrees (worktree.sh), so
# every working copy shares the one ledger.
main_clone() {
  local d; d=$(git -C "$1" rev-parse --git-common-dir 2>/dev/null) || { echo "$1"; return; }
  case "$d" in /*) ;; *) d="$(cd "$1" && cd "$d" && pwd -P)" ;; esac
  echo "${d%/.git}"
}
# slug_of <dir>: the product's slug, the name of its clone, also from a worktree, whose own
# directory is named after its branch (hello-world #13-#15 failed the manifests check on that).
slug_of() { basename "$(main_clone "$1")"; }
ledger() {
  local f; f="$(main_clone "$1")/.factory/ledger"; mkdir -p "${f%/ledger}"; touch "$f"
  case "$2" in
    get) local v; v=$(grep -F "$3=" "$f" | grep "^$3=" | tail -1); [ -n "$v" ] && _dec "${v#*=}" ;;
    set) grep -vF "$3=" "$f" > "$f.tmp" || true; grep -F "$3=" "$f" | grep -v "^$3=" >> "$f.tmp" || true
         printf '%s=%s\n' "$3" "$(_enc "$4")" >> "$f.tmp"; mv "$f.tmp" "$f" ;;
    del) grep -v "^$3=" "$f" > "$f.tmp" || true; mv "$f.tmp" "$f" ;;
    show) cat "$f" ;;
  esac
}

# unported <clone> <release-branch>: release-branch commits that main does not have. A commit
# counts as on main when `git cherry` finds its patch there, or when a commit on main says it
# was cherry-picked from it (`-x`), which covers a forward-port whose conflict had to be resolved.
unported() {
  local clone=$1 rb=$2 main c; main=$(default_branch "$clone")
  git -C "$clone" cherry "origin/$main" "origin/$rb" 2>/dev/null | sed -n 's/^+ //p' | while read -r c; do
    [ "$(git -C "$clone" rev-list --parents -n1 "$c" | wc -w)" -gt 2 ] && continue   # a merge of main
    git -C "$clone" log "origin/$main" --format=%b --grep "cherry picked from commit $c" -1 | grep -q . && continue
    echo "$c"
  done
}

# The domain apps are served under (factory.toml app_domain): <slug>-dev.<domain>,
# <slug>-qa.<domain>, <slug>.<domain>. "localhost" on a laptop; a public domain on a server.
APP_DOMAIN=$(cfg app_domain localhost)
# A Traefik certificate resolver name (factory.toml tls_resolver) turns on HTTPS with Let's Encrypt.
TLS_RESOLVER=$(cfg tls_resolver "")
app_host() { case "$2" in prod) echo "$1.$APP_DOMAIN" ;; *) echo "$1-$2.$APP_DOMAIN" ;; esac; }   # <slug> <env>
app_url() { if [ -n "$TLS_RESOLVER" ]; then echo "https://$(app_host "$1" "$2")"; else echo "http://$(app_host "$1" "$2")"; fi; }

# deployment_state <clone> <env> <sha>: what this cluster's latest Deployment of exactly this commit
# to the environment recorded (success, failure), or nothing when there is none. Clusters share a
# product's Deployments, so only a status with this cluster's own URL counts. That also skips the
# "inactive" GitHub adds when another Deployment succeeds. Returns 1 when GitHub could not be read.
deployment_state() {
  local repo url ids id state
  repo=$(repo_of "$1"); url=$(app_url "$(slug_of "$1")" "$2")
  ids=$(gh api "repos/$repo/deployments?environment=$2&sha=$3" --jq '.[].id' 2>/dev/null) || return 1
  for id in $ids; do
    state=$(gh api "repos/$repo/deployments/$id/statuses" --jq "[.[] | select(.environment_url == \"$url\")][0].state // empty" 2>/dev/null) || return 1
    [ -n "$state" ] && { echo "$state"; return 0; }
  done
  return 0
}
# qa_passed <clone> <sha>: this cluster's QA passed exactly this commit.
qa_passed() { [ "$(deployment_state "$1" qa "$2")" = success ]; }

# wait_checks <repo> <pr> <branch> <clone>: wait until every check on the PR is done.
# Prints nothing and returns 0 when all passed; prints the reason and returns 1 otherwise.
wait_checks() {
  local repo=$1 pr=$2 branch=$3 clone=$4 deadline first rollup n pending bad run unread=0
  local has_ci=""
  [ -n "$(git -C "$clone" ls-tree -r --name-only "$branch" .github/workflows 2>/dev/null)" ] && has_ci=1
  deadline=$(( $(date +%s) + $(cfg ci_timeout_min 30) * 60 ))
  first=$(( $(date +%s) + 180 ))
  while :; do
    # Never 2>&1 here: gh prints hints on stderr, and they are not JSON.
    if ! rollup=$(gh pr view "$pr" -R "$repo" --json statusCheckRollup --jq '.statusCheckRollup' 2>/dev/null) || ! echo "$rollup" | jq -e 'type == "array"' >/dev/null 2>&1; then
      unread=$((${unread:-0} + 1))
      [ "$unread" -ge 5 ] && { echo "cannot read pull request #$pr in $repo (gh pr view failed 5 times)"; return 1; }
      sleep "${LAND_RETRY_SLEEP:-15}"; continue
    fi
    unread=0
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
  local clone=$1 branch=$2 title=$3 body=$4 mode="" base="" method="" gated="" repo main pr url err tip=""
  shift 4
  while [ $# -gt 0 ]; do
    case "$1" in --checkpoint) mode=--checkpoint; shift ;; --base) base=$2; shift 2 ;; --method) method=$2; shift 2 ;; --gated) gated=1; shift ;; *) echo "land: unknown argument $1"; return 1 ;; esac
  done
  repo=$(repo_of "$clone"); main=$(default_branch "$clone"); base=${base:-$main}
  git -C "$clone" fetch -q --prune origin
  if [ "$(ahead "$clone" "$branch" "$base")" = 0 ]; then
    [ "$mode" = --checkpoint ] && { echo "nothing to review: $branch has no commits that are not on $base"; return 1; }
    info "nothing to land on $branch"; return 0
  fi
  # --gated (land.sh): merge only the exact commit the gate passed. A runner that kept working after
  # its hand-back, or a rebase onto the remote, makes code no gate has seen.
  if [ -n "$gated" ]; then
    local rec="$clone/.factory/out/gated.$(echo "$branch" | tr '/' '_')"
    tip=$(git -C "$clone" rev-parse "$branch")
    [ -f "$rec" ] || { echo "no gate has passed $branch: run gate.sh first"; return 1; }
    [ "$(cat "$rec")" = "$tip" ] || { echo "$branch moved after its gate passed (gated $(cut -c1-12 "$rec"), now ${tip:0:12}): run the gate again"; return 1; }
    # Built beside another ticket that landed first: its check.sh never ran on the two together.
    if [ "$mode" != --checkpoint ] && ! git -C "$clone" merge-base --is-ancestor "origin/$base" "$tip"; then
      echo "BEHIND: $base moved since $branch was gated. Run worktree.sh <clone> sync $branch, gate it again, then land"; return 1
    fi
  fi
  # Never force: the remote branch may hold the human's own commits (a checkpoint they edited).
  if ! git_net -C "$clone" push -q -u origin "$branch" 2>/dev/null; then
    [ -n "$gated" ] && { echo "push of $branch failed: the remote branch has commits the gate never saw. Pull them, run the gate again, then land"; return 1; }
    if ! { git -C "$clone" pull -q --rebase origin "$branch" 2>/dev/null && git_net -C "$clone" push -q -u origin "$branch"; }; then
      git -C "$clone" rebase --abort 2>/dev/null
      echo "push of $branch failed: the remote branch has commits that do not rebase cleanly under yours"; return 1
    fi
  fi
  mark_body "$body"
  pr=$(gh pr list -R "$repo" --head "$branch" --state open --json number --jq '.[0].number // empty')
  if [ -n "$pr" ]; then
    gh pr edit "$pr" -R "$repo" --title "$title" --body-file "$body" >/dev/null
  else
    # GitHub answers 502 now and then (hello-word #5's land failed on one), and may have created the
    # pull request all the same: look for it before trying again.
    local try=0
    while :; do
      # stderr goes to its own file: gh also prints progress and hints there, and the number is read
      # from the URL on stdout (with 2>&1 the "number" was a hint line, and the wait never ended).
      url=$(gh pr create -R "$repo" --base "$base" --head "$branch" --title "$title" --body-file "$body" 2>"$body.err") \
        && { pr=$(echo "$url" | sed -nE 's#.*/pull/([0-9]+).*#\1#p' | tail -1); rm -f "$body.err"; [ -n "$pr" ] && break; }
      url=$(cat "$body.err" 2>/dev/null); rm -f "$body.err"
      pr=$(gh pr list -R "$repo" --head "$branch" --state open --json number --jq '.[0].number // empty' 2>/dev/null)
      [ -n "$pr" ] && break
      try=$((try + 1))
      if [ $try -ge 3 ] || ! echo "$url" | grep -qE 'HTTP 5[0-9][0-9]|timeout|timed out|connection reset|EOF'; then
        echo "could not open a pull request for $branch: $(echo "$url" | tail -2)"; return 1
      fi
      sleep "${LAND_RETRY_SLEEP:-15}"
    done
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
  if ! err=$(gh pr merge "$pr" -R "$repo" "--${method:-$(cfg merge_method squash)}" --delete-branch ${tip:+--match-head-commit "$tip"} 2>&1); then
    if [ "$(gh pr view "$pr" -R "$repo" --json state --jq .state)" != MERGED ]; then
      echo "merging pull request #$pr failed: $(echo "$err" | tail -3)"
      echo "If it needs a code owner's review, it changes a file only the human approves (brief, spec, security review, prod pin)."
      return 1
    fi
  fi
  git -C "$clone" fetch -q --prune origin
  local mc; mc=$(main_clone "$clone")
  if [ "$mc" != "$(cd "$clone" && pwd -P)" ]; then
    # A worktree: the clone keeps main checked out; bring it up to date. worktree.sh removes this copy.
    [ "$(git -C "$mc" branch --show-current)" = "$main" ] && [ -z "$(dirty "$mc")" ] && git -C "$mc" merge -q --ff-only "origin/$main" 2>/dev/null
  else
    git -C "$clone" checkout -q "$main" 2>/dev/null
    git -C "$clone" reset -q --hard "origin/$main"
    git -C "$clone" branch -q -D "$branch" 2>/dev/null
  fi
  info "merged pull request #$pr"
  echo "$pr"
}
