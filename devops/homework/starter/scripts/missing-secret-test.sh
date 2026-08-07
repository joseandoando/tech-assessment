#!/usr/bin/env bash
set -euo pipefail

echo "Testing missing-secret failure..."

LOG_FILE=$(mktemp)
trap 'rm -f "$LOG_FILE"' EXIT

set +e
docker compose run --rm \
  -e INVENTORY_API_TOKEN_SECRET_ID=secret-that-does-not-exist \
  inventory >"$LOG_FILE" 2>&1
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
