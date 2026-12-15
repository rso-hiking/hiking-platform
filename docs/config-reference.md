# Configuration reference (R14)

Every configuration parameter of every service: what it does, its default, an example and where
the value comes from in each environment. Update this file whenever a setting is added.

## How configuration works (the same in every Python service)

Each service has one `Settings` class in `app/config.py` (pydantic-settings). A value can come
from four sources; **the first one that has it wins**:

| # | Source | Used for | Where it is set |
|---|---|---|---|
| 1 | environment variables | secrets and per-environment overrides | Compose `environment:`; Kubernetes `env:` (secrets via `secretKeyRef` from a Secret) |
| 2 | `.env` file in the repo root | local runs with `uv run` | `cp .env.example .env` (git-ignored, never in the image) |
| 3 | YAML file `/config/app.yaml` | non-secret settings in Kubernetes | ConfigMap rendered by the chart from the `config.*` values, mounted into the pod |
| 4 | defaults in `app/config.py` | everything not set elsewhere | code |

- **Secrets** (passwords, URLs containing passwords, API keys) are only ever environment
  variables from a Kubernetes Secret (or `.env` locally). They are never in a ConfigMap, a chart
  value file or git.
- Settings are read once at startup. The charts put a hash of the ConfigMap on the pod template
  (`checksum/config`), so `helm upgrade --set config.<key>=<value>` restarts the pods by itself.
  The same image runs everywhere; only the configuration differs.
- **Feature flags** are boolean settings named `FEATURE_<NAME>`. Each service shows its flags at
  `GET /config/features`, so the UI can hide what is switched off.

**Ports** are not a setting of the services: every service listens on port 8000 inside its
container (`CMD` in the Dockerfile, a convention for all services). Which port it gets from
outside is configured per environment: Compose `ports:` (e.g. `8001:8000`), the Kubernetes Service
(`catalog:8000`), later the gateway route (`/api/catalog`).

## catalog

| Parameter (env) | YAML key / chart value | Purpose | Default | Example | Source: local / Compose / kind / AKS |
|---|---|---|---|---|---|
| `DATABASE_URL` | none (secret) | SQLAlchemy URL of the catalog DB (contains the password). Unset = in-memory sample trails. | unset | `postgresql+psycopg://catalog:***@catalog-postgresql:5432/catalog` | `.env` / `environment:` / Secret `catalog-db` (chart, from `--set`) / Secret `catalog-db` (chart, password from GitHub secret); Phase 3: Secret `db-catalog` |
| `LOG_LEVEL` | `log_level` / `config.logLevel` | How much the service logs; `DEBUG` also logs every search. | `INFO` | `DEBUG` | `.env` / `INFO` / ConfigMap `DEBUG` / ConfigMap `INFO` |
| `FEATURE_TRAIL_IMPORT` | `feature_trail_import` / `config.features.trailImport` | Feature flag: allow `POST /trails/import` (else `403`). | `false` | `true` | `.env` / `true` / ConfigMap `true` / ConfigMap `false` (until the gateway checks for an admin login, Phase 3) |
| `CONFIG_FILE` | | Path of the YAML config file. | `/config/app.yaml` | `./app.yaml` | not set anywhere (default) |

## profiles

| Parameter (env) | YAML key / chart value | Purpose | Default | Example | Source: local / Compose / kind / AKS |
|---|---|---|---|---|---|
| `DATABASE_URL` | none (secret) | SQLAlchemy URL of the profiles DB. Unset = in-memory storage (lost on restart). | unset | `postgresql+psycopg://profiles:***@profiles-postgresql:5432/profiles` | `.env` / `environment:` / Secret (chart) / Secret (chart, password from GitHub secret) |

TODO (profiles owner): ConfigMap file, `LOG_LEVEL`, feature flags, like the catalog.

## weather

| Parameter (env) | YAML key / chart value | Purpose | Default | Example | Source: local / Compose / kind / AKS |
|---|---|---|---|---|---|
| `DATABASE_URL` | none (secret) | SQLAlchemy URL of the weather DB = the forecast cache (contains the password). Unset = cache in memory (lost on restart). | unset | `postgresql+psycopg://weather:***@weather-postgresql:5432/weather` | `.env` / `environment:` / Secret `weather-db` (chart, from `--set`) / Secret `weather-db` (chart, password from GitHub secret `WEATHER_DB_PASSWORD`); Phase 3: Secret `db-weather` |
| `LOG_LEVEL` | `log_level` / `config.logLevel` | How much the service logs; `DEBUG` also logs every cache hit. | `INFO` | `DEBUG` | `.env` / `INFO` / ConfigMap `DEBUG` / ConfigMap `INFO` |
| `OPEN_METEO_URL` | `open_meteo_url` / `config.openMeteo.url` | Open-Meteo's forecast endpoint (no API key). | `https://api.open-meteo.com/v1/forecast` | (a mock server in a demo) | `.env` / default / ConfigMap / ConfigMap |
| `OPEN_METEO_TIMEOUT_SECONDS` | `open_meteo_timeout_seconds` / `config.openMeteo.timeoutSeconds` | How long to wait for Open-Meteo; slower = `503 WEATHER_UNAVAILABLE`. Must be > 0. | `5` | `2` | `.env` / default / ConfigMap `5` / ConfigMap `5` |
| `CACHE_TTL_MINUTES` | `cache_ttl_minutes` / `config.cacheTtlMinutes` | How long a fetched forecast is reused; `0` = always ask Open-Meteo. | `180` | `0` | `.env` / default / ConfigMap `180` / ConfigMap `180` |
| `FORECAST_MAX_DAYS` | `forecast_max_days` / `config.forecastMaxDays` | Forecasts for today .. today + N days (0-15, Open-Meteo's limit); other days answer `"available": false`. | `14` | `7` | `.env` / default / ConfigMap `14` / ConfigMap `14` |
| `CONFIG_FILE` | | Path of the YAML config file. | `/config/app.yaml` | `./app.yaml` | not set anywhere (default) |

No feature flags (so no `GET /config/features`).

## ui

No runtime configuration yet. Planned (step 2.5): `/config.js` written by a ConfigMap (e.g. the
Keycloak URL), so the same image runs in every environment.
