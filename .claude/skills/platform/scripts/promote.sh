#!/usr/bin/env bash
# promote.sh <clone> <env> [target] [--open --body <file> | --after-merge]
#   env dev:  target is a commit on main (default: main's head)
#   env qa:   target is a release candidate tag, vX.Y.Z-rc.N
#   env prod: two steps around the human's approval (checkpoint 4):
#     promote.sh <clone> prod vX.Y.Z-rc.N --open --body <file>
#         opens the fleet pull request that pins prod to the candidate's commit and image,
#         labelled factory:checkpoint, and does NOT merge it. Refuses a candidate without a
#         successful QA Deployment. Prints "CHECKPOINT <fleet-repo>#<pr>". The human's merge is
#         the production approval; Flux deploys it.
#     promote.sh <clone> prod vX.Y.Z --after-merge
#         after the merge (and release.sh final): waits for Flux, smoke-tests, records the
#         Deployment, marks the GitHub Release as the latest, and on a failed smoke test rolls
#         prod back to the previous pin. Safe to run twice: the second run reports the first's result.
#
# Build once, promote everywhere: the image for a commit is built once, pushed to the cluster's
# registry, and every environment pins its digest (fleet-lib.sh ensure_image). A promotion is a
# fleet pull request that changes one environment's file. Then Flux applies it, the rollout
# finishes, the product's deploy/smoke.sh runs against the environment's URL (without the
# factory's credentials, with a deadline), and the result is recorded as a GitHub Deployment.
#
# Output ends with one of:
#   LIVE <env> <target> (<sha>) at <url>
#   FAILED <env> <target>                    and, for prod, one line before it:
#     ROLLED BACK prod to <sha>              the previous version is serving again, smoke-tested
#     ROLLBACK NEEDS APPROVAL <repo>#<pr>    with a factory bot, a prod pin needs the human: merge it
#     ROLLBACK FAILED                        prod needs a human now
#     NO ROLLBACK TARGET                     prod's first release: the failed version is still serving
set -uo pipefail
. "$(dirname "$0")/../../factory/scripts/lib.sh"
. "$(dirname "$0")/fleet-lib.sh"

clone=${1:?usage: promote.sh <clone> <env> [target] [--open --body <file> | --after-merge]}; env=${2:?usage}; shift 2
target=""; mode=""; pr_body=""
if [ $# -gt 0 ] && [ "${1#--}" = "$1" ]; then target=$1; shift; fi
while [ $# -gt 0 ]; do
  case "$1" in --open) mode=open; shift ;; --after-merge) mode=after; shift ;; --body) pr_body=$2; shift 2 ;; *) die "unknown argument $1" ;; esac
done
repo=$(repo_of "$clone"); slug=$(basename "$clone"); f=$(pin_file "$slug" "$env"); fleet=$(repo_of "$FC")
DOCKER_HOST=$(docker_host); export DOCKER_HOST
timeout_s=$(( $(cfg deploy_timeout_min 10) * 60 ))
case "$env" in
  dev)  [ -n "$target" ] || target=origin/$(default_branch "$clone"); host="$slug-dev.localhost" ;;
  qa)   echo "$target" | grep -qE '^v[0-9]+\.[0-9]+\.[0-9]+-rc\.[0-9]+$' || die "qa takes a release candidate tag vX.Y.Z-rc.N"; host="$slug-qa.localhost" ;;
  prod) host="$slug.localhost"
        case "$mode" in
          open)  echo "$target" | grep -qE '^v[0-9]+\.[0-9]+\.[0-9]+-rc\.[0-9]+$' || die "prod --open takes the candidate QA passed, vX.Y.Z-rc.N" ;;
          after) echo "$target" | grep -qE '^v[0-9]+\.[0-9]+\.[0-9]+$' || die "prod --after-merge takes the release tag vX.Y.Z" ;;
          *) die "prod is promoted in two steps: --open (a checkpoint PR for the human) then --after-merge" ;;
        esac ;;
  *) die "env must be dev, qa, or prod" ;;
esac
git -C "$clone" fetch -q --tags origin
sha=$(git -C "$clone" rev-parse "$target^{commit}") || die "cannot resolve $target"
url="http://$host"
fleet_lock
git -C "$FC" fetch -q origin; git -C "$FC" checkout -q main 2>/dev/null; git -C "$FC" reset -q --hard origin/main
[ -f "$f" ] || die "$slug is not onboarded (no $(basename "$f") in the fleet). Run platform/scripts/onboard.sh $clone (an older fleet layout: migrate-fleet.sh)"

deployment_state() { # the state of the latest Deployment of <sha> to this env, or nothing
  local id; id=$(gh api "repos/$repo/deployments?environment=$env&sha=$1" --jq '.[0].id // empty' 2>/dev/null)
  [ -n "$id" ] && gh api "repos/$repo/deployments/$id/statuses" --jq '.[0].state // empty' 2>/dev/null
}
record() { # record <state> <description> [sha] [what]
  local id s=${3:-$sha} what=${4:-$target} prod=false
  [ "$env" = prod ] && prod=true
  id=$(gh api -X POST "repos/$repo/deployments" --input - --jq .id 2>/dev/null <<JSON
{"ref":"$s","environment":"$env","auto_merge":false,"required_contexts":[],"description":"$what","transient_environment":false,"production_environment":$prod}
JSON
) || { info "warning: could not record the Deployment on $repo"; return 0; }
  gh api -X POST "repos/$repo/deployments/$id/statuses" -f state="$1" -f environment_url="$url" \
    -f description="$2" >/dev/null 2>&1 || info "warning: could not record the Deployment status on $repo"
}
land_pin() { # land_pin <sha> <digest> <title> [--checkpoint]: one fleet PR that changes this environment's file
  local body br="promote/$slug-$env-${1:0:12}"
  git -C "$FC" fetch -q origin; git -C "$FC" checkout -q -B "$br" origin/main
  set_pin "$f" "$env" "$1" "$2"
  if [ -z "$(dirty "$FC")" ]; then info "$env already pinned to ${1:0:12}"; git -C "$FC" checkout -q main; return 0; fi
  commit_all "$FC" "$3"
  body=$(mktemp)
  printf '%s\n\n- product: %s\n- commit: %s\n- image: %s/%s@%s (built once from that commit)\n' "$3" "$repo" "$1" "$REG" "$slug" "$2" > "$body"
  if [ "${4:-}" = --checkpoint ]; then land "$FC" "$br" "$3" "$body" --checkpoint; else land "$FC" "$br" "$3" "$body"; fi
}
wait_live() { # wait_live <sha>: Flux applied exactly this commit and every Deployment rolled out
  local end=$(( $(date +%s) + timeout_s )) rev
  flux reconcile source git flux-system -n flux-system >/dev/null 2>&1
  flux reconcile kustomization flux-system -n flux-system >/dev/null 2>&1
  flux reconcile kustomization "$slug-$env" -n flux-system --with-source >/dev/null 2>&1
  while :; do
    rev=$(kubectl -n flux-system get kustomization "$slug-$env" -o jsonpath='{.status.lastAppliedRevision}' 2>/dev/null)
    case "$rev" in *"$1"*) break ;; esac
    if [ "$(date +%s)" -gt "$end" ]; then
      echo "Flux did not apply $1 to $env within $(cfg deploy_timeout_min 10) minutes. Kustomization:"
      flux get kustomization "$slug-$env" -n flux-system; return 1
    fi
    sleep 10
  done
  kubectl -n "$slug-$env" rollout status deployment --timeout="${timeout_s}s" >&2 \
    || { echo "rollout in $slug-$env did not finish"; kubectl -n "$slug-$env" get pods; return 1; }
}
smoke() { # smoke <sha>: that commit's own smoke test, run without the factory's credentials
  local wt out rc mins; mins=$(cfg smoke_timeout_min 5)
  wt=$(mktemp -d)/src; git -C "$clone" worktree add -q --detach "$wt" "$1"
  out=$(scrubbed "$wt" perl -e 'alarm shift; exec @ARGV' "$((mins * 60))" bash deploy/smoke.sh "$url" 2>&1); rc=$?
  git -C "$clone" worktree remove --force "$wt"
  echo "$out" | tail -20
  [ $rc -eq 142 ] && echo "the smoke test did not finish in $mins minutes"
  return $rc
}

err=""; out=""; previous=""; prev_digest=""
if [ "$mode" = open ]; then
  [ -f "$pr_body" ] || die "prod --open needs --body <file>: the release's Attention section and the QA result"
  qa_passed "$clone" "$sha" || die "$target ($sha) has no successful QA Deployment. Promote it to QA first."
  digest=$(ensure_image "$clone" "$slug" "$sha") || die "no image for $sha"
  [ -n "$digest" ] || die "no image digest for $sha"
  [ "$(pin_commit "$f" prod)" = "$sha" ] && die "prod is already pinned to ${sha:0:12}"
  br="promote/$slug-prod-${sha:0:12}"
  git -C "$FC" checkout -q -B "$br" origin/main
  set_pin "$f" prod "$sha" "$digest"
  commit_all "$FC" "$slug: deploy ${target%-rc.*} to prod"
  pr=$(land "$FC" "$br" "⏸ Checkpoint 4: deploy $slug ${target%-rc.*} to production" "$pr_body" --checkpoint) \
    || { git -C "$FC" checkout -q main; die "could not open the production pull request: $pr"; }
  git -C "$FC" checkout -q main
  echo "CHECKPOINT $fleet#$pr"; exit 0
fi

if [ "$mode" = after ]; then
  [ "$(pin_commit "$f" prod)" = "$sha" ] || die "prod's pin on the fleet's main is $(pin_commit "$f" prod), not $sha. Has the human merged the production pull request?"
  case "$(deployment_state "$sha")" in
    success) echo "ALREADY LIVE: an earlier run proved it"; echo "LIVE prod $target ($sha) at $url"; exit 0 ;;
    failure|error) echo "ALREADY FAILED: an earlier run recorded the failure and handled the rollback"; echo "FAILED prod $target"; exit 1 ;;
  esac
  # The pin this promotion replaced: the prod file as it was before its latest change.
  prior=$(git -C "$FC" log -2 --format=%H -- "clusters/local/$slug-prod.yaml" | sed -n 2p)
  if [ -n "$prior" ]; then
    previous=$(git -C "$FC" show "$prior:clusters/local/$slug-prod.yaml" | pin_commit /dev/stdin prod)
    prev_digest=$(git -C "$FC" show "$prior:clusters/local/$slug-prod.yaml" | pin_digest /dev/stdin prod)
  fi
else
  digest=$(ensure_image "$clone" "$slug" "$sha") || { record failure "no image"; echo "FAILED $env $target"; exit 1; }
  [ -n "$digest" ] || { record failure "no image digest"; echo "FAILED $env $target"; exit 1; }
  err=$(land_pin "$sha" "$digest" "$slug: deploy $target to $env") || { record failure "promotion PR failed"; echo "$err"; echo "FAILED $env $target"; exit 1; }
fi

if err=$(wait_live "$sha") && out=$(smoke "$sha"); then
  record success "$target live, smoke test passed"
  echo "$out"
  if [ "$mode" = after ]; then
    gh release edit "$target" -R "$repo" --prerelease=false --latest >/dev/null 2>&1 || info "warning: could not mark $target as the latest release"
  fi
  echo "LIVE $env $target ($sha) at $url"; exit 0
fi
echo "$err"; echo "$out"
record failure "$target failed its rollout or smoke test"

if [ "$mode" = after ]; then
  gh release edit "$target" -R "$repo" --prerelease --latest=false \
    --notes "$(gh release view "$target" -R "$repo" --json body --jq .body 2>/dev/null)

> **Failed in production.** This release failed its production smoke test. See the prod Deployments for what prod runs now." >/dev/null 2>&1
  if [ -z "$previous" ] || [ "$previous" = "$ZERO_SHA" ] || [ "$previous" = "$sha" ]; then
    echo "NO ROLLBACK TARGET: this was prod's first release, so the failed version is still serving. Fix forward."
  elif have_bot; then
    # A prod pin needs the owner's review: open the rollback for them, do not wait.
    if pr=$(land_pin "$previous" "$prev_digest" "⏸ Roll $slug prod back to ${previous:0:12} ($target failed its smoke test)" --checkpoint); then
      echo "ROLLBACK NEEDS APPROVAL $fleet#$pr: prod still serves the failed $target until the human merges it"
    else
      echo "ROLLBACK FAILED: could not open the rollback pull request. Prod needs a human now."
    fi
  else
    info "rolling prod back to $previous"
    if land_pin "$previous" "$prev_digest" "$slug: roll prod back to ${previous:0:12} ($target failed)" >/dev/null && wait_live "$previous" >/dev/null; then
      if smoke "$previous" >/dev/null 2>&1; then
        record success "rolled back from $target, smoke test passed" "$previous" "rollback from $target"
        echo "ROLLED BACK prod to $previous"
      else
        record failure "rolled back from $target, but the previous version fails its smoke test too" "$previous" "rollback from $target"
        echo "ROLLBACK FAILED: prod is back on $previous, and it fails its smoke test too. Prod needs a human now."
      fi
    else
      echo "ROLLBACK FAILED: prod needs a human now"
    fi
  fi
fi
echo "FAILED $env $target"; exit 1
