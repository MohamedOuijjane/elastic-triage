PROJECT_ID ?= $(shell gcloud config get-value project 2>/dev/null)
REGION     ?= europe-west1
REGISTRY   ?= $(REGION)-docker.pkg.dev/$(PROJECT_ID)/elastic-triage
VERSION    ?= $(shell git describe --tags --always --dirty)
TAG        ?= r-$(shell echo $(VERSION) | tr '[:upper:].' '[:lower:]-')
RESULTS    ?= bench/results/$(shell date -u +%Y%m%dT%H%M%SZ)
TF         := terraform -chdir=infra/envs/prod
PYTHON     ?= bench/.venv/bin/python

export PROJECT_ID REGION

.DEFAULT_GOAL := help
.PHONY: help build test run native image image-native push bootstrap infra-init infra-plan infra-apply \
	deploy bench-load bench-coldstart bench-compare report logs clean

help: ## List the targets
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk -F ':.*## ' '{printf "  %-16s %s\n", $$1, $$2}'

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

image-native: ## Build the native image
	docker build -f Dockerfile.native -t elastic-triage:native .

push: image image-native ## Push both images to Artifact Registry
	gcloud auth configure-docker $(REGION)-docker.pkg.dev --quiet
	for variant in jvm native; do \
	  docker tag elastic-triage:$$variant $(REGISTRY)/$$variant:$(VERSION) && \
	  docker push $(REGISTRY)/$$variant:$(VERSION); \
	done

bootstrap: ## Create the Terraform state bucket (once)
	infra/bootstrap/create-state-bucket.sh $(PROJECT_ID) $(REGION)

infra-init:
	$(TF) init -backend-config=backend.hcl

infra-plan: infra-init ## Show the infrastructure changes
	$(TF) plan -out=tfplan

infra-apply: ## Apply the reviewed plan
	$(TF) apply tfplan

deploy: push ## Roll out both services: tagged revision, smoke test, traffic shift
	for variant in jvm native; do \
	  digest=$$(gcloud artifacts docker images describe $(REGISTRY)/$$variant:$(VERSION) --format 'value(image_summary.digest)') && \
	  infra/scripts/deploy.sh elastic-triage-$$variant $(REGISTRY)/$$variant@$$digest $(TAG) || exit 1; \
	done

bench/.venv: bench/scripts/requirements.txt
	python3 -m venv bench/.venv && bench/.venv/bin/pip install -q -r $<

bench-load: ## Load profile on both services, metrics and scale to zero
	bench/scripts/load.sh elastic-triage-jvm $(RESULTS)
	bench/scripts/load.sh elastic-triage-native $(RESULTS)
	@echo "Results in $(RESULTS)"

bench-coldstart: ## Cold start from zero, JVM versus native (RUNS=5)
	bench/scripts/coldstart.sh $(RESULTS) elastic-triage-jvm elastic-triage-native

bench-compare: ## Fixed (1 instance) versus elastic (0..4); needs fixed_capacity_service = true
	bench/scripts/load.sh elastic-triage-fixed $(RESULTS)
	bench/scripts/load.sh elastic-triage-jvm $(RESULTS)
	@echo "Results in $(RESULTS). Set fixed_capacity_service = false again to stop paying for it."

report: bench/.venv ## Build report.md and charts for the latest run (or RUN=dir)
	$(PYTHON) bench/scripts/report.py $(or $(RUN),$(shell ls -d bench/results/*/ | sort | tail -1))

logs: ## Stream the logs of a service (SERVICE=elastic-triage-native)
	gcloud beta run services logs tail $(or $(SERVICE),elastic-triage-native) --project $(PROJECT_ID) --region $(REGION)

clean: ## Remove build outputs
	./mvnw -B clean
	rm -rf bench/.venv
