.PHONY: up down logs migrate test lint e2e

up:        ## build and start the API + PostgreSQL (hot reload)
	docker compose up -d --build

down:
	docker compose down

logs:
	docker compose logs -f api

migrate:   ## apply Alembic migrations inside the container
	docker compose exec api alembic upgrade head

test:      ## unit + API tests (in-memory SQLite, no external services)
	cd backend && python -m pytest tests -q

lint:
	cd backend && ruff check .

e2e:       ## product flow over HTTP against a running stack
	python scripts/e2e/smoke.py
