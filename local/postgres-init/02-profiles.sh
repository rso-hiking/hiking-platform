#!/bin/bash
# Creates the profiles service's own database user and database (same pattern as 01-catalog.sh).
# Runs ONCE, on the first start with an empty data volume (docker compose down -v to redo).
# No PostGIS here: profiles stores no geometry.
set -euo pipefail

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" \
  -v password="$PROFILES_DB_PASSWORD" <<'EOSQL'
CREATE ROLE profiles LOGIN PASSWORD :'password';
CREATE DATABASE profiles OWNER profiles;
-- Other users (e.g. catalog) may not even connect to the profiles database.
REVOKE CONNECT ON DATABASE profiles FROM PUBLIC;
EOSQL
