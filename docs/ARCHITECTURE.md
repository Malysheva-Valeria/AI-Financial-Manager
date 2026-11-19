# Backend architecture

Clean Architecture with four layers. Source code dependencies point inwards only.

```
 presentation ──▶ application ──▶ domain ◀── infrastructure
 (FastAPI)        (use cases)     (entities,   (SQLAlchemy, local LLM,
                                  value objects, Monobank, APNs, Fernet)
                                  ports)
```

| Layer | Contains | May import |
|---|---|---|
| `domain` | entities, value objects, ports (`interfaces/`) | the standard library only |
| `application` | use cases, services (orchestrators), DTOs | `domain`, `core` |
| `infrastructure` | ORM models, repositories, mappers, local LLM (Ollama), Monobank, APNs, encryption | `domain`, `core` |
| `presentation` | endpoints, schemas, middleware, `dependencies.py` | `application`, `domain`, `core`; `infrastructure` only in `dependencies.py` |

`tests/test_architecture.py` parses every module and fails if the rule is broken.

## A request, end to end

`POST /api/v1/transactions/`

1. **Middleware** — rate limiter, request id + log line, CORS.
2. **Endpoint** — validates the JSON with a Pydantic schema, builds a `CreateTransactionDTO`, calls `TransactionService`.
3. **Service** — if the user gave no category, `CategorizeTransactionUseCase` asks the `IAIAdvisor` port;
   then `CreateTransactionUseCase` builds a `Transaction` entity (which validates itself) and hands it to
   `ITransactionRepository`.
4. **Repository** (infrastructure) — maps the entity to a `TransactionModel` row, stages it (flush) and copies the
   generated id back onto the entity. It never commits: the service's Unit of Work (`with uow.transaction():`)
   commits, and runs side effects such as pushes only after the commit.
5. The service returns the entity; the endpoint turns it into the response schema (`TransactionResponse.from_entity`).

Endpoints and services are synchronous (`def`): the database session, bcrypt and the local model block, and FastAPI
runs `def` endpoints in its thread pool, so a slow model call never stalls the event loop
(`tests/test_event_loop.py`). Three endpoints stay `async` because they wait for the bank over HTTP:
`POST /transactions/sync`, `PUT /users/me/settings` and `DELETE /users/me`; their database part runs in the thread
pool (`run_in_threadpool`).

Before a slow call to the model (categorising a transaction, the plan chat, advice) the service calls
`uow.release()`: the request's reads are finished, so the connection goes back to the pool instead of sitting
"idle in transaction" for up to a minute. Otherwise 15 parallel model calls would take the whole pool (5 + 10) and even
`GET /users/me` would fail (`tests/test_connection_pool.py`).

Nothing above the repository knows SQL exists, and nothing below the endpoint knows HTTP exists.

## Domain

- **Entities** are dataclasses that validate in `__post_init__` and carry behaviour:
  `Transaction.apply_user_edit` (bank-imported rows keep their amount and date), `Budget.reallocate`
  (the 50/30/20 split must still add up to the income), `Goal.contribute`, `User.is_monobank_connected`.
- **Value objects**: `Money` (exact, rounded to cents, half up), and the enums `BudgetCategory`, `TrackingMode`,
  `TransactionType`, `TransactionSource`, `PaymentMethod`, each with a tolerant `parse`.
- **Ports**: `IUserRepository`, `ITransactionRepository`, `IBudgetRepository`, `IPlanRepository`,
  `IDeviceTokenRepository`, `IRefreshTokenRepository`, `IUnitOfWork`, `IAIAdvisor`, `IPaymentGateway`, `IEncryptionService`, `IPasswordHasher`, `ITokenService`,
  `INotificationService`.

## Infrastructure

SQLModel table classes (`persistence/*_model.py`) are storage details. Entity fields mirror the columns, so
`persistence/mappers.py` is generic: `to_entity`, `to_row`, `apply_to_row`, `sync_entity`. The PostgreSQL enum type
names are pinned (`SQLEnum(..., name="budgetcategoryenum")`), so moving the enums into the domain did not change
the schema (`alembic check` reports no drift).

## Transactions: the Unit of Work

Repositories only *stage* changes (`flush`); they never commit. The application layer decides what belongs
together with `with uow.transaction():` (`IUnitOfWork`, implemented by `SQLAlchemyUnitOfWork`). Scopes nest and only
the outermost commits, so a service method can call another and the whole stays atomic: a chat message that adds
an obligation, a goal and a contribution is saved together, or (on a storage failure) not at all. A edit that
breaks a business rule is rejected on its own and does not stop the others. Side effects such as push
notifications are registered with `uow.after_commit(...)` and run only after the commit.
`tests/test_unit_of_work.py` reads the data back through a second, independent session to prove it, and
`tests/test_architecture.py` fails if a repository calls `commit()`.

## Security

`infrastructure/security/` holds `BcryptPasswordHasher`, `JwtTokenService` and `EncryptionHandler`, each behind a port,
so use cases never import bcrypt, PyJWT (`jwt`) or cryptography (`tests/test_architecture.py` checks this). The token
service raises the domain error `InvalidTokenError`; only the presentation layer turns it into a 401. Access tokens and
refresh tokens are not interchangeable: a refresh token (30 days) is rejected by every normal endpoint.

**Sessions** (`application/use_cases/auth/session_tokens.py`). A JWT names the user by id (`sub`) and carries the
user's `token_version` (`ver`) and the issue time (`iat`); a token older than the account (a deleted account
re-registered with the same email) is refused. Every refresh token is recorded in `refresh_tokens` by its random
`jti` (the token itself is never stored). `POST /auth/refresh` rotates: the presented token is revoked with one
conditional `UPDATE ... WHERE revoked_at IS NULL`, so of two concurrent refreshes only one wins, and a new pair is
issued. A token row is LIVE, ROTATED (`replaced_by` = the newest token issued for it), SUPERSEDED (`replaced_by` = its
own `jti`: a successor nobody should hold, displaced by a retry, a late retry or a sign-out) or SIGNED_OUT
(`replaced_by` empty). A revoked token that comes back is decided under a row lock (`SELECT ... FOR UPDATE`), so
concurrent requests see each other's work:

| presented token | its successor | since rotation | answer |
|---|---|---|---|
| LIVE | — | — | 200, new pair |
| ROTATED | LIVE (never used) | < 60 s | 200: a retry after a lost answer; the successor becomes SUPERSEDED |
| ROTATED | LIVE (never used) | ≥ 60 s | 401 for this device; the successor becomes SUPERSEDED (no live token left in the family) |
| ROTATED | SUPERSEDED | any | 401 for this device (the family is already dead) |
| ROTATED | used / signed out | any | 401, every session ends (`token_version + 1`) |
| SUPERSEDED | — | any | 401, every session ends |
| SIGNED_OUT | — | any | 401 for this device |

A legitimate client never holds a SUPERSEDED token (it is the answer that got lost; the app refreshes single-flight
and stores every pair it receives), so presenting one means a copy. A thief replaying the victim's previous token
inside the window gets a pair, but the victim's next refresh ends every session, the thief's included. After the
window a lost answer and a stolen token look the same: the presenting device gets 401 and signs out on its own, the
other devices stay signed in, and the successor is superseded, so a thief who exchanged the copy first has no chain
left and the thief's next refresh ends every session. A thief is never left with a live session chain while the
victim is merely signed out. `token_version + 1` invalidates every access token as well.

`POST /auth/logout` always answers 204. It revokes a live refresh token (sign out on this device); with an already
rotated token (the refresh answer was lost) it supersedes the successor the app never received; with a superseded
token it ends every session (that token can only be a copy). The rules are tested with an injected clock
(`tests/test_sessions.py`) and against PostgreSQL with concurrent requests (10 x 4 within the window, 5 x 4 late).

## The AI never does the arithmetic

Plan, forecast and cash maths are pure functions in `application/use_cases/plan/`. The model only extracts edits from a
message (`extract_plan_actions`) and narrates facts that were already computed (`narrate_plan`). Without a model,
`IAIAdvisor.is_available` is false and a rule-based parser and a deterministic reply take over.

## Cross-cutting

- `shared/logger.py` — structlog: readable console in debug, JSON otherwise.
- `middleware/logging_middleware.py` — one log line per request with `request_id`, echoed as `X-Request-ID`.
- `middleware/error_handler.py` — one JSON error shape (`ErrorResponse`) for known and unexpected errors;
  internals are hidden unless `DEBUG=true`.
- `middleware/rate_limiter.py` — per signed-in user (the id in a verified access token), per client IP for anonymous
  requests and `/auth/*`: 120 requests/min in general, 10/min on `/auth/*`; webhooks and
  `/health` are exempt. The counting is behind `IRateLimiter`: `SlidingWindowLimiter` (one process) or
  `RedisRateLimiter` (shared by all workers; chosen automatically when Redis answers, falls back to memory if it fails).

## Responses and the plan

Services return entities (`Transaction`, `Budget`) and `Page[T]`; the response schemas build themselves from them
(`TransactionResponse.from_entity`, `PaginatedTransactionResponse.from_page`), so formatting stays in presentation.
The plan is split by responsibility: `PlanService` (read model + edits + alerts), `PlanChatService` (the conversation),
and pure modules in `use_cases/plan/` (`build_plan`, `flexible_spending`, `forecast`, `cash`, `alerts`, `replies`,
`rule_parser`). The offline parser reads several intents from one message ("rent 8000 and save 15000 for a trip").

## Testing

`pytest tests/` runs on in-memory SQLite. With `TEST_DATABASE_URL=postgresql://.../finance_test` (a disposable
database whose name contains "test") the repository tests also run on PostgreSQL and the migrations are applied and
checked for drift against the models. CI does both, then starts the API on a migrated PostgreSQL and runs
`scripts/e2e/smoke.py` over HTTP.

## Where to add things

| I want to… | Touch |
|---|---|
| a new business rule on an existing concept | the entity (and its test in `tests/domain/entities`) |
| a new use case | `application/use_cases/<area>/`, wire it in a service, add the DTO if it takes input |
| a new external system | a port in `domain/interfaces`, an implementation in `infrastructure/external`, a provider in `dependencies.py` |
| a new table | a model in `persistence/`, an entity, an Alembic migration, a repository method on the port |
