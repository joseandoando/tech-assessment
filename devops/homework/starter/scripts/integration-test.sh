#!/usr/bin/env bash
set -euo pipefail

INVENTORY_URL="${INVENTORY_URL:-http://inventory:8081}"
NOTIFICATIONS_URL="${NOTIFICATIONS_URL:-http://notifications:8082}"
ORDERS_URL="${ORDERS_URL:-http://orders:8080}"

echo "Checking health endpoints..."

curl -fsS "${INVENTORY_URL}/health" >/dev/null
curl -fsS "${NOTIFICATIONS_URL}/health" >/dev/null
curl -fsS "${ORDERS_URL}/health" >/dev/null

echo "Reading inventory..."

BEFORE=$(curl -fsS "${INVENTORY_URL}/stock/SKU-MUG" | jq -r '.quantity')

echo "Creating test order..."

ORDER_RESPONSE=$(curl -fsS -X POST \
  "${ORDERS_URL}/orders" \
  -H "Content-Type: application/json" \
  -d '{
    "sku":"SKU-MUG",
    "quantity":1,
    "customerEmail":"integration@example.com"
  }')

STATUS=$(echo "$ORDER_RESPONSE" | jq -r '.status')

if [ "$STATUS" != "accepted" ]; then
  echo "Order was not accepted"
  exit 1
fi

echo "Checking inventory change..."

AFTER=$(curl -fsS "${INVENTORY_URL}/stock/SKU-MUG" | jq -r '.quantity')
EXPECTED=$((BEFORE - 1))

if [ "$AFTER" -ne "$EXPECTED" ]; then
  echo "Expected inventory $EXPECTED but got $AFTER"
  exit 1
fi

echo "Checking notification..."

NOTIFICATION_COUNT=$(curl -fsS "${NOTIFICATIONS_URL}/notifications" | jq '.items | length')

if [ "$NOTIFICATION_COUNT" -lt 1 ]; then
  echo "No notification was generated"
  exit 1
fi

echo "Integration test passed"
