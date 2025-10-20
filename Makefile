.PHONY: help install uninstall upgrade test test-data grafana lint package clean

NAMESPACE ?= observability
RELEASE_NAME ?= otel-lgtm
VALUES_FILE ?= values.yaml

help: ## Show this help message
	@echo 'Usage: make [target]'
	@echo ''
	@echo 'Available targets:'
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | sort | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-20s\033[0m %s\n", $$1, $$2}'

deps: ## Add required Helm repositories
	@echo "Adding Helm repositories..."
	helm repo add grafana https://grafana.github.io/helm-charts
	helm repo add open-telemetry https://open-telemetry.github.io/opentelemetry-helm-charts
	helm repo add jetstack https://charts.jetstack.io
	helm repo update
	@echo "Updating chart dependencies..."
	helm dependency update

check-cert-manager: ## Check if cert-manager is installed
	@echo "Checking for cert-manager..."
	@if ! kubectl get namespace cert-manager >/dev/null 2>&1; then \
		echo "❌ cert-manager is not installed!"; \
		echo ""; \
		echo "cert-manager is required for OpenTelemetry Operator webhooks."; \
		echo ""; \
		echo "To install cert-manager, run:"; \
		echo "  make install-cert-manager"; \
		echo ""; \
		exit 1; \
	else \
		echo "✅ cert-manager is installed"; \
	fi

install-cert-manager: ## Install cert-manager (required for OpenTelemetry Operator)
	@echo "Installing cert-manager..."
	helm repo add jetstack https://charts.jetstack.io
	helm repo update
	kubectl create namespace cert-manager --dry-run=client -o yaml | kubectl apply -f -
	helm install cert-manager jetstack/cert-manager \
		--namespace cert-manager \
		--version v1.14.5 \
		--set installCRDs=true \
		--wait \
		--timeout 5m
	@echo "✅ cert-manager installed successfully"
	@echo "Waiting for cert-manager to be ready..."
	@kubectl wait --for=condition=ready pod -l app.kubernetes.io/instance=cert-manager -n cert-manager --timeout=2m

install: deps check-cert-manager ## Install the chart
	@echo "Installing $(RELEASE_NAME) in namespace $(NAMESPACE)..."
	@if helm status $(RELEASE_NAME) -n $(NAMESPACE) >/dev/null 2>&1; then \
		echo "❌ Release $(RELEASE_NAME) already exists in namespace $(NAMESPACE)"; \
		echo "Run 'make uninstall' or 'make upgrade' instead"; \
		exit 1; \
	fi
	kubectl create namespace $(NAMESPACE) --dry-run=client -o yaml | kubectl apply -f -
	helm install $(RELEASE_NAME) . \
		--namespace $(NAMESPACE) \
		--values $(VALUES_FILE) \
		--timeout 15m

install-minimal: deps check-cert-manager ## Install with minimal resources (for testing)
	@echo "Installing $(RELEASE_NAME) with minimal configuration..."
	@if helm status $(RELEASE_NAME) -n $(NAMESPACE) >/dev/null 2>&1; then \
		echo "❌ Release $(RELEASE_NAME) already exists in namespace $(NAMESPACE)"; \
		echo "Run 'make uninstall' or 'make upgrade' instead"; \
		exit 1; \
	fi
	kubectl create namespace $(NAMESPACE) --dry-run=client -o yaml | kubectl apply -f -
	helm install $(RELEASE_NAME) . \
		--namespace $(NAMESPACE) \
		--values examples/minimal-values.yaml \
		--timeout 15m

install-dry-run: deps ## Dry run installation (test without actually installing)
	@echo "Dry run: Installing $(RELEASE_NAME) in namespace $(NAMESPACE)..."
	helm install $(RELEASE_NAME) . \
		--namespace $(NAMESPACE) \
		--values $(VALUES_FILE) \
		--dry-run \
		--debug | head -100

upgrade: ## Upgrade the chart
	@echo "Upgrading $(RELEASE_NAME)..."
	helm upgrade $(RELEASE_NAME) . \
		--namespace $(NAMESPACE) \
		--values $(VALUES_FILE) \
		--timeout 15m

upgrade-wait: ## Upgrade the chart and wait for resources to be ready
	@echo "Upgrading $(RELEASE_NAME) (waiting for resources)..."
	helm upgrade $(RELEASE_NAME) . \
		--namespace $(NAMESPACE) \
		--values $(VALUES_FILE) \
		--wait \
		--timeout 15m

uninstall: ## Uninstall the chart
	@echo "Uninstalling $(RELEASE_NAME)..."
	helm uninstall $(RELEASE_NAME) --namespace $(NAMESPACE)

clean-namespace: ## Force cleanup of namespace resources (use after uninstall if namespace won't delete)
	@echo "⚠️  Force cleaning namespace $(NAMESPACE)..."
	@echo "This will delete all resources in the namespace."
	@read -p "Are you sure? [y/N] " -n 1 -r; \
	echo; \
	if [[ $$REPLY =~ ^[Yy]$$ ]]; then \
		echo "Removing finalizers from OpenTelemetry Collectors..."; \
		kubectl get opentelemetrycollectors.opentelemetry.io -n $(NAMESPACE) -o name 2>/dev/null | xargs -I {} kubectl patch {} -n $(NAMESPACE) -p '{"metadata":{"finalizers":[]}}' --type=merge 2>/dev/null || true; \
		echo "Removing finalizers from PVCs..."; \
		kubectl get pvc -n $(NAMESPACE) -o name 2>/dev/null | xargs -I {} kubectl patch {} -n $(NAMESPACE) -p '{"metadata":{"finalizers":[]}}' --type=merge 2>/dev/null || true; \
		echo "Removing finalizers from PVs..."; \
		kubectl get pv -o name 2>/dev/null | xargs -I {} kubectl patch {} -p '{"metadata":{"finalizers":[]}}' --type=merge 2>/dev/null || true; \
		echo "Deleting OpenTelemetry resources..."; \
		kubectl delete opentelemetrycollectors.opentelemetry.io --all -n $(NAMESPACE) --grace-period=0 --force 2>/dev/null || true; \
		kubectl delete instrumentation.opentelemetry.io --all -n $(NAMESPACE) --grace-period=0 --force 2>/dev/null || true; \
		echo "Deleting all resources in namespace..."; \
		kubectl delete all --all -n $(NAMESPACE) --grace-period=0 --force 2>/dev/null || true; \
		kubectl delete pvc --all -n $(NAMESPACE) --grace-period=0 --force 2>/dev/null || true; \
		kubectl delete configmap --all -n $(NAMESPACE) 2>/dev/null || true; \
		kubectl delete secret --all -n $(NAMESPACE) 2>/dev/null || true; \
		kubectl delete sa --all -n $(NAMESPACE) 2>/dev/null || true; \
		kubectl delete rolebinding --all -n $(NAMESPACE) 2>/dev/null || true; \
		kubectl delete role --all -n $(NAMESPACE) 2>/dev/null || true; \
		echo "Deleting namespace..."; \
		kubectl delete namespace $(NAMESPACE) --grace-period=0 --force 2>/dev/null || true; \
		echo "Waiting for namespace to be removed..."; \
		for i in {1..30}; do \
			if ! kubectl get namespace $(NAMESPACE) >/dev/null 2>&1; then \
				echo "✅ Namespace cleaned successfully"; \
				break; \
			fi; \
			if [ $$i -eq 30 ]; then \
				echo "⚠️  Namespace still exists, trying to remove finalizers..."; \
				kubectl get namespace $(NAMESPACE) -o json 2>/dev/null | jq '.spec.finalizers = []' | kubectl replace --raw "/api/v1/namespaces/$(NAMESPACE)/finalize" -f - 2>/dev/null || true; \
			fi; \
			sleep 2; \
		done; \
	else \
		echo "Cancelled."; \
	fi

uninstall-clean: uninstall ## Uninstall and force cleanup namespace
	@sleep 5
	@if kubectl get namespace $(NAMESPACE) >/dev/null 2>&1; then \
		echo "Namespace still exists, forcing cleanup..."; \
		$(MAKE) clean-namespace REPLY=y; \
	else \
		echo "✅ Namespace already deleted"; \
	fi

uninstall-cert-manager: ## Uninstall cert-manager
	@echo "Uninstalling cert-manager..."
	helm uninstall cert-manager --namespace cert-manager
	kubectl delete namespace cert-manager

uninstall-all: uninstall uninstall-cert-manager ## Uninstall everything including cert-manager
	@echo "✓ Everything uninstalled"

test: ## Run installation tests
	@echo "Running tests..."
	./scripts/test-installation.sh $(NAMESPACE) $(RELEASE_NAME)

test-data: ## Send test telemetry data
	@echo "Sending test data..."
	./scripts/send-test-data.sh $(NAMESPACE) $(RELEASE_NAME)

grafana: ## Port forward to Grafana
	@echo "Port forwarding to Grafana..."
	@echo "Open http://localhost:3000 (admin/admin)"
	kubectl port-forward -n $(NAMESPACE) svc/$(RELEASE_NAME)-lgtm-distributed-grafana 3000:80

status: ## Show deployment status
	@echo "Helm Release Status:"
	@helm status $(RELEASE_NAME) -n $(NAMESPACE)
	@echo ""
	@echo "Pods:"
	@kubectl get pods -n $(NAMESPACE)
	@echo ""
	@echo "Services:"
	@kubectl get svc -n $(NAMESPACE)

logs-gateway: ## View gateway collector logs
	@echo "Gateway collector logs:"
	kubectl logs -n $(NAMESPACE) -l app.kubernetes.io/component=opentelemetry-collector,collector=gateway --tail=100 -f

logs-daemon: ## View daemon collector logs
	@echo "Daemon collector logs:"
	kubectl logs -n $(NAMESPACE) -l app.kubernetes.io/component=opentelemetry-collector,collector=daemon --tail=100 -f

logs-grafana: ## View Grafana logs
	@echo "Grafana logs:"
	kubectl logs -n $(NAMESPACE) -l app.kubernetes.io/name=grafana --tail=100 -f

lint: ## Lint the chart
	@echo "Linting chart..."
	helm lint .

template: ## Generate Kubernetes manifests
	@echo "Generating manifests..."
	helm template $(RELEASE_NAME) . \
		--namespace $(NAMESPACE) \
		--values $(VALUES_FILE) \
		> manifests.yaml
	@echo "Manifests saved to manifests.yaml"

package: lint ## Package the chart
	@echo "Packaging chart..."
	helm package .

clean: ## Clean generated files
	@echo "Cleaning..."
	rm -f *.tgz
	rm -f manifests.yaml
	rm -rf charts/

update-deps: ## Update chart dependencies
	@echo "Updating dependencies..."
	helm dependency update

validate: lint ## Validate the chart
	@echo "Validating chart..."
	helm template $(RELEASE_NAME) . --namespace $(NAMESPACE) --values $(VALUES_FILE) | kubectl apply --dry-run=client -f -
	@echo "✓ Validation passed"

# Development targets
dev-install: install-cert-manager install-minimal ## Quick dev setup (cert-manager + install + test)
	@echo "Running tests..."
	@./scripts/test-installation.sh $(NAMESPACE) $(RELEASE_NAME) || true
	@echo ""
	@echo "To access Grafana, run: make grafana"

dev-reset: uninstall install-minimal ## Reset dev environment (keeps cert-manager)

dev-reset-all: uninstall-all install-cert-manager install-minimal ## Complete reset (including cert-manager)

# Documentation
docs: ## Open documentation
	@echo "Documentation files:"
	@echo "  - README.md - Main documentation"
	@echo "  - QUICKSTART.md - Quick start guide"
	@echo "  - examples/ - Example configurations"

.DEFAULT_GOAL := help
