#!/usr/bin/env bash
set -euo pipefail

# The operator creates the collector asynchronously after Helm returns.
kubectl -n observability wait --for=create daemonset/otel-collector --timeout=5m
kubectl -n observability rollout status deployment,statefulset,daemonset --timeout=10m

# Exercise the Services through the API server without exposing host ports.
for endpoint in grafana:80/api/health loki-query-frontend:3100/ready mimir-query-frontend:8080/ready tempo-query-frontend:3200/ready; do
  echo "Checking $endpoint"
  kubectl get --raw "/api/v1/namespaces/observability/services/http:otel-lgtm-${endpoint%%/*}/proxy/${endpoint#*/}"
done
