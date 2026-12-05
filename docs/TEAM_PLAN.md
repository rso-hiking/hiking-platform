# Project plan: Smart hiking planner for Slovenia (RSO 2026/27)

> A step-by-step guide for our team of 2, written against
> `Navodila za projekt in kriterij ocenjevanja.pdf` (the requirements) and `nacrt_projekta.pdf` (the project plan).
> Requirement numbers like **[R7]** refer to the numbered requirements in the course instructions.

---

## Table of contents

0. [How to use this document](#0-how-to-use-this-document)
1. [The big picture: what you are building](#1-the-big-picture-what-you-are-building)
2. [Strategy: how the grade works and what to build first](#2-strategy-how-the-grade-works-and-what-to-build-first)
3. [Key technical decisions (and suggested changes to the original plan)](#3-key-technical-decisions-and-suggested-changes-to-the-original-plan)
4. [Tools and accounts](#4-tools-and-accounts)
5. [Repository organization and file structure](#5-repository-organization-and-file-structure)
6. [The phases, step by step](#6-the-phases-step-by-step)
7. [Azure guide](#7-azure-guide)
8. [GitHub guide](#8-github-guide)
9. [Report and presentation strategy](#9-report-and-presentation-strategy)
10. [Suggested timeline](#10-suggested-timeline)
11. [Cheat sheets and troubleshooting](#11-cheat-sheets-and-troubleshooting)
12. [Learning resources](#12-learning-resources)

---

## 0. How to use this document

- Read sections 1 to 3 once, fully, before writing any code. They give you the map.
- Section 6 is the actual work. Do the phases **in order**. Each phase has:
  - **Big picture**: what you are doing and why.
  - **Connect the dots**: how this phase links to what you already built and to what comes next.
  - **Steps**: concrete actions, including what to click in Azure or GitHub.
  - **Done when**: a checklist. Don't start the next phase until it's ticked.
  - **For the report**: what to write down *now*, while it's fresh.
- The golden rule for novices: **make one small thing work end to end, then grow it.** Never write 6 services and then try to deploy them all at once. You'll drown in errors you can't locate.

---

## 1. The big picture: what you are building

### 1.1 The product in one paragraph

A web app where a user can search hiking trails in Slovenia (filters: area, distance from location, length, ascent/descent, difficulty, walking time, weather), save wished and completed hikes, and plan single-day or multi-day trips. An AI planner turns a natural-language request ("2 days in the Julian Alps, max 6 h per day, I'm moderately fit") into a plan with stages, breaks, gear and weather-aware departure times. Trails are shown on a map, can be exported as GPX for phone navigation (e.g. OsmAnd), and trips can be shared with friends.

### 1.2 What the course actually wants

The course isn't really testing whether you can build a hiking app. It tests whether you can build **any** app the cloud-native way:

- split into **microservices** (small independent programs, each with one job and its own database),
- packaged as **containers** (Docker images),
- run on **Kubernetes** (AKS on Azure),
- deployed automatically by **CI/CD** (GitHub Actions) using **Helm** charts,
- with the "grown-up" features: health checks, config management, fault tolerance, messaging, logging, metrics, auth, an API gateway, and so on.

The hiking app is the *vehicle*. Keep the product features modest and the cloud-native features solid. A simple app that ticks 20 requirements beats a beautiful app that ticks 8.

### 1.3 The architecture (target state)

```
                         Browser (React single-page app)
                                      │  HTTPS
                                      ▼
   https://<your-name>.<region>.cloudapp.azure.com      (one public IP, one entry point)
 ┌────────────────────────────── AKS cluster (Kubernetes) ───────────────────────────────┐
 │                                                                                        │
 │   API GATEWAY (Envoy Gateway): TLS termination, JWT check, rate limiting, routing      │
 │     │                                                                                  │
 │     ├── /              → ui          (nginx serving the built React files)             │
 │     ├── /auth          → keycloak    (login, OAuth2/OIDC tokens)                       │
 │     ├── /api/catalog   → catalog     ──► catalog DB (PostgreSQL + PostGIS)             │
 │     ├── /api/profiles  → profiles    ──► profiles DB                                   │
 │     ├── /api/plans     → plans       ──► plans DB (event store + read model)           │
 │     ├── /api/weather   → weather     ──► weather DB (forecast cache) ──► Open-Meteo    │
 │     ├── /api/ai        → ai-advisor  ──► ai DB ──► LLM in Microsoft Foundry            │
 │     └── /api/groups    → groups      ──► groups DB                                     │
 │                                                                                        │
 │   Service ↔ service:  REST over HTTP (sync questions), gRPC (plans → weather)          │
 │   Kafka (Strimzi):    commands + domain events (async)                                 │
 │   Observability:      Prometheus + Grafana (metrics), Loki + Fluent Bit (logs)         │
 └────────────────────────────────────────────────────────────────────────────────────────┘
   Outside the cluster (Azure):  Azure Container Registry (images) · Azure Database for
   PostgreSQL (prod DBs) · Azure Function (GPX export, serverless) · Microsoft Foundry (LLM)
```

**Connect the dots:** every box above maps to one or more requirements. You'll build them one at a time. Section 2 says in which order.

### 1.4 The six microservices (from the project plan)

| Service (code name) | Slovenian name | Owns (its database) | Talks to |
|---|---|---|---|
| `catalog` | Katalog poti | trails, geometries (PostGIS), import metadata | publishes `TrailUpdated` |
| `profiles` | Profili in aktivnosti | fitness, experience, gear, wishlist, completed hikes | publishes `HikeCompleted` |
| `plans` | Načrti izletov | trips, stages, breaks, AI task status (event-sourced) | REST → catalog, gRPC → weather, Kafka ↔ ai-advisor |
| `ai-advisor` | AI svetovalec | AI tasks, results, LLM usage | REST → profiles, catalog, weather; LLM; Kafka ↔ plans |
| `weather` | Vremenska storitev | cached forecasts | Open-Meteo (external API) |
| `groups` | Skupine in deljenje | friendships, groups, invites, sharing rights | REST → plans |

Plus `ui` (the GUI), plus shared "platform" components (gateway, Keycloak, Kafka, monitoring) that aren't your own code but that you configure.

**Use English identifiers in code** (`catalog`, `PreparePlan`), Slovenian in the UI and the report. Mapping for the event names from the project plan:

| Plan (SLO) | Code (ENG) | Kind |
|---|---|---|
| PripraviNacrt | `PreparePlan` | command (plans → ai-advisor) |
| NacrtPripravljen | `PlanPrepared` | event (ai-advisor → plans) |
| NacrtNiUspel | `PlanFailed` | event |
| PotPosodobljena | `TrailUpdated` | event (catalog → plans) |
| PohodOpravljen | `HikeCompleted` | event (profiles → anyone) |
| NapovedPosodobljena | `ForecastUpdated` | event (weather → plans) |
| IzletDeljen | `TripShared` | event (groups → anyone) |

---

## 2. Strategy: how the grade works and what to build first

### 2.1 How you're graded (read this twice)

From the instructions:

- You must fulfil **all mandatory requirements** and **at least 50 % of the total points** (the three tables add up to 100 points). The GUI plus **at least 2 microservices per person** (so at least **4** for you two) are required.
- Final grade = **presentation 40 %** + **report 40 %** + **code 20 %**.
- Code and report are graded **per requirement, all-or-nothing**: implemented and working means full points, otherwise 0. Report: described and analysed means full points, otherwise 0.
- You need **at least 50 % in the code component** to pass, regardless of the rest.
- Bonus requirements (R21 to R24) give up to +25 % but the final grade is capped at 100 %.
- The course explicitly says code can be LLM-generated, so **understanding** (report + live Q&A) carries the weight.

**Consequences for your strategy:**

1. **Breadth beats depth.** A requirement that works in a minimal but honest way gets full points. Polishing one requirement past "works and is explained" earns nothing extra.
2. **Every requirement you implement must also be written up in the report** (40 %!). Write the report section *right after* finishing each requirement (section 9).
3. **You must be able to explain everything**, including parts the other team member built, because the assistant may ask about any implemented requirement.
4. **Do the midterm presentation [R21]**: +10 % for a short pitch. It's the best points-per-hour deal in the whole course.

### 2.2 All requirements, prioritized

Priority: **P0** = mandatory, **P1** = cheap and high value (do early), **P2** = medium effort, **P3** = hardest, do last. "Phase" = where in section 6 it gets done.

| # | Requirement | Mandatory | Points | Priority | Phase | How you'll satisfy it (short) |
|---|---|---|---|---|---|---|
| R1 | Git repository (README, branching) | yes | 2 | P0 | 0 | GitHub org, repo per service, `main` + `dev` + feature branches |
| R2 | Microservices + cloud-native app on K8s | yes | 5 | P0 | 1 to 2 | 4 to 6 FastAPI services + UI, K8s Deployments/Services, clean architecture |
| R3 | Database per service | yes | 3 | P0 | 1 to 2 | Own PostgreSQL DB + own DB user per service, tables + seed data |
| R4 | Documentation | yes | 3 | P0 | all | READMEs, `docs/` in platform repo, architecture + runbook |
| R5 | API documentation | no | 4 | P1 | 2 | FastAPI auto-generates OpenAPI (`/docs`); add examples + error models |
| R6 | CI/CD | no | 6 | P1 | 1 | GitHub Actions: test → build image → push to ACR → `helm upgrade` on AKS |
| R7 | Helm charts (dev + prod values) | no | 5 | P1 | 1 | Chart per service with `values-dev.yaml` and `values-prod.yaml` |
| R8 | Deploy to cloud (public) | yes | 6 | P0 | 1 to 3 | AKS + public URL through the gateway |
| R9 | External API (with authentication) | no | 4 | P1 | 4 | LLM via Microsoft Foundry (API key). Open-Meteo has no auth, so it doesn't count alone |
| R10 | Multitenancy | no | 6 | P3 | 6 | personal + group "spaces", `space_id` everywhere, Postgres Row Level Security, namespaces |
| R11 | Health checks | no | 5 | P1 | 2 | `/health/live` + `/health/ready`, K8s liveness/readiness probes |
| R12 | Event sourcing + CQRS | no | 6 | P3 | 6 | `plans` stores events; projection tables for reads; replay endpoint |
| R13 | Fault isolation + tolerance | no | 6 | P2 | 4 | timeouts, retry (tenacity), circuit breaker, fallbacks, demo by killing a service |
| R14 | Configuration management | no | 5 | P1 | 2 | pydantic-settings; env vars + ConfigMap file + Secrets; feature flags; config table in docs |
| R15 | GUI (framework, 2+ pages, REST) | yes | 5 | P0 | 2 | React + Vite + TypeScript, Leaflet map |
| R16 | Serverless function | no | 6 | P3 | 6 | Azure Function: GPX export (HTTP trigger), load-test to show scaling |
| R17 | GraphQL + gRPC | no | 5 | P3 | 6 | GraphQL on `catalog` (`/graphql`), gRPC `plans` → `weather` |
| R18 | Event streaming | no | 6 | P2 | 4 | Kafka (Strimzi) between plans ↔ ai-advisor, catalog → plans |
| R19 | Centralized logging (+ alerts) | no | 6 | P2 | 5 | Fluent Bit → Loki → Grafana, alert on error-log rate |
| R20 | Metrics | no | 6 | P2 | 5 | Prometheus + Grafana dashboards (latency, request rate, errors) |
| R21 | Midterm presentation | bonus | +10 | P1 | whenever scheduled | 5-minute pitch: architecture + what already runs |
| R22 | Terraform | bonus | +3 | P3 | 7 | Terraform with modules for RG, AKS, ACR, Postgres |
| R23 | API gateway | bonus | +8 | P2 | 3 | Envoy Gateway: routing, TLS, JWT auth, rate limiting |
| R24 | IAM, OAuth2, OIDC | bonus | +4 | P2 | 3 | Keycloak realm, login in UI (OIDC + PKCE), roles |

**Running total, to see when you're safe:**

- Mandatory only (R1, R2, R3, R4, R8, R15) = **24 points**. Not enough.
- \+ P1 (R5, R6, R7, R9, R11, R14) = 24 + 29 = **53 points**. **You've crossed the 50 % threshold.** This is reachable by the end of Phase 4.
- \+ P2 (R13, R18, R19, R20) = **77 points**, plus bonuses R23 + R24 = +12.
- \+ P3 (R10, R12, R16, R17) = **100 points**, plus R22 = +3.

So the plan: **reach 53 points early with a solid base, then climb.** Don't start R12 (event sourcing) before the basics are deployed and working.

### 2.3 Scope control for the product itself

The project plan proposes 6 services. That's fine (more services = more to show), but build them in waves:

- **Wave 1 (MVP, the minimum 4):** `catalog`, `profiles`, `weather`, `plans` (manual planning, no AI yet).
- **Wave 2:** `ai-advisor` (the project's main selling point; it makes Kafka meaningful).
- **Wave 3:** `groups` (sharing). If time runs out, keep it minimal: invite a friend to a trip and accept/decline.

Product features to **postpone or drop** without hurting the grade: chat, forum, date voting, weather-change notifications, mobile-optimized UI, Slovenia-wide trail coverage. Start with **20 to 50 hand-picked trails** (seed data) rather than a full import pipeline.

**Suggested ownership split** (adjust as you like, but each person should own ≥ 2 services end to end: code, DB, Helm chart, pipeline, report section):

| Person A | Person B |
|---|---|
| `catalog` (PostGIS, GraphQL, trail import) | `profiles` |
| `weather` (external API, gRPC server) | `plans` (event sourcing, CQRS, Kafka producer) |
| `ai-advisor` (LLM, Kafka consumer) | `groups` (multitenancy) |
| Platform: gateway, TLS, Keycloak, Terraform | Platform: Kafka, observability, CI/CD templates |
| UI pages: trail search, trail detail/map | UI pages: profile, planner, groups |

---

## 3. Key technical decisions (and suggested changes to the original plan)

### 3.1 The stack

| Concern | Choice | Why |
|---|---|---|
| Backend language/framework | **Python 3.12+ / FastAPI** | In the project plan; simple; auto-generates OpenAPI docs (R5 for free); same as the demo app |
| Python tooling | **uv** (package manager), **ruff** (lint/format), **pytest** | uv is fast and replaces pip/venv/pip-tools in one tool |
| DB access | **SQLAlchemy 2** + **Alembic** (migrations), **psycopg 3** driver, **GeoAlchemy2** for PostGIS | Industry standard; migrations version your schema like git versions code |
| Database | **PostgreSQL** (+ **PostGIS** for catalog) | In the project plan; Azure has a managed version |
| Frontend | **React + Vite + TypeScript** | Most tutorials and examples, and AI assistants are very good at it. Vite = fast dev server and build |
| Map | **Leaflet** via `react-leaflet`, OpenStreetMap tiles | In the project plan |
| Login in UI | `react-oidc-context` (+ `oidc-client-ts`) | Standard OIDC Authorization Code + PKCE flow against Keycloak |
| Containers | **Docker**, images in **Azure Container Registry (ACR)** | In the project plan; AKS can pull from ACR without passwords (`--attach-acr`) |
| Orchestration | **AKS** (cloud), **kind** (local Kubernetes in Docker) | AKS is already set up from the gist |
| Packaging/deploy | **Helm** (one chart per service) | R7 |
| CI/CD | **GitHub Actions**, OIDC login to Azure (no stored passwords) | R6; same approach as the demo |
| API gateway | **Envoy Gateway** (Kubernetes Gateway API) | R23; see 3.2 |
| TLS certificates | **cert-manager** + Let's Encrypt, hostname from an **Azure DNS label** | Free, automatic HTTPS |
| Identity | **Keycloak** on AKS | R24; in the project plan; Entra ID pages are often blocked for student accounts |
| Messaging | **Apache Kafka** via **Strimzi** operator (KRaft mode, 1 broker) | R18; in the project plan |
| Python Kafka client | **FastStream** (on top of aiokafka) | Very little boilerplate, Pydantic messages, generates AsyncAPI docs |
| Metrics | **kube-prometheus-stack** (Prometheus + Grafana), `prometheus-fastapi-instrumentator` | R20 |
| Logs | **Fluent Bit → Loki → Grafana** (+ Grafana alert rules) | R19; Loki is much lighter than Elasticsearch |
| Fault tolerance | **tenacity** (retry), a circuit breaker (`pybreaker` or a small own class), `httpx` timeouts | R13 |
| GraphQL / gRPC | **Strawberry** (GraphQL on FastAPI), **grpcio** | R17 |
| Serverless | **Azure Functions** (Python, Flex Consumption plan) | R16 |
| LLM | Model via **Microsoft Foundry** | In the project plan; R9 (API key authentication) |
| IaC | **Terraform** (`azurerm` provider) | R22 |

### 3.2 Suggested changes to `nacrt_projekta.pdf`, with reasons

Plans change; just explain the changes in the report ("design decisions and why we changed them" reads as maturity, not failure). **Confirm bigger changes with the assistant.**

1. **Azure API Management → an in-cluster gateway (Envoy Gateway).**
   APIM's cheap tier (Consumption) sits *outside* the cluster, so your services would need to be publicly reachable anyway and you'd have to stop people bypassing APIM. The Developer tier costs roughly half of your yearly credit per month. An in-cluster gateway is free, runs the same locally on kind, and ticks every R23 bullet: L7 routing by path, TLS termination, JWT authentication/authorization, rate limiting.
   *Alternative:* Traefik or Kong (both named in the requirements). Envoy Gateway is recommended because JWT validation against Keycloak is a few lines of YAML (it just points at Keycloak's public keys URL).
   Note: the popular `ingress-nginx` controller has been retired by the Kubernetes project. Don't build on it.

2. **Dev, test and prod all in Azure → dev locally, prod in Azure.**
   R7 requires *parametrized* dev and prod configurations, not that both run in the cloud. Running 3 copies of everything on AKS would triple cost and won't fit on student-sized nodes. Plan:
   - `dev` = your laptop: Docker Compose for quick coding, and a **kind** cluster with `values-dev.yaml` to test the Helm charts.
   - `prod` = AKS namespace `prod` with `values-prod.yaml`, deployed by CI/CD on merge to `main`.
   - (Optional) `staging` namespace on AKS if you have spare resources.

3. **Azure Monitor / Application Insights → Prometheus + Grafana + Loki in the cluster.**
   The requirements name Prometheus/Grafana and ELK/Fluentd. Azure log ingestion is billed per GB and can quietly eat credit. Self-hosted is free and it's exactly what the requirements describe.

4. **Azure Key Vault → optional, later.**
   Kubernetes Secrets (created from GitHub Secrets by the pipeline, or once by hand) are enough for R14. Key Vault via the AKS "Secrets Store CSI driver" add-on is a nice upgrade in Phase 7 if time allows.

5. **Six services at once → 4 + 1 + 1 in waves** (section 2.3).

6. **Avoid Bitnami Helm charts/images.** In 2025 Bitnami moved most of its free images behind a paid offering, and many old tutorials still use them. Use official images (`postgres`, `postgis/postgis`, `quay.io/keycloak/keycloak`) and official operators/charts (Strimzi, prometheus-community, grafana, fluent).

### 3.3 Things from the project plan that are good and should stay

- Database-per-service on **one** managed PostgreSQL server (separate DBs, separate users, no shared tables). Cheap and correct.
- Async AI planning: `POST` returns **202 Accepted** + task id; the UI polls status. A textbook async pattern you can explain well.
- Transactional outbox, idempotent consumers, dead-letter topic. Advanced, but they're the right answer for R13/R18 and great Q&A material. Do them in Phase 4 once basic Kafka works.
- "The LLM never invents trail geometry; suggestions are validated in code." Excellent point for the report.

---

## 4. Tools and accounts

### 4.1 What to install

From the course setup gist you should already have `git`, Docker (Docker Desktop), `az` (Azure CLI), `kubectl` and an IDE (VS Code). Also install the GitHub CLI (`gh`, https://cli.github.com/) and the tools below. Commands are for Linux/Ubuntu; on Windows, run them inside WSL2 (Ubuntu) or use the `winget` equivalents.

Tip: keep the code in a folder **without spaces in the path**, on the native filesystem (in WSL2: inside the Linux home, e.g. `~/rso`, not under `/mnt/c`). On Windows-mounted drives `npm install` and Docker builds are very slow and symlinks break.

```bash
# uv: Python project/package manager (also installs Python versions for you)
curl -LsSf https://astral.sh/uv/install.sh | sh
uv python install 3.12          # use 3.12 or 3.13 for the services; 3.14 may lack wheels for some libs

# Node.js (for the React UI) via nvm; use the current LTS version
curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/master/install.sh | bash
# open a new terminal, then:
nvm install --lts
node --version && npm --version

# Helm (follow https://helm.sh/docs/intro/install/ ; the official script works)
# kind (local Kubernetes in Docker): https://kind.sigs.k8s.io/docs/user/quick-start/#installation
# k9s (optional, a terminal UI for Kubernetes; very helpful for beginners): https://k9scli.io/
# Terraform (later, Phase 7): https://developer.hashicorp.com/terraform/install

# Make sure you can use docker without sudo
sudo usermod -aG docker $USER   # then log out and back in
```

VS Code extensions: Python, Pylance, Ruff, ESLint, Docker, Kubernetes, YAML, GitLens, (later) HashiCorp Terraform, vscode-proto3.

Useful CLI helpers: `jq` (JSON in the terminal), `httpie` or `curl` for testing APIs, `hey` or `k6` for load tests.

### 4.2 Accounts checklist

- [ ] GitHub accounts for both of you; one **GitHub organization** (free plan) with both as owners.
- [ ] Azure for Students subscription (done per the gist). Note: **each** of you has $100. Resources live in one subscription (the "cloud owner"); the second subscription is a reserve (e.g. host the LLM resource or the Function there if credit gets low).
- [ ] Docker Hub account (from the gist; optional if you use ACR).
- [ ] (Phase 4) Access to a model in Microsoft Foundry (section 7.8).

---

## 5. Repository organization and file structure

### 5.1 Polyrepo in a GitHub organization

The gist's homework and the project plan both say **one public repository per microservice inside an organization**. Keep that, and add one repo for shared infrastructure and docs.

```
GitHub organization:  rso-<team-name>          (e.g. rso-pohodi)
├── .github               → org profile README: overview, links, shared docs (like the demo)
├── hiking-catalog        → Katalog poti
├── hiking-profiles       → Profili in aktivnosti
├── hiking-plans          → Načrti izletov
├── hiking-ai-advisor     → AI svetovalec
├── hiking-weather        → Vremenska storitev
├── hiking-groups         → Skupine in deljenje
├── hiking-ui             → Spletni vmesnik (React)
├── hiking-gpx-function   → Azure Function (serverless GPX export)
└── hiking-platform       → shared infra: local compose, gateway, Keycloak, Kafka,
                            observability, Terraform, contracts, docs, report
```

Why public: on the GitHub Free plan, **organization secrets only reach public repositories** (the demo README documents this trap). Never commit secrets, and public is fine.

### 5.2 Local workspace layout

Clone all repos side by side into one (non-git) folder:

```
~/rso/                         ← workspace folder, NOT a git repo
├── hiking-catalog/
├── hiking-profiles/
├── hiking-plans/
├── hiking-ai-advisor/
├── hiking-weather/
├── hiking-groups/
├── hiking-ui/
├── hiking-gpx-function/
└── hiking-platform/
```

`hiking-platform/local/docker-compose.yml` builds sibling folders (`../../hiking-catalog`), so the whole system starts with one command.

A handy script `hiking-platform/scripts/clone-all.sh` that clones every repo makes setting up a new machine a one-liner.

### 5.3 Structure of one backend microservice (e.g. `hiking-catalog`)

Based on the demo's clean architecture, with an `app/` package, separate tests and migrations:

```
hiking-catalog/
├── app/
│   ├── __init__.py
│   ├── main.py                 # composition root: load Settings, build adapters, wire use cases, create FastAPI app
│   ├── config.py               # Settings class (pydantic-settings): EVERY config parameter in one place
│   ├── domain/                 # pure business logic, no framework imports
│   │   ├── entities.py         #   Trail, Difficulty, ...
│   │   ├── errors.py           #   TrailNotFound, ...
│   │   └── ports.py            #   TrailRepository, EventPublisher (abstract classes)
│   ├── usecases/               # one file per action
│   │   ├── search_trails.py
│   │   ├── get_trail.py
│   │   └── import_trails.py
│   ├── adapters/               # implementations of the ports
│   │   ├── db/
│   │   │   ├── models.py       #   SQLAlchemy tables
│   │   │   ├── session.py      #   engine / session factory
│   │   │   └── repository.py   #   PostgresTrailRepository
│   │   ├── messaging/
│   │   │   └── kafka.py        #   KafkaEventPublisher (+ outbox relay)
│   │   └── memory.py           #   InMemoryTrailRepository (tests, quick local runs)
│   └── web/                    # HTTP layer only
│       ├── routes.py           #   /trails endpoints
│       ├── schemas.py          #   Pydantic request/response models (these become the OpenAPI docs)
│       ├── graphql.py          #   Strawberry schema (R17)
│       ├── health.py           #   /health/live, /health/ready (R11)
│       └── errors.py           #   domain error → HTTP status mapping
├── migrations/                 # Alembic: env.py + versions/
├── seed/                       # seed data, e.g. trails.geojson
├── tests/
│   ├── unit/                   # use cases with fakes (fast, no DB)
│   └── integration/            # API + real Postgres (optional, docker)
├── helm/
│   ├── Chart.yaml
│   ├── values.yaml             # defaults
│   ├── values-dev.yaml         # kind / local
│   ├── values-prod.yaml        # AKS
│   ├── files/                  # e.g. app.yaml config file → ConfigMap
│   └── templates/              # deployment, service, configmap, secret, postgres (dev only), migration job, servicemonitor
├── .github/workflows/ci-cd.yml
├── Dockerfile
├── .dockerignore
├── pyproject.toml              # dependencies (uv) + ruff + pytest config
├── uv.lock                     # exact versions (commit it!)
├── alembic.ini
├── .env.example                # documented example config for local runs (never commit the real .env)
├── .gitignore
└── README.md                   # what it does, API summary, how to run/test/deploy, config table
```

All services use **the same layout**. Once you know one, you know all. Build the first one carefully as the **template**, then copy it for the others.

### 5.4 Structure of the UI (`hiking-ui`)

```
hiking-ui/
├── src/
│   ├── main.tsx                # entry point
│   ├── App.tsx                 # routes (react-router) + layout (nav bar)
│   ├── config.ts               # runtime config (API base, Keycloak URL), read from /config.js
│   ├── auth/                   # OIDC setup (react-oidc-context), ProtectedRoute
│   ├── api/                    # one file per backend service + a shared fetch wrapper adding the token
│   │   ├── http.ts
│   │   ├── catalog.ts
│   │   ├── plans.ts
│   │   └── ...
│   ├── pages/                  # one component per page (each is a "podstran")
│   │   ├── TrailsPage.tsx      #   search + filters + map + list
│   │   ├── TrailDetailPage.tsx #   map, elevation profile, weather, save/complete, GPX
│   │   ├── PlannerPage.tsx     #   manual + AI planning, task status polling
│   │   ├── ProfilePage.tsx     #   fitness, gear, preferences, completed hikes
│   │   └── GroupsPage.tsx      #   friends, groups, invitations
│   ├── components/             # reusable pieces: TrailMap, TrailCard, FilterPanel, ElevationChart
│   └── types/                  # TypeScript types matching the API schemas
├── public/
│   └── config.js               # overwritten in K8s by a ConfigMap (same image, different config)
├── nginx.conf                  # serve SPA, fallback to index.html for client-side routes
├── Dockerfile                  # multi-stage: node (npm ci && npm run build) → nginx (serve dist/)
├── helm/ (values-dev.yaml, values-prod.yaml, templates/)
├── .github/workflows/ci-cd.yml
├── package.json, package-lock.json, vite.config.ts, tsconfig.json, eslint.config.js
└── README.md
```

Tip: `vite.config.ts` gets a dev **proxy** so `fetch('/api/catalog/trails')` during `npm run dev` goes to `http://localhost:8001/trails`. Same-origin calls, no CORS headaches.

### 5.5 Structure of `hiking-platform`

```
hiking-platform/
├── local/
│   ├── docker-compose.yml      # all services + Postgres (6 DBs) + Kafka + Keycloak, for laptop dev
│   ├── postgres-init/          # SQL creating one DB + one user per service
│   └── .env.example
├── kind/
│   └── kind-config.yaml        # local K8s cluster definition
├── k8s/                        # cluster-wide components (installed once, not per service)
│   ├── namespaces.yaml
│   ├── gateway/                # EnvoyProxy, GatewayClass, Gateway, HTTPRoutes, SecurityPolicy (JWT), rate limit
│   ├── cert-manager/           # ClusterIssuer for Let's Encrypt
│   ├── keycloak/               # Deployment/Service + realm-export.json (reproducible realm, users, roles, clients)
│   ├── kafka/                  # Strimzi Kafka + KafkaNodePool + KafkaTopic objects
│   └── observability/          # values for kube-prometheus-stack, loki, fluent-bit; dashboards; alert rules
├── contracts/                  # the "API between services", single source of truth
│   ├── proto/weather.proto     # gRPC contract (copied into weather + plans)
│   └── events/                 # JSON schemas / AsyncAPI for every Kafka message
├── terraform/                  # Phase 7 (R22)
│   ├── modules/{aks,acr,postgres}/
│   └── envs/prod/
├── scripts/                    # clone-all.sh, kind-up.sh, bootstrap-cluster.sh, create-db-secrets.sh
├── docs/
│   ├── architecture.md         # diagrams + service responsibilities
│   ├── adr/                    # Architecture Decision Records: 001-envoy-gateway-instead-of-apim.md, ...
│   ├── config-reference.md     # every config parameter of every service (R14)
│   ├── events.md               # topics, message types, producers/consumers (R18)
│   ├── runbook.md              # how to deploy, start/stop cluster, common errors
│   └── requirements-matrix.md  # requirement → where implemented → how to demo (section 9)
├── report/                     # technical report source (LaTeX or Markdown)
└── README.md
```

### 5.6 Branching strategy (R1)

- `main`: production. Protected: changes only via pull request; **merging to `main` deploys to AKS** (`prod`).
- `dev`: integration branch. CI runs tests and builds on every push. Deploy it locally/kind.
- Feature branches: `feat/<short-name>`, `fix/<short-name>`, branched from `dev`, merged into `dev` by PR (the other person reviews; it's also how you learn each other's code for the defense).
- Release: PR `dev` → `main` when a set of features works.
- Commit messages: [Conventional Commits](https://www.conventionalcommits.org/) style (`feat(catalog): add distance filter`), short and descriptive.

### 5.7 Conventions to agree on day 1

| Topic | Convention |
|---|---|
| Container port | every backend listens on **8000** inside its container (gRPC on **50051**) |
| Local ports (compose) | catalog 8001, profiles 8002, plans 8003, ai-advisor 8004, weather 8005, groups 8006, UI 5173 (`npm run dev`, Vite) / 8090 (Compose, nginx), Keycloak 8080, Kafka 9092, Postgres 5432 |
| K8s Service names | `catalog`, `profiles`, `plans`, `ai-advisor`, `weather`, `groups`, `ui` (stable names, same namespace) |
| Public paths | `/api/<service>/...` at the gateway, which strips the prefix (service sees `/trails`) |
| Health | `GET /health/live`, `GET /health/ready` |
| Metrics | `GET /metrics` |
| API docs | `GET /docs` (Swagger UI), `GET /openapi.json` |
| JSON field naming | `camelCase` in JSON (Pydantic alias generator), `snake_case` in Python |
| IDs | UUIDs for user-created entities |
| Times | ISO-8601 UTC in APIs (`2027-01-10T07:30:00Z`) |
| Logs | JSON to stdout with `service`, `level`, `request_id`, `user_id`, `space_id` |
| Kafka topics | `<owner>.commands`, `<owner>.events`, `<topic>.dlq` |
| Env var names | `UPPER_SNAKE_CASE`, documented in each README |

---

## 6. The phases, step by step

Overview:

| Phase | Goal | Requirements ticked | Points after |
|---|---|---|---|
| 0 | Setup: accounts, org, repos, conventions, cost guardrails | R1 (start) | |
| 1 | **Walking skeleton**: ONE service + DB + UI page, locally → kind → AKS via CI/CD | R1, R6, R7, R8 (basic) | |
| 2 | Core services (catalog, profiles, weather, plans), real UI, docs, health, config | R2, R3, R4, R5, R11, R14, R15 | |
| 3 | Gateway, HTTPS, Keycloak login, managed Postgres in prod | R8 (final), R23, R24 | |
| 4 | Kafka, ai-advisor with LLM, fault tolerance | R9, R13, R18 | ≥ 53 (passed) |
| 5 | Logging, metrics, alerts | R19, R20 | ~77 |
| 6 | Event sourcing/CQRS, multitenancy, GraphQL/gRPC, serverless, groups | R10, R12, R16, R17 | ~100 |
| 7 | Terraform, hardening, report, presentation | R22, R4 (final) | |

---

### Phase 0: Setup and foundations (1 to 2 days)

**Big picture:** before any code, get the "workshop" ready: tools installed, accounts connected, empty repos created, rules agreed. Doing this properly avoids days of "it works on my machine" later.

**Connect the dots:** the gist got you an Azure subscription and an AKS cluster. Now you connect GitHub to that world and agree how you'll work together.

**Steps:**

1. **Verify the Azure starting point** (from the gist):
   ```bash
   az login
   az account show -o table                       # the Azure for Students subscription
   az aks list -o table                           # rso-cluster in rso-rg?
   az aks show -g rso-rg -n rso-cluster --query "{state:powerState.code, k8s:kubernetesVersion, nodes:agentPoolProfiles[].{size:vmSize,count:count}}"
   az aks get-credentials -g rso-rg -n rso-cluster
   kubectl get nodes                              # nodes Ready?
   ```
   Write down: region, node VM size, node count. Check your vCPU quota (section 7.2): you'll probably want 2 nodes or a bigger node later.
2. **Set cost guardrails now** (section 7.1): create a budget with alerts at $25/$50/$75. Stop the cluster when not working.
3. **Create the GitHub organization** (one person) and invite the other as **Owner** (section 8.1).
4. **Create the repos** (empty, public, with README): start with `hiking-platform`, `hiking-catalog`, `hiking-ui`, and the `.github` profile repo. Create the others when you start them.
5. **Install local tools** (section 4.1) and create `~/rso/`. Clone the repos there.
6. **Agree on conventions** (section 5.7) and write them into `hiking-platform/README.md`.
7. **Set up branch protection** on `main` (section 8.3) and create a `dev` branch in each repo.
8. **Pick a communication channel** (Slack/Discord) and a task board (GitHub Projects on the org, with a column per phase).
9. **Read the demo app** (`github.com/Cloud-Computing-FRI`): open `delivery-app-orders` and trace a request from `web/api.py` → `usecases/create_order.py` → `adapters/`. Then read its `helm/` and `.github/workflows/ci-cd.yml`. You'll reuse these patterns heavily.

**Done when:** both of you can `kubectl get nodes` against AKS, push to the org's repos, and the conventions are written down.

**For the report:** team organization, branching strategy, tool choices (R1).

---

### Phase 1: The walking skeleton (about 1 week; the most important phase)

**Big picture:** build the thinnest possible version of the *whole pipeline*: one service (`catalog`) with a real database, one UI page that shows its data, packaged in containers, running locally, then on a local Kubernetes cluster with Helm, then on AKS, deployed automatically by GitHub Actions on push to `main`. The product does almost nothing yet (it lists trails), but **every layer exists and is connected**.

**Connect the dots:** every later feature is "add code to a service and push". If this pipeline works, each later service is mostly copy-paste of this template. If you skip it and build everything first, you'll face 50 errors at once in a system you don't understand. This phase is where you learn 70 % of the course.

#### Step 1.1: A FastAPI service running locally

```bash
cd ~/rso/hiking-catalog
uv init --app --no-package --python 3.12   # --no-package: flat layout (app/ at repo root), no src/, no build system
uv add fastapi "uvicorn[standard]" pydantic-settings
uv add --dev pytest ruff httpx
```

Create `app/main.py` with a `FastAPI()` app, `GET /health/live` returning `{"status": "ok"}` and `GET /trails` returning a hard-coded list of 3 trails. Run:

```bash
uv run uvicorn app.main:app --reload --port 8001
# open http://localhost:8001/docs : the Swagger UI FastAPI generates for you (R5 starts here)
curl http://localhost:8001/trails
```

**Understand:** what `uvicorn` is (the HTTP server that runs your FastAPI app), what `--reload` does, what you see at `/docs` and where it comes from (your Pydantic models and route signatures).

#### Step 1.2: Clean architecture + first unit test

Move the hard-coded trails into `InMemoryTrailRepository` (adapter) behind a `TrailRepository` port; add a `SearchTrails` use case with a filter (e.g. max length); the route calls the use case. Write `tests/unit/test_search_trails.py` and run `uv run pytest`. Run `uv run ruff check . && uv run ruff format .`.

#### Step 1.3: A real database

```bash
docker run -d --name catalog-db -e POSTGRES_USER=catalog -e POSTGRES_PASSWORD=catalog \
  -e POSTGRES_DB=catalog -p 5432:5432 postgis/postgis:16-3.5
uv add sqlalchemy "psycopg[binary]" alembic geoalchemy2
uv run alembic init migrations
```

- `app/config.py`: `Settings` with `database_url` read from env var `DATABASE_URL`.
- `adapters/db/models.py`: `trails` table (id, name, region, length_km, ascent_m, descent_m, difficulty, duration_min, start point, track geometry, source, source_id, updated_at).
- First migration (`alembic revision --autogenerate -m "create trails"` then **read the generated file**), apply with `alembic upgrade head`. Enable PostGIS in the migration: `CREATE EXTENSION IF NOT EXISTS postgis`.
- Seed script loading 5 to 10 trails from `seed/trails.geojson` (draw/export a few real ones, or take tracks from OpenStreetMap; record the source and licence).
- `PostgresTrailRepository` implements the port; `main.py` picks Postgres when `DATABASE_URL` is set, in-memory otherwise (like the demo).

#### Step 1.4: Containerize

Write a `Dockerfile` (an AI assistant can draft it, but make sure you can explain every line):

```dockerfile
FROM python:3.12-slim
COPY --from=ghcr.io/astral-sh/uv:<pinned-version> /uv /usr/local/bin/uv
WORKDIR /app
COPY pyproject.toml uv.lock ./
RUN uv sync --frozen --no-dev --no-install-project      # install deps first: Docker layer caching
COPY app ./app
COPY migrations ./migrations
COPY alembic.ini ./
ENV PATH="/app/.venv/bin:$PATH"
USER 10001                                               # don't run as root
EXPOSE 8000
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
```

```bash
docker build -t hiking-catalog:dev .
docker run --rm -p 8001:8000 -e DATABASE_URL=postgresql+psycopg://catalog:catalog@host.docker.internal:5432/catalog \
  --add-host=host.docker.internal:host-gateway hiking-catalog:dev
```

Add a `.dockerignore` (`.venv`, `__pycache__`, `.git`, `tests`, `.env`).

#### Step 1.5: Docker Compose for local dev

In `hiking-platform/local/docker-compose.yml`: a `postgres` service (PostGIS image, init script creating DB `catalog` with user `catalog`) and a `catalog` service built from `../../hiking-catalog`, with `DATABASE_URL` pointing at `postgres`. `docker compose up --build`. Notice: inside compose, services reach each other **by service name** (`postgres:5432`), exactly like K8s Services later.

#### Step 1.6: Minimal UI

```bash
cd ~/rso/hiking-ui
npm create vite@latest . -- --template react-ts
npm install
npm install react-router-dom leaflet react-leaflet
npm install -D @types/leaflet
npm run dev
```

- Add a Vite proxy: `/api/catalog` → `http://localhost:8001` (rewrite prefix away).
- One page: fetch `/api/catalog/trails`, show a list and the start points on a Leaflet map.
- Production Dockerfile: multi-stage (`node` image runs `npm ci && npm run build`; `nginx` image serves `dist/`), with an nginx config that proxies `/api/catalog/` to `http://catalog:8000/` (this proxy is temporary; the gateway replaces it in Phase 3) and falls back to `index.html` for client-side routes.

#### Step 1.7: Local Kubernetes with kind + Helm

```bash
kind create cluster --name rso --config ~/rso/hiking-platform/kind/kind-config.yaml
kubectl cluster-info --context kind-rso
```

- Create `hiking-catalog/helm/` (start from the demo's chart: `Chart.yaml`, `values*.yaml`, `templates/` for Deployment, Service, Secret, in-cluster Postgres for dev).
- Add an **initContainer** (or a Helm hook Job) that runs `alembic upgrade head` before the app starts.
- `values-dev.yaml`: in-cluster Postgres enabled, 1 replica, `imagePullPolicy: Never`/`IfNotPresent`, debug logging.
- `values-prod.yaml`: in-cluster Postgres disabled, DB URL from an existing Secret, 2 replicas, resource requests/limits.

```bash
docker build -t hiking-catalog:dev ~/rso/hiking-catalog
kind load docker-image hiking-catalog:dev --name rso       # kind can't see your local images otherwise
helm lint ~/rso/hiking-catalog/helm
helm upgrade --install catalog ~/rso/hiking-catalog/helm -f ~/rso/hiking-catalog/helm/values-dev.yaml -n dev --create-namespace
kubectl -n dev get pods -w
kubectl -n dev port-forward svc/catalog 8001:8000
```

Do the same for the UI chart. **Understand:** what each template renders to (`helm template ...` prints the final YAML), what a Service selector is, why the pod is `Running` but maybe not `Ready`.

#### Step 1.8: To the cloud with CI/CD (details in sections 7 and 8)

1. **Azure (once):** create ACR and attach it to AKS (7.3); create a managed identity for GitHub Actions with federated credentials and roles (7.4).
2. **GitHub (once):** set org secrets (8.4), create a `prod` environment in each repo (8.5).
3. **Workflow** `.github/workflows/ci-cd.yml` in `hiking-catalog` (skeleton in 9.6):
   - on PR / push to `dev`: lint + test + `helm lint`
   - on push to `main`: test → build image tagged with the commit SHA → push to ACR → `helm upgrade --install` into namespace `prod` with `values-prod.yaml` and `--set image.tag=<sha>`
4. **Prod database (temporary):** until Phase 3, it's fine to keep in-cluster Postgres in prod too (set `postgresql.enabled: true` in prod values for now) so the pipeline can be tested independently. Phase 3 moves prod to Azure Database for PostgreSQL.
5. **Make it public (temporary):** set the UI Service to `type: LoadBalancer` in `values-prod.yaml` and find the IP with `kubectl -n prod get svc ui`. Phase 3 replaces this with the gateway.
6. Merge `dev` → `main`, watch the Actions tab, then open `http://<EXTERNAL-IP>`: your trail list, served from Azure.

**Done when:**
- [ ] `docker compose up` runs catalog + DB + (optionally) UI locally
- [ ] `helm upgrade --install` works on kind with `values-dev.yaml`
- [ ] a push to `main` automatically deploys to AKS, and the UI is reachable on a public IP
- [ ] you can explain every file in `hiking-catalog` and every step of the pipeline

**For the report:** CI/CD pipeline diagram and stages (R6); Helm chart structure and the dev vs prod differences (R7); deployment architecture on AKS (R8).

**If you have the midterm presentation soon, this is exactly what to show:** the architecture plan (section 1.3) + a live push-to-deploy.

---

### Phase 2: Core services and a real UI (about 1.5 weeks)

**Big picture:** clone the template into `profiles`, `weather` and `plans`, give each its real features and its own DB, make them talk to each other via REST, and build the UI pages. Along the way add the "cheap" requirements every service needs anyway: API docs, health checks, configuration management.

**Connect the dots:** Phase 1 gave you a reusable template (code layout, Dockerfile, chart, pipeline). Now each new service is: copy the template → rename → write domain + use cases + routes → add to compose → push. The interesting new thing is **service-to-service calls**: one service is now a *client* of another, which is where failures start to matter (handled in Phase 4).

#### Step 2.1: Build the services (one person per service, in parallel)

| Service | Minimal features for Phase 2 |
|---|---|
| `catalog` | filters: region, distance from a point (`ST_DWithin`), length, ascent, difficulty, duration; trail detail with GeoJSON geometry + elevation profile; `GET /trails/{id}/geojson`; admin import endpoint (idempotent upsert by `source` + `source_id`, as the project plan says) |
| `profiles` | profile (fitness level, experience, preferences, gear list), wishlist, completed hikes log (date, actual duration); `GET /me/...` endpoints (user id from a header for now; from the JWT in Phase 3) |
| `weather` | `GET /forecast?lat=..&lon=..&date=..` calling **Open-Meteo**, cache results in its DB with a TTL, return forecast time + source + "not available" for dates too far ahead |
| `plans` | CRUD for trips: days, stages (trail ids), breaks, start times; calls `catalog` (trail details) and `weather` (forecast per stage) over REST; validates daily max walking time |

Each service: own DB (`profiles`, `weather`, `plans`), own Alembic migrations, seed data where useful (R3 requires some tables and data).

Service-to-service calls go through an **adapter** (`HttpTrailGateway` in `plans/adapters/http/`) that uses `httpx` with a **timeout** and translates errors into domain errors (exactly like the demo's `gateways.py`). The base URL comes from config (`CATALOG_URL=http://catalog:8000`).

#### Step 2.2: Health checks (R11)

- `GET /health/live`: "the process is alive" (no dependency checks, otherwise a DB blip would restart all pods).
- `GET /health/ready`: "I can serve traffic": checks the DB connection (`SELECT 1`) and other critical dependencies; returns `503` with details if not.
- In the Helm Deployment template: `livenessProbe` → `/health/live`, `readinessProbe` → `/health/ready`, and a `startupProbe` for slow starts.
- **Demo:** stop the DB → the pod becomes `0/1 Ready` → traffic stops going to it → DB back → Ready again. `kubectl describe pod` shows probe failures.

#### Step 2.3: Configuration management (R14)

- One `Settings` class per service (`app/config.py`) reading: defaults → `/config/app.yaml` (mounted from a ConfigMap rendered from `helm/files/app.yaml`) → environment variables → secrets (`DATABASE_URL`, API keys, from Kubernetes Secrets).
- Feature flags, e.g. `FEATURE_AI_PLANNER`, `FEATURE_WEATHER_IN_SEARCH`, exposed by a `GET /config/features` endpoint that the UI reads to hide/show features.
- Log level, timeouts, retry counts, cache TTL, URLs of other services: all config, none hard-coded.
- Write `hiking-platform/docs/config-reference.md`: for every service, a table of parameter / purpose / default / example / source (R14 explicitly requires this).
- **Demo:** change `LOG_LEVEL` or a feature flag in the ConfigMap via `helm upgrade --set`, restart pods (`kubectl rollout restart`), behaviour changes without rebuilding the image.

#### Step 2.4: API documentation (R5)

FastAPI already generates OpenAPI at `/docs` and `/openapi.json`. To fully satisfy R5:

- Pydantic models with `Field(description=..., examples=[...])` for every request and response.
- Declare error responses on routes (`responses={404: {"model": ErrorResponse}}`) with a common `ErrorResponse` schema (`{"code": "TRAIL_NOT_FOUND", "message": "..."}`).
- Tags and summaries per endpoint; a short description per service in `FastAPI(title=..., description=..., version=...)`.
- Export `openapi.json` in CI as a build artifact (or commit it to `docs/api/`). Optionally expose the docs through the gateway (`/api/catalog/docs`; set FastAPI's `root_path` so the links work behind the prefix).
- Kafka messages: FastStream generates **AsyncAPI** docs; mention it in Phase 4.

#### Step 2.5: The UI (R15)

- Pages (each is a "podstran"; you need ≥ 2): **Trails** (filters + map + list), **Trail detail** (map with the track, elevation chart, weather, add to wishlist / mark completed, download GPX), **Planner** (build a trip from stages; Phase 4 adds "Ask AI"), **Profile** (fitness, gear, history).
- One `api/*.ts` file per service, one shared `http.ts` wrapper (adds base URL, JSON headers, later the auth token, unified error handling).
- Keep styling simple: plain CSS or one component library (e.g. Mantine). Don't spend days on design.
- **Runtime config**: the UI image must be the same in dev and prod. Load `/config.js` (written by a ConfigMap in K8s) containing e.g. the Keycloak URL; never bake environment-specific URLs into the build.

#### Step 2.6: Pipelines, charts and compose for every service

Copy the workflow and chart from `catalog`, adjust names/ports/values. Add every service + its DB to `docker-compose.yml`. Deploy to kind with dev values, then merge to `main`.

**Done when:**
- [ ] 4 services + UI run locally (compose) and in AKS (`prod`)
- [ ] each service has its own DB with tables + seed data; no service reads another's DB
- [ ] `/docs` documents all endpoints with examples and error models
- [ ] probes are configured and demonstrably work
- [ ] config reference table exists; one feature flag demonstrably toggles a feature
- [ ] UI has ≥ 2 pages talking to services via REST

**For the report:** service responsibilities + API overview (R2); data model per service and the database-per-service rule (R3); health check design (R11); config parameters table + sources + demo (R14); UI pages with screenshots (R15); API documentation approach (R5).

---

### Phase 3: Gateway, HTTPS, login and a managed database (about 1 week)

**Big picture:** replace the temporary "UI with a public IP" with a proper front door. The **API gateway** becomes the single public entry point: it terminates HTTPS, routes `/api/<service>` to the right service, rejects requests without a valid login token, and rate-limits. **Keycloak** handles users and login. Prod data moves to **Azure Database for PostgreSQL**.

**Connect the dots:** in Phase 2 your services trusted a fake user-id header and anyone could call them. Now identity becomes real: the user logs in at Keycloak (via the gateway at `/auth`), the UI attaches the token to every call, the gateway verifies it, and services use the verified user id for permission checks. Phase 6's multitenancy builds directly on this identity.

#### Step 3.1: Install the gateway and route traffic (R23)

1. Install Envoy Gateway with Helm (official instructions: gateway.envoyproxy.io → "Quickstart"; pin the chart version you install).
2. Create, in `hiking-platform/k8s/gateway/`:
   - an `EnvoyProxy` object that annotates the generated LoadBalancer Service with `service.beta.kubernetes.io/azure-dns-label-name: <unique-label>`. Azure then gives you a free hostname `<unique-label>.<region>.cloudapp.azure.com`;
   - a `GatewayClass` + `Gateway` (listener on port 80 first);
   - `HTTPRoute`s: `/` → `ui`, `/auth` → `keycloak`, `/api/catalog` → `catalog` (with a `URLRewrite` filter replacing the `/api/catalog` prefix with `/`), and so on for each service.
3. Switch the UI Service back to `ClusterIP` and remove the temporary nginx `/api` proxy from the UI image. Now only **one** public IP exists (student subscriptions are limited to about 3 public IPs per region, so this matters).
4. Repeat locally on kind (same YAML; on kind use `kubectl port-forward` to the gateway service, or install `cloud-provider-kind`).

#### Step 3.2: HTTPS (R23 TLS)

1. Install **cert-manager** (Helm), with Gateway API support enabled.
2. Create a `ClusterIssuer` for Let's Encrypt using the HTTP-01 challenge via your Gateway. Test with the Let's Encrypt **staging** issuer first (production has strict rate limits), then switch to production.
3. Add an HTTPS listener (port 443) for your hostname referencing the certificate Secret, and an HTTP → HTTPS redirect route.
4. Check: `curl -v https://<label>.<region>.cloudapp.azure.com/api/catalog/health/live` shows a valid certificate.

#### Step 3.3: Rate limiting (R23 "additional API management feature")

Add a `BackendTrafficPolicy` with a local rate limit (e.g. 20 requests/second per client IP on `/api/*`, stricter on `/api/ai`, because LLM calls cost money; a good argument for the report). Demo: `for i in $(seq 1 100); do curl -s -o /dev/null -w "%{http_code}\n" https://.../api/catalog/trails; done | sort | uniq -c` shows some `429`.

#### Step 3.4: Keycloak (R24)

1. Deploy Keycloak (official image `quay.io/keycloak/keycloak`, command `start`) with its own database (a `keycloak` database on the same Postgres server, its own user). Key settings: run behind a proxy (`KC_PROXY_HEADERS=xforwarded`, `KC_HTTP_ENABLED=true`), relative path `/auth`, hostname = your public URL + `/auth`, admin credentials from a Secret.
2. In the admin console create realm `hiking`:
   - client `hiking-ui`: public client, Standard flow (Authorization Code) + PKCE, valid redirect URIs `https://<host>/*`, `http://localhost:5173/*` (Vite dev) and `http://localhost:8090/*` (Compose), web origins likewise;
   - realm roles `user`, `admin`; default role `user`;
   - 3 to 4 test users (e.g. `ana`, `bor`, `cene`, admin `admin-demo`) for the demo.
3. **Export the realm to `k8s/keycloak/realm-export.json`** and import it at startup (`--import-realm`), so the setup is reproducible and versioned (strip secrets/passwords from the export).
4. Run Keycloak locally in compose too (same realm file) so dev login works offline.

#### Step 3.5: Login in the UI

- `react-oidc-context`: authority = `https://<host>/auth/realms/hiking`, client id `hiking-ui`, redirect URI = app origin.
- `http.ts` adds `Authorization: Bearer <access_token>` to API calls; a `ProtectedRoute` sends logged-out users to login; show the user's name (from the ID token / `userinfo`, the OIDC part of R24) and a logout button.
- Public pages (trail search) can work without login; personal pages (profile, plans) require it.

#### Step 3.6: JWT authentication and authorization at the gateway (R23, R24)

- `SecurityPolicy` with a JWT provider: issuer = your Keycloak realm URL, keys = Keycloak's JWKS endpoint (`.../realms/hiking/protocol/openid-connect/certs`). Attach it to the `/api/*` routes (exclude public ones like trail search and health).
- Forward selected claims to services as headers (`sub` → `X-User-Id`).
- Authorization rule: only tokens with role `admin` may call `POST /api/catalog/import` (a clean demo of authorization at the gateway).
- **Defense in depth:** services must still check *business* permissions ("is this your plan?") using the verified user id. Either trust the gateway's header and add a `NetworkPolicy` so only the gateway (and sibling services) can reach service pods, or validate the JWT again in each service with PyJWT + its JWKS client (a small shared `auth.py` copied into each service). The second is safer and easy to explain.

#### Step 3.7: Managed PostgreSQL for prod (R3, R8)

Follow section 7.5 (it mirrors the demo's "Prod database" steps):

1. Create **one** Flexible Server (Burstable B1ms), in the same region as AKS.
2. Allow-list the `POSTGIS` extension (server parameter `azure.extensions`).
3. Create one database **and one user per service** (`catalog`, `profiles`, `plans`, `weather`, later `ai`, `groups`, plus `keycloak`); grant each user rights only on its own DB. This is the strict database-per-service from the project plan.
4. Firewall: allow the AKS outbound IP.
5. Create Kubernetes Secrets `db-<service>` in namespace `prod` holding `DATABASE_URL` (with `sslmode=require`), set `postgresql.enabled: false` + `existingSecret` in `values-prod.yaml`.
6. Migrations run automatically via the initContainer; seed data via a one-off Job or an idempotent seed step.

**Done when:**
- [ ] the app is reachable at `https://<label>.<region>.cloudapp.azure.com` with a valid certificate
- [ ] only the gateway has a public IP; services are `ClusterIP`
- [ ] login/logout works; API calls without a token get `401`; non-admin import gets `403`; flooding gets `429`
- [ ] prod services use Azure PostgreSQL, one DB + one user each

**For the report:** gateway design (routing table, TLS, auth, rate limit) with a diagram (R23); identity design: realm, clients, roles, the Authorization Code + PKCE flow as a sequence diagram (R24); prod database setup and isolation (R3); public deployment (R8). Write an ADR on "Envoy Gateway instead of Azure API Management".

---

### Phase 4: Messaging, the AI planner and fault tolerance (about 1.5 weeks)

**Big picture:** add asynchronous communication with **Kafka**. First a simple event (`TrailUpdated`), then the project's showcase: the **AI planning flow** (`PreparePlan` → `PlanPrepared`/`PlanFailed`). Then make inter-service calls resilient (timeouts, retries, circuit breakers, fallbacks). After this phase you've passed the 50 % threshold.

**Connect the dots:** in Phase 2 services called each other synchronously, so a slow or dead dependency made the caller slow or broken. AI planning takes many seconds, so a synchronous call is the wrong tool: the user would wait and requests would time out. Kafka decouples it: `plans` records the request, returns `202` immediately, and continues when `ai-advisor` publishes the result. The resilience patterns protect the remaining synchronous calls.

**Capacity check first:** `kubectl top nodes`. Kafka + Keycloak + monitoring need more room. Scale the node pool to 2 nodes or move to a bigger VM size if your quota allows (section 7.2), and give every pod modest `resources.requests`.

#### Step 4.1: Kafka locally + the first event (R18)

1. Add Kafka to `docker-compose.yml` (official `apache/kafka` image runs a single-node KRaft broker out of the box).
2. Add **FastStream** (`faststream[kafka]`) to `catalog` and `plans`.
3. `catalog` publishes `TrailUpdated {messageId, trailId, version, changedFields, occurredAt}` to `catalog.events` whenever a trail is imported/changed.
4. `plans` subscribes (consumer group `plans`), finds plans containing that trail and marks them `needsReview`. Store processed `messageId`s in a `processed_messages` table to **skip duplicates** (idempotency).
5. Document the topic and message in `hiking-platform/docs/events.md` and as a JSON schema in `contracts/events/`.

#### Step 4.2: Kafka on AKS with Strimzi

1. Install the Strimzi operator (Helm) into namespace `kafka`.
2. Apply a `Kafka` + `KafkaNodePool` (1 node, roles controller+broker, KRaft, small persistent volume, JVM heap limited to ~512 MB) and `KafkaTopic` objects (`catalog.events`, `plans.commands`, `plans.events`, `profiles.events`, `*.dlq`). All of it versioned in `hiking-platform/k8s/kafka/`.
3. Services get the bootstrap address from config: `KAFKA_BOOTSTRAP_SERVERS=<cluster-name>-kafka-bootstrap.kafka.svc:9092`.

#### Step 4.3: The `ai-advisor` service and the async planning flow (R9, R18)

```
UI ──POST /api/plans/ai-requests──► plans: save task (status=PENDING) + outbox row ──► returns 202 {taskId}
                                      │ outbox relay
                                      ▼
                              Kafka: plans.commands  ── PreparePlan{taskId, userId, spaceId, request} ──►  ai-advisor
                                                                                                           │ REST: profile, candidate trails, forecasts
                                                                                                           │ LLM call (Microsoft Foundry)
                                                                                                           │ validate proposal in code
Kafka: plans.events  ◄── PlanPrepared{taskId, proposal} / PlanFailed{taskId, reason} ──────────────────────┘
      │
      ▼
plans: store proposal, status=READY ◄── UI polls GET /api/plans/ai-requests/{taskId} every 2 s
```

- `ai-advisor` has a port `LlmClient` with adapters `FoundryLlmClient` (real) and `FakeLlmClient` (returns a canned plan; used in tests, locally without a key, and as a fallback when the feature flag is off).
- Ask the LLM for **structured JSON** (stages, start times, breaks, gear) matching a Pydantic schema. **Validate in code**: every trail id must exist in the catalog, daily time limits respected, daylight respected. The LLM picks among *real* trails you give it; it never invents geometry (the project plan's rule).
- Store tasks, prompts/results and token usage in the `ai` database (the project plan: "Hrani stanje nalog, rezultate in porabo LLM").
- The LLM key lives in a Secret; the call is authenticated, which satisfies **R9** (Open-Meteo is also an external API but has no authentication).

#### Step 4.4: Reliability of messaging

- **Transactional outbox** in `plans` (and wherever a DB write + publish happen together): insert business rows + outbox row in one transaction; a background task publishes unsent rows and marks them sent.
- **Retries + dead-letter topic**: consumer retries a failing message a few times with backoff; then publishes it to `<topic>.dlq` with the error, and moves on.
- Messages carry `messageId`, `correlationId`/`taskId`, `spaceId`, `userId`, `occurredAt` (the project plan already specifies this).

#### Step 4.5: Fault tolerance (R13)

- **Timeouts** on every `httpx` call (config: `HTTP_TIMEOUT_SECONDS`).
- **Retry** with `tenacity` (exponential backoff + jitter) for idempotent GETs on transient errors (connection errors, 502/503/504).
- **Circuit breaker** around calls to `weather`, `catalog` and the LLM. Expose its state as a metric and log state changes.
- **Fallbacks**: no forecast → plan shown with "forecast unavailable"; LLM down/open circuit → `PlanFailed` with a clear reason and the UI offers manual planning; catalog down → search shows an error but profile and planner pages still work.
- **Isolation**: 2 replicas for user-facing services in prod, CPU/memory limits on every pod, separate DBs; Kafka buffers requests while `ai-advisor` is down and processing resumes when it returns.
- Write a **demo script** (`hiking-platform/scripts/demo-fault-tolerance.sh`): scale `weather` to 0 → show UI + logs + breaker metric → scale back → recovers. Kill an `ai-advisor` pod mid-task → the task still completes after restart (Kafka redelivers).

**Done when:**
- [ ] `TrailUpdated` flows catalog → plans in AKS
- [ ] the AI planning flow works end to end in AKS with a real LLM
- [ ] duplicates are ignored; poison messages land in the DLQ
- [ ] the fault-tolerance demo script works

**For the report:** messaging architecture, topics table, command vs event, sequence diagram of AI planning, outbox + idempotency + DLQ explanation (R18); external API integration and how authentication/secrets are handled (R9); failure scenarios and how each pattern limits the blast radius, with the demo's logs/graphs (R13).

---

### Phase 5: Observability: logs, metrics, alerts (about 4 to 5 days)

**Big picture:** make the running system visible. Every service emits structured logs and metrics; the cluster collects them centrally; Grafana shows dashboards and fires alerts.

**Connect the dots:** with 6 services, Kafka and a gateway, `kubectl logs` on one pod no longer tells you what happened to a user's request. Correlation ids (added here) let you follow one request through gateway → plans → Kafka → ai-advisor in one Loki query. Metrics also give you the *proof* for the report: request rates during the load test, latency before/after an optimization, breaker state during the fault demo.

#### Step 5.1: Structured logging in services (R19)

- JSON logs to stdout (`structlog` or `python-json-logger`): timestamp, level, service, message, `request_id`, `user_id`, `space_id`.
- Middleware: read `X-Request-ID` from the incoming request (the gateway can generate one) or create one; pass it on outgoing HTTP calls and in Kafka message headers.

#### Step 5.2: Metrics (R20)

1. Install **kube-prometheus-stack** (Helm, namespace `monitoring`) with small resources and short retention (2 to 3 days). Disable components you don't need.
2. Each service: `prometheus-fastapi-instrumentator` → `/metrics` (request count, latency histogram per endpoint and status). Add a few **custom metrics**: `ai_tasks_total{status}`, `llm_request_seconds`, `circuit_breaker_state{target}`, `outbox_pending`.
3. Each Helm chart gets a `ServiceMonitor` template (enabled in prod values) so Prometheus scrapes it automatically.
4. Grafana (via `kubectl port-forward` is fine; or a protected route): a dashboard per service with **RED** panels plus pod CPU/memory, plus a Kafka consumer-lag panel if you enable Strimzi's Kafka Exporter. Export dashboards as JSON into `k8s/observability/dashboards/`.

#### Step 5.3: Centralized logs (R19)

1. Install **Loki** (Helm, single-binary mode, filesystem storage, small PVC) and **Fluent Bit** (Helm, DaemonSet) with Loki output, parsing the JSON logs and adding Kubernetes labels (namespace, pod, app).
2. Add Loki as a Grafana data source. Learn a few LogQL queries: all errors in prod, all lines for one `request_id`, AI failures per hour.

#### Step 5.4: Alerts (R19 requires alerts on log patterns)

- Log-based: more than 5 `ERROR` lines in 5 minutes in `prod`; any message landing in a DLQ; repeated `PlanFailed`.
- Metric-based: p95 latency > 1 s for 5 minutes; a pod restarting repeatedly; circuit breaker open.
- Notification: e-mail or a Discord/Slack webhook contact point in Grafana. Trigger each alert once deliberately and take screenshots.

#### Step 5.5: "Use metrics to optimize the application" (R20, third bullet; plan it deliberately)

Pick one real bottleneck, measure, fix, measure again. Good candidates:
- trail search by distance without a GiST index → add the index → latency drops;
- `weather` calling Open-Meteo every time → caching → latency and external calls drop;
- CPU-bound endpoint → raise replicas or add a HorizontalPodAutoscaler → throughput rises.
Run a load test (`k6` or `hey`) before and after; screenshot the Grafana panels. This is excellent report and presentation material.

**Done when:**
- [ ] all services' logs are searchable in Grafana/Loki, correlated by request id
- [ ] dashboards show RED metrics for every service
- [ ] at least one log alert and one metric alert fired and notified you
- [ ] a before/after optimization is documented with graphs

**For the report:** observability architecture diagram, what's logged and why, the queries, alert rules, dashboards (screenshots), the optimization case study (R19, R20).

---

### Phase 6: Advanced requirements (about 1.5 to 2 weeks; split between you)

**Big picture:** four independent "advanced" requirements worth 23 points. They don't depend on each other, so split them: each person takes two. Suggested order by points-per-effort: GraphQL + gRPC → serverless → event sourcing/CQRS → multitenancy (together with the `groups` service).

**Connect the dots:** each one extends something that already exists: GraphQL is another delivery mechanism (`web/` layer) over the same catalog use cases (clean architecture paying off); gRPC is another adapter for the plans→weather call you already have; event sourcing changes how `plans` *stores* data, not what the API does; multitenancy uses the identity from Phase 3 and the message context from Phase 4.

#### Step 6.1: GraphQL + gRPC (R17)

- **GraphQL on `catalog`:** add Strawberry, mount `/graphql`. Types `Trail`, `Region`; query `trails(filter: TrailFilter, first: Int)` and `trail(id)`. Resolvers call the **same use cases** as the REST routes. Use it from the UI in one place (e.g. trail search fetching only the fields the list needs) and show the GraphiQL explorer at the defense.
- **gRPC `plans` → `weather`:** write `contracts/proto/weather.proto` with `service Weather { rpc GetForecast(ForecastRequest) returns (ForecastResponse); }` (multiple points + date). Generate code with `grpcio-tools`. Run an async gRPC server inside the weather service on port 50051 (started in the FastAPI lifespan) and add the port to the K8s Service. In `plans`, write a `GrpcWeatherGateway` adapter implementing the *same port* as the old HTTP adapter, and switch via config (`WEATHER_TRANSPORT=grpc|http`). That one-line config switch is a great clean-architecture demo.
- **For the report:** why GraphQL fits flexible client queries and gRPC fits typed, fast internal calls; the proto contract; a comparison table REST vs GraphQL vs gRPC.

#### Step 6.2: Serverless GPX export (R16)

1. Repo `hiking-gpx-function`: Python Azure Function with an **HTTP trigger** `POST /api/gpx` taking `{stages: [{name, geojson}]}` (or trail ids, with the function fetching GeoJSON from the catalog's public API) and returning a GPX file (library `gpxpy`) with one track per stage, so multi-day trips keep separate stages (as the project plan requires).
2. Develop locally with Azure Functions Core Tools (`func start`).
3. Create a Function App on the **Flex Consumption** plan (section 7.7) and deploy from GitHub Actions (`Azure/functions-action`) with OIDC, like the other repos.
4. The UI calls it through the gateway (add a route that forwards `/api/gpx` to the function's URL) or directly (then configure CORS on the Function App).
5. **Scaling demo:** run a load test (`hey -z 60s -c 50 ...` or `k6`), then show in the portal (Function App → Metrics / Monitoring) the execution count and instance count growing; set a maximum instance count to show you control scaling.
- **For the report:** why GPX conversion fits serverless (stateless, bursty, short), trigger types, cold starts, cost model, the scaling observation with graphs.

#### Step 6.3: Event sourcing + CQRS in `plans` (R12)

> If the `plans` owner is confident, build `plans` event-sourced already in Phase 2 instead of refactoring now.

- **Write side:** table `plan_events(event_id, plan_id, version, type, data JSONB, metadata JSONB, occurred_at)` with `UNIQUE(plan_id, version)`. Commands (`CreatePlan`, `AddStage`, `RemoveStage`, `MoveStage`, `AcceptAiProposal`, `ConfirmPlan`) load the plan's events, rebuild state with `apply(state, event)`, check business rules, append new events with the next version (a unique-constraint violation = concurrent edit = `409 Conflict`).
- **Read side:** projection tables (`plan_summary`, `plan_stages_view`) updated by a projector right after events are appended (same process; asynchronous via Kafka is a nice optional upgrade). All `GET` endpoints read only from projections.
- **Replay:** an admin endpoint/CLI `rebuild-projections`: truncate projections, replay all events in order. Demo: show a plan → wipe projections → replay → identical plan. Bonus: `GET /plans/{id}?asOf=<timestamp>` shows the plan as it was at that time ("time travel"), and a "history" tab in the UI listing the plan's events.
- The confirmed plan keeps the trail *versions* it used (from `TrailUpdated.version`), which is exactly the project plan's "a catalog change doesn't silently change a confirmed plan".
- **For the report:** event list with payloads, write/read model diagram, why ES fits plans (history, audit, versioning), replay demo, trade-offs (complexity, eventual consistency of projections, schema evolution of events).

#### Step 6.4: `groups` service + multitenancy (R10)

1. **`groups` service:** friendships (request/accept), groups, memberships with roles (`owner`, `member`), invitations to a trip, sharing rights. Publishes `TripShared`, `MemberJoined`.
2. **Tenant model ("spaces"):** every user has a personal space (`space_id` = user id); every group has a group space. Plans, AI tasks and shared items carry a `space_id`.
3. **Microservice level:** every request carries the space context (`X-Space-Id` header or path segment); services check membership (ask `groups` via REST, cache briefly) before reading/writing; Kafka messages carry `spaceId` and consumers enforce it too.
4. **Database level:** `space_id` column + **PostgreSQL Row Level Security** policies (`USING (space_id = current_setting('app.space_id')::uuid)`); each request sets `SET LOCAL app.space_id = ...` at the start of its transaction. Show that even a buggy query without a `WHERE` can't leak another space's rows.
5. **Kubernetes level:** namespaces per environment with `ResourceQuota` + `NetworkPolicy`; demonstrate a **dedicated tenant** (silo model) by installing the same Helm charts into a namespace `tenant-<club>` with its own values (own DB name, own hostname path), e.g. for a hiking club that wants isolation. Do it on kind if AKS is short on resources. Confirm with the assistant how much K8s-level tenancy they expect.
6. **Demo:** users `ana` and `bor` each see only their own plans; both join group "FRI pohodniki" and see the shared trip; `cene` (not a member) gets `403`/empty.
- **For the report:** tenancy model comparison (silo/bridge/pool) and why you chose pool + RLS (+ silo option), how tenant context flows through gateway → service → DB → Kafka, the demo.

**Done when:** each implemented requirement has a working demo and a report section.

---

### Phase 7: Terraform, hardening, final documentation (last week)

**Big picture:** stop adding features. Make what exists reproducible, robust and well documented, then prepare the report and the presentation. Freeze features ~5 days before the deadline.

#### Step 7.1: Terraform (R22, bonus)

- In `hiking-platform/terraform/`: `modules/acr`, `modules/aks`, `modules/postgres` (variables + outputs each), and `envs/prod/main.tf` composing them; remote state in an Azure Storage account.
- Your existing resources were created by hand, so either **import** them (`terraform import` / `import` blocks) or create a fresh second environment with Terraform and show `terraform plan` / `apply` (and `destroy` to save money). Importing an existing AKS cluster is fiddly; a fresh small environment that you destroy right after the demo is often easier.
- Optional: a GitHub Actions workflow that runs `terraform fmt -check`, `validate` and `plan` on pull requests.

#### Step 7.2: Hardening checklist

- [ ] every service: 2 replicas in prod (where resources allow), resource requests/limits, probes, non-root container
- [ ] no secrets in git (search history: `git log -p | grep -i password`); `.env` in `.gitignore`
- [ ] `helm rollback` tested once
- [ ] re-deploy everything from scratch on kind using only the READMEs (proves the docs are complete, R4)
- [ ] (optional) Key Vault for secrets via the AKS Secrets Store CSI driver add-on
- [ ] (optional) HorizontalPodAutoscaler on catalog/plans
- [ ] (optional) image vulnerability scan in CI (e.g. Trivy)

#### Step 7.3: Documentation (R4)

- Each repo's README: purpose, API summary + link to `/docs`, local run, tests, config table, deployment.
- `hiking-platform/docs/`: architecture, events, config reference, runbook, ADRs, requirements matrix.
- Org profile README (`.github/profile/README.md`): what the app is, the URL, the repos, how everything fits together (like the demo).

#### Step 7.4: Report + presentation + backup recordings

See section 9. Record short screen videos of each demo while everything works: a live demo can fail, and recordings are explicitly allowed ("v živo/slike/posnetki").

---

## 7. Azure guide

Commands are bash (the demo's org README has PowerShell versions of most of them). Replace `<...>` placeholders. Use **one region for everything** (the one your AKS cluster is in). Set variables once per terminal session:

```bash
RG=rso-rg
CLUSTER=rso-cluster
LOCATION=$(az aks show -g $RG -n $CLUSTER --query location -o tsv)
ACR=<globally-unique-name, lowercase letters+digits, e.g. rsopohodiacr>
```

### 7.1 Money: what costs what, and how not to run out

You have **$100 per person per year**. Resources are billed **per hour while they exist/run**, not per use.

| Resource | Rough cost (check the portal's "Cost/month" column) | How to save |
|---|---|---|
| AKS control plane (Free tier) | $0 | |
| AKS node VM (2 vCPU, 7 to 8 GB) | about $0.10 to 0.20 per hour each | **stop the cluster** when not working: `az aks stop -g $RG -n $CLUSTER` / `az aks start ...` |
| Azure PostgreSQL Flexible (B1ms) | about $15 to 25/month if always on (the demo says ~$21) | `az postgres flexible-server stop -g $RG -n <server>`; Azure auto-starts it after 7 days |
| ACR Basic | about $5/month | |
| Public IP (gateway) | a few $/month | only one public IP (the gateway) |
| Function App (Flex Consumption) | free grant covers student usage | |
| LLM calls | cents to a few $ | use a small model, limit tokens, rate-limit `/api/ai` |

**Example budget** (2 nodes × ~$0.15/h, cluster running ~5 h/day for 7 weeks ≈ 245 h): nodes ≈ $70; Postgres (mostly stopped) ≈ $10; ACR + IP ≈ $10. Total ≈ $90. **It fits only if you stop things when you're not working.** If credit runs low, host the Function App or the Foundry resource in the second person's subscription.

Guardrails:
1. Portal → **Cost Management + Billing** → check spending **by resource** after the first week, so you know what actually costs money.
2. Portal → Cost Management → **Budgets** → Add: scope = your subscription, amount $100, alerts at 25 %, 50 %, 75 % to both your e-mails. (If budgets aren't offered for the student offer, check credit weekly instead.)
3. Habit: **last person to stop working runs `az aks stop`** (and stops Postgres if nobody works the next day). Put the start/stop commands in `hiking-platform/scripts/` and the runbook.
4. Never delete the `MC_rso-rg_rso-cluster_<region>` resource group by hand (AKS internals).

### 7.2 Cluster size and quotas

The full system (6 services, Kafka, Keycloak, Prometheus/Grafana/Loki, gateway) needs roughly **4 vCPU and 10 to 14 GB RAM** with small resource requests. One 2-vCPU node won't be enough from Phase 4 on.

```bash
# vCPU quota per VM family in your region ("0 of 10" = OK, "0 of 0" = not allowed)
az vm list-usage --location $LOCATION -o table | grep -i -E "family|Total Regional"
# current node pool(s)
az aks nodepool list -g $RG --cluster-name $CLUSTER -o table
# option A: 2 nodes of the current size
az aks nodepool scale -g $RG --cluster-name $CLUSTER -n <nodepool-name> --node-count 2
# option B: let AKS scale between 1 and 2 nodes as needed
az aks nodepool update -g $RG --cluster-name $CLUSTER -n <nodepool-name> --enable-cluster-autoscaler --min-count 1 --max-count 2
kubectl top nodes        # see actual usage
```

Until Phase 4, one node is fine. Set `resources.requests` on every pod you deploy (small: e.g. 50m CPU / 128Mi for a FastAPI service), otherwise scheduling becomes unpredictable.

### 7.3 Azure Container Registry (Phase 1)

```bash
az provider register --namespace Microsoft.ContainerRegistry
az acr create -g $RG -n $ACR --sku Basic --location $LOCATION
az aks update -g $RG -n $CLUSTER --attach-acr $ACR      # AKS can now pull from ACR, no passwords needed
az acr login -n $ACR                                     # lets your local docker push (for testing)
```

Images are then named `$ACR.azurecr.io/hiking-catalog:<git-sha>`.

### 7.4 An identity for GitHub Actions (OIDC, no stored passwords; Phase 1)

The pipeline logs in to Azure as a **user-assigned managed identity**. Azure trusts GitHub's tokens for specific repo + environment combinations ("federated credentials").

```bash
az identity create -g $RG -n hiking-ci
CLIENT_ID=$(az identity show -g $RG -n hiking-ci --query clientId -o tsv)
PRINCIPAL_ID=$(az identity show -g $RG -n hiking-ci --query principalId -o tsv)
TENANT_ID=$(az account show --query tenantId -o tsv)
SUB_ID=$(az account show --query id -o tsv)

# permissions: deploy to the cluster + push images
az role assignment create --assignee-object-id $PRINCIPAL_ID --assignee-principal-type ServicePrincipal \
  --role "Azure Kubernetes Service Cluster User Role" --scope $(az aks show -g $RG -n $CLUSTER --query id -o tsv)
az role assignment create --assignee-object-id $PRINCIPAL_ID --assignee-principal-type ServicePrincipal \
  --role AcrPush --scope $(az acr show -n $ACR --query id -o tsv)

# one federated credential per repo + environment
ORG=<your-github-org>
ORG_ID=$(gh api orgs/$ORG --jq .id)
for REPO in hiking-catalog hiking-profiles hiking-plans hiking-weather hiking-ai-advisor hiking-groups hiking-ui; do
  REPO_ID=$(gh api repos/$ORG/$REPO --jq .id)
  az identity federated-credential create -g $RG --identity-name hiking-ci \
    --name "gh-$REPO-prod" \
    --issuer https://token.actions.githubusercontent.com \
    --audiences api://AzureADTokenExchange \
    --subject "repo:$ORG@$ORG_ID/$REPO@$REPO_ID:environment:prod"
done
az identity federated-credential list -g $RG --identity-name hiking-ci --query "[].subject" -o tsv
```

Notes:
- The demo found that GitHub sends the **ID-based** subject format shown above; the plain `repo:<org>/<repo>:environment:prod` failed with `AADSTS700213: No matching federated identity record found`. If login fails, the `azure/login` step's log prints the exact subject GitHub sent; copy it.
- A managed identity allows at most 20 federated credentials. 8 repos × 1 environment is fine.
- Manage these with `az identity` (not the Entra ID portal pages, which student accounts often can't open).

### 7.5 Azure Database for PostgreSQL Flexible Server (Phase 3)

Portal: **Azure Database for PostgreSQL flexible servers → Create**:
- resource group `rso-rg`, same region as AKS, server name with a random suffix (must be globally unique);
- workload type **Development** (Burstable **B1ms**), high availability **off**, storage 32 GB;
- authentication: **PostgreSQL authentication**; admin user `pgadmin` + a strong password with letters/digits only (special characters must be URL-encoded in connection strings);
- networking: **public access**; you'll add a firewall rule for the cluster below.

Then:

```bash
PG=<server-name>
# allow PostGIS
az postgres flexible-server parameter set -g $RG --server-name $PG --name azure.extensions --value POSTGIS

# firewall: allow the cluster's outbound IP
IP_ID=$(az aks show -g $RG -n $CLUSTER --query "networkProfile.loadBalancerProfile.effectiveOutboundIPs[0].id" -o tsv)
AKS_IP=$(az network public-ip show --ids $IP_ID --query ipAddress -o tsv)
az postgres flexible-server firewall-rule create -g $RG --name $PG --rule-name aks-egress \
  --start-ip-address $AKS_IP --end-ip-address $AKS_IP

# open a psql shell from inside the cluster (temporary pod)
kubectl run psql --rm -it --restart=Never --image=postgres:16 -- \
  psql "postgresql://pgadmin:<password>@$PG.postgres.database.azure.com:5432/postgres?sslmode=require"
```

In psql, for each service (here `catalog`):

```sql
CREATE USER catalog_user WITH PASSWORD '<strong-password>';
CREATE DATABASE catalog OWNER catalog_user;          -- the service user owns only its own DB
REVOKE CONNECT ON DATABASE catalog FROM PUBLIC;       -- other users can't even connect
\c catalog
CREATE EXTENSION IF NOT EXISTS postgis;               -- catalog only; run as admin
```

Kubernetes Secret per service (never in git):

```bash
kubectl -n prod create secret generic db-catalog \
  --from-literal=DATABASE_URL='postgresql+psycopg://catalog_user:<pw>@<server>.postgres.database.azure.com:5432/catalog?sslmode=require'
kubectl -n prod rollout restart deploy/catalog        # pods read secrets only at start
```

Write these steps as a script (`scripts/create-db-secrets.sh`) that reads passwords from your environment, so you can redo them.

### 7.6 Giving the second team member access

The subscription owner can try:

```bash
az role assignment create --assignee <second-member-uni-email> --role Contributor --scope $(az group show -n $RG --query id -o tsv)
az role assignment create --assignee <second-member-uni-email> --role "Azure Kubernetes Service Cluster User Role" \
  --scope $(az aks show -g $RG -n $CLUSTER --query id -o tsv)
```

The second member then runs `az login` and `az aks get-credentials -g rso-rg -n rso-cluster --subscription <owner's subscription id>`. If university tenant restrictions block this, fall back to: CI/CD does all deployments, and the owner shares a kubeconfig privately (never commit it).

### 7.7 Azure Functions, Flex Consumption plan (Phase 6)

```bash
az provider register --namespace Microsoft.Web
az provider register --namespace Microsoft.Storage
az functionapp list-flexconsumption-locations -o table     # is your region listed?
SA=<unique-storage-name>
az storage account create -n $SA -g $RG -l $LOCATION --sku Standard_LRS
az functionapp create -g $RG -n <unique-func-name> --storage-account $SA \
  --flexconsumption-location $LOCATION --runtime python --runtime-version 3.12
```

Locally: install **Azure Functions Core Tools**, `func init --python`, `func new --template "HTTP trigger"`, `func start`. Deploy from GitHub Actions with OIDC (add a federated credential for `hiking-gpx-function` and give the identity the **Website Contributor** role on the Function App). If no allowed region supports Flex Consumption, ask the assistant or try the second subscription.

### 7.8 LLM through Microsoft Foundry (Phase 4)

1. `az provider register --namespace Microsoft.CognitiveServices`.
2. Portal → **Microsoft Foundry** → create a Foundry resource/project in an allowed region.
3. Model catalog → deploy a **small, cheap model** (planning output is short structured JSON; you don't need the largest model). Note the **endpoint**, **API key** and **deployment/model name**.
4. **Billing caveat:** models sold by Microsoft (e.g. Azure OpenAI models) are billed to your Azure credit. Third-party models (Anthropic Claude, etc.) on Foundry are billed through the **Microsoft Marketplace**, and student/sponsorship credit often **can't** pay for Marketplace offers. Check before you rely on one. If Claude is available to you there, the small model is Claude Haiku 5.5 (`claude-haiku-5-5`) and the official `anthropic` Python package has a Foundry client (`AnthropicFoundry`).
5. If quota for the student subscription is zero, request quota or fall back to another LLM provider's API. It still satisfies R9, and thanks to the `LlmClient` port it's one new adapter.
6. Store endpoint/key/model in a Secret (`ai-advisor-llm`) and reference it from the chart: `LLM_ENDPOINT`, `LLM_API_KEY`, `LLM_MODEL`.

### 7.9 After grading

Delete what you no longer need (`az group delete -n rso-rg` deletes everything in the group, permanently) so leftover resources don't eat next year's credit.

---

## 8. GitHub guide

### 8.1 Organization

1. github.com → your avatar → **Your organizations** → **New organization** → **Free** plan → name (e.g. `rso-pohodi`).
2. **People** → invite the other team member → role **Owner**.
3. Create repo `.github` with `profile/README.md`: it becomes the org's landing page (overview, live URL, links to repos, shared setup docs; see the demo's org page).

### 8.2 Repositories

```bash
ORG=<your-org>
gh auth login
for R in hiking-platform hiking-catalog hiking-ui; do
  gh repo create $ORG/$R --public --add-readme --description "<one-line description of the service>"
done
cd ~/rso && for R in hiking-platform hiking-catalog hiking-ui; do gh repo clone $ORG/$R; done
```

Use the service's name and description as the repo name/description (the gist asks for this). Add a `.gitignore` per language (Python: `.venv/`, `__pycache__/`, `.env`; Node: `node_modules/`, `dist/`, `.env`).

### 8.3 Protect `main` (and `dev`)

Repo → **Settings → Rules → Rulesets → New branch ruleset**: target branches `main` and `dev`; enable *Require a pull request before merging* (1 approval, so you review each other's work; 0 if it blocks you too much), *Require status checks to pass* (select your `test` job after it has run once), *Block force pushes*.

### 8.4 Secrets and variables (org level, shared by all repos)

Org → **Settings → Secrets and variables → Actions**. Secrets are hidden; variables are visible plain config.

| Name | Type | Value |
|---|---|---|
| `AZURE_CLIENT_ID` | secret | client id of the `hiking-ci` identity (7.4) |
| `AZURE_TENANT_ID` | secret | `az account show --query tenantId -o tsv` |
| `AZURE_SUBSCRIPTION_ID` | secret | `az account show --query id -o tsv` |
| `ACR_NAME` | variable | e.g. `rsopohodiacr` |
| `AKS_RESOURCE_GROUP` | variable | `rso-rg` |
| `AKS_CLUSTER_NAME` | variable | `rso-cluster` |

```bash
gh auth refresh -s admin:org
gh secret set AZURE_CLIENT_ID --org $ORG --visibility all --body "$CLIENT_ID"
gh secret set AZURE_TENANT_ID --org $ORG --visibility all --body "$TENANT_ID"
gh secret set AZURE_SUBSCRIPTION_ID --org $ORG --visibility all --body "$SUB_ID"
gh variable set ACR_NAME --org $ORG --visibility all --body "$ACR"
gh variable set AKS_RESOURCE_GROUP --org $ORG --visibility all --body "rso-rg"
gh variable set AKS_CLUSTER_NAME --org $ORG --visibility all --body "rso-cluster"
```

Remember: on the Free plan, org secrets only reach **public** repos.

### 8.5 Environments

Each deploying repo → **Settings → Environments → New environment** `prod`. The deploy job declares `environment: prod`, which is part of the OIDC subject Azure checks (7.4). Optional: *Required reviewers* = a manual approval button before each prod deploy (a nice "release gate" for the report; skip it if it slows you down).

### 8.6 Workflow skeleton for a Python service

`.github/workflows/ci-cd.yml`. Start from the demo's workflow and adapt; use current major versions of the actions.

```yaml
name: catalog CI/CD
on:
  push:
    branches: [main, dev]
  pull_request:
  workflow_dispatch:

permissions:
  contents: read

env:
  SERVICE: catalog
  IMAGE: ${{ vars.ACR_NAME }}.azurecr.io/hiking-catalog

jobs:
  test:                                   # runs on every push and PR
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: astral-sh/setup-uv@v6
      - run: uv sync --frozen
      - run: uv run ruff check .
      - run: uv run pytest
      - uses: azure/setup-helm@v4
      - run: helm lint helm -f helm/values-prod.yaml

  deploy-prod:                            # only after a merge to main
    needs: test
    if: github.event_name == 'push' && github.ref == 'refs/heads/main'
    runs-on: ubuntu-latest
    environment: prod
    permissions:
      id-token: write                     # needed for OIDC login to Azure
      contents: read
    steps:
      - uses: actions/checkout@v4
      - uses: azure/login@v2
        with:
          client-id: ${{ secrets.AZURE_CLIENT_ID }}
          tenant-id: ${{ secrets.AZURE_TENANT_ID }}
          subscription-id: ${{ secrets.AZURE_SUBSCRIPTION_ID }}
      - name: Build and push image
        run: |
          az acr login -n ${{ vars.ACR_NAME }}
          docker build -t $IMAGE:${{ github.sha }} .
          docker push $IMAGE:${{ github.sha }}
      - uses: azure/aks-set-context@v4
        with:
          resource-group: ${{ vars.AKS_RESOURCE_GROUP }}
          cluster-name: ${{ vars.AKS_CLUSTER_NAME }}
      - uses: azure/setup-helm@v4
      - name: Deploy with Helm
        run: |
          helm upgrade --install $SERVICE helm \
            -f helm/values-prod.yaml -n prod --create-namespace \
            --set image.repository=$IMAGE --set image.tag=${{ github.sha }} \
            --wait --timeout 5m
```

The UI workflow is the same shape, with `actions/setup-node` + `npm ci && npm run lint && npm run build` in the test job. Tagging images with the **commit SHA** means you always know which code runs in prod, and rollback = redeploy an older SHA (or `helm rollback`).

### 8.7 Organizing the work

- **GitHub Projects** board on the org: columns Backlog / In progress / Review / Done; one issue per requirement (R1 to R24) and per feature, labelled with the phase and the owner.
- Link PRs to issues (`Closes #12`), so the history documents who did what (useful for the report's "contributions" section).

---

## 9. Report and presentation strategy

### 9.1 The report (40 % of the grade)

Each implemented requirement scores only if it's **described and analysed**. "Analysed" means: not just *what* you did, but *why*, which alternatives you considered, trade-offs and limitations.

Suggested structure:

1. Introduction: problem, users, main use cases (from the project plan).
2. Architecture overview: the diagram, services and responsibilities, communication (REST/gRPC/Kafka), deployment view (AKS, namespaces, Azure resources).
3. **One subsection per requirement (R1 to R24 that you implemented)**, each with the same template:
   - *Goal*: what the requirement asks (one sentence).
   - *Implementation*: where (repos/files), how it works, a diagram or short code/YAML snippet.
   - *Design decisions*: why this approach, alternatives considered (e.g. Envoy Gateway vs APIM vs Traefik).
   - *Evidence*: screenshot/command output/graph showing it works.
   - *Limitations and improvements*: honest analysis.
4. Operations: how to deploy, run, monitor, roll back; costs and how you controlled them.
5. Team contributions.
6. Conclusion and lessons learned.
7. Appendices: config reference, event catalog, API links.

**Write as you go.** Keep `hiking-platform/docs/requirements-matrix.md` updated after every phase:

| Req | Status | Where (repo/path) | How to demo | Evidence (screenshot file) | Owner |
|---|---|---|---|---|---|
| R11 | done | each service `app/web/health.py`, chart `deployment.yaml` | stop DB, `kubectl get pods` shows 0/1 Ready | `report/img/r11-probes.png` | A |

At the end of each phase, spend an hour turning the matrix rows into report prose while you still remember the details. If an AI assistant drafts it, **rewrite it in your own words**: the Q&A will check that you understand what's written.

### 9.2 The final presentation (40 %)

What's graded: clarity of the architecture overview, the demo (live/screenshots/recordings), and how well you justify the highlighted parts. You must highlight **at least one requirement from each group you worked on**: configuration (R1 to R8), functionality (R9 to R15), technologies (R16 to R20), bonus (R22 to R24).

Suggested highlights (pick what works best for you):
- *Configuration:* push-to-deploy CI/CD with Helm dev/prod values (show a commit going live).
- *Functionality:* fault tolerance (kill `weather`, app degrades gracefully, breaker metric) or event sourcing (replay rebuilds the plan).
- *Technologies:* Kafka-based AI planning flow (show the topics, the 202 + polling, a consumer restart).
- *Bonus:* gateway + Keycloak (login, 401 without token, 403 for non-admin, 429 under load).

Prepare:
- a 1-slide architecture diagram you can explain in 2 minutes;
- a written **demo script** with exact commands/clicks, and **backup recordings** of every demo;
- start the cluster and database **an hour before**, check everything works, pre-login in the browser;
- both of you rehearse **both** halves: the assistant can ask either of you about any requirement.

Practice questions (be able to answer all of them):
- Why does every service have its own database? How does `plans` get trail data without reading the catalog DB?
- What is the difference between liveness and readiness probes? What happens if readiness fails?
- How does the gateway verify a JWT without calling Keycloak on every request?
- Walk through the AI planning flow. Why `202 Accepted`? What if `ai-advisor` crashes mid-task?
- What does at-least-once delivery mean for your consumers? What is the outbox for?
- What happens when the circuit breaker is open? How did you choose timeouts/retries?
- How do dev and prod differ in your Helm values? Where do secrets live and how do they get into pods?
- How would you roll back a bad deploy?
- How does Row Level Security isolate tenants? Where does the tenant id come from?
- Why GraphQL for the catalog and gRPC for weather? Why serverless for GPX?
- What did your metrics show and what did you optimize?

### 9.3 The midterm presentation (R21, +10 %)

A short public pitch: the problem, the architecture (section 1.3 diagram), the tech choices and what already runs (ideally the walking skeleton deployed by CI/CD). Check the date on the course page and plan Phase 1 to be finished before it.

---

## 10. Suggested timeline

Today is 1 December 2026. **Fill in the real deadline** (course page) and shift the weeks; the plan assumes about 7 weeks, with the holidays as lighter weeks. Keep at least 5 days of buffer at the end.

| Week | Dates | Phase | Person A | Person B |
|---|---|---|---|---|
| 1 | Dec 1 to 7 | 0 + 1 | org, repos, conventions; `catalog` skeleton + DB + Docker | tools; compose; minimal UI; kind + Helm chart |
| 2 | Dec 8 to 14 | 1 + 2 | ACR + CI identity + pipeline → AKS; start `weather` | prod values, LoadBalancer, docs; start `profiles` |
| 3 | Dec 15 to 21 | 2 | `catalog` filters/PostGIS, `weather` + cache; API docs | `profiles`, `plans` (REST → catalog/weather); UI pages |
| 4 | Dec 22 to 28 (holidays) | 3 | gateway, TLS, rate limit | Keycloak, UI login, Azure PostgreSQL |
| 5 | Dec 29 to Jan 4 | 4 | `ai-advisor` + LLM | Kafka (local + Strimzi), outbox/DLQ in `plans`; fault tolerance |
| 6 | Jan 5 to 11 | 5 + 6 | Loki/Fluent Bit + alerts; GraphQL + gRPC | Prometheus/Grafana + optimization; event sourcing/CQRS |
| 7 | Jan 12 to 18 | 6 + 7 | serverless GPX; Terraform | `groups` + multitenancy; hardening |
| 8 | until deadline | 7 | report, recordings, rehearsal | report, recordings, rehearsal |

Check after every week: is the requirements matrix up to date, and is the matching report text written?

---

## 11. Cheat sheets and troubleshooting

### 11.1 Everyday commands

```bash
# --- kubectl ---
kubectl config get-contexts                    # which cluster am I talking to? (kind-rso vs rso-cluster)
kubectl config use-context kind-rso            # switch to local
kubectl -n prod get pods,svc,deploy            # what's running
kubectl -n prod describe pod <pod>             # events: why is it not starting?
kubectl -n prod logs deploy/catalog -f         # follow logs (add --previous after a crash)
kubectl -n prod exec -it deploy/catalog -- sh  # shell inside a container
kubectl -n prod port-forward svc/catalog 8001:8000
kubectl -n prod rollout restart deploy/catalog
kubectl -n prod get events --sort-by=.lastTimestamp | tail -20
kubectl top pods -A                            # resource usage

# --- helm ---
helm -n prod list
helm template catalog ./helm -f helm/values-prod.yaml | less   # see rendered YAML without installing
helm -n prod history catalog
helm -n prod rollback catalog <revision>

# --- docker ---
docker compose up --build -d && docker compose logs -f catalog
docker compose down -v                          # -v also deletes DB volumes (fresh start)
docker system df && docker system prune         # disk cleanup

# --- azure ---
az aks start -g rso-rg -n rso-cluster && az aks get-credentials -g rso-rg -n rso-cluster
az aks stop -g rso-rg -n rso-cluster
az postgres flexible-server start|stop -g rso-rg -n <server>
```

### 11.2 Pod status → cause → fix

| Symptom | Likely cause | Fix |
|---|---|---|
| `ImagePullBackOff` / `ErrImagePull` | wrong image name/tag, or AKS can't pull from ACR | check tag exists in ACR (`az acr repository show-tags -n $ACR --repository hiking-catalog`); `az aks check-acr -g rso-rg -n rso-cluster --acr $ACR.azurecr.io`; on kind: `kind load docker-image` |
| `CrashLoopBackOff` | app crashes at start (bad config, missing env var, DB unreachable, import error) | `kubectl logs <pod> --previous` |
| `CreateContainerConfigError` | referenced Secret/ConfigMap doesn't exist | create it (e.g. `db-catalog`), check names/keys |
| `Pending` | not enough CPU/memory on nodes, or PVC can't bind | `kubectl describe pod` → events; lower requests or add a node |
| `Running` but `0/1 Ready` | readiness probe failing | `kubectl describe pod`; call `/health/ready` via port-forward |
| `OOMKilled` | memory limit too low | raise `resources.limits.memory` |
| Service `EXTERNAL-IP <pending>` | public IP limit reached (~3 per region on student subscriptions) | delete unused LoadBalancer Services; only the gateway should be public |
| DB `connection timeout` from AKS | cluster egress IP not in Postgres firewall (it can change after stop/start) | update the firewall rule (7.5) |
| DB `password authentication failed` | wrong user/password or unencoded special characters in the URL | recreate Secret, URL-encode, restart pods |
| `relation ... does not exist` | migrations didn't run | check the migration initContainer logs |
| Browser: CORS error | UI calling a different origin | call relative `/api/...` (same origin via gateway / Vite proxy) |
| `401` from gateway with a valid login | token issuer doesn't match configured issuer (e.g. `localhost` vs public host), or token expired | compare the `iss` claim (paste token at jwt.io, test tokens only) with the SecurityPolicy issuer |
| Certificate not issued | HTTP-01 challenge can't reach the gateway, or Let's Encrypt rate limit | `kubectl describe certificate,challenge -A`; use the staging issuer while testing |
| Kafka consumer receives nothing | wrong bootstrap address/topic, or the group already consumed (offsets) | check config, `kubectl -n kafka get kafkatopics`, try a new group id locally |
| CI `azure/login` fails `AADSTS700213` | federated credential subject mismatch | copy the exact subject from the job log into a federated credential (7.4) |

### 11.3 Debugging method (use it every time)

1. **Where** does it break? Follow the request: browser → gateway → service → DB/Kafka/other service. Test each hop separately (`curl` via port-forward skips the gateway; `kubectl exec` + `curl http://catalog:8000/health/ready` tests in-cluster DNS).
2. **Read the actual error** (logs, `describe`, events) before changing anything.
3. **Change one thing at a time**, then re-test.
4. **Reproduce locally** (compose/kind) when the cloud is slow to iterate.

---
