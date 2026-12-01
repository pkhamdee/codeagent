---
name: devops-pipeline
description: Set up or update the CI/CD pipeline for this project. Configures multi-environment build, test, and deploy workflows (dev, test, qa, staging, prod) including artifact promotion, approval gates, health checks, and rollback. Use standalone for pipeline work outside the feature factory, or to bootstrap pipeline configuration on a new project.
---

# DevOps Pipeline

Set up or update the CI/CD pipeline for multi-environment build, test, and deploy workflows.

## Usage

```
/devops-pipeline
```

Or with a specific goal:
```
/devops-pipeline add staging environment with manual approval gate
/devops-pipeline fix broken deploy to prod
/devops-pipeline add canary deployment for prod
```

---

## When to use this skill

Use `/devops-pipeline` (standalone) for:
- **New project setup** — bootstrap the full pipeline before any features are built
- **Environment changes** — adding, removing, or reconfiguring an environment
- **Pipeline fixes** — debugging a broken build or deploy
- **Strategy changes** — switching from rolling to blue-green, adding canary
- **New deploy target** — the project is moving to a new cloud or container platform

The `feature-factory` skill invokes the `devops-engineer` agent automatically when a feature introduces pipeline changes. Use this skill when you need pipeline work outside of a feature cycle.

---

## What the devops-engineer agent will do

### For a new project pipeline (no existing CI)

1. **Inventory the stack** — reads CLAUDE.md, package.json/requirements.txt/go.mod, Dockerfile (if any), existing scripts
2. **Identify deploy targets** — asks for cloud provider, container registry, or server details if not in the codebase
3. **Create the build pipeline** — install → typecheck → lint → test → build → artifact
4. **Create deploy pipelines per environment** — dev (auto), test (auto), qa (auto), staging (approval), prod (approval + smoke)
5. **Document environment variables** — updates `.env.example`, creates deployment runbook
6. **Define rollback** — automated on health check failure, manual procedure documented

### For an existing pipeline (extending or fixing)

1. **Read the existing pipeline files** — understand current structure
2. **Identify the gap** — what is missing, broken, or needs changing
3. **Make surgical changes** — do not rewrite what works
4. **Validate the change** — run available linting/validation tools on the pipeline files

---

## Checklist: what a complete pipeline looks like

The agent will produce or verify all of these:

**Build pipeline**
- [ ] Triggered on PR open and push to main
- [ ] Install → typecheck → lint → test → build → upload artifact
- [ ] Dependency caching configured
- [ ] Test results reported as annotations
- [ ] Artifact versioned and uploaded (not re-built per environment)

**Deploy pipeline — each environment**
- [ ] Downloads artifact from build (never rebuilds)
- [ ] Runs migrations before deploying app
- [ ] Deploys application
- [ ] Health check / smoke test after deploy
- [ ] Automatic rollback on health check failure
- [ ] Manual approval gate for staging and prod

**Promotion order**
- [ ] dev → test → qa: automatic on commit
- [ ] qa → staging: triggered by release candidate tag
- [ ] staging → prod: manual approval required

**Environment variables**
- [ ] `.env.example` documents every variable with description
- [ ] CI/CD secret references correct (never hardcoded)
- [ ] Per-environment values documented (not the secrets themselves)

**Rollback**
- [ ] Automated: condition and behaviour documented
- [ ] Manual: step-by-step instructions documented
- [ ] Database migration rollback: strategy documented

**Secrets to provision**
- [ ] List of what a human must add to CI/CD secret store before the pipeline runs

---

## Inputs the agent may ask for

If the pipeline cannot be completed without them:

- **Container registry URL** — where built images are pushed
- **Deploy targets per environment** — server hostnames, Kubernetes cluster names, cloud region
- **Approval reviewers for prod** — GitHub team or user handles
- **Health check endpoint** — path the pipeline should hit post-deploy
- **Migration command** — how to run database migrations in this project

The agent will not generate a silently-broken pipeline. If information is missing, it will stop and ask.
