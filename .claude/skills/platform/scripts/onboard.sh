#!/usr/bin/env bash
# onboard.sh <clone>
# Register a product with Flux: a read-only deploy key so Flux can read the private product
# repo, and clusters/local/<slug>.yaml in the fleet repo with one GitRepository and one
# Kustomization per environment (dev, qa, prod), suspended until their first promotion.
# Lands through a fleet pull request. Safe to run again.
set -euo pipefail
. "$(dirname "$0")/../../factory/scripts/lib.sh"

as_owner   # a deploy key needs the owner
clone=${1:?usage: onboard.sh <clone>}
repo=$(repo_of "$clone"); slug=$(basename "$clone"); fc="$(work_dir)/_fleet"
[ -d "$fc/.git" ] || die "no fleet clone at $fc. Run platform/scripts/bootstrap.sh first."

# Deploy key: the private half lives only in the cluster; the public half is a read-only key on the repo.
if ! kubectl -n flux-system get secret "$slug-deploy-key" >/dev/null 2>&1; then
  flux create secret git "$slug-deploy-key" --namespace flux-system \
    --url="ssh://git@github.com/$repo" --ssh-key-algorithm=ed25519 >/dev/null
  pub=$(kubectl -n flux-system get secret "$slug-deploy-key" -o jsonpath='{.data.identity\.pub}' | base64 -d)
  tmp=$(mktemp); echo "$pub" > "$tmp"
  gh repo deploy-key add "$tmp" -R "$repo" --title "flux $(cfg kube_context rancher-desktop)" >/dev/null
  rm -f "$tmp"
fi

f="$fc/clusters/local/$slug.yaml"
git -C "$fc" fetch -q origin; git -C "$fc" checkout -q -B "onboard/$slug" origin/main
if [ ! -f "$f" ]; then
  : > "$f"
  for env in dev qa prod; do cat >> "$f" <<YAML
---
apiVersion: source.toolkit.fluxcd.io/v1
kind: GitRepository
metadata:
  name: $slug-$env
  namespace: flux-system
spec:
  suspend: true # pin: $env suspend
  interval: 1m
  url: ssh://git@github.com/$repo
  secretRef:
    name: $slug-deploy-key
  ref:
    commit: "0000000000000000000000000000000000000000" # pin: $env ref
---
apiVersion: kustomize.toolkit.fluxcd.io/v1
kind: Kustomization
metadata:
  name: $slug-$env
  namespace: flux-system
spec:
  suspend: true # pin: $env suspend
  interval: 5m
  path: ./deploy/overlays/$env
  prune: true
  wait: true
  timeout: 5m
  sourceRef:
    kind: GitRepository
    name: $slug-$env
  images:
    - name: $slug
      newTag: "none" # pin: $env image
YAML
  done
  commit_all "$fc" "$slug: onboard dev, qa and prod (suspended until promoted)"
  body=$(mktemp); printf 'Registers %s with Flux. Each environment stays suspended until its first promotion.\n' "$repo" > "$body"
  land "$fc" "onboard/$slug" "$slug: onboard" "$body" >/dev/null || die "could not land the onboarding PR in the fleet repo"
fi
git -C "$fc" checkout -q main 2>/dev/null || true
echo "onboarded $slug"
