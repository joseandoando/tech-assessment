#!/usr/bin/env bash
set -euo pipefail

echo "Running dependency audit (fail on high/critical)..."
npm audit --audit-level=high

echo "Checking Terraform formatting..."
cd terraform
terraform fmt -check -recursive

echo "Initializing Terraform for validation..."
terraform init -backend=false -input=false >/dev/null

echo "Validating Terraform..."
terraform validate

echo "Security and IaC checks passed"
