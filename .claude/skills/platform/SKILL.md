---
name: platform
description: The factory's production platform on the local Rancher Desktop cluster. Flux synced from a private fleet repository, one namespace per product and environment (dev, qa, prod), images built once per commit on the cluster's own Docker engine, promotion by pull request, smoke tests recorded as GitHub Deployments, automatic prod rollback. Use when setting up or repairing the platform, onboarding a product, promoting or rolling back, or answering what runs where.
---

# The platform

```
product repo ──(deploy/overlays/<env> at a pinned commit)──┐
                                                           ▼
fleet repo clusters/local/<slug>.yaml ──► Flux ──► <slug>-dev   http://<slug>-dev.localhost
   (pins per env, changed only by PR)            ► <slug>-qa    http://<slug>-qa.localhost
                                                 ► <slug>-prod  http://<slug>.localhost
image <slug>:<sha12>, built once per commit on Rancher Desktop's Docker engine (no registry)
```

- **Cluster**: kube context `rancher-desktop` (k3s on Docker). Traefik, k3s's bundled ingress, serves `*.localhost` on port 80.
- **Flux** syncs `clusters/local` of the fleet repo (`<owner>/<fleet_repo>`, private, `main` protected). Nothing else installs workloads.
- **Per product**, `clusters/local/<slug>.yaml` holds, for each of dev, qa, prod, a GitRepository (the product repo at a pinned commit, read with a per-product deploy key) and a Kustomization (`./deploy/overlays/<env>`, `prune`, `wait`, the image tag pin). Lines ending `# pin: <env> ref|image|suspend` are the only ones a promotion changes. A new environment stays suspended until its first promotion.
- **Images** are `<slug>:<first 12 of the commit>`, built from a clean checkout of exactly that commit, labelled with the revision and source. They never leave the machine, so every container uses `imagePullPolicy: Never`, and a missing image fails loudly instead of pulling something else.

## Scripts

Run from the factory root. All are idempotent.

| Script | Does |
|---|---|
| `scripts/bootstrap.sh` | Installs Flux from the fleet repo (created private if missing), protects its `main`, clones it to `<work_dir>/_fleet`. Refuses if a different Flux is installed. |
| `scripts/onboard.sh <clone>` | Deploy key (private half only in the cluster), and the product's fleet file, by fleet PR. |
| `scripts/promote.sh <clone> dev [commit]` | Pins dev to a commit on main (default: main's head). |
| `scripts/promote.sh <clone> qa vX.Y.Z-rc.N` | Pins QA to a release candidate. |
| `scripts/promote.sh <clone> prod vX.Y.Z` | Pins prod to a release. Rolls back to the previous pin if the smoke test fails. |

A promotion builds the image if it does not exist, lands the pin by fleet PR, waits until Flux applied exactly that commit and every Deployment rolled out, runs the product's `deploy/smoke.sh <url>` from that commit, and records a GitHub Deployment (success or failure) on the product repo. It prints `LIVE <env> ...` or `FAILED <env> ...`.

**Rollback by hand**: `promote.sh <clone> prod v<previous>`. It moves manifests and image back, never data: a product with a database must keep migrations backward compatible, which `deploy-pipeline` requires.

## What runs where

```bash
flux get kustomizations -A                                  # every environment, its revision, Ready
gh api repos/<repo>/deployments --jq '.[] | "\(.environment) \(.description) \(.sha[0:12])"'
git -C ~/repos/factory-work/_fleet log --oneline -- clusters/local/<slug>.yaml   # every promotion and rollback
kubectl -n <slug>-<env> get deploy,pods,ingress
```

## Human-only

- Removing a product from the cluster: delete `clusters/local/<slug>.yaml` by fleet PR (Flux prunes the namespaces), then `kubectl -n flux-system delete secret <slug>-deploy-key` and the repo's deploy key.
- Reinstalling Flux, changing the fleet repo's protection, or anything outside the namespaces Flux manages.
- Re-bootstrapping Flux pushes to the fleet repo's `main` directly, which its protection refuses. Disable the ruleset first, then put it back (`bootstrap.sh` does).
