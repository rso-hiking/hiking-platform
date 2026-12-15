# Shortcuts for the commands we run every day: the local stack (Docker Compose), local
# Kubernetes (kind) and looking at production (AKS). Every target is a thin wrapper around
# commands documented in README.md; `make -n <target>` prints them without running anything.
#
#   cd ~/rso-projekt/hiking-platform && make help      # list all targets
#   make -C ~/rso-projekt/hiking-platform help         # the same, from any folder
#
# Per-service work (run, test, lint, migrate, ...) is in each service repo's own Makefile.
# There is deliberately no "deploy to prod" target: only the CI/CD pipeline deploys to prod.

# Recipes use bash (e.g. "read -p" in the confirm helper below).
SHELL := /bin/bash
.DEFAULT_GOAL := help

# Local passwords (CATALOG_DB_PASSWORD, ...) come from local/.env, the same file Docker Compose
# reads. Make understands its simple VAR=value lines; values must not contain spaces or "$".
# "-include": no error if the file doesn't exist yet (cp local/.env.example local/.env).
-include local/.env
# Hand it to the commands as an environment variable. The recipes write "$$CATALOG_DB_PASSWORD",
# so make's echo of a command shows the variable name, never the password.
export CATALOG_DB_PASSWORD
export PROFILES_DB_PASSWORD
export WEATHER_DB_PASSWORD

# ---- settings; any of them can be overridden: make kind-pf SVC=ui LOCAL_PORT=8091 ----
SERVICES     := catalog profiles weather ui
# Folder that contains all repos side by side (hiking-catalog, hiking-ui, ...).
REPOS        := ..
COMPOSE      := docker compose -f local/docker-compose.yml
KIND_CLUSTER := rso
KIND_CTX     := kind-rso
KIND_NS      := dev
AZ_RG        := rso-rg
AKS_CLUSTER  := rso-cluster
AKS_CTX      := rso-cluster
AKS_NS       := prod
ACR          := rsohikingacr
# Database for "make psql" (each service has its own DB and DB user with the same name).
DB           := catalog

# Port-forward: laptop port and the port of the service's Kubernetes Service.
LOCAL_PORT_catalog := 8001
SVC_PORT_catalog   := 8000
LOCAL_PORT_profiles := 8002
SVC_PORT_profiles   := 8000
LOCAL_PORT_weather  := 8005
SVC_PORT_weather    := 8000
LOCAL_PORT_ui      := 8090
SVC_PORT_ui        := 80
# LOCAL_PORT=... on the command line wins (e.g. when Compose already uses 8001/8090).
PF_LOCAL = $(or $(LOCAL_PORT),$(LOCAL_PORT_$(SVC)))
PF_PORTS = $(PF_LOCAL):$(SVC_PORT_$(SVC))

# Extra "helm upgrade" arguments per service: the catalog chart runs its own PostgreSQL in
# kind and needs the DB user's password.
HELM_ARGS_catalog = --set postgresql.auth.password="$$CATALOG_DB_PASSWORD"
HELM_ARGS_profiles = --set postgresql.auth.password="$$PROFILES_DB_PASSWORD"
HELM_ARGS_weather = --set postgresql.auth.password="$$WEATHER_DB_PASSWORD"
HELM_ARGS_ui      =

# ---- helpers ----
# Stops with a clear message unless SVC is one of SERVICES ($@ = the target's name).
check-svc = $(if $(filter $(SVC),$(SERVICES)),,$(error Set SVC to one of: $(SERVICES), e.g. make $@ SVC=catalog))
# Asks a yes/no question; anything other than "y" stops make before the dangerous command.
confirm = @read -p "$(1) [y/N] " answer && [ "$$answer" = y ]

.PHONY: help
help: ## list all targets
	@# Prints "##@ Section" lines as headings and "target: ## text" lines as the list.
	@awk 'BEGIN {FS = ":.*## "} \
		/^##@/ {printf "\n%s\n", substr($$0, 5)} \
		/^[a-zA-Z0-9_-]+:.*## / {printf "  %-16s %s\n", $$1, $$2}' $(firstword $(MAKEFILE_LIST))
	@echo
	@echo "SVC = $(SERVICES).  Example: make kind-redeploy SVC=catalog"

##@ Local stack (Docker Compose, ports: catalog 8001, profiles 8002, weather 8005, ui 8090, postgres 5432)
.PHONY: up down reset ps logs rebuild psql
up: ## build images and start everything in the background
	$(COMPOSE) up --build -d
	@echo "UI: http://localhost:8090   catalog API: http://localhost:8001/docs   profiles API: http://localhost:8002/docs   weather API: http://localhost:8005/docs"
down: ## stop and remove the containers (DB data is kept)
	$(COMPOSE) down
reset: ## stop and also delete the DB volume (next "up" starts with a fresh, seeded DB)
	$(COMPOSE) down -v
ps: ## state of all containers (catalog-migrate "Exited (0)" = OK)
	$(COMPOSE) ps -a
logs: ## follow logs; all services, or one with SVC=catalog
	$(COMPOSE) logs -f $(SVC)
rebuild: ## rebuild + restart one service after a code change (SVC=catalog)
	$(call check-svc)
	$(COMPOSE) up --build -d $(SVC)
psql: ## SQL shell in a service's database (DB=catalog)
	$(COMPOSE) exec postgres psql -U $(DB) -d $(DB)

##@ Local Kubernetes (kind cluster "rso", namespace dev)
.PHONY: kind-create kind-start kind-stop kind-delete kind-build kind-deploy kind-redeploy \
	kind-all kind-pods kind-pf kind-logs kind-psql
kind-create: ## create the cluster (once)
	kind create cluster --config kind/kind-config.yaml
kind-start: ## continue a stopped cluster (~1 min until pods are Ready)
	docker start $(KIND_CLUSTER)-control-plane
kind-stop: ## pause the cluster to free RAM (data and loaded images are kept)
	docker stop $(KIND_CLUSTER)-control-plane
kind-delete: ## delete the cluster and all its data (local only, asks first)
	$(call confirm,Delete the kind cluster "$(KIND_CLUSTER)" and its databases?)
	kind delete cluster --name $(KIND_CLUSTER)
kind-build: ## build a service's image and copy it into the kind node (SVC=...)
	$(call check-svc)
	docker build -t hiking-$(SVC):dev $(REPOS)/hiking-$(SVC)
	kind load docker-image hiking-$(SVC):dev --name $(KIND_CLUSTER)
kind-deploy: ## helm install/upgrade a service with values-dev.yaml (SVC=...)
	$(call check-svc)
	helm upgrade --install $(SVC) $(REPOS)/hiking-$(SVC)/helm \
		-f $(REPOS)/hiking-$(SVC)/helm/values-dev.yaml $(HELM_ARGS_$(SVC)) \
		-n $(KIND_NS) --create-namespace --kube-context $(KIND_CTX)
# The tag is always ":dev", so the Deployment doesn't change and Kubernetes would keep the old
# pods: "rollout restart" replaces them, and they start from the newly loaded image.
kind-redeploy: kind-build ## after a code change: build + load + restart the pods (SVC=...)
	kubectl --context $(KIND_CTX) -n $(KIND_NS) rollout restart deploy/$(SVC)
	kubectl --context $(KIND_CTX) -n $(KIND_NS) rollout status deploy/$(SVC)
# Order matters: the UI's nginx needs the catalog, profiles and weather Services to exist when
# it starts.
kind-all: ## build and deploy every service (backends first, then ui)
	$(MAKE) kind-build kind-deploy SVC=catalog
	$(MAKE) kind-build kind-deploy SVC=profiles
	$(MAKE) kind-build kind-deploy SVC=weather
	$(MAKE) kind-build kind-deploy SVC=ui
kind-pods: ## pods, services and volumes in the dev namespace
	kubectl --context $(KIND_CTX) -n $(KIND_NS) get pods,svc,pvc
kind-pf: ## port-forward a service to the laptop (SVC=..., optional LOCAL_PORT=...)
	$(call check-svc)
	@echo "http://localhost:$(PF_LOCAL)   (Ctrl+C to stop)"
	kubectl --context $(KIND_CTX) -n $(KIND_NS) port-forward svc/$(SVC) $(PF_PORTS)
kind-logs: ## follow a service's app logs (SVC=...)
	$(call check-svc)
	kubectl --context $(KIND_CTX) -n $(KIND_NS) logs -f deploy/$(SVC)
kind-psql: ## SQL shell in the catalog's in-cluster PostgreSQL
	kubectl --context $(KIND_CTX) -n $(KIND_NS) exec -it catalog-postgresql-0 -- psql -U catalog -d catalog

##@ Production (AKS, namespace prod; looking only, CI/CD does the deploys)
.PHONY: aks-creds aks-status aks-start aks-stop aks-pods aks-images aks-pf aks-logs aks-history acr-tags
aks-creds: ## write the kubectl context "rso-cluster" (once, after az login)
	az aks get-credentials -g $(AZ_RG) -n $(AKS_CLUSTER)
aks-status: ## is the cluster running or stopped?
	az aks show -g $(AZ_RG) -n $(AKS_CLUSTER) --query powerState.code -o tsv
aks-start: ## start the cluster (VMs are billed while it runs)
	az aks start -g $(AZ_RG) -n $(AKS_CLUSTER)
aks-stop: ## stop the cluster to save credit; prod goes offline (asks first)
	$(call confirm,Stop AKS "$(AKS_CLUSTER)"? The production site goes offline.)
	az aks stop -g $(AZ_RG) -n $(AKS_CLUSTER)
aks-pods: ## pods and services in prod
	kubectl --context $(AKS_CTX) -n $(AKS_NS) get pods,svc
aks-images: ## which image (= commit SHA) every Deployment runs
	kubectl --context $(AKS_CTX) -n $(AKS_NS) get deploy \
		-o custom-columns='NAME:.metadata.name,IMAGE:.spec.template.spec.containers[0].image'
aks-pf: ## port-forward a prod service to the laptop (SVC=..., optional LOCAL_PORT=...)
	$(call check-svc)
	@echo "http://localhost:$(PF_LOCAL)   (Ctrl+C to stop)"
	kubectl --context $(AKS_CTX) -n $(AKS_NS) port-forward svc/$(SVC) $(PF_PORTS)
aks-logs: ## follow a prod service's logs (one of its pods) (SVC=...)
	$(call check-svc)
	kubectl --context $(AKS_CTX) -n $(AKS_NS) logs -f deploy/$(SVC)
aks-history: ## helm revisions of a service in prod, one per deploy (SVC=...)
	$(call check-svc)
	helm --kube-context $(AKS_CTX) -n $(AKS_NS) history $(SVC)
acr-tags: ## image tags of a service pushed to ACR, newest first (SVC=...)
	$(call check-svc)
	az acr repository show-tags -n $(ACR) --repository hiking-$(SVC) --orderby time_desc -o table
