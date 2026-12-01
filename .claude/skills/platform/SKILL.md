---
name: platform
description: The factory's production platform on the local Rancher Desktop cluster. Flux synced from a private fleet repository, one namespace per product and environment (dev, qa, prod), images built once per commit into the cluster's own registry and pinned by digest, promotion by pull request, smoke tests recorded as GitHub Deployments, prod rollback, and a watcher that finishes a production merge when no session is running. Use when setting up or repairing the platform, onboarding a product, promoting or rolling back, or answering what runs where.
---

# The platform

```
product repo ──(deploy/overlays/<env> at a pinned commit)──┐
                                                           ▼
fleet repo clusters/local/<slug>-<env>.yaml ──► Flux ──► <slug>-dev   http://<slug>-dev.localhost
   (one file per environment; a pin changes                ► <slug>-qa    http://<slug>-qa.localhost
    only by pull request)                                  ► <slug>-prod  http://<slug>.localhost
image localhost:30500/<slug>@sha256:…  built once per commit, kept in the cluster's registry
```

- **Cluster**: kube context `rancher-desktop` (k3s on Docker). Traefik, k3s's bundled ingress, serves `*.localhost` on port 80.
- **Flux** syncs `clusters/local` of the fleet repo (`<owner>/<fleet_repo>`, private, `main` protected). Nothing else installs workloads.
- **Per product and environment**, `clusters/local/<slug>-<env>.yaml` holds a GitRepository (the product repo at a pinned commit, read with a per-product deploy key) and a Kustomization (`./deploy/overlays/<env>`, `prune`, `wait`, the image pin). Lines ending `# pin: <env> ref|image|suspend` are the only ones a promotion changes. A new environment stays suspended until its first promotion. One file per environment means a prod pin never conflicts with a dev promotion, and with a factory bot it is the file whose changes need the owner's review (`CODEOWNERS`).
- **Images** live in a registry inside the cluster (`factory-registry`, a NodePort the Docker engine trusts as `localhost:30500`, with its own volume). `ensure_image` builds the image for a commit once, pushes it, and returns its digest; an image that exists is never rebuilt. Every environment pins that digest, so QA and prod run the same bytes, and a pruned Docker engine pulls them back.

## Scripts

Run from the factory root. All are safe to run again.

| Script | Does |
|---|---|
| `scripts/bootstrap.sh` | Installs Flux from the fleet repo (created private if missing), protects its `main`, installs the registry, clones the fleet to `<work_dir>/_fleet`. Refuses if a different Flux is installed. |
| `scripts/onboard.sh <clone>` | Deploy key (private half only in the cluster), and the product's three fleet files, by fleet PR. |
| `scripts/promote.sh <clone> dev [commit]` | Pins dev to a commit on main (default: main's head). |
| `scripts/promote.sh <clone> qa vX.Y.Z-rc.N` | Pins QA to a release candidate. |
| `scripts/promote.sh <clone> prod vX.Y.Z-rc.N --open --body <file>` | Opens the production pull request (checkpoint 4) and stops. Refuses a candidate QA did not pass. |
| `scripts/promote.sh <clone> prod vX.Y.Z --after-merge` | After the human merged it: waits for Flux, smoke-tests, records, marks the release latest, rolls back on failure. |
| `scripts/watch.sh [once\|install\|uninstall\|status]` | Finishes a production merge nobody is watching (see below). |
| `scripts/bot.sh status\|adopt <repo>\|adopt-fleet` | The factory's own GitHub identity (`docs/BOT-SETUP.md`). |
| `scripts/migrate-fleet.sh` | One-time move from the older one-file-per-product layout. |

A promotion makes sure the image is in the registry, lands the pin by fleet PR, waits until Flux applied exactly that commit and every Deployment rolled out, runs the product's `deploy/smoke.sh <url>` from that commit (without the factory's credentials, with a deadline), and records a GitHub Deployment on the product repo. Its last line is `LIVE <env> ...` or `FAILED <env> ...`.

## When prod fails its smoke test

`promote.sh ... --after-merge` marks the GitHub Release as a pre-release that failed in production, then:

- **`ROLLED BACK prod to <sha>`**: without a factory bot, it lands the previous pin itself, waits, and smoke-tests the old version again.
- **`ROLLBACK NEEDS APPROVAL <repo>#<pr>`**: with a bot, a prod pin needs the owner's review, so it opens the rollback as a checkpoint pull request and returns. Prod serves the failed release until the human merges it.
- **`NO ROLLBACK TARGET`**: prod's first release; the failed version keeps serving. Fix forward.
- **`ROLLBACK FAILED`**: prod needs a human now.

A rollback moves manifests and image back, never data: a product with a database must keep migrations backward compatible, which `deploy-pipeline` requires. By hand: open a fleet PR that sets the prod file's pins to an earlier release's commit and digest (`git log -p -- clusters/local/<slug>-prod.yaml` in the fleet has every one).

## The watcher

Merging the production pull request deploys at once, through Flux, whether or not a conductor session is alive to check it. `watch.sh once` looks at every product's prod pin on the fleet's `main`; where the pinned commit is a release candidate with no prod Deployment recorded, it runs `release.sh final` and `promote.sh --after-merge` itself. Both are safe to run twice, so a conductor that is alive and the watcher cannot trip each other: the second gets `ALREADY LIVE` or `ALREADY FAILED`. `watch.sh install` runs it every five minutes with launchd. The human installs it; it is not on by default.

## What runs where

```bash
flux get kustomizations -A                                  # every environment, its revision, Ready
gh api repos/<repo>/deployments --jq '.[] | "\(.environment) \(.description) \(.sha[0:12])"'
git -C ~/repos/factory-work/_fleet log --oneline -- clusters/local/<slug>-prod.yaml   # every prod promotion and rollback
kubectl -n <slug>-<env> get deploy,pods,ingress
curl -s http://localhost:30500/v2/<slug>/tags/list          # from inside the node; from the Mac: http://<node-ip>:30500
```

## Human-only

- Removing a product from the cluster: delete its three `clusters/local/<slug>-*.yaml` files by fleet PR (Flux prunes the namespaces), then `kubectl -n flux-system delete secret <slug>-deploy-key` and the repo's deploy key.
- Reinstalling Flux, changing the fleet repo's protection, installing the watcher, setting up the bot.
- Re-bootstrapping Flux pushes to the fleet repo's `main` directly, which its protection refuses. Disable the ruleset first, then run `bootstrap.sh`, which puts it back.
- The registry holds every image ever promoted. It has deletes enabled; pruning old ones is by hand.
