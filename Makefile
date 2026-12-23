NAMESPACE ?= observability
RELEASE_NAME ?= otel-lgtm
VALUES_FILE ?=
VALUES = $(if $(VALUES_FILE),-f "$(VALUES_FILE)")
HELM_FLAGS = -n $(NAMESPACE) $(VALUES) --timeout 15m
GRAFANA = $(if $(findstring grafana,$(RELEASE_NAME)),$(RELEASE_NAME),$(RELEASE_NAME)-grafana)
COLLECTOR = $(if $(findstring collector,$(RELEASE_NAME)),$(RELEASE_NAME),$(RELEASE_NAME)-collector)

.PHONY: help deps install install-minimal upgrade uninstall status check grafana password otlp lint template package
.DEFAULT_GOAL := help

help: ## Show available targets
	@awk -F ':.*## ' '/^[a-z-]+:.*## / {printf "  %-18s %s\n", $$1, $$2}' $(MAKEFILE_LIST)

deps: ## Download the versions in Chart.lock
	helm repo add grafana-community https://grafana-community.github.io/helm-charts
	helm repo add grafana https://grafana.github.io/helm-charts
	helm repo add open-telemetry https://open-telemetry.github.io/opentelemetry-helm-charts
	helm repo add seaweedfs https://seaweedfs.github.io/seaweedfs/helm
	helm repo update grafana-community grafana open-telemetry seaweedfs
	helm dependency build --skip-refresh

# The storage chart creates buckets in a post-install hook. Wait after the hook.
install: deps ## Install a new stack and wait for workloads
	helm install $(RELEASE_NAME) . $(HELM_FLAGS) --create-namespace
	$(MAKE) ready

.PHONY: ready
ready:
	kubectl -n $(NAMESPACE) rollout status deployment,statefulset,daemonset -l app.kubernetes.io/instance=$(RELEASE_NAME) --timeout=10m

install-minimal: ## Install with smaller disks
	$(MAKE) install VALUES_FILE=examples/minimal-values.yaml

upgrade: deps ## Upgrade a 0.2.x release with the selected values
	@helm list -n $(NAMESPACE) --filter '^$(RELEASE_NAME)$$' | grep -q 'otel-lgtm-stack-0\.2\.' || { echo "Expected a 0.2.x release. See docs/README.md for migration."; exit 1; }
	helm upgrade $(RELEASE_NAME) . $(HELM_FLAGS) --reset-values
	$(MAKE) ready

uninstall: ## Remove this release only (back up storage first)
	helm uninstall $(RELEASE_NAME) -n $(NAMESPACE)

status: ## Show release status and pods
	helm status $(RELEASE_NAME) -n $(NAMESPACE)
	kubectl get pods,pvc -n $(NAMESPACE) -l app.kubernetes.io/instance=$(RELEASE_NAME)

check: ## Verify dashboards and all three telemetry backends
	bash scripts/check-kind.sh $(NAMESPACE) $(RELEASE_NAME)

grafana: ## Forward Grafana to localhost:3000
	kubectl port-forward -n $(NAMESPACE) svc/$(GRAFANA) 3000:80

password: ## Print the generated Grafana password
	@kubectl -n $(NAMESPACE) get secret $(GRAFANA) -o go-template='{{index .data "admin-password" | base64decode}}{{"\n"}}'

otlp: ## Forward local OTLP gRPC and HTTP ports
	kubectl port-forward -n $(NAMESPACE) svc/$(COLLECTOR) 4317:4317 4318:4318

lint: ## Validate the chart and its examples after make deps
	bash scripts/validate.sh

template: ## Render manifests to stdout (includes Secrets)
	@helm template $(RELEASE_NAME) . -n $(NAMESPACE) $(VALUES)

package: deps lint ## Build a chart archive including dependencies
	helm package .
