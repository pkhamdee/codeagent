---
name: platform
description: The factory's production platform on this machine's Kubernetes cluster (Rancher Desktop on a laptop, k3s on a server). Flux synced from a private fleet repository, one namespace per product and environment (dev, qa, prod), images built once per commit into the cluster's own registry and pinned by digest, promotion by pull request, smoke tests recorded as GitHub Deployments, prod rollback, and a watcher that finishes a production merge when no session is running. Use when setting up or repairing the platform, onboarding a product, promoting or rolling back, or answering what runs where.
---

# The platform

```
product repo ──(deploy/overlays/<env> at a pinned commit)──┐
                                                           ▼
fleet repo <fleet_path>/<slug>-<env>.yaml ──► Flux ──► <slug>-dev   <slug>-dev.<app_domain>
   (one file per environment; a pin changes               ► <slug>-qa    <slug>-qa.<app_domain>
    only by pull request)                                 ► <slug>-prod  <slug>.<app_domain>
image <registry>/<slug>@sha256:…  built once per commit, kept in the cluster's registry
```

- **This machine's facts** come from `factory.local.toml` over `factory.toml`: the cluster, the Docker socket, `fleet_path`, `app_domain`, `tls_resolver`, the registry. `scripts/where.sh [slug]` prints them, with a product's three URLs. Never assume `localhost`.
- **Cluster**: k3s, with its bundled Traefik as the ingress. On a laptop apps are served at `http://<slug>.localhost`; on a server, at `https://<slug>.<app_domain>` with Let's Encrypt certificates (`tls_resolver`) and HTTP redirected to HTTPS.
- **Flux** syncs `<fleet_path>` of the fleet repo (`<owner>/<fleet_repo>`, private, `main` protected). Several clusters share the repo, one directory each. Nothing else installs workloads.
- **Per product and environment**, `<fleet_path>/<slug>-<env>.yaml` holds a GitRepository (the product repo at a pinned commit, read with a per-product deploy key) and a Kustomization (`./deploy/overlays/<env>`, `prune`, `wait`, the image pin, and patches that set the Ingress host and, with TLS, merge in Traefik's annotations). Lines ending `# pin: <env> ref|image|suspend` are the only ones a promotion changes. A new environment stays suspended until its first promotion. One file per environment means a prod pin never conflicts with a dev promotion, and with a factory bot it is the file whose changes need the owner's review (`CODEOWNERS`).
- **Images** live in a registry inside the cluster (`factory-registry`, with its own volume; reached as `localhost:30500` through a NodePort on a laptop, or bound to the node's loopback on a server, so it is never public). `ensure_image` builds the image for a commit once, pushes it, and returns its digest; an image that exists is never rebuilt. Every environment pins that digest, so QA and prod run the same bytes, and a pruned Docker engine pulls them back.

## Scripts

Run from the factory root. All are safe to run again.

| Script | Does |
|---|---|
| `scripts/where.sh [slug]` | Prints this machine's platform facts and a product's URLs. Read-only; agents may run it. |
| `scripts/bootstrap.sh` | Installs Flux by fleet pull request (the fleet repo is created private if missing, its `main` protected), the registry, and HTTPS when `tls_resolver` is set; clones the fleet to `<work_dir>/_fleet`. Refuses if a different Flux is installed. |
| `scripts/onboard.sh <clone>` | Deploy key (private half only in the cluster), and the product's three fleet files, by fleet PR. |
| `scripts/promote.sh <clone> dev [commit]` | Pins dev to a commit on main (default: main's head). |
| `scripts/promote.sh <clone> qa vX.Y.Z-rc.N` | Pins QA to a release candidate. |
| `scripts/promote.sh <clone> prod vX.Y.Z-rc.N --open --body <file>` | Opens the production pull request (checkpoint 4) and stops. Refuses a candidate QA did not pass. |
| `scripts/promote.sh <clone> prod vX.Y.Z --after-merge` | After the human merged it: waits for Flux, smoke-tests, records, marks the release latest, rolls back on failure. |
| `scripts/watch.sh [once\|install\|uninstall\|status]` | Finishes a production merge nobody is watching (see below). |
| `scripts/bot.sh status\|adopt <repo>\|adopt-fleet` | The factory's own GitHub identity (`docs/BOT-SETUP.md`). |
| `scripts/migrate-fleet.sh` | One-time move from the older one-file-per-product layout. |

A promotion makes sure the image is in the registry, lands the pin by fleet PR, waits until Flux applied exactly that commit and every Deployment rolled out, runs the product's `deploy/smoke.sh <url>` from that commit (without the factory's credentials, with a deadline), and records a GitHub Deployment on the product repo. Its last line is `LIVE <env> ...` or `FAILED <env> ...`.

## After a release

The watcher (`scripts/watch.sh install`) reruns each live release's own smoke test against prod every `prod_check_min` minutes. Two failures in a row open an issue on the product's repo; the first pass after that closes it. It never rolls back, because a release that worked and then stopped is usually its environment. It says nothing while the cluster is off.

## When prod fails its smoke test

`promote.sh ... --after-merge` marks the GitHub Release as a pre-release that failed in production, then:

- **`ROLLED BACK prod to <sha>`**: without a factory bot, it lands the previous pin itself, waits, and smoke-tests the old version again.
- **`ROLLBACK NEEDS APPROVAL <repo>#<pr>`**: with a bot, a prod pin needs the owner's review, so it opens the rollback as a checkpoint pull request and returns. Prod serves the failed release until the human merges it.
- **`NO ROLLBACK TARGET`**: prod's first release; the failed version keeps serving. Fix forward.
- **`ROLLBACK FAILED`**: prod needs a human now.

A rollback moves manifests and image back, never data: a product with a database must keep migrations backward compatible, which `deploy-pipeline` requires. By hand: open a fleet PR that sets the prod file's pins to an earlier release's commit and digest (`git log -p -- <fleet_path>/<slug>-prod.yaml` in the fleet has every one).

## The watcher

Merging the production pull request deploys at once, through Flux, whether or not a conductor session is alive to check it. `watch.sh once` looks at every product's prod pin on the fleet's `main`; where the pinned commit is a release candidate with no prod Deployment recorded, it runs `release.sh final` and `promote.sh --after-merge` itself. Both are safe to run twice, so a conductor that is alive and the watcher cannot trip each other: the second gets `ALREADY LIVE` or `ALREADY FAILED`. `watch.sh install` runs it every five minutes (launchd on macOS, a systemd timer on Linux). The human installs it; it is not on by default.

## What runs where

```bash
flux get kustomizations -A                                  # every environment, its revision, Ready
gh api repos/<repo>/deployments --jq '.[] | "\(.environment) \(.description) \(.sha[0:12])"'
git -C <work_dir>/_fleet log --oneline -- <fleet_path>/<slug>-prod.yaml   # every prod promotion and rollback
kubectl -n <slug>-<env> get deploy,pods,ingress
curl -s http://localhost:30500/v2/<slug>/tags/list          # on the node (a laptop VM: http://<node-ip>:30500 from the host)
```

## The NetworkPolicy proof

`bash skills/platform/scripts/netprobe.sh <clone> <env>` asks the product's pod from a throwaway pod in the `default` namespace, with Traefik's Service as the control, and prints `NETPOL <env> HOLDS`, `FAILS` or `UNPROVEN <why>`. The output is kept in `<clone>/.factory/out/netpol-probe-<env>.txt` for the verify run. It proves ingress from another namespace only.

## Human-only

- Removing a product from the cluster: delete its three `<fleet_path>/<slug>-*.yaml` files by fleet PR, then `kubectl delete namespace <slug>-dev <slug>-qa <slug>-prod` (prune is disabled on them, so Flux leaves them), then `kubectl -n flux-system delete secret <slug>-deploy-key` and the repo's deploy key.
- Reinstalling Flux, changing the fleet repo's protection, installing the watcher, setting up the bot.
- The registry holds every image ever promoted. It has deletes enabled; pruning old ones is by hand.

## What confines a product

Flux's kustomize-controller has cluster-admin, but it applies a product as that product's own deployer: each pin file sets `serviceAccountName: <slug>-<env>-deployer` and `targetNamespace: <slug>-<env>`. The deployer is a ServiceAccount in `flux-system`, bound to `admin` in that namespace only, plus Traefik middlewares there. A manifest that asks for a ClusterRoleBinding, or anything in another namespace, is refused by the API server, whatever any gate missed. The fleet owns each namespace: its pin file creates it with `kustomize.toolkit.fluxcd.io/prune: disabled`, and a patch drops the product's own Namespace object, so nothing a product or a pin file does can delete a namespace and everything in it.

`onboard.sh` writes new pin files that way. `confine.sh <env>` converts an existing environment: one fleet pull request, then it waits for each Kustomization to be Ready as its deployer and runs each product's smoke test. `factory/scripts/manifests.sh` still checks the same rules earlier, at the gates and in `promote.sh`, where a refusal says why.
