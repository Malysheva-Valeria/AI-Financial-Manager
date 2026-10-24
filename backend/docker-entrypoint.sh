#!/bin/sh
set -e

# Pre-migration backup so a bad migration on this financial-data app is
# recoverable. Mount BACKUP_DIR as a volume in production so backups
# survive container restarts/replacement — see docker-compose.yml.
#
# Rollback procedure if a migration goes wrong:
#   1. Stop the API container so nothing writes to the half-migrated schema.
#   2. Restore the most recent file in BACKUP_DIR:
#        gunzip -c "$BACKUP_DIR/pre-migration-<timestamp>.sql.gz" | \
#          psql -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" "$DB_NAME"
#   3. `alembic downgrade <previous_revision>` is deliberately NOT run
#      automatically here — some migrations are lossy in reverse (e.g. a
#      dropped column), so downgrading blind can lose data a restore
#      wouldn't. Decide downgrade-vs-restore per incident, with the
#      dump above as the safety net either way.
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
