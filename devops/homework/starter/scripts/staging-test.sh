#!/usr/bin/env bash
set -euo pipefail

BASE_ORDERS_IMAGE="ghcr.io/joseandoando/orders@sha256:58a5805ab11b9b01527a6db204ed8a683472118912a8f211af9928870b80f688"
BASE_INVENTORY_IMAGE="ghcr.io/joseandoando/inventory@sha256:d487c1491cdbf15a6bbceb7d4023a3aa88807e53fce67af540275a27dda010fb"
BASE_NOTIFICATIONS_IMAGE="ghcr.io/joseandoando/notifications@sha256:51ecf8c3bea5047d7b5404331eab9c3d5c3d64fb3a3198594e10cc2fe165f7d6"

ORDERS_IMAGE="${ORDERS_IMAGE:-$BASE_ORDERS_IMAGE}"
INVENTORY_IMAGE="${INVENTORY_IMAGE:-$BASE_INVENTORY_IMAGE}"
NOTIFICATIONS_IMAGE="${NOTIFICATIONS_IMAGE:-$BASE_NOTIFICATIONS_IMAGE}"

AFFECTED_ORDERS="${AFFECTED_ORDERS:-false}"
AFFECTED_INVENTORY="${AFFECTED_INVENTORY:-false}"
AFFECTED_NOTIFICATIONS="${AFFECTED_NOTIFICATIONS:-false}"

run_tf() {
  docker compose run --rm tools -lc "cd terraform && $*"
}

echo "Starting pinned floci-gcp..."
docker compose up -d floci

echo "Waiting for floci-gcp..."
for attempt in $(seq 1 30); do
  if docker compose run --rm tools -lc 'curl -fsS http://floci:4588/q/health/ready >/dev/null 2>&1 || curl -fsS http://floci:4588/health >/dev/null 2>&1'; then
    break
  fi

  if [ "$attempt" -eq 30 ]; then
    echo "floci-gcp did not become ready"
    docker compose logs floci
    exit 1
  fi

  sleep 2
done

echo "Initializing Terraform..."
run_tf 'terraform init -input=false'

echo "Selecting isolated staging Terraform workspace..."
run_tf 'terraform workspace select staging >/dev/null 2>&1 || terraform workspace new staging'

echo "Enabling Cloud Run and Secret Manager APIs..."
run_tf 'terraform apply -auto-approve -input=false -target=google_project_service.cloud_run -target=google_project_service.secret_manager'

echo "Seeding integration-test secrets..."
docker compose run --rm tools -lc 'bash scripts/seed-secrets.sh'

echo "Bootstrapping the ephemeral staging environment with known-good immutable images..."
docker compose run --rm \
  -e TF_VAR_orders_image="$BASE_ORDERS_IMAGE" \
  -e TF_VAR_inventory_image="$BASE_INVENTORY_IMAGE" \
  -e TF_VAR_notifications_image="$BASE_NOTIFICATIONS_IMAGE" \
  tools -lc 'cd terraform && terraform workspace select staging >/dev/null && terraform apply -auto-approve -input=false -var="environment=staging"'

if [ "$AFFECTED_INVENTORY" = "true" ]; then
  echo "Differential deploy: inventory -> $INVENTORY_IMAGE"
  docker compose run --rm \
    -e TF_VAR_inventory_image="$INVENTORY_IMAGE" \
    tools -lc 'cd terraform && terraform workspace select staging >/dev/null && terraform apply -auto-approve -input=false -var="environment=staging" -target=google_cloud_run_v2_service.inventory'
fi

if [ "$AFFECTED_NOTIFICATIONS" = "true" ]; then
  echo "Differential deploy: notifications -> $NOTIFICATIONS_IMAGE"
  docker compose run --rm \
    -e TF_VAR_notifications_image="$NOTIFICATIONS_IMAGE" \
    tools -lc 'cd terraform && terraform workspace select staging >/dev/null && terraform apply -auto-approve -input=false -var="environment=staging" -target=google_cloud_run_v2_service.notifications'
fi

if [ "$AFFECTED_ORDERS" = "true" ]; then
  echo "Differential deploy: orders -> $ORDERS_IMAGE"
  docker compose run --rm \
    -e TF_VAR_orders_image="$ORDERS_IMAGE" \
    tools -lc 'cd terraform && terraform workspace select staging >/dev/null && terraform apply -auto-approve -input=false -var="environment=staging" -target=google_cloud_run_v2_service.orders'
fi

echo "Running missing-secret negative test..."
INVENTORY_IMAGE="$INVENTORY_IMAGE" ./scripts/missing-secret-test.sh

echo "Running deployed integration test..."
docker compose run --rm tools -lc '
  INVENTORY_URL="http://floci:4588/run/v2/projects/floci-local/locations/us-central1/services/staging-inventory" \
  NOTIFICATIONS_URL="http://floci:4588/run/v2/projects/floci-local/locations/us-central1/services/staging-notifications" \
  ORDERS_URL="http://floci:4588/run/v2/projects/floci-local/locations/us-central1/services/staging-orders" \
  bash scripts/integration-test.sh
'

echo "Staging deployment and integration tests passed"
