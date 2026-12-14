#!/usr/bin/env bash
# checkpoint.sh <owner/repo> <pr> [--since <comment-id>] [--wait]
#
# Read what the human did with a checkpoint pull request. The human answers on GitHub:
#   merge the PR (or approve it, when a ruleset requires that)  -> approved
#   comment "/revise <notes>"        -> run the stage again with the notes
#   comment "/accept-risk <reason>"  -> recorded; the merge that follows accepts the risk
#   comment "/build <ids>"           -> (security) recorded; the merge that follows builds those
#                                       advisories too, e.g. "/build A1, A4"
#   comment "/reject <notes>"        -> (production) the notes become tickets; close the PR
#   close the PR (or "/stop")        -> stop the line
#
# Only an approver's actions count (factory.toml `approvers`, default the repo owner's login).
# A slash comment from anyone else, the factory's bot included, is ignored. A merge by anyone
# else is a VIOLATION: nothing may be built on it.
# Only comments newer than --since count, so an answered /revise is not read twice.
#
# Prints the outcome on the first line, then the human's words verbatim:
#   MERGED              (followed by any /accept-risk text, then a line "BUILD <ids>" per /build)
#   REVISE <comment-id> (followed by the notes, then any inline review comments as path:line: text)
#   REJECTED <comment-id>
#   STOPPED
#   VIOLATION <who>     merged or closed-with-reject by someone who is not an approver
#   ERROR <why>         GitHub could not be read 10 times in a row (only with --wait)
#   PENDING             (only without --wait)
# With --wait it polls every 60 seconds until the outcome is not PENDING.
set -uo pipefail
. "$(dirname "$0")/lib.sh"

repo=${1:?usage: checkpoint.sh <owner/repo> <pr> [--since <id>] [--wait]}; pr=${2:?usage}; shift 2
since=0; wait=""
while [ $# -gt 0 ]; do
  case "$1" in --since) since=$2; shift 2 ;; --wait) wait=1; shift ;; *) die "unknown argument $1" ;; esac
done
allowed=$(approvers | jq -R . | jq -sc 'map(ascii_downcase)')
[ "$allowed" != "[]" ] || die "no approvers: set approvers in factory.toml or log in with gh"
if ! have_bot; then
  info "warning: no factory bot is set up, so the factory and the human share one GitHub identity and this check cannot tell them apart (docs/BOT-SETUP.md)."
fi

commands() { # an approver's slash commands newer than --since, as "<id>\t<command>\t<text>"
  gh api "repos/$repo/issues/$pr/comments" --paginate \
    --jq ".[] | select(.id > $since) | select((.user.login | ascii_downcase) as \$u | $allowed | index(\$u)) | select(.body | test(\"^\\\\s*/(revise|reject|accept-risk|build|stop)\\\\b\")) | [(.id|tostring), (.body | capture(\"^\\\\s*/(?<c>[a-z-]+)\").c), (.body | sub(\"^\\\\s*/[a-z-]+\\\\s*\"; \"\"))] | @tsv"
}
inline() { # an approver's inline review comments, newer than --since by time of the /revise
  gh api "repos/$repo/pulls/$pr/comments" --paginate \
    --jq ".[] | select((.user.login | ascii_downcase) as \$u | $allowed | index(\$u)) | \"\(.path):\(.line // .original_line // 0): \(.body | gsub(\"\\n\"; \" \"))\"" 2>/dev/null
}
words() { printf '%b\n' "$1"; } # @tsv escapes newlines and tabs; restore them

outcome() {
  local view state by cmds line id cmd text
  view=$(gh pr view "$pr" -R "$repo" --json state,mergedBy 2>/dev/null) || return 1
  state=$(echo "$view" | jq -r .state); by=$(echo "$view" | jq -r '.mergedBy.login // ""')
  cmds=$(commands) || return 1
  case "$state" in
    MERGED)
      is_approver "$by" || { echo "VIOLATION $by"; return 0; }
      echo "MERGED"
      echo "$cmds" | awk -F'\t' '$2=="accept-risk"' | while IFS=$'\t' read -r id cmd text; do words "$text"; done
      echo "$cmds" | awk -F'\t' '$2=="build"' | while IFS=$'\t' read -r id cmd text; do echo "BUILD $(words "$text" | head -1)"; done
      return 0 ;;
    CLOSED)
      line=$(echo "$cmds" | awk -F'\t' '$2=="reject"' | tail -1)
      if [ -n "$line" ]; then IFS=$'\t' read -r id cmd text <<< "$line"; echo "REJECTED $id"; words "$text"
      else echo "STOPPED"; fi
      return 0 ;;
  esac
  line=$(echo "$cmds" | awk -F'\t' '$2=="stop"' | tail -1)
  [ -n "$line" ] && { echo "STOPPED"; return 0; }
  line=$(echo "$cmds" | awk -F'\t' '$2=="revise"' | tail -1)
  if [ -n "$line" ]; then
    IFS=$'\t' read -r id cmd text <<< "$line"; echo "REVISE $id"; words "$text"
    text=$(inline); [ -n "$text" ] && { echo; echo "Inline review comments:"; echo "$text"; }
    return 0
  fi
  echo "PENDING"
}

fails=0
while :; do
  if out=$(outcome); then fails=0
  else
    fails=$((fails + 1)); out="PENDING"
    [ -z "$wait" ] && { echo "ERROR could not read $repo#$pr from GitHub"; exit 1; }
    [ $fails -ge 10 ] && { echo "ERROR could not read $repo#$pr from GitHub 10 times in a row (is gh logged in?)"; exit 1; }
  fi
  if [ "$(echo "$out" | head -1)" != PENDING ] || [ -z "$wait" ]; then echo "$out"; exit 0; fi
  sleep 60
done
