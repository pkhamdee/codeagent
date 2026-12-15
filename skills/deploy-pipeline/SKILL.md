---
name: deploy-pipeline
description: Factory stage after the last ticket. Make a built product deployable to the factory's platform (dev, qa, prod on its Kubernetes cluster, with Flux): a container image, Kustomize base and overlays, a health endpoint, a smoke test, an environment variable manifest, CI that builds the image, and a deployment runbook with rollback. Use when the conductor starts a deploy run, or when asked to make a product deployable.
---

# Make it deployable

Every ticket is built, and verification runs on what you deploy to dev. Your job is everything that gets the same artifact running in dev, QA, and prod, and proven there. Read the `platform` skill first: it says how environments, images, and promotions work. You write files in the product repo. The conductor onboards the product to Flux and promotes it; you never apply anything to the cluster.

If a previous attempt failed its promotion, the prompt has the rollout or smoke output. Start with the `diagnose` skill on that.

## 1. Inventory what was built

Read `README.md`, `.factory/spec.md` (Global constraints), `.factory/VERIFY.md`, `.factory/security-review.md`, and the code's entry points. List, with `file:line` evidence:

- how the product starts, its port, and what it serves;
- every environment variable it reads, with its default;
- every external service it calls, and every piece of state it keeps (files, database, cache);
- what "healthy" means for it.

A static site has no server: start from the factory's static base (`skills/factory/static`: `Dockerfile`, `deploy/nginx.conf`, the manifests, `deploy/smoke.sh`), replace `__SLUG__`, and change only what the product needs, such as a build step or `script-src 'self'`. (At Rigor Static this stage does not run: the conductor installs the base unchanged.) Where the repository already holds the base from an earlier Static run and the brief is now Low or higher, those files are the product's to edit: drop their "do not edit" header.

## 2. The image

`Dockerfile` at the repo root:

- Multi-stage when there is a build step; the final stage holds only what runs.
- Base images pinned by exact version (a digest when the spec's constraints ask for it).
- Runs as a non-root user, listens on a port above 1024, has a health endpoint (`/healthz`) that answers 200 when the process can serve.
- `.dockerignore` keeps `.git`, `node_modules`, tests, and `.factory/` out.

Build it and run it once to prove it. `bash skills/platform/scripts/where.sh <slug>` (from the factory root) prints this machine's facts, among them `docker_host=`; then `DOCKER_HOST=<that> docker build -t <slug>:try <clone>`, run the container, `curl` the health endpoint and the main page, stop it, remove the `:try` image. Build and run it once more from a clone made with `umask 077`, and once with `DOCKER_BUILDKIT=0`. Where one cannot work, name the requirement beside the command in `docs/deployment.md`.

## 3. Manifests

```
deploy/base/            kustomization.yaml, deployment.yaml, service.yaml, ingress.yaml (+ configmap.yaml)
deploy/overlays/dev/    kustomization.yaml, namespace.yaml
deploy/overlays/qa/     kustomization.yaml, namespace.yaml
deploy/overlays/prod/   kustomization.yaml, namespace.yaml
```

- **Image**: `image: <slug>`, with no registry and no tag, and `imagePullPolicy: IfNotPresent`. At promotion Flux points it at the cluster's registry and pins the exact digest built from the commit. Never write a registry, a tag, or a digest yourself.
- **Namespace**: each overlay sets `namespace: <slug>-<env>` and creates that Namespace.
- **Ingress**: one Ingress, `ingressClassName: traefik`, path `/`, and one rule whose host is a placeholder per overlay: `<slug>-dev.localhost`, `<slug>-qa.localhost`, `<slug>.localhost`. The platform replaces that host with the cluster's real one at promotion and adds TLS when the cluster has it, so never write a real domain, a `tls:` block, or TLS annotations. The app must work under any hostname and behind HTTPS: no absolute URLs with a host, no redirect to `http://`.
- **Probes**: readiness and liveness on the health endpoint. Requests and memory limits on every container. `securityContext`: non-root, no privilege escalation, read-only root filesystem where the app allows it.
- **Replicas**: 1 in dev and QA, 2 in prod.
- **Config**: environment variables from a ConfigMap per overlay. A value that differs per environment (the environment name shown in a badge, a log level) is set in the overlay.
- **Secrets**: none in git, ever. If the product needs one, the manifest references a Secret by name, `.env.example` documents it, and the runbook's "Secrets to provision" names the exact `kubectl create secret` command for the human. The gate does not provision secrets.
- **State**: a database or volume needs a StatefulSet with a PVC per environment. Migrations run forward-only and backward-compatible, so a rollback of the app never breaks on the data.

Check every overlay builds: `kubectl kustomize deploy/overlays/<env>`.

Flux applies a product's manifests with the cluster's own rights, so the gate holds them to what a product may own: `bash skills/factory/scripts/manifests.sh <clone> <env> HEAD --baseline` for each environment. It refuses any kind outside its list (no ClusterRole, ClusterRoleBinding, CRD, webhook), any object outside `<slug>-<env>`, any Namespace but that one, and host access (hostNetwork, hostPID, hostIPC, hostPath, privileged, dangerous capabilities). `--baseline` also wants, on every pod: `automountServiceAccountToken: false` unless the app calls the Kubernetes API, `runAsNonRoot: true`, `allowPrivilegeEscalation: false`, cpu and memory limits, and a NetworkPolicy in each environment. `promote.sh` runs the same confinement check again before anything reaches the fleet.

## 4. Smoke test

`deploy/smoke.sh <base-url>`, executable, exits 0 only when the deployed product works for a user:

- starts by checking each tool it uses (`command -v curl`), and exits at once with one line that names the missing one;
- waits up to 60 seconds for the health endpoint;
- takes the base URL as its only argument (`http://...` on a laptop, `https://...` on a server) and never assumes a host;
- fetches the main page and checks text a user would see;
- exercises the one most important path the brief's Done means names, the way `VERIFY.md` drives it, without changing real data (the platform reruns it against prod every half hour). A path that needs an external service the environment cannot reach is checked as far as the product's own surface goes; say so in a comment. The smoke test proves the deployment, not a third party: when the product answers an upstream outage with its own designed page (an Unavailable page, a cached reading), that page passes, so a provider's outage during a prod promotion does not roll the release back;
- prints one line per check and `smoke ok: <url>` at the end.

Run it against your `:try` container to prove it can pass. Then break something on purpose (wrong text), see it fail, and restore it.

## 5. CI

Extend `.github/workflows/ci.yml` (never add a second CI system): on pull requests and pushes to `main`, after `check.sh`, a job that builds the image with `docker build` (no push: images are built on the cluster's engine at promotion) and validates every overlay with `kubectl kustomize`. Pin actions by commit SHA with a `# vX.Y.Z` comment.

## 6. Runbook

`docs/deployment.md`:

- Environments: name, URL, what promotes into it (`promote.sh` from the `platform` skill), approval needed (prod: the human at checkpoint 4).
- Environment variables: a table of every variable, its meaning, and its value per environment.
- Secrets to provision: each one with the exact command, or "None".
- Health check: the endpoint and what it checks.
- `## Rollback`: automatic (prod rolls back when its smoke test fails) and by hand (`promote.sh <clone> prod v<previous>`), and what a rollback does not undo (data).

Update `.env.example` with every variable, placeholder values only.

## 7. Check, log, commit

If you extend `check.sh` or CI (a manifest test, an image build), commit that on its own with a line `Check-change: <why>` in the message: the gate refuses it otherwise. Run `bash .factory/check.sh` and the gate (`gate.sh deploy`). Log the deploy decisions with `decision-log`: base image, port, replicas, what the smoke test exercises and what it cannot. Commit on the branch: `deploy: image, manifests, smoke test`.

**Get it reviewed.** What you wrote here is the product's server and everything the cluster runs, and no ticket's reviewer saw it. Before the review, run `bash skills/factory/scripts/gate.sh checks <clone> <branch>` from the factory root and fix what it reports, so the sha the reviewer sees is the sha that lands. Then start a fresh `reviewer` as `build-ticket` section 4 does, with the spec, `.factory/security-review.md` (every control carried to this stage), and the review package for your branch. Fix what it finds, within the same round cap. Save its final report as `.factory/reviews/deploy.md` with the same header lines: `Verdict: APPROVED` or `RULED`, `Round: <n>`, `Reviewed: <sha>`. When `bash skills/factory/scripts/risk.sh <clone>` grades the branch medium or high, have a second reviewer (medium) or an adversary on a working copy (high) attack the running container, and add what they proved to the same record. The gate refuses the branch without the record, or with a change to the product or its checks after the reviewed sha.

Sources: pkhamdee/software-factory-agent `devops-engineer` and `devops-pipeline` (environment manifest, build once and promote, health checks, rollback, secrets to provision, never a silently broken pipeline); pkhamdee/eshop-infra (promotion by pull request, smoke tests recorded as Deployments).
