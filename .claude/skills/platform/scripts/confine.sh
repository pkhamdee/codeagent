#!/usr/bin/env bash
# confine.sh <env>   move every product's <env> in this cluster's fleet path to a namespaced deployer:
#                    Flux applies it as <slug>-<env>-deployer (admin in that namespace only) instead of
#                    the controller's cluster-admin, the fleet owns the namespace, and prune is disabled
#                    on it. One fleet pull request per environment. Then waits for each product's
#                    Kustomization and runs its own smoke test at the commit it runs.
# Run dev first, then qa, then prod. Safe to run again: a confined pin file is left as it is.
# Prints "CONFINED <env>: <slugs>" or "FAILED <env> <slug>: <why>". On a failure nothing was
# deleted (a failed apply prunes nothing): revert the fleet commit it names to go back.
set -euo pipefail
. "$(dirname "$0")/../../factory/scripts/lib.sh"
. "$(dirname "$0")/fleet-lib.sh"
env=${1:?usage: confine.sh dev|qa|prod}
case "$env" in dev|qa|prod) ;; *) die "usage: confine.sh dev|qa|prod" ;; esac
as_owner
[ -d "$FC/.git" ] || die "no fleet clone at $FC. Run platform/scripts/bootstrap.sh first."

fleet_lock
git -C "$FC" fetch -q origin; git -C "$FC" checkout -q -B "platform/confine-$env-$(basename "$FLEET_PATH")" origin/main
slugs=""
for f in "$FC/$FLEET_PATH"/*-"$env".yaml; do
  grep -q "# pin: $env ref" "$f" 2>/dev/null || continue
  slug=$(basename "$f" "-$env.yaml")
  confine_pin "$f" "$slug" "$env"; slugs="$slugs $slug"
done
[ -n "$slugs" ] || { git -C "$FC" checkout -q main; echo "CONFINED $env: no products"; exit 0; }
if [ -n "$(dirty "$FC")" ]; then
  commit_all "$FC" "fleet: $env applies each product as its own namespaced deployer"
  body=$(mktemp)
  printf 'Flux applied every product with cluster-admin, so a product manifest could change anything in the cluster. Now each product'"'"'s %s is applied as `<slug>-%s-deployer`, which is admin only in its own namespace (plus Traefik middlewares). The fleet owns each namespace, with prune disabled on it, and drops the product'"'"'s own Namespace object.\n\nProducts:%s\n' "$env" "$env" "$slugs" > "$body"
  land "$FC" "platform/confine-$env-$(basename "$FLEET_PATH")" "fleet: confine $env to namespaced deployers" "$body" >/dev/null \
    || die "could not land the fleet change for $env"
fi
git -C "$FC" checkout -q main 2>/dev/null || true
git -C "$FC" pull -q --ff-only origin main
rev=$(git -C "$FC" rev-parse HEAD)
flux reconcile source git flux-system -n flux-system >/dev/null 2>&1 || true
flux reconcile kustomization flux-system -n flux-system >/dev/null 2>&1 || true

for slug in $slugs; do
  k="$slug-$env"
  [ "$(kubectl -n flux-system get kustomization "$k" -o jsonpath='{.spec.suspend}')" = true ] && { info "$k is suspended: nothing to check"; continue; }
  # The new spec must be the one Flux applied, as the deployer, and Ready.
  end=$(( $(date +%s) + 60 * $(cfg deploy_timeout_min 10) ))
  until [ "$(kubectl -n flux-system get kustomization "$k" -o jsonpath='{.spec.serviceAccountName}')" = "$k-deployer" ]; do
    [ "$(date +%s)" -gt "$end" ] && { echo "FAILED $env $slug: the fleet change (${rev:0:12}) did not reach the Kustomization"; exit 1; }
    sleep 5
  done
  flux reconcile kustomization "$k" -n flux-system >/dev/null 2>&1 || true
  until kubectl -n flux-system get kustomization "$k" -o json | jq -e '.status.observedGeneration == .metadata.generation and ([.status.conditions[] | select(.type == "Ready" and .status == "True")] | length == 1)' >/dev/null; do
    if [ "$(date +%s)" -gt "$end" ]; then
      echo "FAILED $env $slug: not Ready as $k-deployer:"
      kubectl -n flux-system get kustomization "$k" -o jsonpath='{range .status.conditions[*]}{.type}={.status} {.message}{"\n"}{end}'
      echo "Nothing was deleted. To go back: revert ${rev:0:12} in the fleet repo."
      exit 1
    fi
    sleep 5
  done
  kubectl get ns "$k" >/dev/null || { echo "FAILED $env $slug: namespace $k is gone"; exit 1; }
  clone="$(work_dir)/$slug"; sha=$(pin_commit "$(pin_file "$slug" "$env")" "$env")
  if [ -d "$clone/.git" ] && [ -n "$sha" ] && git -C "$clone" cat-file -e "$sha" 2>/dev/null && git -C "$clone" cat-file -e "$sha:deploy/smoke.sh" 2>/dev/null; then
    out=$(smoke_at "$clone" "$sha" "$(app_url "$slug" "$env")") || { echo "FAILED $env $slug: its smoke test failed:"; echo "$out"; exit 1; }
    info "$k: Ready as $k-deployer, smoke passed"
  else
    info "$k: Ready as $k-deployer (no clone or smoke test here to run)"
  fi
done
echo "CONFINED $env:$slugs"
