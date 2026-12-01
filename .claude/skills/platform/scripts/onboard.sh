#!/usr/bin/env bash
# onboard.sh <clone>
# Register a product with Flux: a read-only deploy key so Flux can read the private product
# repo, and one file per environment in the fleet repo (clusters/local/<slug>-<env>.yaml: a
# GitRepository and a Kustomization, suspended until their first promotion).
# Lands through a fleet pull request. Safe to run again.
set -euo pipefail
. "$(dirname "$0")/../../factory/scripts/lib.sh"
. "$(dirname "$0")/fleet-lib.sh"

as_owner   # a deploy key needs the owner
clone=${1:?usage: onboard.sh <clone>}
repo=$(repo_of "$clone"); slug=$(basename "$clone")
[ -d "$FC/.git" ] || die "no fleet clone at $FC. Run platform/scripts/bootstrap.sh first."

# Deploy key: the private half lives only in the cluster; the public half is a read-only key on the repo.
if ! kubectl -n flux-system get secret "$slug-deploy-key" >/dev/null 2>&1; then
  flux create secret git "$slug-deploy-key" --namespace flux-system \
    --url="ssh://git@github.com/$repo" --ssh-key-algorithm=ed25519 >/dev/null
  pub=$(kubectl -n flux-system get secret "$slug-deploy-key" -o jsonpath='{.data.identity\.pub}' | base64 -d)
  tmp=$(mktemp); echo "$pub" > "$tmp"
  gh repo deploy-key add "$tmp" -R "$repo" --title "flux $(cfg kube_context rancher-desktop)" >/dev/null
  rm -f "$tmp"
fi

fleet_lock
git -C "$FC" fetch -q origin; git -C "$FC" checkout -q -B "onboard/$slug" origin/main
for env in dev qa prod; do
  [ -f "$(pin_file "$slug" "$env")" ] || write_pin_file "$slug" "$env" "$repo"
done
if [ -n "$(dirty "$FC")" ]; then
  commit_all "$FC" "$slug: onboard dev, qa and prod (suspended until promoted)"
  body=$(mktemp); printf 'Registers %s with Flux. Each environment stays suspended until its first promotion.\n' "$repo" > "$body"
  land "$FC" "onboard/$slug" "$slug: onboard" "$body" >/dev/null || die "could not land the onboarding PR in the fleet repo"
fi
git -C "$FC" checkout -q main 2>/dev/null || true
echo "onboarded $slug"
