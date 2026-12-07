VERSION    ?= $(shell git describe --tags --always --dirty)
PYTHON     ?= bench/.venv/bin/python
ifndef RESULTS
# Expanded once, so every step of a run writes to the same folder.
RESULTS    := bench/results/$(shell date -u +%Y%m%dT%H%M%SZ)
endif

.DEFAULT_GOAL := help
.PHONY: help build test run native image image-native clean demo \
	init plan apply push deploy url smoke bench-load bench-coldstart bench-compare report logs destroy \
	azure-init azure-plan azure-apply azure-push azure-deploy azure-url azure-smoke azure-bench-load \
	azure-bench-coldstart azure-bench-compare azure-report azure-logs azure-github azure-destroy \
	gcp-push gcp-bootstrap gcp-infra-init gcp-infra-plan gcp-infra-apply gcp-deploy gcp-bench-load \
	gcp-bench-coldstart gcp-bench-compare gcp-logs

help: ## List the targets
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F ':.*## ' '{printf "  %-22s %s\n", $$1, $$2}'

# --- Build ------------------------------------------------------------------------------------

build: ## Format check, tests, coverage gate, architecture rules
	./mvnw -B verify

test: ## Run the tests
	./mvnw -B test

run: ## Run the service on port 8080
	./mvnw spring-boot:run

native: ## Compile the native executable (GraalVM required)
	./mvnw -B -Pnative native:compile -DskipTests

image: ## Build the JVM image
	docker build -t elastic-triage:jvm .

image-native: ## Build the native image (NATIVE_BUILDER_JVM_ARGS=-Xmx6g if memory is short)
	docker build -f Dockerfile.native $(if $(NATIVE_BUILDER_JVM_ARGS),--build-arg NATIVE_BUILDER_JVM_ARGS=$(NATIVE_BUILDER_JVM_ARGS)) \
	  -t elastic-triage:native .

bench/.venv: bench/scripts/requirements.txt
	python3 -m venv bench/.venv && bench/.venv/bin/pip install -q -r $<

report: bench/.venv ## report.md and charts for the latest run (or RUN=dir)
	$(PYTHON) bench/scripts/report.py $(or $(RUN),$(shell ls -d bench/results/*/ | sort | tail -1))

demo: ## Interactive live demo, step by step (DEMO_ARGS=--dry-run to rehearse)
	@scripts/demo.sh $(DEMO_ARGS)

clean: ## Remove build outputs
	./mvnw -B clean
	rm -rf bench/.venv

# --- Azure Container Apps (primary platform) --------------------------------------------------
# Recursive variables: evaluated only by the targets that use them.
AZ_SUBSCRIPTION ?= $(shell az account show --query id -o tsv 2>/dev/null)
AZ_LOCATION     ?= francecentral
AZ_TF           := terraform -chdir=infra/azure
AZ_ENV           = TF_VAR_subscription_id=$(AZ_SUBSCRIPTION) TF_VAR_location=$(AZ_LOCATION)
AZ_RG            = $(shell $(AZ_TF) output -raw resource_group 2>/dev/null)
AZ_ACR           = $(shell $(AZ_TF) output -raw acr_name 2>/dev/null)
AZ_REGISTRY      = $(shell $(AZ_TF) output -raw acr_login_server 2>/dev/null)
AZ_APP          ?= elastic-triage-native
AZ_FIXED_APP    ?= elastic-triage-fixed
AZ_PROVIDERS    := Microsoft.App Microsoft.ContainerRegistry Microsoft.OperationalInsights \
	Microsoft.ManagedIdentity Microsoft.Consumption

init: azure-init
plan: azure-plan ## Show the infrastructure changes (Azure)
apply: azure-apply ## Apply the reviewed plan (Azure, billable)
push: azure-push ## Push the native image to ACR
deploy: azure-deploy ## Roll out the pushed image, then smoke test (Azure)
url: azure-url ## Public URL of the service (Azure)
smoke: azure-smoke ## Smoke test the public URL (Azure)
bench-load: azure-bench-load ## Load profile, Azure Monitor CSVs, time back to zero
bench-coldstart: azure-bench-coldstart ## Cold start from zero replicas (RUNS=5)
bench-compare: azure-bench-compare ## Fixed (1 replica) versus elastic (0..4)
logs: azure-logs ## Stream the logs of the service (Azure)
destroy: azure-destroy ## Delete every Azure resource of the project

azure-init:
	$(AZ_TF) init -input=false

azure-plan: azure-init
	$(AZ_ENV) $(AZ_TF) plan -input=false -out=azure.tfplan

azure-apply:
	for ns in $(AZ_PROVIDERS); do az provider register --subscription $(AZ_SUBSCRIPTION) --namespace $$ns --wait; done
	$(AZ_TF) apply azure.tfplan
	@$(AZ_TF) output urls

azure-push: image-native
	az acr login -n $(AZ_ACR)
	docker tag elastic-triage:native $(AZ_REGISTRY)/native:$(VERSION)
	docker push $(AZ_REGISTRY)/native:$(VERSION)
	digest=$$(az acr repository show -n $(AZ_ACR) --image native:$(VERSION) --query digest -o tsv) && \
	  echo "native_image = \"$(AZ_REGISTRY)/native@$$digest\"" > infra/azure/image.auto.tfvars && \
	  cat infra/azure/image.auto.tfvars

azure-deploy: azure-push
	@image=$$(sed -n 's/^native_image = "\(.*\)"/\1/p' infra/azure/image.auto.tfvars); \
	apps=$$(az containerapp list -g $(AZ_RG) --query '[].name' -o tsv); \
	if [ -z "$$apps" ]; then \
	  echo "No Container App yet: run make plan, then make apply, to create it with $$image"; exit 1; \
	fi; \
	for app in $$apps; do \
	  echo "$$app -> $$image"; \
	  az containerapp update -n $$app -g $(AZ_RG) --image $$image --query properties.latestRevisionName -o tsv || exit 1; \
	done
	$(MAKE) --no-print-directory azure-smoke

AZ_URL           = https://$(shell az containerapp show -n $(AZ_APP) -g $(AZ_RG) --query properties.configuration.ingress.fqdn -o tsv 2>/dev/null)

azure-url:
	@echo "$(AZ_URL)"

azure-smoke:
	bench/scripts/smoke.sh $(AZ_URL)

azure-bench-load:
	AZ_RG=$(AZ_RG) bench/scripts/azure/load.sh $(AZ_APP) $(RESULTS)
	@echo "Results in $(RESULTS)"

azure-bench-coldstart:
	AZ_RG=$(AZ_RG) bench/scripts/azure/coldstart.sh $(RESULTS) $(AZ_APP)

# Needs fixed_capacity_app = true. The fixed app is billed while it exists.
azure-bench-compare:
	AZ_RG=$(AZ_RG) SKIP_ZERO=true bench/scripts/azure/load.sh $(AZ_FIXED_APP) $(RESULTS)
	AZ_RG=$(AZ_RG) bench/scripts/azure/load.sh $(AZ_APP) $(RESULTS)
	@echo "Results in $(RESULTS)."
	@echo "REMINDER: $(AZ_FIXED_APP) is billed while it runs. Set fixed_capacity_app = false, then make plan apply."

azure-report: report

azure-logs:
	az containerapp logs show -n $(AZ_APP) -g $(AZ_RG) --follow --format text

azure-github: ## Repository variables and the v*-only environment of the release workflow
	$(AZ_TF) output -json github_variables | jq -r 'to_entries[] | "\(.key) \(.value)"' | \
	  while read -r name value; do gh variable set "$$name" --body "$$value"; done
	echo '{"deployment_branch_policy":{"protected_branches":false,"custom_branch_policies":true}}' | \
	  gh api -X PUT "repos/{owner}/{repo}/environments/azure" --input - >/dev/null
	gh api -X POST "repos/{owner}/{repo}/environments/azure/deployment-branch-policies" \
	  -f name='v*' -f type=tag >/dev/null || true

azure-destroy:
	$(AZ_ENV) $(AZ_TF) destroy

# --- Google Cloud Run (secondary platform, docs/alternatives/cloud-run.md) --------------------
PROJECT_ID ?= $(shell gcloud config get-value project 2>/dev/null)
REGION     ?= europe-west1
REGISTRY   ?= $(REGION)-docker.pkg.dev/$(PROJECT_ID)/elastic-triage
TAG        ?= r-$(shell echo $(VERSION) | tr '[:upper:].' '[:lower:]-')
GCP_ENV     = PROJECT_ID=$(PROJECT_ID) REGION=$(REGION)
GCP_TF     := terraform -chdir=infra/envs/prod

gcp-push: image image-native ## Cloud Run: push both images to Artifact Registry
	gcloud auth configure-docker $(REGION)-docker.pkg.dev --quiet
	for variant in jvm native; do \
	  docker tag elastic-triage:$$variant $(REGISTRY)/$$variant:$(VERSION) && \
	  docker push $(REGISTRY)/$$variant:$(VERSION); \
	done

gcp-bootstrap: ## Cloud Run: create the Terraform state bucket (once)
	infra/bootstrap/create-state-bucket.sh $(PROJECT_ID) $(REGION)

gcp-infra-init:
	$(GCP_TF) init -backend-config=backend.hcl

gcp-infra-plan: gcp-infra-init ## Cloud Run: show the infrastructure changes
	$(GCP_TF) plan -out=gcp.tfplan

gcp-infra-apply: ## Cloud Run: apply the reviewed plan
	$(GCP_TF) apply gcp.tfplan

gcp-deploy: gcp-push ## Cloud Run: tagged revision, smoke test, traffic shift, both images
	for variant in jvm native; do \
	  digest=$$(gcloud artifacts docker images describe $(REGISTRY)/$$variant:$(VERSION) --format 'value(image_summary.digest)') && \
	  $(GCP_ENV) infra/scripts/deploy.sh elastic-triage-$$variant $(REGISTRY)/$$variant@$$digest $(TAG) || exit 1; \
	done

gcp-bench-load: ## Cloud Run: load profile on both services, metrics and scale to zero
	$(GCP_ENV) bench/scripts/load.sh elastic-triage-jvm $(RESULTS)
	$(GCP_ENV) bench/scripts/load.sh elastic-triage-native $(RESULTS)
	@echo "Results in $(RESULTS)"

gcp-bench-coldstart: ## Cloud Run: cold start from zero, JVM versus native (RUNS=5)
	$(GCP_ENV) bench/scripts/coldstart.sh $(RESULTS) elastic-triage-jvm elastic-triage-native

gcp-bench-compare: ## Cloud Run: fixed versus elastic; needs fixed_capacity_service = true
	$(GCP_ENV) bench/scripts/load.sh elastic-triage-fixed $(RESULTS)
	$(GCP_ENV) bench/scripts/load.sh elastic-triage-jvm $(RESULTS)
	@echo "Results in $(RESULTS). Set fixed_capacity_service = false again to stop paying for it."

gcp-logs: ## Cloud Run: stream the logs of a service (SERVICE=elastic-triage-native)
	gcloud beta run services logs tail $(or $(SERVICE),elastic-triage-native) --project $(PROJECT_ID) --region $(REGION)
