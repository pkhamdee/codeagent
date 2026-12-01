#!/usr/bin/env bash
# promote.sh <clone> <env> [target] [--open --body <file> | --after-merge]
#   env dev:  target is a commit on main (default: main's head)
#   env qa:   target is a release candidate tag, vX.Y.Z-rc.N
#   env prod: two steps around the human's approval (checkpoint 4):
#     promote.sh <clone> prod vX.Y.Z-rc.N --open --body <file>
#         opens the fleet pull request that pins prod to the candidate's commit and image,
#         labelled factory:checkpoint, and does NOT merge it. Prints the PR's number. The
#         human's merge is the production approval; Flux deploys it.
#     promote.sh <clone> prod vX.Y.Z --after-merge
#         after the merge (and release.sh final): waits for Flux, smoke-tests, records the
#         Deployment, and rolls back to the previous pin if the smoke test fails.
#
# Build once, promote everywhere: the image <slug>:<sha12> is built from the target's commit on
# Rancher Desktop's Docker engine (k3s runs on it, so no registry) only if it does not exist yet.
# Then a fleet PR pins the environment to that commit and image, Flux applies it, the rollout
# finishes, deploy/smoke.sh runs against the environment's URL, and the result is recorded as a
# GitHub Deployment on the product repo. A prod promotion whose smoke test fails is rolled back
# to the previous pin automatically. Exit 0 only when the target is live and its smoke test passed.
set -uo pipefail
. "$(dirname "$0")/../../factory/scripts/lib.sh"

clone=${1:?usage: promote.sh <clone> <env> [target] [--open --body <file> | --after-merge]}; env=${2:?usage}; target=${3:-}
mode=""; pr_body=""; shift 2; [ $# -gt 0 ] && shift
while [ $# -gt 0 ]; do
  case "$1" in --open) mode=open; shift ;; --after-merge) mode=after; shift ;; --body) pr_body=$2; shift 2 ;; *) die "unknown argument $1" ;; esac
done
repo=$(repo_of "$clone"); slug=$(basename "$clone"); fc="$(work_dir)/_fleet"
f="$fc/clusters/local/$slug.yaml"
export DOCKER_HOST=$(cfg docker_host unix://$HOME/.rd/docker.sock)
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
[ -f "$f" ] || die "$slug is not onboarded (no $f). Run platform/scripts/onboard.sh $clone"
git -C "$clone" fetch -q --tags origin
sha=$(git -C "$clone" rev-parse "$target^{commit}") || die "cannot resolve $target"
tag=${sha:0:12}; url="http://$host"

record() { # record <state> <description>
  local id
  id=$(gh api -X POST "repos/$repo/deployments" --input - --jq .id 2>/dev/null <<JSON
{"ref":"$sha","environment":"$env","auto_merge":false,"required_contexts":[],"description":"$target","transient_environment":false,"production_environment":$( [ "$env" = prod ] && echo true || echo false )}
JSON
) || return 0
  gh api -X POST "repos/$repo/deployments/$id/statuses" -f state="$1" -f environment_url="$url" \
    -f description="$2" >/dev/null 2>&1 || true
}

# 1. The image, built once per commit from a clean checkout of exactly that commit.
if ! docker image inspect "$slug:$tag" >/dev/null 2>&1; then
  wt=$(mktemp -d)/src
  git -C "$clone" worktree add -q --detach "$wt" "$sha" || die "cannot check out $sha"
  info "building $slug:$tag"
  docker build -q -t "$slug:$tag" --label "org.opencontainers.image.revision=$sha" \
    --label "org.opencontainers.image.source=https://github.com/$repo" "$wt" >&2 \
    || { git -C "$clone" worktree remove --force "$wt"; record failure "image build failed"; die "docker build of $sha failed"; }
  git -C "$clone" worktree remove --force "$wt"
fi

# 2. Pin the environment in the fleet repo, through a pull request.
pin() { # pin <ref-sha> <image-tag> <suspend>
  sed -i '' -E \
    -e "s|^( *commit: )\"[0-9a-f]+\"( # pin: $env ref)$|\1\"$1\"\2|" \
    -e "s|^( *newTag: )\"[^\"]*\"( # pin: $env image)$|\1\"$2\"\2|" \
    -e "s|^( *suspend: )(true\|false)( # pin: $env suspend)$|\1$3\3|" "$f"
}
current() { sed -nE "s|^ *commit: \"([0-9a-f]+)\" # pin: $env ref$|\1|p" "$f" | head -1; }
land_pin() { # land_pin <sha> <tag> <title>
  local body
  git -C "$fc" fetch -q origin; git -C "$fc" checkout -q -B "promote/$slug-$env-$2" origin/main
  pin "$1" "$2" false
  [ -z "$(dirty "$fc")" ] && { info "$env already pinned to $2"; git -C "$fc" checkout -q main; return 0; }
  commit_all "$fc" "$3"
  body=$(mktemp)
  printf '%s\n\n- product: %s\n- commit: %s\n- image: %s:%s (built from that commit)\n' "$3" "$repo" "$1" "$slug" "$2" > "$body"
  land "$fc" "promote/$slug-$env-$2" "$3" "$body" >/dev/null
}
# 3. Wait until Flux applied exactly this commit and every Deployment rolled out.
wait_live() { # wait_live <sha>
  local end=$(( $(date +%s) + timeout_s )) rev
  flux reconcile source git flux-system -n flux-system >/dev/null 2>&1
  flux reconcile kustomization flux-system -n flux-system >/dev/null 2>&1
  flux reconcile kustomization "$slug-$env" -n flux-system --with-source >/dev/null 2>&1
  while :; do
    rev=$(kubectl -n flux-system get kustomization "$slug-$env" -o jsonpath='{.status.lastAppliedRevision}' 2>/dev/null)
    case "$rev" in *"$1"*) break ;; esac
    [ "$(date +%s)" -gt "$end" ] && { echo "Flux did not apply $1 to $env within $(cfg deploy_timeout_min 10) minutes. Kustomization:"; flux get kustomization "$slug-$env" -n flux-system; return 1; }
    sleep 10
  done
  kubectl -n "$slug-$env" rollout status deployment --timeout="${timeout_s}s" >&2 \
    || { echo "rollout in $slug-$env did not finish"; kubectl -n "$slug-$env" get pods; return 1; }
}
smoke() { # smoke <sha>
  local wt out
  wt=$(mktemp -d)/src; git -C "$clone" worktree add -q --detach "$wt" "$1"
  out=$(bash "$wt/deploy/smoke.sh" "$url" 2>&1); local rc=$?
  git -C "$clone" worktree remove --force "$wt"
  echo "$out" | tail -20; return $rc
}

err=""; out=""
git -C "$fc" fetch -q origin; git -C "$fc" checkout -q main 2>/dev/null; git -C "$fc" reset -q --hard origin/main
if [ "$mode" = open ]; then
  [ -f "$pr_body" ] || die "prod --open needs --body <file>: the release's Attention section and the QA result"
  br="promote/$slug-prod-$tag"
  git -C "$fc" checkout -q -B "$br" origin/main
  pin "$sha" "$tag" false
  [ -z "$(dirty "$fc")" ] && die "prod is already pinned to $tag"
  commit_all "$fc" "$slug: deploy ${target%-rc.*} to prod"
  pr=$(land "$fc" "$br" "⏸ Checkpoint 4: deploy $slug ${target%-rc.*} to production" "$pr_body" --checkpoint) \
    || { git -C "$fc" checkout -q main; die "could not open the production pull request: $pr"; }
  git -C "$fc" checkout -q main
  echo "CHECKPOINT $(repo_of "$fc")#$pr"; exit 0
fi
# The pin before this promotion, for rollback. After a human-merged prod PR, it is the pin
# that PR replaced, read from the fleet history.
if [ "$mode" = after ]; then
  prior=$(git -C "$fc" log -2 --format=%H -- "clusters/local/$slug.yaml" | tail -1)
  previous=$(git -C "$fc" show "$prior:clusters/local/$slug.yaml" | sed -nE "s|^ *commit: \"([0-9a-f]+)\" # pin: $env ref$|\1|p" | head -1)
  prev_tag=$(git -C "$fc" show "$prior:clusters/local/$slug.yaml" | sed -nE "s|^ *newTag: \"([^\"]*)\" # pin: $env image$|\1|p" | head -1)
  [ "$(current)" = "$sha" ] || die "prod's pin on the fleet's main is $(current), not $sha. Has the human merged the production PR?"
else
  previous=$(current); prev_tag=$(sed -nE "s|^ *newTag: \"([^\"]*)\" # pin: $env image$|\1|p" "$f" | head -1)
  err=$(land_pin "$sha" "$tag" "$slug: deploy $target to $env") || { record failure "promotion PR failed"; echo "$err"; exit 1; }
fi
if err=$(wait_live "$sha") && out=$(smoke "$sha"); then
  record success "$target live, smoke test passed"
  echo "$out"; echo "LIVE $env $target ($sha) at $url"; exit 0
fi
echo "$err"; echo "$out"
record failure "$target failed its smoke test or rollout"
if [ "$env" = prod ] && [ -n "$previous" ] && [ "$previous" != 0000000000000000000000000000000000000000 ]; then
  info "rolling prod back to $previous"
  land_pin "$previous" "$prev_tag" "$slug: roll prod back to $previous ($target failed)" >/dev/null \
    && wait_live "$previous" >/dev/null && sha=$previous && target="rollback from $target" && record success "$target" \
    && echo "ROLLED BACK prod to $previous" || echo "ROLLBACK FAILED: prod needs a human now"
fi
if [ "$env" = prod ] && [ "$mode" = after ]; then
  # The release was published before prod proved it: say so on the Release page.
  rel=$(echo "$target" | sed -nE 's/.*(v[0-9]+\.[0-9]+\.[0-9]+).*/\1/p')
  [ -n "$rel" ] && gh release edit "$rel" -R "$repo" --prerelease --latest=false \
    --notes "$(gh release view "$rel" -R "$repo" --json body --jq .body)

> **Failed in production.** This release failed its production smoke test. See the prod Deployments for what prod runs now." >/dev/null 2>&1 \
    && echo "MARKED $rel as a pre-release: it failed in production"
fi
if [ "$env" = prod ] && { [ -z "$previous" ] || [ "$previous" = 0000000000000000000000000000000000000000 ]; }; then
  echo "NO ROLLBACK TARGET: this was prod's first release, so the failed version is still serving. Fix forward."
fi
echo "FAILED $env $target"; exit 1
