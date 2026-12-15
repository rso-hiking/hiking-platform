# hiking-platform

Shared infrastructure of the hiking planner (RSO 2026/27): local development stack, and later
Kubernetes manifests, gateway, Keycloak, Kafka, observability, Terraform and documentation.

```
hiking-platform/
├── Makefile                   # shortcuts for the commands below (make help)
├── local/
│   ├── docker-compose.yml     # the whole system on a laptop, one command
│   ├── postgres-init/         # one script per service: creates its own DB + DB user
│   └── .env.example           # template for local/.env (passwords; .env is git-ignored)
└── kind/
    └── kind-config.yaml       # local Kubernetes cluster "rso" (for testing the Helm charts)
```

## Shortcuts (Makefile)

The long commands in this README also exist as short `make` targets, run in this folder (or from
anywhere with `make -C ~/rso-projekt/hiking-platform <target>`). `make help` lists them all, and
`make -n <target>` prints the real commands without running them. Per-service targets take
`SVC=catalog` or `SVC=ui`. Each service repo has its own Makefile too (run, test, lint, migrate, ...).

```bash
make up                         # Compose: build + start everything in the background
make logs SVC=catalog           # Compose: follow one service's logs
make kind-all                   # kind: build, load and helm-install catalog, then ui
make kind-redeploy SVC=catalog  # kind: after a code change (build + kind load + rollout restart)
make kind-pf SVC=ui             # kind: port-forward → http://localhost:8090 (LOCAL_PORT=8091 to change)
make aks-status                 # AKS: running or stopped?
make aks-images                 # AKS: which image (commit SHA) runs in prod
make aks-pf SVC=catalog         # AKS: port-forward a prod service
```

| Setting | Default | Description |
|---|---|---|
| `CATALOG_DB_PASSWORD` | from `local/.env` | Password of the catalog DB user for `kind-deploy`. Makefile reads `local/.env` itself, so no `export` is needed. |
| `LOCAL_PORT` | catalog 8001, ui 8090 | Laptop port for `kind-pf` / `aks-pf` (e.g. while Compose already uses 8001/8090). |
| `DB` | `catalog` | Database for `make psql` (Compose). |

`kind-delete` and `aks-stop` ask for confirmation first. There is deliberately no target that
deploys to or deletes anything in prod: only the CI/CD pipeline deploys to prod.

## Local stack (Docker Compose)

Expects the service repos cloned next to this one (`../hiking-catalog`, ...), because Compose
builds their images from there.

```bash
cd local
cp .env.example .env               # once
docker compose up --build          # add -d to run in the background
```

Startup order: `postgres` becomes healthy → each service's `*-migrate` job runs the Alembic
migrations (catalog and profiles also the seed), then exits with 0 → the service starts → `ui` starts.

| Service | Port on the laptop | What it is |
|---|---|---|
| `postgres` | 5432 | PostgreSQL 16 + PostGIS 3.5; one database + user per service |
| `catalog-migrate` | – | one-off job: `alembic upgrade head` + seed, then exits |
| `catalog` | 8001 | catalog API, e.g. http://localhost:8001/docs |
| `profiles-migrate` | – | one-off job: `alembic upgrade head` + seed, then exits |
| `profiles` | 8002 | profiles API, http://localhost:8002/docs |
| `weather-migrate` | – | one-off job: `alembic upgrade head` (no seed: the forecast cache starts empty) |
| `weather` | 8005 | weather API, http://localhost:8005/docs; calls Open-Meteo, so it needs internet access |
| `ui` | 8090 | web UI (nginx), http://localhost:8090; forwards `/api/catalog/` to the catalog |

Inside the Compose network, services reach each other by service name (`postgres:5432`), not via `localhost`.

### Configuration (`local/.env`)

| Variable | Description |
|---|---|
| `POSTGRES_PASSWORD` | Password of the `postgres` superuser of the local DB server. |
| `CATALOG_DB_PASSWORD` | Password of the `catalog` DB user; used by the init script and in the catalog's `DATABASE_URL`. |
| `PROFILES_DB_PASSWORD` | Password of the `profiles` DB user (same use, for profiles). |
| `WEATHER_DB_PASSWORD` | Password of the `weather` DB user (same use, for weather). |

### Everyday commands

```bash
docker compose ps -a                         # state of all containers (catalog-migrate: "Exited (0)" = OK)
docker compose logs -f catalog               # follow the logs of one service
docker compose up --build -d catalog         # rebuild + restart after a code change
docker compose up -d catalog                 # only the backend (+ what it depends on), e.g. while
                                             # working on the UI with npm run dev (hot reload, port 5173)
docker compose exec postgres psql -U catalog -d catalog     # SQL shell in the catalog DB
docker compose down                          # stop and remove containers; DB data is kept
docker compose down -v                       # also delete the DB volume (fresh start)
```

### Common problems

- **"port is already allocated" / "address already in use"**: something else uses 5432, 8001 or 8090,
  e.g. the `catalog-db` container from the catalog README (`docker stop catalog-db`) or a
  `uv run uvicorn` on port 8001.
- **Changed a script in `postgres-init/` and nothing happened**: init scripts run only when the
  DB volume is empty. `docker compose down -v` and start again.
- **A new service's database is missing** (e.g. `password authentication failed for user "weather"`
  after pulling a new `postgres-init/03-weather.sh`): same cause. To keep the other data, add the
  new password to `local/.env`, then run only the new script by hand:
  `docker compose up -d postgres && docker compose exec -e POSTGRES_DB=postgres postgres /docker-entrypoint-initdb.d/03-weather.sh`
- **"required variable ... is missing"**: there is no `local/.env`; run `cp .env.example .env`.
- **`catalog` doesn't start**: check `docker compose logs catalog-migrate`; the service waits for
  the migration job to succeed.

## Local Kubernetes (kind)

Before anything goes to AKS, we test the Helm charts on a local Kubernetes cluster. kind
("Kubernetes in Docker") runs the cluster's node as a Docker container (`rso-control-plane`).

Tested with kind v0.33.0 (Kubernetes v1.37.0) and Helm v4.3.2. Both of us should use the same kind
version: each kind release has its own default node image, and with it its own Kubernetes version.

```bash
kind create cluster --config kind/kind-config.yaml   # once; the first run downloads the node image (1.3 GB on disk)
kubectl --context kind-rso get nodes                 # rso-control-plane   Ready
```

**Which cluster am I talking to?** `kind create cluster` makes `kind-rso` kubectl's current context;
`az aks get-credentials` makes it `rso-cluster` (AKS) again. `kubectl config get-contexts` shows
the current one (`*`). To never send a command to the wrong cluster, name the cluster in every command:
`kubectl --context kind-rso ...`, `helm --kube-context kind-rso ...`.

**Images:** the cluster cannot see the images in your local Docker; it has its own image store
inside the node container. After every `docker build`, copy the image in:
`kind load docker-image <image>:<tag> --name rso`. Images from public registries (e.g. `postgis/postgis`)
the node downloads by itself.

How each service is deployed onto this cluster: "Deploy to Kubernetes" in the service's README.
The whole system: `make kind-all`. By hand it's the same order: every backend first, the UI last,
because the UI's nginx needs the `catalog`, `profiles` and `weather` Services to exist when it
starts. Below only catalog + UI; profiles and weather are installed like the catalog (see their
READMEs), before the UI. From the folder that contains all repos:

```bash
export CATALOG_DB_PASSWORD=<password>    # copy the CATALOG_DB_PASSWORD= value from hiking-platform/local/.env

docker build -t hiking-catalog:dev hiking-catalog && kind load docker-image hiking-catalog:dev --name rso
helm upgrade --install catalog hiking-catalog/helm -f hiking-catalog/helm/values-dev.yaml \
  --set postgresql.auth.password="$CATALOG_DB_PASSWORD" -n dev --create-namespace --kube-context kind-rso

docker build -t hiking-ui:dev hiking-ui && kind load docker-image hiking-ui:dev --name rso
helm upgrade --install ui hiking-ui/helm -f hiking-ui/helm/values-dev.yaml -n dev --kube-context kind-rso

kubectl --context kind-rso -n dev get pods -w                 # all 1/1 Running, then Ctrl+C
kubectl --context kind-rso -n dev port-forward svc/ui 8090:80  # http://localhost:8090
```

The Compose stack (`local/`) also uses ports 8001 and 8090 on the laptop: stop it, or port-forward
to other laptop ports (e.g. `8091:80`).

```bash
kind get clusters                                    # list kind clusters
kubectl --context kind-rso get pods -A               # everything running in the cluster
kind delete cluster --name rso                       # delete the cluster and all its data (local only)
```

The cluster keeps running in the background until you delete it (an empty cluster uses about
0.6 GB RAM). Recreating it later is much faster than the first time, because the node image stays
cached in Docker.
