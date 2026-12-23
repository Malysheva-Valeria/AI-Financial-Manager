# AI Financial Manager

[![Backend](https://github.com/Malysheva-Valeria/AI-Financial-Manager/actions/workflows/backend.yml/badge.svg)](https://github.com/Malysheva-Valeria/AI-Financial-Manager/actions/workflows/backend.yml)
![Swift](https://img.shields.io/badge/Swift-SwiftUI-F05138)
![iOS](https://img.shields.io/badge/iOS-26.2%2B-black)
![Python](https://img.shields.io/badge/python-3.11-blue)
![FastAPI](https://img.shields.io/badge/FastAPI-0.141-009688)
![PostgreSQL](https://img.shields.io/badge/PostgreSQL-16-336791)

A personal-finance iOS app with a FastAPI backend that answers one question: **"can I afford this right now?"**

Banking apps show where money went. This one shows what is left to spend **today**, after fixed payments and
savings goals are set aside, and gives a verdict on a planned purchase. Every number is computed by deterministic,
tested code. The AI (a local open model served by Ollama, no cloud account) only classifies transactions, turns chat
messages into plan edits and phrases the answer, and every AI path has a rule-based fallback.

## Features

- **Daily allowance.** Income minus obligations minus goal contributions, spread over the days left in the month,
  with a forecast of when each goal is really reachable from the user's history.
- **Irregular income.** For pocket money and gigs the plan uses the money actually received plus what is left
  from last month, and stretches it until the next payment predicted from the user's own rhythm.
- **Purchase verdicts.** `OK` / `CAUTION` / `NOT_RECOMMENDED` from a pure function of the plan.
- **Budget coach chat.** "Rent 8000 and save 15000 for a trip" becomes plan edits, each validated against the
  user's own words before it is applied. The conversation is saved and follow-ups like "and a cola for 100"
  add up. Two tones: *Accountant* and *Buddy*.
- **Bank import.** Monobank webhook and statement sync, tokens encrypted at rest; manual and cash tracking
  (ATM withdrawals become a cash wallet) for people who do not connect a bank.
- **50/30/20 budgeting** with AI categorisation, Redis caching, a circuit breaker and a keyword fallback.
- **iOS app.** SwiftUI, MVVM + Clean Architecture, home-screen widget, Face ID lock, push notifications,
  Ukrainian and English localisation, dark burgundy design.
- **Security.** bcrypt, short-lived JWTs, rotating refresh tokens with reuse detection, rate limiting,
  idempotent writes, password reset with an emailed one-time code, account deletion.

## Architecture

```mermaid
flowchart LR
    subgraph iPhone
        APP[iOS app<br/>SwiftUI · MVVM] --- W[Widget]
    end
    APP -->|HTTPS / JSON| P
    subgraph Backend
        P[presentation<br/>FastAPI, schemas, middleware] --> A[application<br/>use cases, services]
        A --> D[domain<br/>entities, value objects, ports]
        I[infrastructure<br/>SQLAlchemy, Ollama, Monobank, APNs] -.implements.-> D
    end
    I --> DB[(PostgreSQL)]
    I --> R[(Redis)]
    I --> G[Ollama<br/>local LLM]
    I --> M[Monobank API]
```

Backend dependencies point inwards only; `tests/test_architecture.py` fails the build if a layer imports something
it should not. More in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Tech stack

| Area | Choice |
|---|---|
| iOS | Swift, SwiftUI, WidgetKit, LocalAuthentication, Keychain, XCTest |
| API | Python 3.11, FastAPI, Pydantic v2, Uvicorn |
| Data | PostgreSQL 16, SQLModel / SQLAlchemy, Alembic |
| AI | Local LLM via Ollama (`gemma3:4b`) behind a port, rule-based fallbacks |
| Security | bcrypt, PyJWT, Fernet; rotating refresh tokens with reuse detection |
| Infra | Docker Compose, Caddy (TLS), Redis, GitHub Actions |
| Quality | 615 backend tests (91% coverage), HTTP end-to-end test, 240+ iOS tests, ruff, pip-audit |

## Repository layout

```
backend/        FastAPI service (domain, application, infrastructure, presentation), migrations, tests
ios/            Xcode project: app, widget extension, tests, fastlane
deploy/         Caddyfile for TLS termination
docs/           architecture, deployment, migrations
scripts/e2e/    HTTP smoke test of the whole product flow
```

## Getting started

### Backend

```bash
cp backend/.env.example .env     # fill in SECRET_KEY, ENCRYPTION_KEY, DB_*
make up                          # API on :8000 with hot reload + PostgreSQL
curl localhost:8000/health
```

Migrations run when the container starts; interactive docs are at `/docs` when `DEBUG=true`.
For the AI advisor: `brew install ollama && ollama pull gemma3:4b`. Without it (or with `AI_PROVIDER=none`) the
rule-based fallbacks answer.

```bash
make test    # unit + API tests (in-memory SQLite)
make lint    # ruff
make e2e     # full product flow over HTTP against a running stack
```

<details>
<summary>Without Docker</summary>

```bash
python3.11 -m venv .venv && . .venv/bin/activate
pip install -r backend/requirements-dev.txt
cp backend/.env.example .env     # set DB_HOST=localhost for a local PostgreSQL 16
cd backend
pytest tests/                    # TEST_DATABASE_URL=postgresql://... adds the PostgreSQL tests
alembic upgrade head
uvicorn app.main:app --reload
```
</details>

### iOS

Requires Xcode 26.2+.

```bash
open ios/Pet-IOS-Project.xcodeproj
```

Debug builds talk to `http://localhost:8000/api/v1`. To use another backend (a tunnel or LAN address), put
`API_BASE_URL = https:/$()/<host>/api/v1` into the git-ignored `ios/Configuration/Development.local.xcconfig`.
Run the tests with ⌘U or:

```bash
cd ios && xcodebuild test -project Pet-IOS-Project.xcodeproj -scheme Pet-IOS-Project \
  -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:Pet-IOS-ProjectTests
```

## API overview

All routes are under `/api/v1`.

| Area | Endpoints |
|---|---|
| Auth | `POST /auth/register`, `/auth/login`, `/auth/token`, `/auth/refresh`, `/auth/logout` |
| Users | `GET /users/me`, `PUT /users/me/settings`, `POST/DELETE /users/me/device-token`, `DELETE /users/me` |
| Transactions | `POST/GET /transactions/`, `GET /transactions/summary`, `POST /transactions/sync`, `GET/PUT/DELETE /transactions/{id}` |
| Budgets | `POST/GET /budgets/`, `GET /budgets/current`, `GET /budgets/safe-to-spend`, `PATCH /budgets/{id}` |
| Plan | `GET /plan/`, obligations and goals, `POST /plan/goals/{id}/contribute`, `POST /plan/chat` |
| Advisor | `POST /advisor/advice`, `POST /advisor/validate-purchase` |
| Webhooks | `POST /webhooks/monobank/{hash}` |

## Deployment

A single-server setup with Docker Compose, Caddy and automatic pre-migration backups is described in
[docs/DEPLOYMENT.md](docs/DEPLOYMENT.md).

## Author

**Valeria Malysheva** · [GitHub](https://github.com/Malysheva-Valeria)
