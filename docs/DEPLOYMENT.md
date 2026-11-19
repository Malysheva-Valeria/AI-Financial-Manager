# Deployment guide

How to run the backend on one Linux server. Nothing here has been deployed: it is the checklist to follow, and the
files it refers to (`docker-compose.prod.yml`, `deploy/Caddyfile`, `backend/Dockerfile`) are ready for it.

## What runs

```
iPhone ──HTTPS──▶ proxy (Caddy :80/:443, certificates) ──▶ api (uvicorn, 2 workers) ──▶ db (PostgreSQL 16)
                                                                   └──────────────────▶ redis (rate limit, AI cache)
```

Only the proxy publishes ports. The API, the database and Redis are reachable on the internal Docker network only.

## 1. Server

- Linux with Docker Engine and the compose plugin; 2 GB RAM is enough to start.
- A DNS `A` record for the API host name (e.g. `api.example.com`) pointing at the server. Ports 80 and 443 open.
- A firewall that allows only 22 (SSH), 80 and 443.

## 2. Configuration (`.env` in the repository root)

Copy `backend/.env.example` to `.env` and fill it in. The API refuses to start in production when:

| Setting | Rule |
|---|---|
| `DEBUG` | must be `false` |
| `SQL_ECHO` | must be `false` (statements are logged with personal data) |
| `SECRET_KEY` | at least 32 random characters: `openssl rand -hex 32` |
| `CORS_ORIGINS` | no `*`, no `yourapp.com` placeholder. The iOS app does not need CORS: leave it empty |

Also required: `DB_USER`, `DB_PASS`, `DB_NAME`, `ENCRYPTION_KEY` (a Fernet key:
`python -c "from cryptography.fernet import Fernet; print(Fernet.generate_key().decode())"`), `API_DOMAIN`. Back up `ENCRYPTION_KEY` separately: without it the stored Monobank tokens cannot be decrypted.

AI: `AI_PROVIDER=ollama` (with `OLLAMA_URL` and `OLLAMA_MODEL`; Ollama runs on the host, on Linux add
`extra_hosts: host.docker.internal:host-gateway` to the `api` service) or `AI_PROVIDER=none` (rule-based answers only).

Optional: `APNS_*` (push notifications, see `.env.example`), `SENTRY_DSN` (error tracking).

## 3. First start

```bash
docker compose -f docker-compose.prod.yml --env-file .env up -d --build
docker compose -f docker-compose.prod.yml logs -f api      # backup, migrations, "Application startup complete"
curl https://api.example.com/health                         # {"status":"healthy",...}
```

On every start the entrypoint dumps the database to `/app/backups` (volume `db_backups`) and then runs
`alembic upgrade head`. If the dump fails the container stops instead of migrating without a safety net.

## 4. Point the app at it

In the iOS project set the release API URL (`Release` configuration) to `https://api.example.com/api/v1`.
Monobank webhooks are registered per user by the API when the user switches to automatic mode; the public URL it
sends is built from the request host, so the first switch must be made through the public HTTPS address.

## 5. Updating

```bash
git pull
docker compose -f docker-compose.prod.yml --env-file .env up -d --build api
```

The dump is taken before the migration. To roll back a bad migration:

1. Stop `api` so nothing writes to the half-migrated schema.
2. Restore the newest dump:
   `gunzip -c "$BACKUP_DIR/pre-migration-<timestamp>.sql.gz" | psql -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" "$DB_NAME"`
3. Start the previous image. `alembic downgrade` is not run automatically: some downgrades lose data.

## 6. Backups and restore

- The automatic pre-migration dump protects deployments, not time: also schedule a daily dump off the server, e.g.
  `docker compose -f docker-compose.prod.yml exec -T db pg_dump -U $DB_USER $DB_NAME | gzip > finance-$(date +%F).sql.gz`
  (cron), and copy it elsewhere.
- Test a restore once into a scratch database before you need it.

## 7. Operations

- **Logs**: JSON on stdout (`docker compose logs api`); every request has an `X-Request-ID`. The webhook secret and
  fields named like `password`/`token`/`hash` are redacted.
- **Health**: `GET /health` is 503 when the database does not answer; the container healthcheck follows it.
- **Rate limiting**: 120 requests/min per client, 10/min on `/auth/*`, counted in Redis so all workers share it.
  The client address comes from the proxy's `X-Forwarded-For`, which uvicorn trusts because the API port is never published.
- **Connections**: workers x (pool 5 + overflow 10) = 30 of Postgres' 100 with the default 2 workers. Raise `WEB_CONCURRENCY`
  only together with a lower pool or a higher `max_connections`.
- **CI**: `.github/workflows/backend.yml` runs lint, the tests (SQLite and PostgreSQL), applies the migrations and runs the
  end-to-end smoke test against a real server.

## Not covered yet

- No staging environment; `docker-compose.prod.yml` was written but not run (no Docker host was available when it was written).
- Redis has no password: it must stay on the internal network, as configured.
- Single server: a restart means seconds of downtime. Multiple instances need a shared Redis (already used) and
  a migration step separated from the container start.
