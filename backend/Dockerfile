# Multi-stage build for production-ready FastAPI application
FROM python:3.11-slim as base

# Set environment variables
ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1

# Create app user (security best practice)
RUN addgroup --system app && adduser --system --group app

# Set working directory
WORKDIR /app

# Install system dependencies
RUN apt-get update && apt-get install -y \
    gcc \
    postgresql-client \
    && rm -rf /var/lib/apt/lists/*


# Development stage
FROM base as development

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY ./app /app/app
COPY ./alembic /app/alembic
COPY alembic.ini /app/
COPY docker-entrypoint.sh /app/

# /app/backups must exist and be owned by the app user *before* the named volume is first
# mounted on it (a new volume inherits the image directory's ownership); otherwise the
# pre-migration backup fails with "Permission denied" and the container crash-loops.
RUN mkdir -p /app/backups && chmod +x /app/docker-entrypoint.sh && chown -R app:app /app

USER app
EXPOSE 8000

ENTRYPOINT ["/app/docker-entrypoint.sh"]
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000", "--reload"]


# Production stage
FROM base as production

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY ./app /app/app
COPY ./alembic /app/alembic
COPY alembic.ini /app/
COPY docker-entrypoint.sh /app/

# /app/backups must exist and be owned by the app user *before* the named volume is first
# mounted on it (a new volume inherits the image directory's ownership); otherwise the
# pre-migration backup fails with "Permission denied" and the container crash-loops.
RUN mkdir -p /app/backups && chmod +x /app/docker-entrypoint.sh && chown -R app:app /app

USER app
EXPOSE 8000

# raise_for_status: a 503 (database down) must make the container unhealthy, not just a refused connection
HEALTHCHECK --interval=30s --timeout=3s --start-period=40s --retries=3 \
    CMD python -c "import httpx; httpx.get('http://localhost:8000/health').raise_for_status()" || exit 1

# uvicorn reads WEB_CONCURRENCY as its worker count. Each worker holds its own DB pool (DB_POOL_SIZE + DB_MAX_OVERFLOW),
# so keep workers x pool below Postgres' max_connections.
ENV WEB_CONCURRENCY=2

ENTRYPOINT ["/app/docker-entrypoint.sh"]
# --proxy-headers: behind the reverse proxy the client address comes from X-Forwarded-For (rate limiting needs it).
# The API port is never published, only the proxy reaches it, so trusting the forwarded header is safe.
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000", "--proxy-headers", "--forwarded-allow-ips", "*", "--no-access-log"]