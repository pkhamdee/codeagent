---
title: popzite
release: local
---

Popzite is a tiny, silly web game: tap the picture, it pops, a counter goes up, and every tap counts toward your country on a live global leaderboard. The idea comes from the click-counter game popcat.click, but this is our own game with our own name and our own picture. Never use the name "popcat", a cat, or any of that site's art or sounds.

## The picture

The only character is the photo at `/Users/pongsak/repos/codeagent/ideas/assets/popzite.jpg` (a baby sitting on a white background). Copy it into the product. Do not generate, draw, or download any other images of people. There is no second "mouth open" frame, so the pop is an animation of this one photo: a quick squash-and-stretch with a little bounce and a "+1" that floats up. Optimise the photo for the web (resize and compress), keep it the hero of the page.

## What it must do in the first release

- Tap, click, or press a key (space or any key) on the picture: it pops, plays a short pop sound made in the browser with the Web Audio API (no audio files), and my personal count goes up. My count survives a reload (localStorage).
- A global leaderboard by country: total pops per country, sorted, with flag emoji, plus a world total. It refreshes every few seconds without reloading the page.
- The browser sends pops to the server in batches, not one request per tap. The server caps how many pops one client may add per time window, so a script cannot flood the board. Pick the numbers and say why.
- The country comes from a request header that a CDN or ingress would set (make the header name configurable). If it is missing, fall back to the region in the browser's language (for example `th-TH` gives `TH`). Validate it as an ISO 3166 alpha-2 code; anything else counts as unknown.
- Works well on a phone: one hand, big target, no zoom on double tap.

## Stack

- Node.js 24 with TypeScript, a small HTTP framework (Fastify), and a plain HTML/CSS/TypeScript front end with no front-end framework. Keep dependencies few.
- Redis for the global counts so several replicas share one board. Tests must not need a real Redis.
- Configuration only through environment variables (port, Redis URL, country header, rate limits, the environment name dev/qa/prod shown in a small badge on non-prod pages).
- `GET /healthz` (process alive) and `GET /readyz` (Redis reachable) for Kubernetes probes. Graceful shutdown on SIGTERM.

## Delivery: dev, QA, prod done properly

This is also a demo of a clean delivery pipeline, so the repo must contain:

- A multi-stage `Dockerfile` that builds one small image, runs as a non-root user on port 8080, and works with a read-only root filesystem. The same image goes to every environment; nothing is rebuilt per environment.
- Kubernetes manifests with Kustomize: a `base` plus overlays `dev`, `qa`, and `prod`, each in its own namespace (`popzite-dev`, `popzite-qa`, `popzite-prod`) with its own Redis. Requests and limits, liveness and readiness probes, a security context. Prod runs 2 replicas with a PodDisruptionBudget. Each overlay pins the image by tag and digest, so promoting to QA or prod is a one-line change in Git.
- The local target is Rancher Desktop (k3s with its bundled Traefik ingress). Hosts: `dev.popzite.localhost`, `qa.popzite.localhost`, `popzite.localhost`.
- A GitHub Actions workflow for the repo `github.com/pkhamdee/popzite`: on pull requests run lint, type check, tests, and an image build (no push); on `main` also push the image to Docker Hub as `pkhamdee/popzite` tagged with the commit SHA, and on a `v*` tag push the version tag too. Pushing must be skipped cleanly when the Docker Hub secrets are not set.
- A short `docs/DEPLOY.md` with the exact commands to deploy dev, promote the same digest to QA and then prod, and roll back.

Prove the manifests render (`kubectl kustomize` for every overlay) and the image builds and starts. Do not deploy, push, or publish anything yourself; list those steps for me in the release note.

## What would make it a failure

- Taps feel laggy, or the page jumps around while you tap.
- Two replicas disagree about the board.
- One client can push the board up by thousands of pops a second.
- A different image runs in prod than the one tested in QA.

## Later

Accounts, per-city boards, themes, more characters.
