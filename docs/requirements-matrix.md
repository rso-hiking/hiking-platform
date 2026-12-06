# Requirements matrix

Where each requirement (R1 to R24) is implemented, how to show it working, and the evidence for
the report. Updated after every finished requirement; report bullet notes are in
`report/notes/R#.md`. Requirement list, points and priorities: `docs/TEAM_PLAN.md`, section 2.2.

Status: **done** = works and can be demoed (for every service that exists so far) ·
**partial** = some of it works, the rest is planned (phase in brackets) · **not started**.

Last updated: 2026-12-05 (after step 1.8).

| Req | Requirement | Pts | Mandatory | Status | Where (repo/path) | How to demo | Evidence | Owner |
|---|---|---|---|---|---|---|---|---|
| R1 | Git repository (README, branching) | 2 | yes | partial | GitHub org `rso-hiking`, one repo per service, READMEs; `main` + `dev` in `hiking-catalog` and `hiking-ui`, PR `dev` → `main` | GitHub org page, PR #1 in `hiking-catalog` / `hiking-ui` | | |
| R2 | Microservices, cloud-native app on K8s | 5 | yes | partial (Phase 2) | `hiking-catalog` (FastAPI, clean architecture) + `hiking-ui`, both on AKS | `kubectl -n prod get deploy,pods` | | |
| R3 | Database per service | 3 | yes | partial (Phase 2–3) | catalog: own PostgreSQL/PostGIS DB + user `catalog`; `hiking-catalog/migrations/`, `helm/templates/postgresql.yaml`, `hiking-platform/local/postgres-init/` | `kubectl -n prod exec -it catalog-postgresql-0 -- psql -U catalog -d catalog` | | |
| R4 | Documentation | 3 | yes | partial (all phases) | README in every repo (run, config, Helm, CI/CD), `hiking-platform/README.md`, `docs/TEAM_PLAN.md` | open the READMEs | | |
| R5 | API documentation | 4 | no | partial (Phase 2) | FastAPI OpenAPI at `/docs`; summaries, descriptions, examples in `hiking-catalog/app/web/` | `kubectl -n prod port-forward svc/catalog 8001:8000` → `http://localhost:8001/docs` | | |
| R6 | CI/CD | 6 | no | **done** (catalog, ui; new services in step 2.6) | `.github/workflows/ci-cd.yml` in `hiking-catalog` and `hiking-ui`; Azure: ACR `rsohikingacr`, identity `hiking-ci` (OIDC); GitHub: org secrets/variables, environment `prod` | merge a PR `dev` → `main`, watch the Actions tab: `test` → `deploy-prod`; `helm -n prod history catalog` | [catalog run](https://github.com/rso-hiking/hiking-catalog/actions/runs/47560786930), [ui run](https://github.com/rso-hiking/hiking-ui/actions/runs/47561375517); TODO screenshot `report/img/r6-actions-run.png` | |
| R7 | Helm charts (dev + prod values) | 5 | no | **done** (catalog, ui; new services in step 2.6) | `helm/` in `hiking-catalog` and `hiking-ui`: `values.yaml`, `values-dev.yaml` (kind), `values-prod.yaml` (AKS) | `helm template` with dev vs prod values; `helm --kube-context kind-rso -n dev list` and `helm --kube-context rso-cluster -n prod list` | `helm lint` in every CI run; TODO screenshot `report/img/r7-helm-list.png` | |
| R8 | Deploy to cloud (public) | 6 | yes | partial (Phase 3: gateway + domain + TLS, managed PostgreSQL) | AKS `rso-cluster` (Austria East), namespace `prod`: catalog (2 pods) + temporary in-cluster PostgreSQL + ui (2 pods) behind a `LoadBalancer` Service | `kubectl -n prod get svc ui` → open `http://<EXTERNAL-IP>` | TODO screenshot `report/img/r8-public-ui.png` | |
| R9 | External API with authentication | 4 | no | not started (Phase 4) | | | | |
| R10 | Multitenancy | 6 | no | not started (Phase 6) | | | | |
| R11 | Health checks | 5 | no | partial (step 2.2: `/health/ready`) | catalog `GET /health/live` (`app/web/health.py`); liveness + readiness probes in both charts' `deployment.yaml` | `kubectl -n prod describe pod <pod>` → Liveness/Readiness | | |
| R12 | Event sourcing + CQRS | 6 | no | not started (Phase 6) | | | | |
| R13 | Fault isolation + tolerance | 6 | no | not started (Phase 4) | | | | |
| R14 | Configuration management | 5 | no | partial (step 2.3) | `hiking-catalog/app/config.py` (pydantic-settings), `.env.example`, `DATABASE_URL` from a K8s Secret; config tables in READMEs | | | |
| R15 | GUI (framework, 2+ pages, REST) | 5 | yes | partial (Phase 2: more pages) | `hiking-ui`: React + Vite + TypeScript, trails page (list + Leaflet map) calling `/api/catalog/trails` | open the public UI | | |
| R16 | Serverless function | 6 | no | not started (Phase 6) | | | | |
| R17 | GraphQL + gRPC | 5 | no | not started (Phase 6) | | | | |
| R18 | Event streaming | 6 | no | not started (Phase 4) | | | | |
| R19 | Centralized logging (+ alerts) | 6 | no | not started (Phase 5) | | | | |
| R20 | Metrics | 6 | no | not started (Phase 5) | | | | |
| R21 | Midterm presentation | +10 | bonus | not started | | | | |
| R22 | Terraform | +3 | bonus | not started (Phase 7) | | | | |
| R23 | API gateway | +8 | bonus | not started (Phase 3) | | | | |
| R24 | IAM, OAuth2, OIDC | +4 | bonus | not started (Phase 3) | | | | |

**Points from finished requirements:** R6 (6) + R7 (5) = 11 of 100. Mandatory requirements still
open: R1, R2, R3, R4, R8, R15.
