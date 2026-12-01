#!/usr/bin/env bash
# bootstrap.sh
# One-time platform setup: Flux on the local Rancher Desktop cluster, synced from a private
# fleet repository (factory.toml fleet_repo) whose main is protected, so every change to what
# runs (a promotion) is a pull request. Safe to run again: it checks and repairs.
set -euo pipefail
. "$(dirname "$0")/../../factory/scripts/lib.sh"

as_owner   # installing Flux and protecting the fleet repo needs the owner
ctx=$(cfg kube_context rancher-desktop); fleet="$(owner)/$(cfg fleet_repo factory-fleet)"
[ "$(kubectl config current-context)" = "$ctx" ] || die "kubectl context is $(kubectl config current-context), expected $ctx"
command -v flux >/dev/null || die "the flux CLI is missing (brew install fluxcd/tap/flux)"
flux check --pre >/dev/null || die "flux check --pre failed"

if kubectl get ns flux-system >/dev/null 2>&1 && flux check >/dev/null 2>&1; then
  src=$(kubectl -n flux-system get gitrepository flux-system -o jsonpath='{.spec.url}' 2>/dev/null || true)
  case "$src" in *"$fleet"*) info "Flux is installed and synced from $fleet" ;;
    *) die "Flux is installed but syncs from '$src', not $fleet. Uninstall it (flux uninstall) or change fleet_repo." ;; esac
else
  info "bootstrapping Flux from $fleet (created private if missing)"
  GITHUB_TOKEN=$(gh auth token) flux bootstrap github --owner="${fleet%%/*}" --repository="${fleet#*/}" \
    --branch=main --path=clusters/local --personal --private=true >&2
fi

# Promotions land by pull request: protect the fleet's main like a product's, and let the bot in.
protect_repo "$fleet"; invite_bot "$fleet"
gh repo edit "$fleet" --delete-branch-on-merge --enable-squash-merge >/dev/null 2>&1 || true

# A local clone of the fleet repo for promotion PRs.
fc="$(work_dir)/_fleet"
if [ ! -d "$fc/.git" ]; then mkdir -p "$(work_dir)"; gh repo clone "$fleet" "$fc" -- -q; fi
git -C "$fc" fetch -q origin && git -C "$fc" checkout -q main && git -C "$fc" reset -q --hard origin/main
flux get kustomizations -A >&2
echo "$fc"
