# Deploying __SLUG__

This product is static files served by the factory's static base: nginx, one configuration file (`deploy/nginx.conf`), and what is under `public/`. The factory wrote `Dockerfile`, `deploy/` and this page from its own copy (`skills/factory/static`); change them there, never here.

## Environments

| Environment | Namespace | Replicas |
|---|---|---|
| dev | `__SLUG__-dev` | 1 |
| qa | `__SLUG__-qa` | 1 |
| prod | `__SLUG__-prod` | 2 |

The factory builds one image per commit, pins it by digest, and promotes it by pull request in the fleet repository. `bash skills/platform/scripts/where.sh __SLUG__`, from the factory root, prints each environment's address.

## Environment variables

None. The server reads no setting.

## Secrets to provision

None.

## Health check

`GET /healthz` answers `200` with the text `ok`. The readiness and liveness probes ask it.

## Smoke test

`bash deploy/smoke.sh <base-url>` checks every rule of the server: the page is `public/index.html` byte for byte, unknown paths and dot files answer 404, any method but GET and HEAD answers 405, the Content-Security-Policy is on every response once, and no response names the server's version. The platform runs it at every promotion.

## Try it without the cluster

```
docker build -t __SLUG__:try .
docker run --rm -d --name __SLUG__-try --read-only --tmpfs /tmp -p 127.0.0.1:18080:8080 __SLUG__:try
SMOKE_DIRECT=1 bash deploy/smoke.sh http://127.0.0.1:18080
docker stop __SLUG__-try
```

`SMOKE_DIRECT=1` skips the two headers only the platform's ingress adds.

## Rollback

Automatic: when prod fails its smoke test after the production pull request is merged, `promote.sh --after-merge` puts prod back on the previous release and runs that release's smoke test. Where the factory runs with its own GitHub bot, the rollback is opened as a pull request for the owner to merge, and prod serves the failed release until then. On a first release there is no previous one, so the failed version keeps serving until a fix is promoted.

By hand, from the factory root:

```
bash skills/platform/scripts/promote.sh <clone> prod v<previous>
```

A rollback moves the manifests and the image back together. There is nothing it does not undo: the product has no data, no migration and no setting outside the repository.
