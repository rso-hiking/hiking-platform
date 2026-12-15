# Requirements matrix

Where each requirement (R1 to R24) is implemented, how to show it working, and the evidence for
the report. Updated after every finished requirement; report bullet notes are in
`report/notes/R#.md`. Requirement list, points and priorities: `docs/TEAM_PLAN.md`, section 2.2.

Status: **done** = works and can be demoed (for every service that exists so far) ·
**partial** = some of it works, the rest is planned (phase in brackets) · **not started**.

Last updated: 2026-12-15 (after Phase 2 for catalog: steps 2.1 to 2.4).

| Req | Requirement | Pts | Mandatory | Status | Where (repo/path) | How to demo | Evidence | Owner |
|---|---|---|---|---|---|---|---|---|
| R1 | Git repository (README, branching) | 2 | yes | partial | GitHub org `rso-hiking`, one repo per service (`hiking-catalog`, `hiking-profiles`, `hiking-ui`, `hiking-platform`), READMEs; `main` + `dev`, PR → `main` | GitHub org page; merged PRs, e.g. `hiking-catalog` #1, `hiking-profiles` #1 | | |
| R2 | Microservices, cloud-native app on K8s | 5 | yes | partial (Phase 2: 4 services, service-to-service calls in `plans`) | `hiking-catalog` + `hiking-profiles` (FastAPI, clean architecture) + `hiking-ui`, all on AKS | `kubectl -n prod get deploy,pods` | | |
| R3 | Database per service | 3 | yes | **done** (catalog, profiles; new services in step 2.6; Azure PostgreSQL in step 3.7) | catalog: PostgreSQL/PostGIS DB + user `catalog` (`hiking-catalog/migrations/`); profiles: PostgreSQL DB + user `profiles`, tables `profiles`, `wishlist`, `completed_hikes` (`hiking-profiles/migrations/`); `helm/templates/postgresql.yaml` in both charts; local: `hiking-platform/local/postgres-init/01-catalog.sh`, `02-profiles.sh` | `kubectl -n prod get pods` (one DB pod per service); locally `docker compose exec postgres psql -U postgres -c '\l'` (one DB per service, each owned by its own user) | `curl -H "X-User-Id: ana" http://<EXTERNAL-IP>/api/profiles/me/profile` returns the seeded profile (2026-12-15); TODO screenshot `report/img/r3-databases.png` | |
| R4 | Documentation | 3 | yes | partial (all phases) | README in every repo (run, config, Helm, CI/CD), `hiking-platform/README.md`, `docs/TEAM_PLAN.md` | open the READMEs | | |
| R5 | API documentation | 4 | no | **done** (catalog, profiles; new services in step 2.6) | FastAPI OpenAPI at `/docs` + `/openapi.json` in catalog and profiles: summaries, descriptions and examples on every field (`app/web/`); one error model `ErrorResponse {code, message}` declared on every route. catalog: service + tag descriptions, validation errors also as `ErrorResponse` (`hiking-catalog/app/web/errors.py`), `openapi.json` exported by CI as an artifact (`make openapi` locally), tests on the document (`tests/unit/test_openapi.py`) | `kubectl -n dev port-forward svc/catalog 8001:8000` → `http://localhost:8001/docs`; `curl "localhost:8001/trails?maxLengthKm=0"` → `VALIDATION_ERROR` | CI artifact `openapi` (catalog); TODO screenshots `report/img/r5-docs.png`, `r5-error.png` | |
| R6 | CI/CD | 6 | no | **done** (catalog, profiles, ui; new services in step 2.6) | `.github/workflows/ci-cd.yml` in `hiking-catalog`, `hiking-profiles` and `hiking-ui`; Azure: ACR `rsohikingacr`, identity `hiking-ci` (OIDC, one federated credential per repo); GitHub: org secrets/variables, environment `prod` in each deploying repo | merge a PR → `main`, watch the Actions tab: `test` → `deploy-prod`; `helm -n prod history catalog` | [catalog run](https://github.com/rso-hiking/hiking-catalog/actions/runs/47560786930), [ui run](https://github.com/rso-hiking/hiking-ui/actions/runs/47561375517), [profiles run](https://github.com/rso-hiking/hiking-profiles/actions/runs/49507432036); TODO screenshot `report/img/r6-actions-run.png` | |
| R7 | Helm charts (dev + prod values) | 5 | no | **done** (catalog, profiles, ui; new services in step 2.6) | `helm/` in `hiking-catalog`, `hiking-profiles` and `hiking-ui`: `values.yaml`, `values-dev.yaml` (kind), `values-prod.yaml` (AKS) | `helm template` with dev vs prod values; `helm --kube-context kind-rso -n dev list` and `helm --kube-context rso-cluster -n prod list` | `helm lint` in every CI run; TODO screenshot `report/img/r7-helm-list.png` | |
| R8 | Deploy to cloud (public) | 6 | yes | partial (Phase 3: gateway + domain + TLS, managed PostgreSQL) | AKS `rso-cluster` (Austria East), namespace `prod`: catalog (2 pods) + profiles (2 pods), each with a temporary in-cluster PostgreSQL, + ui (2 pods) behind a `LoadBalancer` Service | `kubectl -n prod get svc ui` → open `http://<EXTERNAL-IP>` (pages `/` and `/profil`) | TODO screenshot `report/img/r8-public-ui.png` | |
| R9 | External API with authentication | 4 | no | not started (Phase 4) | | | | |
| R10 | Multitenancy | 6 | no | not started (Phase 6) | | | | |
| R11 | Health checks | 5 | no | **done** (catalog, profiles; new services in step 2.6) | `GET /health/live` (process only) + `GET /health/ready` (`SELECT 1` on the DB, `503` when down) in catalog (`hiking-catalog/app/web/health.py`) and profiles; probes in every chart's `deployment.yaml`: liveness → `/health/live`, readiness → `/health/ready`, catalog also a startup probe | stop the DB (`kubectl -n dev scale statefulset catalog-postgresql --replicas=0`) → catalog `0/1 Ready`, `503`; back → `1/1`, 0 restarts | done on kind 2026-12-15 (see `report/notes/R11.md`); TODO screenshots `report/img/r11-not-ready.png`, `r11-describe.png` | |
| R12 | Event sourcing + CQRS | 6 | no | not started (Phase 6) | | | | |
| R13 | Fault isolation + tolerance | 6 | no | not started (Phase 4) | | | | |
| R14 | Configuration management | 5 | no | partial (catalog done 2026-12-15; profiles: ConfigMap + `LOG_LEVEL` like catalog) | `app/config.py` (pydantic-settings) in every service; catalog: env vars > `.env` > `/config/app.yaml` from a ConfigMap (`hiking-catalog/helm/templates/configmap.yaml`) > defaults, `DATABASE_URL` from a Secret, `LOG_LEVEL`, feature flag `FEATURE_TRAIL_IMPORT` + `GET /config/features`, checksum annotation restarts pods on change; all parameters in `docs/config-reference.md` | `helm upgrade ... --set config.features.trailImport=false` → pods restart by themselves, `/config/features` → `false`, import → `403` | done on kind 2026-12-15 (see `report/notes/R14.md`); TODO screenshots `report/img/r14-configmap.png`, `r14-flag-toggle.png` | |
| R15 | GUI (framework, 2+ pages, REST) | 5 | yes | **done** (more pages in Phase 2) | `hiking-ui`: React + Vite + TypeScript; pages `/` (trails: search filters + list + Leaflet map + wishlist stars), `/poti/<id>` (trail detail: facts, track on the map, GeoJSON download) and `/profil` (profile, wishlist, completed hikes); REST to catalog (`src/api/catalog.ts`) and profiles (`src/api/profiles.ts`) | open `http://<EXTERNAL-IP>`, filter by difficulty, click the map + "Išči" for trails nearby, open a trail, click "Moj profil", switch the demo user | deployed 2026-12-15 ([ui run](https://github.com/rso-hiking/hiking-ui/actions/runs/49508383913)); TODO screenshots `report/img/r15-trails.png`, `report/img/r15-profile.png` | |
| R16 | Serverless function | 6 | no | not started (Phase 6) | | | | |
| R17 | GraphQL + gRPC | 5 | no | not started (Phase 6) | | | | |
| R18 | Event streaming | 6 | no | not started (Phase 4) | | | | |
| R19 | Centralized logging (+ alerts) | 6 | no | not started (Phase 5) | | | | |
| R20 | Metrics | 6 | no | not started (Phase 5) | | | | |
| R21 | Midterm presentation | +10 | bonus | not started | | | | |
| R22 | Terraform | +3 | bonus | not started (Phase 7) | | | | |
| R23 | API gateway | +8 | bonus | not started (Phase 3) | | | | |
| R24 | IAM, OAuth2, OIDC | +4 | bonus | not started (Phase 3) | | | | |

**Points from finished requirements:** R3 (3) + R5 (4) + R6 (6) + R7 (5) + R11 (5) + R15 (5) = 28 of 100. Mandatory
requirements still open: R1, R2, R4, R8.
