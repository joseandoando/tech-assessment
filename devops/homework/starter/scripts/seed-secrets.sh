#!/usr/bin/env bash
set -euo pipefail

BASE_URL="${FLOCI_URL:-http://floci:4588}"
PROJECT_ID="${GCP_PROJECT_ID:-floci-local}"

random_token() {
  head -c 32 /dev/urandom | base64 | tr -d '\n'
}

INVENTORY_TOKEN="${INVENTORY_API_TOKEN_VALUE:-$(random_token)}"
NOTIFICATIONS_TOKEN="${NOTIFICATIONS_API_TOKEN_VALUE:-$(random_token)}"

seed_secret() {
  local secret_id="$1"
  local secret_value="$2"
  local encoded

  if ! curl -fsS "${BASE_URL}/v1/projects/${PROJECT_ID}/secrets/${secret_id}" >/dev/null 2>&1; then
    curl -fsS -X POST \
      "${BASE_URL}/v1/projects/${PROJECT_ID}/secrets?secretId=${secret_id}" \
      -H 'Content-Type: application/json' \
      -d '{"replication":{"automatic":{}}}' \
      >/dev/null
  fi

  encoded="$(printf '%s' "${secret_value}" | base64 | tr -d '\n')"

  curl -fsS -X POST \
    "${BASE_URL}/v1/projects/${PROJECT_ID}/secrets/${secret_id}:addVersion" \
    -H 'Content-Type: application/json' \
    -d "{\"payload\":{\"data\":\"${encoded}\"}}" \
    >/dev/null

  echo "Seeded ${secret_id}"
}

seed_secret "inventory-api-token" "${INVENTORY_TOKEN}"
seed_secret "notifications-api-token" "${NOTIFICATIONS_TOKEN}"
