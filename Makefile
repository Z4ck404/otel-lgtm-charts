.PHONY: help install uninstall upgrade lint package clean

NAMESPACE ?= observability
RELEASE_NAME ?= otel-lgtm
VALUES_FILE ?= values.yaml

help: ## Show available targets
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | sort | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-20s\033[0m %s\n", $$1, $$2}'

deps: ## Build the locked Helm dependencies
	helm repo add grafana-community https://grafana-community.github.io/helm-charts
	helm repo add grafana https://grafana.github.io/helm-charts
	helm repo add open-telemetry https://open-telemetry.github.io/opentelemetry-helm-charts
	helm repo add jetstack https://charts.jetstack.io
	helm repo update
	helm dependency build --skip-refresh

install-cert-manager: ## Install cert-manager
	kubectl create namespace cert-manager --dry-run=client -o yaml | kubectl apply -f -
	helm upgrade --install cert-manager jetstack/cert-manager \
		--namespace cert-manager \
		--version v1.14.5 \
		--set installCRDs=true \
		--wait --timeout 5m

install: deps ## Install the chart
	@if helm status $(RELEASE_NAME) -n $(NAMESPACE) >/dev/null 2>&1; then \
		echo "Release exists. Use 'make upgrade' instead"; exit 1; \
	fi
	kubectl create namespace $(NAMESPACE) --dry-run=client -o yaml | kubectl apply -f -
	helm install $(RELEASE_NAME) . -n $(NAMESPACE) -f $(VALUES_FILE) --timeout 15m

install-minimal: deps ## Install with minimal resources
	@if helm status $(RELEASE_NAME) -n $(NAMESPACE) >/dev/null 2>&1; then \
		echo "Release exists. Use 'make upgrade' instead"; exit 1; \
	fi
	kubectl create namespace $(NAMESPACE) --dry-run=client -o yaml | kubectl apply -f -
	helm install $(RELEASE_NAME) . -n $(NAMESPACE) -f examples/minimal-values.yaml --timeout 15m

upgrade: ## Upgrade the chart
	helm upgrade $(RELEASE_NAME) . -n $(NAMESPACE) -f $(VALUES_FILE) --timeout 15m

uninstall: ## Uninstall the chart
	helm uninstall $(RELEASE_NAME) -n $(NAMESPACE) || true
	kubectl delete namespace $(NAMESPACE) --wait=false

cleanup: ## Clean up leftover OTEL resources
	@echo "Cleaning up leftover OpenTelemetry resources..."
	kubectl delete opentelemetrycollector -n $(NAMESPACE) --all --force --grace-period=0 2>/dev/null || true
	kubectl delete clusterrolebinding otel --ignore-not-found=true
	kubectl delete clusterrole otel --ignore-not-found=true
	@echo "Cleanup complete!"

uninstall-all: uninstall cleanup ## Uninstall everything including cert-manager and cleanup
	helm uninstall cert-manager -n cert-manager || true
	kubectl delete namespace cert-manager --wait=false

status: ## Show deployment status
	helm status $(RELEASE_NAME) -n $(NAMESPACE)
	@echo "\nPods:"
	@kubectl get pods -n $(NAMESPACE)

grafana: ## Port forward to Grafana
	kubectl port-forward -n $(NAMESPACE) svc/$(RELEASE_NAME)-grafana 3000:80

lint: ## Lint the chart
	helm lint .

template: ## Generate Kubernetes manifests
	helm template $(RELEASE_NAME) . -n $(NAMESPACE) -f $(VALUES_FILE) > manifests.yaml

package: lint ## Package the chart
	helm package .

clean: ## Clean generated files
	rm -f *.tgz manifests.yaml
	rm -rf charts/

.DEFAULT_GOAL := help
