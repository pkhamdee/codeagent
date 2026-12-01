#!/usr/bin/env bash
# watch.sh [once]      finish any production promotion the human merged while no conductor was
#                      running: for every product whose prod pin in the fleet has no Deployment
#                      recorded yet, tag and publish the release, smoke-test prod, record the
#                      result, and roll back (or open the rollback for approval) on failure.
# watch.sh install     run it every 5 minutes with launchd (macOS), logging to
#                      ~/Library/Logs/codeagent-watch.log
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

case "${1:-once}" in
install)
  mkdir -p "$(dirname "$PLIST")" "$(dirname "$LOG")"
  cat > "$PLIST" <<XML
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>/bin/bash</string><string>$(cd "$P" && pwd)/watch.sh</string><string>once</string></array>
  <key>StartInterval</key><integer>300</integer>
  <key>EnvironmentVariables</key><dict><key>PATH</key><string>$PATH</string><key>HOME</key><string>$HOME</string></dict>
  <key>StandardOutPath</key><string>$LOG</string>
  <key>StandardErrorPath</key><string>$LOG</string>
</dict></plist>
XML
  launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null
  launchctl bootstrap "gui/$(id -u)" "$PLIST" && echo "installed: every 5 minutes, log at $LOG" ;;
uninstall)
  launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null; rm -f "$PLIST"; echo "uninstalled" ;;
status)
  if launchctl print "gui/$(id -u)/$LABEL" >/dev/null 2>&1; then echo "installed"; else echo "not installed"; fi
  [ -f "$LOG" ] && tail -5 "$LOG" ;;
once)
  [ -d "$FC/.git" ] || exit 0
  git -C "$FC" fetch -q origin 2>/dev/null || { echo "$(date '+%F %T') cannot reach the fleet repo"; exit 0; }
  for f in $(git -C "$FC" ls-tree --name-only origin/main clusters/local/ | grep -- '-prod\.yaml$'); do
    slug=$(basename "$f" -prod.yaml); clone="$(work_dir)/$slug"
    sha=$(git -C "$FC" show "origin/main:$f" | pin_commit /dev/stdin prod)
    suspended=$(git -C "$FC" show "origin/main:$f" | sed -nE 's|^ *suspend: (true\|false) # pin: prod suspend$|\1|p' | head -1)
    [ "$suspended" = false ] && [ -n "$sha" ] && [ "$sha" != "$ZERO_SHA" ] && [ -d "$clone/.git" ] || continue
    repo=$(repo_of "$clone")
    n=$(gh api "repos/$repo/deployments?environment=prod&sha=$sha" --jq length 2>/dev/null) || continue
    [ "$n" = 0 ] || continue                        # already proven, or already recorded as failed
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
