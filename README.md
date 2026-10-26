# AI Financial Manager

[![CI](https://github.com/Malysheva-Valeria/AI-Financial-Manager/actions/workflows/ci.yml/badge.svg)](https://github.com/Malysheva-Valeria/AI-Financial-Manager/actions/workflows/ci.yml)
![Python](https://img.shields.io/badge/python-3.11-blue)
![FastAPI](https://img.shields.io/badge/FastAPI-0.141-009688)
![PostgreSQL](https://img.shields.io/badge/PostgreSQL-16-336791)

Backend for a personal-finance app that answers one question: **"can I afford this right now?"**

Most banking apps show where money went. This one shows what is left to spend today, after fixed
payments and savings goals are set aside, and gives a verdict on a planned purchase. The numbers are always
computed by deterministic code; the AI (a local open model served by Ollama, no cloud account) only classifies transactions, parses chat messages
into plan edits and phrases the answer, and every AI path has a rule-based fallback.

An iOS client (SwiftUI) consumes this API and is developed separately.

## Highlights

- **Daily allowance engine.** Income minus obligations minus goal contributions, spread over the days left in the
  month, with a forecast of when each goal is really reachable from the user's bank history.
- **Purchase verdicts.** `OK` / `CAUTION` / `NOT_RECOMMENDED` from a pure function of the plan, free to call and
  testable without a model.
- **Advisor with a personality.** Users pick *Accountant* (formal, dry) or *Buddy* (casual, teasing). Tone changes
  the wording only; verdicts and figures stay identical. Works offline through phrase templates.
- **Bank import.** Monobank webhook and sync, tokens encrypted at rest (Fernet); manual and cash tracking
  (ATM withdrawals become a cash wallet) for people who do not connect a bank.
- **AI categorisation** into the 50/30/20 buckets with Redis caching, a circuit breaker and keyword fallback.
- **Safe retries.** `Idempotency-Key` on `POST /transactions/`: a retried request returns the first result.
- **Push notifications** (APNs over HTTP/2): spending thresholds and goal milestones, per-device language.
- **Hardening.** bcrypt passwords, short-lived JWT + refresh tokens, per-user rate limiting (per IP on `/auth`),
  soft deletes, account deletion endpoint, request ids and structured logs.

## Architecture

Clean Architecture; source dependencies point inwards only, and `tests/test_architecture.py` fails the build if a
layer imports something it should not.

```mermaid
flowchart LR
    C[iOS client] -->|HTTPS / JSON| P
    subgraph Backend
        P[presentation<br/>FastAPI, schemas, middleware] --> A[application<br/>use cases, services, DTOs]
        A --> D[domain<br/>entities, value objects, ports]
        I[infrastructure<br/>SQLAlchemy, Ollama, Monobank, APNs, Fernet] -.implements.-> D
    end
    I --> DB[(PostgreSQL)]
    I --> R[(Redis, optional)]
    I --> G[Ollama<br/>local model]
    I --> M[Monobank API]
```

Details: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md). Deployment checklist: [docs/DEPLOYMENT.md](docs/DEPLOYMENT.md).
Migrations: [docs/alembic-guide.md](docs/alembic-guide.md).

## Tech stack

| Area | Choice |
|---|---|
| API | FastAPI, Pydantic v2, Uvicorn |
| Data | PostgreSQL 16, SQLModel / SQLAlchemy, Alembic |
| AI | Local LLM via Ollama (e.g. `gemma3:4b`) behind a port, rule-based fallbacks |
| Security | bcrypt, python-jose (JWT), cryptography (Fernet) |
| Infra | Docker Compose, Caddy (TLS), optional Redis |
| Quality | pytest (370+ tests), ruff, pip-audit, GitHub Actions with a real PostgreSQL and an HTTP e2e job |

## Quick start

```bash
cp backend/.env.example .env     # then fill in SECRET_KEY, ENCRYPTION_KEY, DB_*
make up                          # API on :8000 with hot reload, PostgreSQL on the compose network
curl localhost:8000/health
```

Migrations run when the container starts. Interactive API docs are served at `/docs` when `DEBUG=true`.
The advisor talks through a local model: `brew install ollama && ollama pull gemma3:4b` (see `AI_PROVIDER`,
`OLLAMA_URL`, `OLLAMA_MODEL` in `.env.example`). Without it, or with `AI_PROVIDER=none`, categorisation, advice and
chat use the rule-based fallbacks.

```bash
make test    # unit + API tests, in-memory SQLite, no external services
make lint    # ruff
make e2e     # full product flow over HTTP against a running stack
```

## API overview

All routes are under `/api/v1`.

| Area | Endpoints |
|---|---|
| Auth | `POST /auth/register`, `/auth/login`, `/auth/token`, `/auth/refresh` |
| Users | `GET /users/me`, `PUT /users/me/settings` (tracking mode, advisor tone), `POST/DELETE /users/me/device-token`, `DELETE /users/me` |
| Transactions | `POST/GET /transactions/`, `GET /transactions/summary`, `POST /transactions/sync`, `GET/PUT/DELETE /transactions/{id}` |
| Budgets | `POST/GET /budgets/`, `GET /budgets/current`, `GET /budgets/safe-to-spend`, `PATCH /budgets/{id}` |
| Plan | `GET /plan/`, obligations and goals (`POST`/`DELETE`), `POST /plan/goals/{id}/contribute`, `POST /plan/chat` |
| Advisor | `POST /advisor/advice`, `POST /advisor/validate-purchase` |
| Webhooks | `POST /webhooks/monobank/{hash}` |

## Project layout

```
backend/
  app/
    domain/          entities, value objects, ports (no framework imports)
    application/     use cases, services, DTOs
    infrastructure/  persistence, repositories, local LLM, Monobank, APNs, security, rate limiting
    presentation/    FastAPI endpoints, schemas, middleware, dependency wiring
  alembic/           migrations
  tests/             unit, API, architecture and Postgres-backed tests
deploy/              Caddyfile for TLS termination
docs/                architecture, deployment, migrations
scripts/e2e/         HTTP smoke test of the whole product flow
```

## Status

The backend is feature-complete for the MVP and covered by CI. It has not been deployed to production yet;
[docs/DEPLOYMENT.md](docs/DEPLOYMENT.md) is the checklist for a single-server setup.

Not done yet: a subscription/billing flow, push credentials (APNs key). Redis is part of the production compose file only; the dev stack falls back to in-memory limits and no AI cache.
