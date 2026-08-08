# DESIGN.md

## Scope and priorities

The goal of this solution is to make the existing npm-workspaces monorepo reproducible, secure enough for a realistic delivery path, and easy to operate without rewriting product code.

The priorities were:

1. deterministic local/CI tooling
2. immutable container delivery
3. dependency-aware differential deployment
4. Secret Manager-backed startup configuration
5. staging integration tests before production promotion
6. a credible path from floci-gcp to real GCP

I deliberately kept the infrastructure footprint small: Cloud Run, Secret Manager, GHCR for the exercise, Terraform, and GitHub Actions.

## Monorepo and change detection

The npm workspaces layout is retained because it already models the product well and allows shared packages to be represented explicitly.

`scripts/detect-changes.sh` maps changed paths to deployable services:

- `services/orders/**` -> orders
- `services/inventory/**` -> inventory
- `services/notifications/**` -> notifications
- `packages/http-client/**` -> orders
- `packages/logger/**`, `packages/secrets/**`, `packages/types/**` -> all three services
- root dependency/configuration files and Terraform changes -> all three services

The CI runs the full unit-test/build suite as a conservative correctness check, but container build/push and Cloud Run deployment are differential. This avoids unnecessary artifact delivery while keeping dependency-test logic simple for the timebox.

A larger monorepo would move the dependency graph to machine-readable metadata or a build graph tool rather than maintaining shell cases manually.

## Artifact and deployment model

Each service has its own Dockerfile. Images are pushed to GHCR because floci Cloud Run needs to pull from a real registry.

GitHub Actions publishes a commit-SHA tag for traceability, but Terraform receives the registry-produced digest and deploys the image as:

`ghcr.io/<owner>/<service>@sha256:<digest>`

The digest is the release identity. A mutable tag is never used as the deployment reference.

Staging is ephemeral in CI. It is bootstrapped with a known-good image set and then only the affected services are updated to the newly built digests. After integration tests succeed, the exact tested image set is saved as the `staging-images` workflow artifact.

One limitation is that the known-good bootstrap digests are currently stored in the staging runner script. For a production platform I would store a release manifest in durable metadata (for example a release manifest in GCS, Artifact Registry metadata, or a GitHub release) and resolve the last promoted digest set dynamically.

## Environment and promotion model

Terraform accepts `environment=staging|production`, and Cloud Run service names are prefixed with that environment. Separate Terraform workspaces isolate state during the emulator exercise.

Production is not deployed from the normal CI workflow. `.github/workflows/devops-promote.yml` is an explicit `workflow_dispatch` promotion flow that takes a successful staging run ID.

The workflow downloads that run's `staging-images` artifact, checks that all three image references end in an immutable `@sha256:<64 hex>` digest, and deploys those exact artifacts to production. It does not rebuild.

The promotion job targets the GitHub `production` Environment. Required reviewers can therefore be enabled in repository settings to add approval without changing pipeline code.

For real GCP I would normally use separate projects for staging and production, not only naming/workspace separation. That gives a stronger IAM, quota, logging, and blast-radius boundary.

## Secrets design

The starter services require two application tokens:

- `inventory-api-token`
- `notifications-api-token`

Secret values are never committed to git or passed through Docker build arguments.

### floci / CI

`scripts/seed-secrets.sh` creates missing secret resources and adds a new version using the emulator API. The test payloads are ephemeral CI values and are not printed.

The shared secrets package uses a small emulator-specific REST path when `SECRET_MANAGER_EMULATOR_HOST` is present. This is needed because the Google SDK still tries to establish normal Google credentials in this local emulator scenario.

Without the emulator variable, the same package uses the normal Google Secret Manager SDK and Application Default Credentials. This keeps the product-facing interface the same while isolating the emulator workaround.

Services fetch secrets at startup. Missing required secrets fail startup. `missing-secret-test.sh` verifies that behavior instead of allowing an insecure fallback.

### Real GCP IAM

I would create one runtime service account per Cloud Run service:

- inventory runtime SA: Secret Accessor only on `inventory-api-token`
- notifications runtime SA: Secret Accessor only on `notifications-api-token`
- orders runtime SA: Secret Accessor on both required tokens

The services should not receive project-wide Secret Manager access.

The GitHub deployment identity would authenticate with GitHub OIDC and GCP Workload Identity Federation. No long-lived service-account JSON key would be stored in GitHub.

The deployment identity would receive only the permissions needed to manage Cloud Run and impersonate the approved runtime service accounts. Secret-value rotation would preferably be handled by a separate restricted process/identity rather than granting the regular deploy pipeline permission to read application secret payloads.

## Secret rotation and failure modes

Rotation creates a new Secret Manager version, deploys/restarts the consumers, verifies health, and only then disables the old version.

The current services read their secret at startup, so rotation is not instantly picked up by an already-running instance. A new Cloud Run revision or restart is required. I would document that in the runbook and automate a controlled redeploy after rotation.

Expected failure modes:

- missing secret: service refuses to start
- unavailable Secret Manager: service refuses to start rather than using a default credential
- bad token value: downstream authenticated request fails and the integration test catches the broken cross-service path
- rotated secret not yet loaded: old instances continue with the previous startup value until replaced

## floci networking decision

floci returns Cloud Run-style service URLs whose generated `.run.floci` hostnames are not automatically resolved by normal Docker DNS in this Compose setup.

For service-to-service calls inside the emulator, orders therefore uses the floci invocation proxy path:

`http://floci:4588/run/v2/projects/floci-local/locations/us-central1/services/<service>`

That is intentionally emulator-specific. Real GCP would use the real Cloud Run service URL or an internal service-discovery/authentication design.

## Local isolation and tooling

The developer and CI both use the same Docker-based entrypoints.

The tools image pins Node.js 20.20.2 and Terraform 1.13.0. Docker Compose pins floci-gcp 0.6.0. The host does not need Node, npm, Terraform, gcloud, or the floci CLI.

The trade-off is extra container startup time and mounting the Docker socket so floci can launch Cloud Run containers. For this exercise that is preferable to environment drift.

A developer may run npm natively as an escape hatch, but the supported/tested path is the containerized one.

## Integration testing

After staging deploy, the pipeline performs:

1. health checks for all three services
2. read initial inventory
3. create an order
4. verify inventory decreased
5. verify a notification was emitted
6. separately verify a service fails when its required secret is missing

The test hits the deployed floci Cloud Run services over HTTP. A failure stops the pipeline and prevents a tested image manifest from being produced for promotion.

## Security baseline

Implemented in the timebox:

- Secret Manager-backed sensitive configuration
- no secret values in git or image build arguments
- missing-secret safe failure
- non-root Node runtime containers
- immutable digest deployment
- restricted GitHub workflow permissions
- explicit production promotion
- dependency audit at high/critical threshold
- Terraform formatting and validation checks

Deliberately deferred:

- container vulnerability scanning
- SBOM generation and signing/verification policy
- full action pinning by commit SHA
- policy-as-code
- SLSA/provenance enforcement

I would add those incrementally rather than adding scanners that are not wired to an actionable policy.

## Terraform and real-GCP mapping

For floci, the Google provider uses a fake access token and explicit custom endpoints for the emulated APIs. Local workspace state is acceptable because CI environments are disposable.

For real GCP I would change:

- provider: normal Google endpoints, no fake token
- authentication: GitHub OIDC -> Workload Identity Federation
- registry: Artifact Registry while keeping digest references
- state: versioned/restricted GCS backend with locking strategy and separate environment state
- runtime identity: one service account per service
- IAM: least privilege on Cloud Run and individual secrets
- environments: preferably separate GCP projects

The service container shape, digest promotion model, Terraform resources, and startup Secret Manager behavior stay conceptually the same.

## Operability and rollback

The active Terraform-known Cloud Run service state can be inspected with `terraform state show` in the desired workspace. In real GCP I would additionally use Cloud Run revision/list/traffic commands and Cloud Logging dashboards.

Rollback for a single service means redeploying a previously known-good immutable digest. This does not require rebuilding an image.

For a full production rollback, rerunning the promotion flow using a previous successful staging manifest is safer because it restores a tested set of service digests.

The use of Terraform `-target` is intentionally limited to emulator API bootstrap and differential service operations. A normal production infrastructure change should use a complete plan/apply to avoid partial-state surprises.

## What I would do next

With more time I would prioritize:

1. replace hard-coded bootstrap digests with a durable release-manifest lookup
2. configure real GCP modules/provider/backend with WIF and per-service runtime identities
3. pin every third-party GitHub Action by full commit SHA
4. add container scanning and an SBOM/signing policy
5. add concurrency controls so only one staging/prod deployment for an environment runs at a time
6. add structured deployment/revision metadata and better rollback commands
7. move dependency detection from shell rules to generated monorepo dependency metadata as the codebase grows
