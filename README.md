# hiking-platform

Shared infrastructure of the hiking planner (RSO 2026/27): local development stack, and later
Kubernetes manifests, gateway, Keycloak, Kafka, observability, Terraform and documentation.

```
hiking-platform/
└── local/
    ├── docker-compose.yml     # the whole system on a laptop, one command
    ├── postgres-init/         # one script per service: creates its own DB + DB user
    └── .env.example           # template for local/.env (passwords; .env is git-ignored)
```

## Local stack (Docker Compose)

Expects the service repos cloned next to this one (`../hiking-catalog`, ...), because Compose
builds their images from there.

```bash
cd local
cp .env.example .env               # once
docker compose up --build          # add -d to run in the background
```

Startup order: `postgres` becomes healthy → `catalog-migrate` runs the Alembic migrations and the
seed, then exits with 0 → `catalog` starts → `ui` starts.

| Service | Port on the laptop | What it is |
|---|---|---|
| `postgres` | 5432 | PostgreSQL 16 + PostGIS 3.5; one database + user per service |
| `catalog-migrate` | – | one-off job: `alembic upgrade head` + seed, then exits |
| `catalog` | 8001 | catalog API, e.g. http://localhost:8001/docs |
| `ui` | 5173 | web UI (nginx), http://localhost:5173; forwards `/api/catalog/` to the catalog |

Inside the Compose network, services reach each other by service name (`postgres:5432`), not via `localhost`.

### Configuration (`local/.env`)

| Variable | Description |
|---|---|
| `POSTGRES_PASSWORD` | Password of the `postgres` superuser of the local DB server. |
| `CATALOG_DB_PASSWORD` | Password of the `catalog` DB user; used by the init script and in the catalog's `DATABASE_URL`. |

### Everyday commands

```bash
docker compose ps -a                         # state of all containers (catalog-migrate: "Exited (0)" = OK)
docker compose logs -f catalog               # follow the logs of one service
docker compose up --build -d catalog         # rebuild + restart after a code change
docker compose up -d catalog                 # only the backend (+ what it depends on), e.g. while
                                             # working on the UI with npm run dev (also port 5173)
docker compose exec postgres psql -U catalog -d catalog     # SQL shell in the catalog DB
docker compose down                          # stop and remove containers; DB data is kept
docker compose down -v                       # also delete the DB volume (fresh start)
```

### Common problems

- **"port is already allocated" / "address already in use"**: something else uses 5432, 8001 or 5173,
  e.g. the `catalog-db` container from the catalog README (`docker stop catalog-db`), a
  `uv run uvicorn` on port 8001, or `npm run dev` in hiking-ui on port 5173.
- **Changed a script in `postgres-init/` and nothing happened**: init scripts run only when the
  DB volume is empty. `docker compose down -v` and start again.
- **"required variable ... is missing"**: there is no `local/.env`; run `cp .env.example .env`.
- **`catalog` doesn't start**: check `docker compose logs catalog-migrate`; the service waits for
  the migration job to succeed.
