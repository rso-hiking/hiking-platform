#!/bin/bash
# Creates the catalog service's own database user and database.
#
# The postgres image runs every script in /docker-entrypoint-initdb.d ONCE, on the first
# start with an EMPTY data volume. To run it again: docker compose down -v (deletes all data).
#
# Each service owns its own database and user and never touches another service's DB.
# The catalog user is NOT a superuser: it owns its database, nothing more (least privilege).
set -euo pipefail

# Runs as the superuser ($POSTGRES_USER) over the local socket.
# -v password=...: hand the password to psql as a variable; :'password' inserts it as a
# correctly quoted SQL string. The quoted 'EOSQL' stops bash from changing the SQL text.
psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" \
  -v password="$CATALOG_DB_PASSWORD" <<'EOSQL'
CREATE ROLE catalog LOGIN PASSWORD :'password';
-- OWNER catalog: the user may create tables in its own database (in PostgreSQL 15+ only
-- the database owner may create objects in the "public" schema).
CREATE DATABASE catalog OWNER catalog;
EOSQL

# Only a superuser may enable PostGIS, so we do it here, in the catalog database.
# The migration's "CREATE EXTENSION IF NOT EXISTS postgis" then finds it and does nothing.
psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname catalog <<'EOSQL'
CREATE EXTENSION IF NOT EXISTS postgis;
EOSQL
