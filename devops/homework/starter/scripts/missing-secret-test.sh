#!/usr/bin/env bash
set -euo pipefail

IMAGE="${INVENTORY_IMAGE:-aceup/inventory:test}"
NETWORK="${DOCKER_NETWORK:-aceup-devops}"

echo "Testing missing-secret failure..."

docker compose up -d floci >/dev/null

LOG_FILE=$(mktemp)
trap 'rm -f "$LOG_FILE"' EXIT

set +e
docker run --rm \
  --network "$NETWORK" \
  -e GCP_PROJECT_ID=floci-local \
  -e SECRET_MANAGER_EMULATOR_HOST=floci:4588 \
  -e INVENTORY_API_TOKEN_SECRET_ID=secret-that-does-not-exist \
  "$IMAGE" >"$LOG_FILE" 2>&1
EXIT_CODE=$?
set -e

if [ "$EXIT_CODE" -eq 0 ]; then
  echo "ERROR: inventory started even though its required secret was missing"
  cat "$LOG_FILE"
  exit 1
fi

if ! grep -q "Required secret is missing or empty" "$LOG_FILE"; then
  echo "ERROR: service failed, but not for the expected missing-secret reason"
  cat "$LOG_FILE"
  exit 1
fi

echo "Missing-secret test passed"
