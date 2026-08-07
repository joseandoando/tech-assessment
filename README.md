# AceUp DevSecOps / Cloud Engineer Assessment

[![DevOps CI](https://github.com/joseandoando/tech-assessment/actions/workflows/devops-ci.yml/badge.svg?branch=feature/devops-solution)](https://github.com/joseandoando/tech-assessment/actions/workflows/devops-ci.yml)

This fork contains my solution to the AceUp differential-delivery DevSecOps homework.

The implementation is under:

```text
devops/homework/starter/
```

Detailed documentation:

- [Implementation README](./devops/homework/starter/README.md)
- [DESIGN.md](./devops/homework/starter/DESIGN.md)
- [Assignment](./devops/homework/assignment.md)
- [CI workflow](./.github/workflows/devops-ci.yml)
- [Production promotion workflow](./.github/workflows/devops-promote.yml)

## Architecture

```mermaid
flowchart LR
    GIT[Git change] --> CI[GitHub Actions]
    CI --> DETECT[Dependency-aware change detection]
    DETECT --> TEST[Tests / build / security checks]
    TEST --> GHCR[GHCR immutable images]
    GHCR --> STG[floci Cloud Run - staging]
    TF[Terraform] --> STG
    SEC[floci Secret Manager] --> STG
    STG --> INT[HTTP integration tests]
    INT --> MANIFEST[Tested digest manifest]
    MANIFEST --> PROMOTE[Manual production promotion]
    PROMOTE --> PROD[floci Cloud Run - production]
```

The three deployed services are `orders`, `inventory`, and `notifications`. `orders` calls the other two, and all required application tokens are obtained through Secret Manager rather than being committed or baked into images.

## What is implemented

- npm workspaces monorepo retained
- Dockerfile per service
- Docker-based tools environment with pinned Node and Terraform versions
- floci-gcp Cloud Run + Secret Manager emulator
- Terraform for staging/production service deployment
- dependency-aware differential image build and deployment
- GHCR delivery using immutable `sha256` image references
- staging integration tests against deployed services
- missing-secret negative startup test
- explicit staging -> production promotion of the exact tested digests
- dependency audit and Terraform formatting/validation checks
- documented real-GCP mapping with Workload Identity Federation, Artifact Registry, least-privilege runtime identities, and remote state
- rollback, secret-rotation, and emulator limitations documented

## Clean-machine path

Host requirements are Docker/Docker Compose plus `make` as a thin task runner. Node, npm, Terraform, gcloud, and the floci CLI are not required on the host.

```bash
cd devops/homework/starter
make tools
make test
make build
make security-check
make floci-down
make staging-test
```

`make staging-test` starts floci, initializes Terraform, seeds test secrets, deploys the Cloud Run services, verifies the missing-secret failure path, and runs the cross-service integration test.

## Differential delivery

Examples:

- change only `services/orders/**` -> build/deploy orders only
- change `packages/http-client/**` -> orders only
- change `packages/logger/**`, `packages/secrets/**`, or `packages/types/**` -> all dependent services
- Terraform or root dependency changes -> all services

Unit tests/builds are intentionally conservative and run across the workspace, while image build/push and Cloud Run service updates are differential.

## Production promotion

The normal CI workflow records the exact image digest set that passed staging in a `staging-images` artifact.

Production uses a separate manual workflow. It accepts a successful staging run ID, downloads its tested manifest, rejects non-`sha256` image references, and deploys the exact same artifacts to the production-prefixed Cloud Run services. No production rebuild occurs.

See [DESIGN.md](./devops/homework/starter/DESIGN.md) for the decisions, trade-offs, secrets/IAM model, rollback approach, real-GCP mapping, and next steps.
