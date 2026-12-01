#!/usr/bin/env bash
# bot.sh status                 is a factory bot set up, who is it, who are the approvers
# bot.sh adopt <owner/repo>     bring an existing product repo under the bot: invite it, add
#                               CODEOWNERS for the checkpoint files by pull request, and turn on
#                               "require code owner review" in the repo's ruleset
# bot.sh adopt-fleet            the same for the fleet repo: prod pins need the owner's review
#
# See docs/BOT-SETUP.md. Run by the human (it needs the owner's own gh login).
set -uo pipefail
. "$(dirname "$0")/../../factory/scripts/lib.sh"

case "${1:-status}" in
status)
  if have_bot; then
    bot=$(bot_login) || die "the token in $(bot_token_file) does not work"
    echo "bot: $bot (token: $(bot_token_file))"
  else
    echo "bot: none. The factory acts as you, so a checkpoint approval cannot be told from the factory's own action."
    echo "     Set one up: docs/BOT-SETUP.md"
  fi
  echo "approvers: $(approvers | tr '\n' ' ')"
  have_bot && is_approver "$(bot_login)" && echo "WARNING: the bot is listed as an approver. Remove it from factory.toml approvers."
  exit 0 ;;
adopt|adopt-fleet)
  have_bot || die "no bot token at $(bot_token_file). See docs/BOT-SETUP.md"
  as_owner
  if [ "$1" = adopt-fleet ]; then
    repo="$(owner)/$(cfg fleet_repo factory-fleet)"; clone="$(work_dir)/_fleet"; paths="/clusters/local/*-prod.yaml"
  else
    repo=${2:?usage: bot.sh adopt <owner/repo>}; clone="$(work_dir)/${repo#*/}"
    paths="/.factory/brief.md /.factory/spec.md /.factory/security-review.md"
  fi
  [ -d "$clone/.git" ] || die "no clone at $clone"
  invite_bot "$repo"
  git -C "$clone" fetch -q origin; main=$(default_branch "$clone")
  git -C "$clone" checkout -q -B factory/codeowners "origin/$main"
  # shellcheck disable=SC2086
  codeowners "$clone" "${repo%%/*}" $paths
  if [ -n "$(dirty "$clone")" ]; then
    commit_all "$clone" "CODEOWNERS: the owner approves the factory's checkpoint files"
    body=$(mktemp); echo "With a factory bot, changes to these files need the owner's approving review." > "$body"
    land "$clone" factory/codeowners "CODEOWNERS for the factory's checkpoints" "$body" >/dev/null || die "could not land CODEOWNERS on $repo"
  else
    git -C "$clone" checkout -q "$main"
  fi
  protect_repo "$repo"
  echo "adopted $repo: bot invited, CODEOWNERS on main, code owner review required" ;;
*) die "usage: bot.sh status | adopt <owner/repo> | adopt-fleet" ;;
esac
