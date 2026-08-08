#!/usr/bin/env bash
set -euo pipefail

: "${ORDERS_IMAGE:?ORDERS_IMAGE is required}"
: "${INVENTORY_IMAGE:?INVENTORY_IMAGE is required}"
: "${NOTIFICATIONS_IMAGE:?NOTIFICATIONS_IMAGE is required}"

for image in "$ORDERS_IMAGE" "$INVENTORY_IMAGE" "$NOTIFICATIONS_IMAGE"; do
  if ! [[ "$image" =~ @sha256:[0-9a-f]{64}$ ]]; then
    echo "Production promotion requires an immutable sha256 image reference: $image"
    exit 1
  fi
done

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

echo "Selecting isolated production Terraform workspace..."
run_tf 'terraform workspace select production >/dev/null 2>&1 || terraform workspace new production'

echo "Enabling Cloud Run and Secret Manager APIs..."
run_tf 'terraform apply -auto-approve -input=false -var="environment=production" -target=google_project_service.cloud_run -target=google_project_service.secret_manager'

echo "Seeding production-test secrets in the emulator..."
docker compose run --rm tools -lc 'bash scripts/seed-secrets.sh'

echo "Promoting the exact staged image digests to production..."
docker compose run --rm \
  -e TF_VAR_orders_image="$ORDERS_IMAGE" \
  -e TF_VAR_inventory_image="$INVENTORY_IMAGE" \
  -e TF_VAR_notifications_image="$NOTIFICATIONS_IMAGE" \
  tools -lc 'cd terraform && terraform workspace select production >/dev/null && terraform apply -auto-approve -input=false -var="environment=production"'

echo "Running production smoke/integration test..."
docker compose run --rm tools -lc '
  INVENTORY_URL="http://floci:4588/run/v2/projects/floci-local/locations/us-central1/services/production-inventory" \
  NOTIFICATIONS_URL="http://floci:4588/run/v2/projects/floci-local/locations/us-central1/services/production-notifications" \
  ORDERS_URL="http://floci:4588/run/v2/projects/floci-local/locations/us-central1/services/production-orders" \
  bash scripts/integration-test.sh
'

echo "Production promotion test passed"
echo "orders=$ORDERS_IMAGE"
echo "inventory=$INVENTORY_IMAGE"
echo "notifications=$NOTIFICATIONS_IMAGE"
