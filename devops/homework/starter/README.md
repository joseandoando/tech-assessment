# AceUp DevSecOps Homework — Differential Cloud Run Delivery

This directory contains the completed delivery system for the AceUp DevSecOps homework. The starter TypeScript services remain intentionally small; the work here focuses on reproducible builds, immutable delivery, differential deployment, secrets, Terraform, floci-gcp, integration testing, and promotion.

## Architecture

```mermaid
flowchart LR
    DEV[Developer / GitHub] --> CI[GitHub Actions]
    CI --> DETECT[Change detection]
    DETECT --> TEST[Tests + build + security checks]
    TEST --> GHCR[GHCR images by sha256 digest]
    GHCR --> FLOCI[floci-gcp Cloud Run]
    TF[Terraform] --> FLOCI
    SM[floci Secret Manager] --> INV[Inventory]
    SM --> NOTIF[Notifications]
    SM --> ORD[Orders]
    FLOCI --> ORD
    FLOCI --> INV
    FLOCI --> NOTIF
    ORD --> INV
    ORD --> NOTIF
```

The same application images that pass staging are promoted to production by digest. Production is never rebuilt during promotion.

## Repository layout

```text
packages/
  http-client/        shared HTTP client; used by orders
  logger/             shared logger; used by all services
  secrets/            Secret Manager client; used by all services
  types/              shared request/response types
services/
  orders/             order API, port 8080
  inventory/          inventory API, port 8081
  notifications/      notifications API, port 8082
scripts/
  detect-changes.sh   dependency-aware affected-service detection
  staging-test.sh     start floci, deploy staging, run tests
  production-test.sh  promote exact digests to production and test
  integration-test.sh deployed cross-service integration test
  missing-secret-test.sh negative startup test
  seed-secrets.sh     local/emulator secret version seeding
terraform/            floci-targeted Cloud Run + API configuration
tools/Dockerfile      pinned Node/Terraform tool container
compose.yaml          tools, floci, and direct local service wiring
```

## Host prerequisites and reproducibility

The host needs:

- Docker Engine / Docker Desktop with Docker Compose
- `make` as the thin task runner used by the examples (the scripts can also be invoked directly from a shell)

The host does **not** need Node.js, npm, Terraform, gcloud, or the floci CLI.

Pinned tooling used by both local runs and CI:

- Node.js `20.20.2` in the tools image
- Terraform `1.13.0` in the tools image
- floci-gcp `0.6.0` in Docker Compose

This keeps the local and CI entrypoints the same instead of maintaining a separate CI-only implementation.

## Developer commands

Build the tools image:

```bash
make tools
```

Run all unit tests:

```bash
make test
```

Build all workspaces:

```bash
make build
```

Run the security/IaC baseline:

```bash
make security-check
```

Run one service test or build through the same containerized toolchain:

```bash
docker compose run --rm tools -lc 'npm ci && npm test -w @aceup/orders-service'
docker compose run --rm tools -lc 'npm ci && npm run build -w @aceup/orders-service'
```

## Differential change detection

`scripts/detect-changes.sh` converts changed paths into affected deployable services.

| Changed path | orders | inventory | notifications |
|---|:---:|:---:|:---:|
| `services/orders/**` | yes | no | no |
| `services/inventory/**` | no | yes | no |
| `services/notifications/**` | no | no | yes |
| `packages/http-client/**` | yes | no | no |
| `packages/logger/**` | yes | yes | yes |
| `packages/secrets/**` | yes | yes | yes |
| `packages/types/**` | yes | yes | yes |
| root package/lock/tsconfig or `terraform/**` | yes | yes | yes |

The CI currently runs the full unit-test/build suite as a conservative validation step, but **container build/push and service deployment are differential**. This trades a small amount of test time for simpler dependency correctness while still avoiding unnecessary image delivery and Cloud Run changes.

## CI flow

`.github/workflows/devops-ci.yml` performs:

1. detect affected services from the Git diff
2. run tests and workspace build
3. run dependency/IaC security checks
4. build and push only affected service images to GHCR
5. obtain the registry-provided `sha256` digest
6. start floci-gcp
7. seed test secrets without printing secret values
8. deploy staging with Terraform
9. redeploy only the affected Cloud Run services with the new digests
10. run the missing-secret negative test
11. run deployed HTTP integration tests
12. upload `staging-images.env`, recording the exact tested digest set

Cloud Run references images as:

```text
ghcr.io/<owner>/<service>@sha256:<digest>
```

The commit-SHA tag is useful for discovery, but deployment uses the immutable digest.

## Local floci staging flow

The complete reproducible path is:

```bash
make floci-down
make staging-test
```

`make staging-test` is the recommended entrypoint and performs the emulator startup, Terraform initialization, API bootstrap, secret seeding, deployment, negative test, and integration test.

For troubleshooting, the equivalent pieces can be run separately:

```bash
make floci-up

docker compose run --rm tools -lc 'bash scripts/seed-secrets.sh'

docker compose run --rm tools -lc \
  'cd terraform && terraform init -input=false'

docker compose run --rm tools -lc \
  'cd terraform && terraform workspace select staging >/dev/null 2>&1 || terraform workspace new staging'

docker compose run --rm tools -lc \
  'cd terraform && terraform apply -auto-approve -input=false -target=google_project_service.cloud_run -target=google_project_service.secret_manager'

docker compose run --rm tools -lc \
  'cd terraform && terraform apply -auto-approve -input=false -var="environment=staging"'
```

No host `floci gcp env` export is required in this implementation: the Terraform Google provider has explicit emulator endpoint overrides, and Cloud Run service environment variables point application secret access at `floci:4588`.

## Integration tests

After staging deployment the pipeline checks:

- `/health` on inventory, notifications, and orders
- inventory stock before the order
- `POST /orders`
- inventory decrement after the order
- notification creation
- startup failure when a required Secret Manager value is unavailable

A failed integration or negative-path test fails the workflow.

## Secrets

The services do not contain application secret values in source code or image build arguments.

Local/CI behavior:

- `scripts/seed-secrets.sh` creates the expected Secret Manager resources if needed and adds a version
- test values exist only in the ephemeral emulator
- the script does not echo secret payloads
- services fetch required secrets at startup
- a missing secret causes startup to fail instead of silently using an insecure fallback

Secret IDs:

| Secret | Consumers |
|---|---|
| `inventory-api-token` | inventory, orders |
| `notifications-api-token` | notifications, orders |

See [DESIGN.md](./DESIGN.md) for the real-GCP IAM and rotation model.

## Staging and production promotion

Terraform uses separate `staging` and `production` workspaces and environment-prefixed Cloud Run service names.

Staging examples:

```text
staging-orders
staging-inventory
staging-notifications
```

Production examples:

```text
production-orders
production-inventory
production-notifications
```

Production promotion is intentionally separate in `.github/workflows/devops-promote.yml` and is triggered with `workflow_dispatch` plus a successful staging workflow run ID.

The promotion workflow:

1. downloads that staging run's `staging-images` artifact
2. verifies each image is an immutable `@sha256:<64 hex>` reference
3. deploys those exact tested digests to production
4. runs the production smoke/integration test

A GitHub `production` Environment is used by the job, so repository-level required reviewers can be added without changing the workflow.

## Operability and rollback

Inspect the Terraform-known live revision and URI for a service:

```bash
docker compose run --rm tools -lc \
  'cd terraform && terraform workspace select staging >/dev/null && terraform state show google_cloud_run_v2_service.orders'
```

A one-service rollback is an immutable image rollback: choose a previously known-good digest and apply only that service, for example:

```bash
docker compose run --rm \
  -e TF_VAR_orders_image='ghcr.io/<owner>/orders@sha256:<previous-digest>' \
  tools -lc 'cd terraform && terraform workspace select staging >/dev/null && terraform apply -auto-approve -input=false -var="environment=staging" -target=google_cloud_run_v2_service.orders'
```

For production, the safer normal path is to run the explicit promotion workflow using a previous successful staging run whose digest set is known good.

Secret rotation adds a new Secret Manager version. Because these small services read secrets at startup, a new Cloud Run revision/restart is required before all instances use the rotated value. Old versions should be disabled only after the new revision is healthy.

## Security baseline

Implemented:

- no application secret values in git or container build args
- Secret Manager-backed runtime secret access
- startup failure on missing secrets
- production containers run as the non-root `node` user
- immutable GHCR digest deployment
- `npm audit --audit-level=high` in the containerized security check
- `terraform fmt -check` and `terraform validate`
- GitHub token permissions limited to the workflow's needs
- explicit production promotion rather than automatic production deploy

Deliberately deferred for this timebox:

- container vulnerability scanner
- SBOM/signing/attestation policy
- full commit-SHA pinning for every third-party GitHub Action
- remote Terraform state and state locking (local emulator uses local workspace state)

## Mapping to real GCP

The application and immutable-image model stay the same. The main changes would be:

| floci/local | real GCP |
|---|---|
| floci Cloud Run endpoints | Google Cloud Run API |
| GHCR for the exercise | Artifact Registry |
| fake/no-auth emulator provider | GitHub OIDC + Workload Identity Federation |
| local Terraform state/workspaces | protected GCS backend, preferably separate state per environment |
| open local emulator | least-privilege deploy and runtime service accounts |
| emulator Secret Manager | Google Secret Manager |

On real GCP each runtime service account would receive only `roles/secretmanager.secretAccessor` on the secret(s) it actually needs. The GitHub deploy identity would authenticate through Workload Identity Federation instead of a long-lived JSON service-account key.

## Known limitations

- floci is an emulator; production Cloud Run networking, IAM enforcement, scaling, revision behavior, and quotas still require real-GCP validation.
- the local Terraform provider is intentionally floci-specific and uses emulator endpoint overrides.
- known-good fallback digests used to bootstrap ephemeral staging are stored in the test script; a larger platform should resolve the last promoted manifest from durable release metadata instead.
- full unit tests/builds run on each relevant workflow even when only one image is affected; image build and deployment remain differential.
- `-target` is used only for emulator/API bootstrap and differential service updates; a normal full Terraform plan/apply remains the preferred production IaC operation.

## Design notes

The rationale, trade-offs, real-GCP identity model, secret lifecycle, and next steps are documented in [DESIGN.md](./DESIGN.md).
