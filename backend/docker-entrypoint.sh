#!/bin/sh
set -e

# Dump the database before migrating; restore from BACKUP_DIR if a migration fails.
# See docs/DEPLOYMENT.md for the rollback procedure.
BACKUP_DIR="${BACKUP_DIR:-/app/backups}"
mkdir -p "$BACKUP_DIR"
BACKUP_FILE="$BACKUP_DIR/pre-migration-$(date +%Y%m%d%H%M%S).sql.gz"

echo "Backing up database to $BACKUP_FILE before migrating..."
# Dump to a plain file first: in `pg_dump | gzip` a pg_dump failure is masked by gzip's exit
# status (dash has no `pipefail`), and a truncated backup would look like a good one.
PGPASSWORD="$DB_PASS" pg_dump -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" -f "$BACKUP_FILE.sql" "$DB_NAME"
gzip -f "$BACKUP_FILE.sql"
mv "$BACKUP_FILE.sql.gz" "$BACKUP_FILE"
echo "Backup complete."

echo "Running Alembic migrations..."
alembic upgrade head

echo "Starting API server..."
exec "$@"
