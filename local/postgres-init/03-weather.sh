#!/bin/bash
# Creates the weather service's own database user and database (same pattern as 01-catalog.sh).
# Runs ONCE, on the first start with an empty data volume (docker compose down -v to redo).
# No PostGIS here: the weather service stores no geometry, only its forecast cache.
set -euo pipefail

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" \
  -v password="$WEATHER_DB_PASSWORD" <<'EOSQL'
CREATE ROLE weather LOGIN PASSWORD :'password';
CREATE DATABASE weather OWNER weather;
-- Other users (e.g. catalog) may not even connect to the weather database.
REVOKE CONNECT ON DATABASE weather FROM PUBLIC;
EOSQL
