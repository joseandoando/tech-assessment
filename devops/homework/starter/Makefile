.PHONY: tools test build floci-up floci-down

tools:
	docker compose build tools

test:
	docker compose run --rm tools scripts/test.sh

build:
	docker compose run --rm tools scripts/build.sh

floci-up:
	docker compose up -d floci

floci-down:
	docker compose down
