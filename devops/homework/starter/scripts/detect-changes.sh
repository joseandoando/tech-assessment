#!/usr/bin/env bash
set -euo pipefail

BASE_REF="${1:-HEAD~1}"
HEAD_REF="${2:-HEAD}"

PREFIX=$(git rev-parse --show-prefix)

CHANGED_FILES=$(git diff --name-only "$BASE_REF" "$HEAD_REF")

orders=false
inventory=false
notifications=false

while IFS= read -r file; do
  # git diff returns paths relative to repository root.
  # Remove the current directory prefix.
  file="${file#"$PREFIX"}"

  case "$file" in
    services/orders/*)
      orders=true
      ;;
    services/inventory/*)
      inventory=true
      ;;
    services/notifications/*)
      notifications=true
      ;;
    packages/http-client/*)
      orders=true
      ;;
    packages/logger/*|packages/secrets/*|packages/types/*)
      orders=true
      inventory=true
      notifications=true
      ;;
    package.json|package-lock.json|tsconfig.json|terraform/*)
      orders=true
      inventory=true
      notifications=true
      ;;
  esac
done <<< "$CHANGED_FILES"

echo "orders=$orders"
echo "inventory=$inventory"
echo "notifications=$notifications"

if [ -n "${GITHUB_OUTPUT:-}" ]; then
  {
    echo "orders=$orders"
    echo "inventory=$inventory"
    echo "notifications=$notifications"
  } >> "$GITHUB_OUTPUT"
fi
