.PHONY: tools test build security-check integration-test missing-secret-test staging-test production-test floci-up floci-down

tools:
	docker compose build tools

test:
	docker compose run --rm tools scripts/test.sh

build:
	docker compose run --rm tools scripts/build.sh

security-check:
	docker compose run --rm tools scripts/security-check.sh

integration-test:
	docker compose run --rm tools scripts/integration-test.sh

missing-secret-test:
	./scripts/missing-secret-test.sh

staging-test:
	./scripts/staging-test.sh

production-test:
	./scripts/production-test.sh

floci-up:
	docker compose up -d floci

floci-down:
	docker compose down -v
