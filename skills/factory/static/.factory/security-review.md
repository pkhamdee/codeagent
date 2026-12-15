# Security review: __SLUG__ (the factory's static base)

This is the standing review of the factory's static base, not a review written for this product. A product whose brief says Rigor Static has no server-side code and no script, takes no input, stores nothing and calls nothing, so everything a request can reach is the base: nginx, `deploy/nginx.conf`, the manifests and the smoke test, which the factory wrote into this repository from its own copy (`skills/factory/static`) and which the deploy gate compares with that copy. `static.sh` wrote this file; the spec gate refuses an edited one.

Verdict: CLEAR

## Threat model

One component: an unprivileged nginx serving the files under `public/`, read-only, behind the platform's Traefik ingress.

- Spoofing: no identity exists. TLS and HSTS are the platform's.
- Tampering: the root filesystem is read-only; the image is built from a commit and pinned by digest.
- Repudiation: nginx logs every request to stdout.
- Information disclosure: only `public/` is in the image; dot files answer 404; no version is disclosed.
- Denial of service: timeouts and a 1k body cap in nginx; the platform caps requests in flight per host.
- Elevation of privilege: non-root, no capabilities, no service account token, no egress.

## Attack surface

`GET` and `HEAD` on any path, over the ingress. Nothing else: no form, no upload, no query the server reads, no cookie, no script the base adds.

## Findings

### Critical

None.

### Important

None open. Each risk a static server carries is closed by a control below.

### Advisory

- A1. The base image's nginx version follows the tag pinned in the factory's `Dockerfile`; raising it is a factory change. No control is required of the product.
- A2. `style-src 'unsafe-inline'` allows inline styles, which a page with a `<style>` block needs. A page that takes no input has nothing to inject. No control is required.

## Mandatory controls

No control here belongs to a ticket: the static base implements each, and the smoke test or the deploy gate proves it. A ticket's only duty is to keep everything the product serves under `public/` with no script, no form and nothing loaded from another host. A product that needs one is not Static: its brief says Low or higher, and it gets a review of its own.

### Output and rendering

- [ ] required: every response carries one Content-Security-Policy that allows only the product's own files and no script, with `frame-ancestors 'none'` (base: `deploy/nginx.conf`; proof: `deploy/smoke.sh`).
- [ ] required: the page is served byte for byte as committed, with compression and ranges off (base: `deploy/nginx.conf`; proof: `deploy/smoke.sh`).

### Data handling and storage

- [ ] required: only `public/` is in the image; dot files and everything else in the repository answer 404 (base: `Dockerfile`, `deploy/nginx.conf`; proof: `deploy/smoke.sh`).

### Errors and logging

- [ ] required: no response names the server's version (base: `server_tokens off`; proof: `deploy/smoke.sh`).

### Abuse and rate limits

- [ ] required: any method but GET and HEAD answers 405; request headers and bodies time out in 10 seconds; a body over 1k is refused (base: `deploy/nginx.conf`; proof: `deploy/smoke.sh` for the method rule).

### Deployment and headers

- [ ] required: the pod runs as non-root user 101 with a read-only root filesystem, no capabilities, no privilege escalation, the default seccomp profile, no service account token, and CPU and memory limits (base: `deploy/base/deployment.yaml`; proof: the deploy gate's `manifests.sh --baseline`).
- [ ] required: a NetworkPolicy lets only the platform's ingress in and nothing out (base: `deploy/base/networkpolicy.yaml`; proof: the conductor's `netprobe.sh` after each dev promotion).
- [ ] required: the base image is pinned by tag and digest (base: `Dockerfile`).
- [ ] required: the product sets no Strict-Transport-Security, X-Content-Type-Options or Referrer-Policy of its own; the platform adds each once (proof: `deploy/smoke.sh`).
