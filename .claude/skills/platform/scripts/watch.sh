#!/usr/bin/env bash
# watch.sh [once]      finish any production promotion the human merged while no conductor was
#                      running: for every product whose prod pin in the fleet has no Deployment
#                      recorded yet, tag and publish the release, smoke-test prod, record the
#                      result, and roll back (or open the rollback for approval) on failure.
#                      Then check that released products still work (check_prod below).
# watch.sh install     run it every 5 minutes: launchd on macOS (log ~/Library/Logs/codeagent-watch.log),
#                      a systemd timer on Linux (log: journalctl -u codeagent-watch)
# watch.sh uninstall   stop that
# watch.sh status      is it installed, and the last lines of its log
#
# Merging a production pull request deploys at once, through Flux, whether or not a Claude
# session is alive to check the result. This closes that gap with no agent involved: it only
# runs release.sh final and promote.sh --after-merge, which are safe to run twice.
set -uo pipefail
. "$(dirname "$0")/../../factory/scripts/lib.sh"
. "$(dirname "$0")/fleet-lib.sh"
F="$(dirname "$0")/../../factory/scripts"; P="$(dirname "$0")"
LABEL=com.codeagent.factory-watch; PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"; LOG="$HOME/Library/Logs/codeagent-watch.log"

# check_prod <slug> <clone> <repo> <sha>: rerun the live release's own smoke test every
# prod_check_min minutes. Two failures in a row open one issue for the human, and the first pass
# after that closes it. It never rolls back: a release that worked and then stopped is usually its
# environment. With the cluster off (a laptop), there is nothing to check.
# Its state is in a file of its own: the conductor may be writing the ledger at the same moment.
check_prod() {
  local slug=$1 clone=$2 repo=$3 sha=$4 every now at=0 fails=0 issue="" out url body st
  every=$(cfg prod_check_min 30); [ "$every" -gt 0 ] || return 0
  mkdir -p "$clone/.factory/out"; st="$clone/.factory/out/prod-check"
  [ -f "$st" ] && read -r at fails issue < "$st"
  now=$(date +%s)
  # After a first failure, look again on the next run instead of waiting.
  [ "$fails" = 1 ] || [ $((now - at)) -ge $((every * 60)) ] || return 0
  kubectl get --raw /readyz --request-timeout=5s >/dev/null 2>&1 || return 0
  url=$(app_url "$slug" prod)
  if out=$(smoke_at "$clone" "$sha" "$url"); then
    fails=0
    if [ -n "$issue" ]; then
      echo "$(date '+%F %T') $slug: prod works again"
      gh issue close "$issue" -R "$repo" --comment "$BOT_MARK: the prod smoke test passes again." >/dev/null && issue=""
    fi
  else
    fails=$((fails + 1))
    echo "$(date '+%F %T') $slug: prod smoke test failed ($fails in a row)"
    if [ "$fails" -ge 2 ] && [ -z "$issue" ]; then
      body=$(mktemp)
      printf '%s\n' "$BOT_MARK: $url passed its smoke test when it was released and now fails it, twice in a row. Nothing was rolled back." "" \
        "Commit: $sha" "" '```' "$out" '```' "" 'If the product is at fault, ship a fix with `/factory hotfix`. This issue closes itself when the smoke test passes.' > "$body"
      issue=$(gh issue create -R "$repo" --title "Production is failing its smoke test" --body-file "$body"); issue=${issue##*/}
      rm -f "$body"
    fi
  fi
  echo "$now $fails $issue" > "$st"
}

here=$(cd "$P" && pwd)
case "${1:-once}" in
install)
  if [ "$(uname)" = Darwin ]; then
    mkdir -p "$(dirname "$PLIST")" "$(dirname "$LOG")"
    cat > "$PLIST" <<XML
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>/bin/bash</string><string>$here/watch.sh</string><string>once</string></array>
  <key>StartInterval</key><integer>300</integer>
  <key>EnvironmentVariables</key><dict><key>PATH</key><string>$PATH</string><key>HOME</key><string>$HOME</string></dict>
  <key>StandardOutPath</key><string>$LOG</string>
  <key>StandardErrorPath</key><string>$LOG</string>
</dict></plist>
XML
    launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null
    launchctl bootstrap "gui/$(id -u)" "$PLIST" && echo "installed: every 5 minutes, log at $LOG"
  else
    u=/etc/systemd/system/codeagent-watch
    cat > "$u.service" <<UNIT
[Unit]
Description=codeagent: finish production promotions nobody is watching
After=network-online.target
[Service]
Type=oneshot
Environment=PATH=$PATH
Environment=HOME=$HOME
ExecStart=/bin/bash $here/watch.sh once
UNIT
    cat > "$u.timer" <<UNIT
[Unit]
Description=codeagent watcher, every 5 minutes
[Timer]
OnBootSec=2min
OnUnitActiveSec=5min
[Install]
WantedBy=timers.target
UNIT
    systemctl daemon-reload && systemctl enable --now codeagent-watch.timer >/dev/null 2>&1 \
      && echo "installed: every 5 minutes, log: journalctl -u codeagent-watch"
  fi ;;
uninstall)
  if [ "$(uname)" = Darwin ]; then launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null; rm -f "$PLIST"
  else systemctl disable --now codeagent-watch.timer >/dev/null 2>&1; rm -f /etc/systemd/system/codeagent-watch.{service,timer}; systemctl daemon-reload; fi
  echo "uninstalled" ;;
status)
  if [ "$(uname)" = Darwin ]; then
    if launchctl print "gui/$(id -u)/$LABEL" >/dev/null 2>&1; then echo "installed"; else echo "not installed"; fi
    [ -f "$LOG" ] && tail -5 "$LOG"
  else
    systemctl is-active codeagent-watch.timer 2>/dev/null | sed 's/^active$/installed/; s/^inactive$/not installed/'
    journalctl -u codeagent-watch -n 5 --no-pager 2>/dev/null
  fi ;;
once)
  [ -d "$FC/.git" ] || exit 0
  git -C "$FC" fetch -q origin 2>/dev/null || { echo "$(date '+%F %T') cannot reach the fleet repo"; exit 0; }
  for f in $(git -C "$FC" ls-tree --name-only origin/main "$FLEET_PATH/" | grep -- '-prod\.yaml$'); do
    slug=$(basename "$f" -prod.yaml); clone="$(work_dir)/$slug"
    sha=$(git -C "$FC" show "origin/main:$f" | pin_commit /dev/stdin prod)
    suspended=$(git -C "$FC" show "origin/main:$f" | sed -nE 's|^ *suspend: (true\|false) # pin: prod suspend$|\1|p' | head -1)
    [ "$suspended" = false ] && [ -n "$sha" ] && [ "$sha" != "$ZERO_SHA" ] && [ -d "$clone/.git" ] || continue
    repo=$(repo_of "$clone")
    n=$(gh api "repos/$repo/deployments?environment=prod&sha=$sha" --jq length 2>/dev/null) || continue
    if [ "$n" != 0 ]; then                          # already proven, or already recorded as failed
      [ "$(deployment_state "$repo" prod "$sha")" = success ] && check_prod "$slug" "$clone" "$repo" "$sha"
      continue
    fi
    git -C "$clone" fetch -q --tags origin
    rc=$(git -C "$clone" tag --points-at "$sha" | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+-rc\.[0-9]+$' | sort -V | tail -1)
    [ -n "$rc" ] || { echo "$(date '+%F %T') $slug: prod is pinned to $sha, which is no release candidate. Not mine to finish."; continue; }
    version=${rc#v}; version=${version%-rc.*}
    echo "$(date '+%F %T') $slug: prod was pinned to $rc with no Deployment recorded. Finishing the release."
    if bash "$F/release.sh" "$clone" final "$version" "$rc"; then
      bash "$P/promote.sh" "$clone" prod "v$version" --after-merge 2>&1 | tail -4
    else
      echo "$(date '+%F %T') $slug: could not release v$version from $rc"
    fi
  done ;;
*) die "usage: watch.sh [once|install|uninstall|status]" ;;
esac
